package com.unboundstudio.app.assets

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Genera miniaturas PNG reales en almacenamiento local para recursos que no tienen
 * URL de imagen remota (HDRI .hdr RGBE, Shaders en esfera 3D, Heightmaps de terreno,
 * muestras WAV de audio y especímenes reales de fuentes TTF/OTF).
 */
object AssetPreviewRenderer {

    fun ensurePreviewPng(
        asset: CatalogAsset,
        sourceFile: File?,
        previewOutFile: File,
    ): Pair<File?, PreviewSourceType> {
        if (previewOutFile.exists() && previewOutFile.length() > 128L) {
            return previewOutFile to asset.previewSource
        }
        previewOutFile.parentFile?.mkdirs()

        val ext = sourceFile?.extension?.lowercase().orEmpty()
        val result: Pair<Bitmap?, PreviewSourceType> = when {
            ext == "hdr" && sourceFile != null && sourceFile.exists() -> {
                decodeRadianceHdrToBitmap(sourceFile, 320, 180) to PreviewSourceType.HDRI_TONEMAPPED
            }
            (ext == "png" || ext == "jpg" || ext == "jpeg" || ext == "webp") &&
                sourceFile != null && sourceFile.exists() -> {
                if (asset.resourceSubtype == ResourceSubtype.TERRAIN_HEIGHTMAP) {
                    renderHeightmapReliefFromImage(sourceFile, 320, 220) to PreviewSourceType.TERRAIN_HEIGHTMAP_RENDER
                } else {
                    return sourceFile to PreviewSourceType.EXTRACTED_TEXTURE
                }
            }
            asset.resourceCategory == ResourceCategory.SHADER -> {
                renderShaderSpherePreview(asset, 320, 220) to PreviewSourceType.SHADER_SPHERE_RENDER
            }
            asset.resourceCategory == ResourceCategory.TERRAIN -> {
                renderProceduralTerrainPreview(asset.slug, 320, 220) to PreviewSourceType.TERRAIN_HEIGHTMAP_RENDER
            }
            asset.resourceSubtype == ResourceSubtype.AUDIO_STREAM -> {
                renderAudioWaveformPreview(asset.title, sourceFile, 320, 220) to PreviewSourceType.AUDIO_WAVEFORM
            }
            asset.resourceSubtype == ResourceSubtype.FONT_DYNAMIC && sourceFile != null && sourceFile.exists() -> {
                renderFontSpecimenPreview(asset.title, sourceFile, 320, 220) to PreviewSourceType.FONT_SPECIMEN
            }
            asset.resourceCategory == ResourceCategory.ANIMATION -> {
                renderRigSkeletonPreview(asset.title, 320, 220) to PreviewSourceType.ILLUSTRATIVE_BADGED
            }
            else -> null to asset.previewSource
        }

        val bmp = result.first ?: return null to asset.previewSource
        return runCatching {
            File(previewOutFile.parent!!).mkdirs()
            previewOutFile.outputStream().use { out ->
                bmp.compress(Bitmap.CompressFormat.PNG, 92, out)
            }
            bmp.recycle()
            previewOutFile to result.second
        }.getOrElse {
            bmp.recycle()
            null to asset.previewSource
        }
    }

    /**
     * Decodificador Radiance RGBE (.hdr) a Bitmap tonemapped Reinhard.
     */
    fun decodeRadianceHdrToBitmap(hdrFile: File, targetW: Int = 320, targetH: Int = 180): Bitmap? =
        runCatching {
            val bytes = hdrFile.readBytes()
            decodeRadianceHdrBytes(bytes, targetW, targetH)
        }.getOrNull()

    fun decodeRadianceHdrBytes(bytes: ByteArray, targetW: Int = 320, targetH: Int = 180): Bitmap? {
        if (bytes.size < 20) return null
        var pos = 0
        var headerLineCount = 0
        var resLine = ""
        while (pos < bytes.size && headerLineCount < 64) {
            val lineEnd = findNewline(bytes, pos)
            val line = String(bytes, pos, lineEnd - pos, Charsets.US_ASCII).trim()
            pos = min(bytes.size, lineEnd + 1)
            headerLineCount++
            if (line.startsWith("-Y ") || line.startsWith("+Y ")) {
                resLine = line
                break
            }
        }
        val m = Regex("""[+-]Y\s+(\d+)\s+[+-]X\s+(\d+)""").find(resLine) ?: return null
        val srcH = m.groupValues[1].toIntOrNull()?.coerceIn(1, 4096) ?: return null
        val srcW = m.groupValues[2].toIntOrNull()?.coerceIn(1, 8192) ?: return null

        val rgbFloat = FloatArray(srcW * srcH * 3)
        val scanline = ByteArray(srcW * 4)

        for (y in 0 until srcH) {
            if (pos + 4 > bytes.size) break
            val b0 = bytes[pos].toInt() and 0xFF
            val b1 = bytes[pos + 1].toInt() and 0xFF
            val b2 = bytes[pos + 2].toInt() and 0xFF
            val b3 = bytes[pos + 3].toInt() and 0xFF

            if (b0 == 2 && b1 == 2 && ((b2 shl 8) or b3) == srcW && srcW in 8..32767) {
                pos += 4
                for (ch in 0 until 4) {
                    var x = 0
                    while (x < srcW && pos < bytes.size) {
                        val code = bytes[pos++].toInt() and 0xFF
                        if (code > 128) {
                            val count = code and 127
                            val value = if (pos < bytes.size) bytes[pos++] else 0
                            for (k in 0 until count) {
                                if (x < srcW) scanline[x * 4 + ch] = value
                                x++
                            }
                        } else {
                            val count = code
                            for (k in 0 until count) {
                                if (x < srcW && pos < bytes.size) {
                                    scanline[x * 4 + ch] = bytes[pos++]
                                } else if (pos < bytes.size) {
                                    pos++
                                }
                                x++
                            }
                        }
                    }
                }
            } else {
                val needed = srcW * 4
                val avail = min(needed, bytes.size - pos)
                System.arraycopy(bytes, pos, scanline, 0, avail)
                pos += avail
            }

            val rowOffset = y * srcW * 3
            for (x in 0 until srcW) {
                val r = scanline[x * 4].toInt() and 0xFF
                val g = scanline[x * 4 + 1].toInt() and 0xFF
                val b = scanline[x * 4 + 2].toInt() and 0xFF
                val e = scanline[x * 4 + 3].toInt() and 0xFF
                if (e != 0) {
                    val f = Math.scalb(1.0f, e - 128 - 8)
                    rgbFloat[rowOffset + x * 3] = r * f
                    rgbFloat[rowOffset + x * 3 + 1] = g * f
                    rgbFloat[rowOffset + x * 3 + 2] = b * f
                }
            }
        }

        val bmp = Bitmap.createBitmap(targetW, targetH, Bitmap.Config.ARGB_8888)
        for (ty in 0 until targetH) {
            val sy = (ty * srcH) / targetH
            for (tx in 0 until targetW) {
                val sx = (tx * srcW) / targetW
                val idx = (sy * srcW + sx) * 3
                val lr = tonemapSrgb(rgbFloat[idx])
                val lg = tonemapSrgb(rgbFloat[idx + 1])
                val lb = tonemapSrgb(rgbFloat[idx + 2])
                bmp.setPixel(tx, ty, Color.rgb(lr, lg, lb))
            }
        }
        return bmp
    }

    private fun findNewline(bytes: ByteArray, start: Int): Int {
        var i = start
        while (i < bytes.size && bytes[i] != '\n'.code.toByte()) i++
        return i
    }

    private fun tonemapSrgb(v: Float): Int {
        val mapped = v / (1.0f + max(0f, v))
        val gamma = mapped.pow(1f / 2.2f)
        return (gamma * 255f).toInt().coerceIn(0, 255)
    }

    /**
     * Renderiza una esfera 3D iluminada sobre cuadrícula obsidiana para previsualizar
     * cada shader de superficie o cúpula sky de forma real y diferenciada.
     */
    fun renderShaderSpherePreview(asset: CatalogAsset, width: Int = 320, height: Int = 220): Bitmap {
        val bmp = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val slug = asset.slug.lowercase()
        val isSky = asset.resourceSubtype == ResourceSubtype.SHADER_ENVIRONMENT || asset.shaderCode.contains("shader_type sky")

        if (isSky) {
            for (y in 0 until height) {
                val v = 1f - y.toFloat() / height.toFloat()
                for (x in 0 until width) {
                    val u = x.toFloat() / width.toFloat()
                    val horizonGlow = max(0f, 1f - abs(v - 0.36f) * 3.8f)
                    val starHash = ((x * 73856093) xor (y * 19349663)) and 0x3FF
                    val star = if (v > 0.42f && starHash == 17) 0.92f else 0f
                    val sunDist = sqrt((u - 0.68f) * (u - 0.68f) + (v - 0.45f) * (v - 0.45f))
                    val sun = max(0f, 1f - sunDist * 9f).pow(2f)
                    val r = ((0.05f + 0.35f * horizonGlow + 0.95f * sun + star) * 255f).toInt().coerceIn(0, 255)
                    val g = ((0.07f + 0.19f * horizonGlow + 0.62f * sun + star) * 255f).toInt().coerceIn(0, 255)
                    val b = ((0.18f + 0.24f * v + 0.28f * horizonGlow + star) * 255f).toInt().coerceIn(0, 255)
                    bmp.setPixel(x, y, Color.rgb(r, g, b))
                }
            }
            return bmp
        }

        val cx = width * 0.5f
        val cy = height * 0.49f
        val radius = min(width, height) * 0.35f
        val lx = -0.45f
        val ly = -0.62f
        val lz = 0.64f

        for (y in 0 until height) {
            for (x in 0 until width) {
                val dx = (x - cx) / radius
                val dy = (y - cy) / radius
                val r2 = dx * dx + dy * dy
                if (r2 <= 1f) {
                    val nz = sqrt(max(0f, 1f - r2))
                    val nx = dx
                    val ny = dy
                    val diff = max(0.08f, nx * lx + ny * ly + nz * lz)
                    val fresnel = (1f - nz).pow(2.4f)
                    val hx = lx
                    val hy = ly
                    val hz = lz + 1f
                    val hLen = sqrt(hx * hx + hy * hy + hz * hz)
                    val spec = max(0f, (nx * hx + ny * hy + nz * hz) / hLen).pow(28f)

                    val (cr, cg, cb) = when {
                        slug.contains("agua") || slug.contains("water") -> {
                            val ripple = 0.5f + 0.5f * sin(nx * 14f + ny * 9f) * cos(ny * 12f)
                            Triple(
                                0.04f + 0.14f * diff + 0.35f * fresnel + 0.7f * spec + 0.05f * ripple,
                                0.34f + 0.32f * diff + 0.45f * fresnel + 0.75f * spec + 0.08f * ripple,
                                0.52f + 0.36f * diff + 0.48f * fresnel + 0.85f * spec,
                            )
                        }
                        slug.contains("fuego") || slug.contains("fire") -> {
                            val turb = 0.5f + 0.5f * sin(nx * 9f + sin(ny * 7f) * 1.5f)
                            val heat = (1f - (ny + 1f) * 0.4f) * 0.65f + turb * 0.45f
                            Triple(
                                0.65f + 0.35f * heat,
                                0.12f + 0.55f * heat * heat,
                                0.03f + 0.12f * heat * fresnel,
                            )
                        }
                        slug.contains("escudo") || slug.contains("shield") || slug.contains("energ") -> {
                            val hex = abs(sin(nx * 15f) * sin(ny * 15f + nx * 7f))
                            val rim = fresnel * 1.15f + (1f - min(1f, hex * 3f)) * 0.35f
                            Triple(
                                0.05f + 0.25f * rim + 0.4f * spec,
                                0.35f + 0.55f * rim + 0.5f * spec,
                                0.65f + 0.35f * rim + 0.7f * spec,
                            )
                        }
                        slug.contains("holo") -> {
                            val scan = if (((y / 3) % 2) == 0) 1.0f else 0.38f
                            Triple(
                                (0.04f + 0.22f * fresnel) * scan,
                                (0.48f + 0.42f * fresnel + 0.3f * diff) * scan,
                                (0.58f + 0.42f * fresnel + 0.3f * diff) * scan,
                            )
                        }
                        else -> {
                            Triple(
                                0.22f + 0.65f * diff + 0.45f * spec,
                                0.18f + 0.32f * diff + 0.35f * spec,
                                0.12f + 0.18f * diff + 0.25f * spec,
                            )
                        }
                    }
                    bmp.setPixel(
                        x,
                        y,
                        Color.rgb(
                            (cr * 255f).toInt().coerceIn(0, 255),
                            (cg * 255f).toInt().coerceIn(0, 255),
                            (cb * 255f).toInt().coerceIn(0, 255),
                        ),
                    )
                } else {
                    // Backdrop oscuro de estudio con sutil cuadrícula de fondo
                    val gx = if (x % 24 == 0) 1 else 0
                    val gy = if (y % 24 == 0) 1 else 0
                    val line = if (gx + gy > 0) 10 else 0
                    bmp.setPixel(x, y, Color.rgb(14 + line, 18 + line, 26 + line))
                }
            }
        }
        return bmp
    }

    fun renderHeightmapReliefFromImage(imageFile: File, width: Int = 320, height: Int = 220): Bitmap {
        val src = runCatching { android.graphics.BitmapFactory.decodeFile(imageFile.absolutePath) }.getOrNull()
        val bmp = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        if (src == null) {
            return renderProceduralTerrainPreview(imageFile.nameWithoutExtension, width, height)
        }
        val sw = src.width
        val sh = src.height
        for (y in 0 until height) {
            val sy = ((y * sh) / height).coerceIn(0, sh - 1)
            for (x in 0 until width) {
                val sx = ((x * sw) / width).coerceIn(0, sw - 1)
                val sxNext = min(sw - 1, sx + 1)
                val syNext = min(sh - 1, sy + 1)
                val h = Color.red(src.getPixel(sx, sy)) / 255f
                val hx = Color.red(src.getPixel(sxNext, sy)) / 255f
                val hy = Color.red(src.getPixel(sx, syNext)) / 255f
                val slope = ((h - hx) * 3.5f + (h - hy) * 3.5f + 0.55f).coerceIn(0.25f, 1.35f)
                val seaContour = if (abs(h - 0.35f) < 0.015f) 1 else 0
                val (r, g, b) = when {
                    seaContour == 1 -> Triple(255, 122, 0) // Nivel de referencia Y=0 resaltado en ámbar
                    h < 0.35f -> Triple((28 * slope).toInt(), (72 * slope).toInt(), (110 * slope).toInt())
                    h < 0.62f -> Triple((52 * slope).toInt(), (118 * slope).toInt(), (64 * slope).toInt())
                    h < 0.84f -> Triple((128 * slope).toInt(), (110 * slope).toInt(), (88 * slope).toInt())
                    else -> Triple((220 * slope).toInt(), (225 * slope).toInt(), (234 * slope).toInt())
                }
                bmp.setPixel(x, y, Color.rgb(r.coerceIn(0, 255), g.coerceIn(0, 255), b.coerceIn(0, 255)))
            }
        }
        src.recycle()
        return bmp
    }

    fun renderProceduralTerrainPreview(slug: String, width: Int = 320, height: Int = 220): Bitmap {
        val hPng = generateHeightmapPngBytes(slug, 64)
        val tmp = android.graphics.BitmapFactory.decodeByteArray(hPng, 0, hPng.size)
        val out = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        if (tmp == null) {
            out.eraseColor(Color.rgb(22, 34, 42))
            return out
        }
        val sw = tmp.width
        val sh = tmp.height
        for (y in 0 until height) {
            val sy = ((y * sh) / height).coerceIn(0, sh - 1)
            for (x in 0 until width) {
                val sx = ((x * sw) / width).coerceIn(0, sw - 1)
                val h = Color.red(tmp.getPixel(sx, sy)) / 255f
                val contour = if (abs(h - 0.35f) < 0.018f) 1 else 0
                val color = if (contour == 1) {
                    Color.rgb(255, 122, 0)
                } else if (h < 0.35f) {
                    Color.rgb(24, 68, 106)
                } else {
                    Color.rgb((48 + h * 150).toInt().coerceIn(0, 255), (86 + h * 110).toInt().coerceIn(0, 255), (56 + h * 120).toInt().coerceIn(0, 255))
                }
                out.setPixel(x, y, color)
            }
        }
        tmp.recycle()
        return out
    }

    fun renderAudioWaveformPreview(title: String, wavFile: File?, width: Int = 320, height: Int = 220): Bitmap {
        val bmp = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        canvas.drawColor(Color.rgb(13, 17, 25))

        val gridPaint = Paint().apply {
            color = Color.rgb(28, 35, 48)
            strokeWidth = 1f
        }
        canvas.drawLine(0f, height * 0.5f, width.toFloat(), height * 0.5f, gridPaint)

        val bars = 48
        val amps = extractWavBarAmplitudes(wavFile, bars)
        val barW = width / (bars + 4f)
        val wavePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.rgb(255, 122, 0)
        }
        for (i in 0 until bars) {
            val hFrac = amps[i].coerceIn(0.08f, 0.9f)
            val bh = hFrac * (height * 0.62f)
            val left = (i + 2) * barW
            val top = height * 0.5f - bh * 0.5f
            canvas.drawRoundRect(left, top, left + barW * 0.65f, top + bh, 3f, 3f, wavePaint)
        }

        val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.rgb(224, 228, 238)
            textSize = 18f
        }
        canvas.drawText(title.take(26), 14f, height - 16f, textPaint)
        return bmp
    }

    private fun extractWavBarAmplitudes(wavFile: File?, bars: Int): FloatArray {
        val out = FloatArray(bars) { i -> 0.25f + 0.5f * abs(sin(i * 0.37f)) }
        if (wavFile == null || !wavFile.exists() || wavFile.extension.lowercase() != "wav") return out
        val bytes = runCatching { wavFile.readBytes() }.getOrNull() ?: return out
        if (bytes.size <= 44) return out
        val dataBytes = bytes.size - 44
        val sampleCount = dataBytes / 2
        if (sampleCount < bars) return out
        val step = sampleCount / bars
        val bb = ByteBuffer.wrap(bytes, 44, dataBytes).order(ByteOrder.LITTLE_ENDIAN)
        for (b in 0 until bars) {
            var peak = 0
            for (s in 0 until min(step, 64)) {
                val idx = (b * step + s) * 2
                if (idx + 1 < dataBytes) {
                    val sample = abs(bb.getShort(44 + idx).toInt())
                    if (sample > peak) peak = sample
                }
            }
            out[b] = (peak / 32768f).coerceIn(0.06f, 1f)
        }
        return out
    }

    fun renderFontSpecimenPreview(title: String, fontFile: File, width: Int = 320, height: Int = 220): Bitmap {
        val bmp = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        canvas.drawColor(Color.rgb(14, 18, 26))
        val tf = runCatching { Typeface.createFromFile(fontFile) }.getOrNull() ?: Typeface.DEFAULT
        val bigPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            typeface = tf
            color = Color.rgb(244, 246, 250)
            textSize = 54f
        }
        val subPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            typeface = tf
            color = Color.rgb(255, 122, 0)
            textSize = 24f
        }
        canvas.drawText("Aa Bb Gg", 24f, 92f, bigPaint)
        canvas.drawText("0123456789 · ${title.take(16)}", 24f, 150f, subPaint)
        return bmp
    }

    fun renderRigSkeletonPreview(title: String, width: Int = 320, height: Int = 220): Bitmap {
        val bmp = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        canvas.drawColor(Color.rgb(12, 16, 24))
        val bonePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.rgb(255, 138, 43)
            strokeWidth = 5f
        }
        val jointPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.rgb(244, 246, 250)
        }
        val cx = width * 0.5f
        val pts = listOf(
            cx to 46f,
            cx to 82f,
            cx - 38f to 108f,
            cx + 38f to 108f,
            cx to 128f,
            cx - 24f to 176f,
            cx + 24f to 176f,
        )
        canvas.drawLine(pts[0].first, pts[0].second, pts[1].first, pts[1].second, bonePaint)
        canvas.drawLine(pts[1].first, pts[1].second, pts[2].first, pts[2].second, bonePaint)
        canvas.drawLine(pts[1].first, pts[1].second, pts[3].first, pts[3].second, bonePaint)
        canvas.drawLine(pts[1].first, pts[1].second, pts[4].first, pts[4].second, bonePaint)
        canvas.drawLine(pts[4].first, pts[4].second, pts[5].first, pts[5].second, bonePaint)
        canvas.drawLine(pts[4].first, pts[4].second, pts[6].first, pts[6].second, bonePaint)
        pts.forEach { (px, py) -> canvas.drawCircle(px, py, 6.5f, jointPaint) }
        val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.rgb(160, 174, 196)
            textSize = 15f
        }
        canvas.drawText(title.take(26), 14f, height - 14f, textPaint)
        return bmp
    }

    /**
     * Genera un heightmap PNG real (64x64 o 128x128) cuyo rango cruza el nivel de referencia Y=0
     * (valores < 0.35 quedan bajo Y=0 y valores > 0.35 se elevan por encima).
     */
    fun generateHeightmapPngBytes(slug: String, size: Int = 64): ByteArray {
        val bmp = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val isCanyon = slug.lowercase().contains("canon") || slug.lowercase().contains("desert")
        for (y in 0 until size) {
            val ny = y.toFloat() / size.toFloat() - 0.5f
            for (x in 0 until size) {
                val nx = x.toFloat() / size.toFloat() - 0.5f
                val v = if (isCanyon) {
                    val trench = abs(nx + 0.14f * sin(ny * 8f))
                    val terrace = (min(1f, trench * 3.1f) * 4f).toInt() / 4f
                    val detail = 0.08f * sin(nx * 18f) * cos(ny * 16f)
                    (0.14f + terrace * 0.72f + detail).coerceIn(0.02f, 0.98f)
                } else {
                    val ridge = 1f - abs(sin(nx * 5.2f + ny * 2.4f))
                    val radial = 1f - sqrt(nx * nx + ny * ny) * 1.1f
                    val fbm = 0.45f * ridge + 0.35f * radial + 0.14f * sin(nx * 14f) * cos(ny * 13f) + 0.12f
                    fbm.coerceIn(0.02f, 0.98f)
                }
                val c = (v * 255f).toInt().coerceIn(0, 255)
                bmp.setPixel(x, y, Color.rgb(c, c, c))
            }
        }
        val baos = ByteArrayOutputStream()
        bmp.compress(Bitmap.CompressFormat.PNG, 100, baos)
        bmp.recycle()
        return baos.toByteArray()
    }

    /**
     * Sintetiza un archivo WAV PCM 16-bit mono 22050 Hz real y reproducible tanto por Android como Godot.
     */
    fun generateSyntheticWavBytes(slug: String, durationSec: Float = 1.1f): ByteArray {
        val sampleRate = 22050
        val numSamples = (sampleRate * durationSec).toInt().coerceAtLeast(2048)
        val dataSize = numSamples * 2
        val totalSize = 44 + dataSize
        val buf = ByteBuffer.allocate(totalSize).order(ByteOrder.LITTLE_ENDIAN)

        buf.put("RIFF".toByteArray(Charsets.US_ASCII))
        buf.putInt(36 + dataSize)
        buf.put("WAVE".toByteArray(Charsets.US_ASCII))
        buf.put("fmt ".toByteArray(Charsets.US_ASCII))
        buf.putInt(16) // PCM chunk size
        buf.putShort(1) // PCM format
        buf.putShort(1) // Mono
        buf.putInt(sampleRate)
        buf.putInt(sampleRate * 2)
        buf.putShort(2) // Block align
        buf.putShort(16) // Bits per sample
        buf.put("data".toByteArray(Charsets.US_ASCII))
        buf.putInt(dataSize)

        val isChime = slug.lowercase().contains("ui") || slug.lowercase().contains("confirm")
        for (i in 0 until numSamples) {
            val t = i.toFloat() / sampleRate.toFloat()
            val env = min(1f, t / 0.04f) * (1f - t / durationSec).pow(1.4f)
            val signal = if (isChime) {
                0.55f * sin(2f * Math.PI.toFloat() * 587.33f * t) +
                    0.35f * sin(2f * Math.PI.toFloat() * 880.0f * t)
            } else {
                0.45f * sin(2f * Math.PI.toFloat() * 220.0f * t) +
                    0.32f * sin(2f * Math.PI.toFloat() * 329.63f * t) +
                    0.22f * sin(2f * Math.PI.toFloat() * 440.0f * t)
            }
            val pcm = (signal * env * 22000f).toInt().coerceIn(-32767, 32767).toShort()
            buf.putShort(pcm)
        }
        return buf.array()
    }

    fun generateSyntheticWavBytes(
        durationSec: Float,
        freqStartHz: Float,
        freqEndHz: Float,
    ): ByteArray {
        val sampleRate = 22050
        val numSamples = (sampleRate * durationSec).toInt().coerceAtLeast(1024)
        val dataSize = numSamples * 2
        val buf = ByteBuffer.allocate(44 + dataSize).order(ByteOrder.LITTLE_ENDIAN)
        buf.put("RIFF".toByteArray(Charsets.US_ASCII))
        buf.putInt(36 + dataSize)
        buf.put("WAVE".toByteArray(Charsets.US_ASCII))
        buf.put("fmt ".toByteArray(Charsets.US_ASCII))
        buf.putInt(16)
        buf.putShort(1)
        buf.putShort(1)
        buf.putInt(sampleRate)
        buf.putInt(sampleRate * 2)
        buf.putShort(2)
        buf.putShort(16)
        buf.put("data".toByteArray(Charsets.US_ASCII))
        buf.putInt(dataSize)
        var phase = 0.0
        for (i in 0 until numSamples) {
            val frac = i.toFloat() / numSamples.toFloat()
            val freq = freqStartHz + (freqEndHz - freqStartHz) * frac
            phase += 2.0 * Math.PI * freq / sampleRate
            val env = min(1f, frac * 10f) * (1f - frac).coerceAtLeast(0f)
            val pcm = (sin(phase).toFloat() * env * 22000f).toInt().coerceIn(-32767, 32767).toShort()
            buf.putShort(pcm)
        }
        return buf.array()
    }

    fun renderHdrPreview(hdrFile: File, outPng: File): Boolean {
        val bmp = decodeRadianceHdrToBitmap(hdrFile, 320, 180) ?: return false
        return writeBitmapPng(bmp, outPng)
    }

    fun renderAudioWaveformPreview(wavFile: File?, title: String, outPng: File): Boolean {
        val bmp = renderAudioWaveformPreview(title, wavFile, 320, 220)
        return writeBitmapPng(bmp, outPng)
    }

    private fun writeBitmapPng(bmp: Bitmap, outPng: File): Boolean {
        return runCatching {
            outPng.parentFile?.mkdirs()
            outPng.outputStream().use { out ->
                bmp.compress(Bitmap.CompressFormat.PNG, 92, out)
            }
            bmp.recycle()
            outPng.exists() && outPng.length() > 0L
        }.getOrElse {
            bmp.recycle()
            false
        }
    }
}
