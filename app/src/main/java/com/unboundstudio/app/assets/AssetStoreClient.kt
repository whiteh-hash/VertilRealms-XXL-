package com.unboundstudio.app.assets

import java.io.ByteArrayInputStream
import java.io.File
import java.util.concurrent.TimeUnit
import java.util.zip.ZipInputStream
import okhttp3.OkHttpClient
import okhttp3.Request
import org.json.JSONObject

data class AssetHttpResponse(
    val code: Int,
    val bodyBytes: ByteArray,
    val isSuccessful: Boolean,
) {
    fun bodyText(): String = bodyBytes.toString(Charsets.UTF_8)
}

interface AssetHttpTransport {
    fun get(url: String): AssetHttpResponse
}

class OkHttpAssetTransport(
    private val client: OkHttpClient = OkHttpClient.Builder()
        .connectTimeout(20, TimeUnit.SECONDS)
        .readTimeout(45, TimeUnit.SECONDS)
        .build(),
) : AssetHttpTransport {
    override fun get(url: String): AssetHttpResponse {
        val req = Request.Builder()
            .url(url)
            .header("User-Agent", "VertilRealmsStudio/1.0 (Android; CC0 Asset Client)")
            .header("Accept", "application/json,*/*")
            .get()
            .build()
        client.newCall(req).execute().use { resp ->
            val bytes = resp.body?.bytes() ?: ByteArray(0)
            return AssetHttpResponse(
                code = resp.code,
                bodyBytes = bytes,
                isSuccessful = resp.isSuccessful,
            )
        }
    }
}

data class DownloadedAssetBundle(
    val primaryGodotPath: String,
    val pbrMaps: Map<String, String>,
    val totalBytes: Long,
)

class AssetStoreClient(
    private val transport: AssetHttpTransport = OkHttpAssetTransport(),
) {
    private val polyHavenCatalogCache = java.util.concurrent.ConcurrentHashMap<String, String>()

    fun searchPolyHaven(
        query: String = "",
        kind: AssetKind = AssetKind.ALL,
        lodOnly: Boolean = false,
        limit: Int = 24,
        forceRefresh: Boolean = false,
    ): Result<List<CatalogAsset>> = runCatching {
        if (kind in setOf(AssetKind.SHADER, AssetKind.TERRAIN, AssetKind.ANIMATION, AssetKind.AUDIO_OTHER)) {
            return@runCatching emptyList()
        }
        val typeParam = when (kind) {
            AssetKind.MODEL_3D -> "models"
            AssetKind.PBR_MATERIAL -> "textures"
            AssetKind.HDRI_SKY -> "hdris"
            else -> "models,textures,hdris"
        }
        val bodyText = if (!forceRefresh && polyHavenCatalogCache.containsKey(typeParam)) {
            polyHavenCatalogCache.getValue(typeParam)
        } else {
            val url = "https://api.polyhaven.com/assets?t=$typeParam"
            val resp = transport.get(url)
            if (!resp.isSuccessful) {
                error("Poly Haven respondió HTTP ${resp.code}")
            }
            resp.bodyText().also { polyHavenCatalogCache[typeParam] = it }
        }
        val root = JSONObject(bodyText)
        val qLower = query.trim().lowercase()
        val results = mutableListOf<CatalogAsset>()
        val keys = root.keys()
        while (keys.hasNext()) {
            val slug = keys.next()
            val obj = root.optJSONObject(slug) ?: continue
            val name = obj.optString("name", slug).ifBlank { slug }
            val typeInt = obj.optInt("type", 2)
            val assetKind = when (typeInt) {
                0 -> AssetKind.HDRI_SKY
                1 -> AssetKind.PBR_MATERIAL
                else -> AssetKind.MODEL_3D
            }
            val authorsObj = obj.optJSONObject("authors")
            val authorNames = buildList {
                if (authorsObj != null) {
                    authorsObj.keys().forEach { add(it) }
                }
            }.joinToString(", ").ifBlank { "Poly Haven" }
            val cats = jsonStringArray(obj, "categories")
            val tags = jsonStringArray(obj, "tags")
            val hasLodTag = tags.any { it.contains("lod", ignoreCase = true) } ||
                cats.any { it.contains("lod", ignoreCase = true) }
            if (lodOnly && !hasLodTag && assetKind == AssetKind.MODEL_3D) continue

            if (qLower.isNotEmpty()) {
                val matches = slug.lowercase().contains(qLower) ||
                    name.lowercase().contains(qLower) ||
                    cats.any { it.lowercase().contains(qLower) } ||
                    tags.any { it.lowercase().contains(qLower) }
                if (!matches) continue
            }

            results.add(
                CatalogAsset(
                    id = "polyhaven:$slug",
                    slug = slug,
                    source = AssetSource.POLY_HAVEN,
                    kind = assetKind,
                    title = name,
                    author = authorNames,
                    license = "CC0",
                    sourceUrl = "https://polyhaven.com/a/$slug",
                    thumbnailUrl = "https://cdn.polyhaven.com/asset_img/thumbs/$slug.png?width=512",
                    categories = cats,
                    tags = tags,
                    hasLods = hasLodTag,
                    resolution = "1k",
                    resourceCategory = ResourceCategory.fromAssetKind(assetKind),
                    resourceSubtype = CatalogAsset.defaultSubtypeForKind(assetKind),
                    previewSource = PreviewSourceType.PROVIDER_THUMBNAIL,
                    summary = cats.take(3).joinToString(" · "),
                ),
            )
            if (results.size >= limit) break
        }
        results
    }

    fun resolvePolyHavenFiles(
        asset: CatalogAsset,
        preferredResolution: String = "1k",
    ): Result<List<AssetDownloadFile>> = runCatching {
        val resp = transport.get("https://api.polyhaven.com/files/${asset.slug}")
        if (!resp.isSuccessful) {
            error("No se pudieron consultar archivos de ${asset.slug} (HTTP ${resp.code})")
        }
        val root = JSONObject(resp.bodyText())
        val files = mutableListOf<AssetDownloadFile>()
        when (asset.kind) {
            AssetKind.MODEL_3D, AssetKind.ALL, AssetKind.TERRAIN, AssetKind.ANIMATION -> {
                val gltfRoot = root.optJSONObject("gltf") ?: root.optJSONObject("glb")
                val resKey = pickResolution(gltfRoot, preferredResolution)
                val resObj = gltfRoot?.optJSONObject(resKey)
                val mainObj = resObj?.optJSONObject("glb") ?: resObj?.optJSONObject("gltf")
                if (mainObj != null) {
                    val mainUrl = mainObj.optString("url", "")
                    val ext = if (mainUrl.endsWith(".glb", ignoreCase = true)) "glb" else "gltf"
                    if (mainUrl.isNotEmpty()) {
                        files.add(
                            AssetDownloadFile(
                                relativePath = "${asset.slug}.$ext",
                                url = mainUrl,
                                role = "model",
                                sizeBytes = mainObj.optLong("size", 0L),
                            ),
                        )
                    }
                    val includeObj = mainObj.optJSONObject("include")
                    if (includeObj != null) {
                        includeObj.keys().forEach { rel ->
                            val inc = includeObj.optJSONObject(rel)
                            val incUrl = inc?.optString("url", "").orEmpty()
                            if (incUrl.isNotEmpty()) {
                                files.add(
                                    AssetDownloadFile(
                                        relativePath = rel,
                                        url = incUrl,
                                        role = "dependency",
                                        sizeBytes = inc?.optLong("size", 0L) ?: 0L,
                                    ),
                                )
                            }
                        }
                    }
                }
            }
            AssetKind.PBR_MATERIAL -> {
                addPolyHavenMap(root, "Diffuse", "albedo", preferredResolution, files)
                addPolyHavenMap(root, "nor_gl", "normal", preferredResolution, files)
                addPolyHavenMap(root, "Rough", "roughness", preferredResolution, files)
                addPolyHavenMap(root, "Metalness", "metallic", preferredResolution, files)
                addPolyHavenMap(root, "AO", "ao", preferredResolution, files)
            }
            AssetKind.HDRI_SKY -> {
                val hdriRoot = root.optJSONObject("hdri")
                val resKey = pickResolution(hdriRoot, preferredResolution)
                val resObj = hdriRoot?.optJSONObject(resKey)
                val hdrObj = resObj?.optJSONObject("hdr") ?: resObj?.optJSONObject("exr")
                val hdrUrl = hdrObj?.optString("url", "").orEmpty()
                if (hdrUrl.isNotEmpty()) {
                    val ext = if (hdrUrl.endsWith(".exr", ignoreCase = true)) "exr" else "hdr"
                    files.add(
                        AssetDownloadFile(
                            relativePath = "${asset.slug}_$resKey.$ext",
                            url = hdrUrl,
                            role = "hdri",
                            sizeBytes = hdrObj?.optLong("size", 0L) ?: 0L,
                        ),
                    )
                } else {
                    val tone = root.optJSONObject("tonemapped")?.optString("url", "").orEmpty()
                    if (tone.isNotEmpty()) {
                        files.add(AssetDownloadFile("${asset.slug}_sky.jpg", tone, role = "hdri"))
                    }
                }
            }
            else -> {}
        }
        if (files.isEmpty()) {
            error("No se encontraron archivos compatibles (glTF/PBR/HDRI) para ${asset.slug}")
        }
        files
    }

    fun searchAmbientCg(
        query: String = "",
        kind: AssetKind = AssetKind.ALL,
        preferredResolution: String = "1K",
        limit: Int = 24,
    ): Result<List<CatalogAsset>> = runCatching {
        if (kind in setOf(AssetKind.SHADER, AssetKind.TERRAIN, AssetKind.ANIMATION, AssetKind.AUDIO_OTHER)) {
            return@runCatching emptyList()
        }
        val types = when (kind) {
            AssetKind.MODEL_3D -> "3DModel"
            AssetKind.PBR_MATERIAL -> "Material"
            AssetKind.HDRI_SKY -> "HDRI"
            else -> "Material,3DModel,HDRI"
        }
        val encodedQ = java.net.URLEncoder.encode(query.trim(), "UTF-8")
        val url = "https://ambientcg.com/api/v2/full_json?type=$types&limit=$limit&include=downloadData,imageData&q=$encodedQ"
        val resp = transport.get(url)
        if (!resp.isSuccessful) {
            error("ambientCG respondió HTTP ${resp.code}")
        }
        val root = JSONObject(resp.bodyText())
        val found = root.optJSONArray("foundAssets") ?: return@runCatching emptyList()
        val list = mutableListOf<CatalogAsset>()
        for (i in 0 until found.length()) {
            val item = found.optJSONObject(i) ?: continue
            val assetId = item.optString("assetId", "").trim()
            if (assetId.isEmpty()) continue
            val dataType = item.optString("dataType", "Material")
            val assetKind = when {
                dataType.contains("Model", ignoreCase = true) -> AssetKind.MODEL_3D
                dataType.contains("HDRI", ignoreCase = true) -> AssetKind.HDRI_SKY
                else -> AssetKind.PBR_MATERIAL
            }
            val category = item.optString("displayCategory", dataType).trim()
            val tags = jsonStringArray(item, "tags")
            val previewObj = item.optJSONObject("previewImage")
            val thumb = previewObj?.optString("512-JPG-FFFFFF")
                ?.takeIf { it.isNotBlank() }
                ?: previewObj?.optString("256-JPG-FFFFFF")
                    ?.takeIf { it.isNotBlank() }
                ?: previewObj?.optString("256-JPG-242424")
                ?: ""

            val downloadFiles = extractAmbientCgDownloads(item, assetId, preferredResolution)
            list.add(
                CatalogAsset(
                    id = "ambientcg:$assetId",
                    slug = assetId,
                    source = AssetSource.AMBIENT_CG,
                    kind = assetKind,
                    title = assetId,
                    author = "ambientCG (Lennart Demes)",
                    license = "CC0 1.0",
                    sourceUrl = "https://ambientcg.com/view?id=$assetId",
                    thumbnailUrl = thumb,
                    categories = listOf(category).filter { it.isNotBlank() },
                    tags = tags,
                    hasLods = false,
                    resolution = preferredResolution.lowercase(),
                    downloadFiles = downloadFiles,
                    resourceCategory = ResourceCategory.fromAssetKind(assetKind),
                    resourceSubtype = CatalogAsset.defaultSubtypeForKind(assetKind),
                    previewSource = if (thumb.isNotBlank()) PreviewSourceType.PROVIDER_THUMBNAIL else PreviewSourceType.ILLUSTRATIVE_BADGED,
                    summary = category,
                ),
            )
        }
        list
    }

    fun downloadAssetFiles(
        asset: CatalogAsset,
        targetDir: File,
        filesToDownload: List<AssetDownloadFile>,
    ): Result<DownloadedAssetBundle> = runCatching {
        if (!AssetLicensePolicy.isAllowed(asset.license)) {
            error("Licencia prohibida por política §10.2: ${asset.license}")
        }
        if (filesToDownload.isEmpty()) {
            error("El asset ${asset.id} no tiene archivos descargables")
        }
        targetDir.mkdirs()

        val godotPrefix = "user://unbound/assets/${asset.safeFolderName()}"
        var totalBytes = 0L
        var primaryGodotPath = ""
        val pbrMaps = mutableMapOf<String, String>()

        for (fileSpec in filesToDownload) {
            val resp = transport.get(fileSpec.url)
            if (!resp.isSuccessful || resp.bodyBytes.isEmpty()) {
                error("Error descargando ${fileSpec.relativePath} (HTTP ${resp.code})")
            }
            totalBytes += resp.bodyBytes.size.toLong()

            if (fileSpec.isZipArchive || fileSpec.relativePath.endsWith(".zip", ignoreCase = true)) {
                val extracted = extractZipSafe(resp.bodyBytes, targetDir)
                for (rel in extracted) {
                    val gPath = "$godotPrefix/$rel"
                    classifyExtractedPath(rel, gPath, asset.kind, pbrMaps)?.let { candidate ->
                        if (primaryGodotPath.isEmpty()) primaryGodotPath = candidate
                    }
                }
            } else {
                val cleanRel = sanitizeRelativePath(fileSpec.relativePath)
                val outFile = File(targetDir, cleanRel)
                outFile.parentFile?.mkdirs()
                outFile.writeBytes(resp.bodyBytes)
                val gPath = "$godotPrefix/$cleanRel"
                when (fileSpec.role) {
                    "model", "hdri" -> primaryGodotPath = gPath
                    "albedo", "normal", "roughness", "metallic", "ao" -> {
                        pbrMaps[fileSpec.role] = gPath
                        if (fileSpec.role == "albedo" && primaryGodotPath.isEmpty()) {
                            primaryGodotPath = gPath
                        }
                    }
                    else -> if (primaryGodotPath.isEmpty()) primaryGodotPath = gPath
                }
            }
        }

        if (primaryGodotPath.isEmpty()) {
            primaryGodotPath = pbrMaps["albedo"] ?: pbrMaps.values.firstOrNull().orEmpty()
        }
        DownloadedAssetBundle(
            primaryGodotPath = primaryGodotPath,
            pbrMaps = pbrMaps,
            totalBytes = totalBytes,
        )
    }

    private fun extractAmbientCgDownloads(
        item: JSONObject,
        assetId: String,
        preferredResolution: String,
    ): List<AssetDownloadFile> {
        val categories = item.optJSONObject("downloadFolders")
            ?.optJSONObject("default")
            ?.optJSONObject("downloadFiletypeCategories") ?: return emptyList()
        val zipDownloads = categories.optJSONObject("zip")?.optJSONArray("downloads")
        val glbDownloads = categories.optJSONObject("gltf")?.optJSONArray("downloads")
            ?: categories.optJSONObject("glb")?.optJSONArray("downloads")
        val hdriDownloads = categories.optJSONObject("hdr")?.optJSONArray("downloads")
            ?: categories.optJSONObject("exr")?.optJSONArray("downloads")
            ?: categories.optJSONObject("tonemapped")?.optJSONArray("downloads")

        val chosenList = glbDownloads ?: hdriDownloads ?: zipDownloads ?: return emptyList()
        val isZip = glbDownloads == null && hdriDownloads == null
        var bestObj: JSONObject? = null
        var bestScore = -1
        for (i in 0 until chosenList.length()) {
            val d = chosenList.optJSONObject(i) ?: continue
            val attr = d.optString("attribute", "")
            val score = when {
                attr.contains(preferredResolution, ignoreCase = true) && attr.contains("JPG", ignoreCase = true) -> 100
                attr.contains(preferredResolution, ignoreCase = true) -> 90
                attr.contains("1K", ignoreCase = true) -> 80
                attr.contains("2K", ignoreCase = true) -> 60
                else -> 10
            }
            if (score > bestScore) {
                bestScore = score
                bestObj = d
            }
        }
        val url = bestObj?.optString("fullDownloadPath", "")?.ifBlank {
            bestObj.optString("downloadLink", "")
        }.orEmpty()
        if (url.isEmpty()) return emptyList()
        val attr = bestObj?.optString("attribute", "1K").orEmpty()
        val ext = when {
            isZip -> "zip"
            hdriDownloads != null -> if (url.endsWith(".exr", ignoreCase = true)) "exr" else "hdr"
            else -> "glb"
        }
        val role = when {
            isZip -> "archive"
            hdriDownloads != null -> "hdri"
            else -> "model"
        }
        return listOf(
            AssetDownloadFile(
                relativePath = "${assetId}_$attr.$ext",
                url = url,
                role = role,
                isZipArchive = isZip,
                sizeBytes = bestObj?.optLong("size", 0L) ?: 0L,
            ),
        )
    }

    private fun addPolyHavenMap(
        root: JSONObject,
        key: String,
        role: String,
        preferredRes: String,
        out: MutableList<AssetDownloadFile>,
    ) {
        val mapObj = root.optJSONObject(key) ?: return
        val resKey = pickResolution(mapObj, preferredRes)
        val resObj = mapObj.optJSONObject(resKey) ?: return
        val fmtObj = resObj.optJSONObject("jpg") ?: resObj.optJSONObject("png") ?: return
        val url = fmtObj.optString("url", "")
        if (url.isNotEmpty()) {
            val ext = if (url.endsWith(".png", ignoreCase = true)) "png" else "jpg"
            out.add(
                AssetDownloadFile(
                    relativePath = "${role}_$resKey.$ext",
                    url = url,
                    role = role,
                    sizeBytes = fmtObj.optLong("size", 0L),
                ),
            )
        }
    }

    private fun pickResolution(obj: JSONObject?, preferred: String): String {
        if (obj == null) return preferred
        if (obj.has(preferred)) return preferred
        for (cand in listOf("1k", "2k", "512", "4k")) {
            if (obj.has(cand)) return cand
        }
        return obj.keys().asSequence().firstOrNull() ?: preferred
    }

    private fun extractZipSafe(zipBytes: ByteArray, targetDir: File): List<String> {
        val extracted = mutableListOf<String>()
        val canonicalTarget = targetDir.canonicalPath
        ZipInputStream(ByteArrayInputStream(zipBytes)).use { zis ->
            while (true) {
                val entry = zis.nextEntry ?: break
                if (!entry.isDirectory) {
                    val cleanName = sanitizeRelativePath(entry.name)
                    if (cleanName.isNotEmpty()) {
                        val outFile = File(targetDir, cleanName)
                        if (outFile.canonicalPath.startsWith(canonicalTarget)) {
                            outFile.parentFile?.mkdirs()
                            outFile.writeBytes(zis.readBytes())
                            extracted.add(cleanName)
                        }
                    }
                }
                zis.closeEntry()
            }
        }
        return extracted
    }

    private fun sanitizeRelativePath(raw: String): String =
        raw.replace('\\', '/')
            .split('/')
            .filter { it.isNotBlank() && it != "." && it != ".." }
            .joinToString("/")

    private fun classifyExtractedPath(
        rel: String,
        godotPath: String,
        kind: AssetKind,
        pbrMaps: MutableMap<String, String>,
    ): String? {
        val lower = rel.lowercase()
        if (lower.endsWith(".glb") || lower.endsWith(".gltf") || lower.endsWith(".obj")) return godotPath
        if (kind == AssetKind.HDRI_SKY && (lower.endsWith(".hdr") || lower.endsWith(".exr"))) {
            return godotPath
        }
        if (lower.endsWith(".jpg") || lower.endsWith(".png") || lower.endsWith(".webp")) {
            when {
                lower.contains("color") || lower.contains("diff") || lower.contains("albedo") -> {
                    pbrMaps["albedo"] = godotPath
                    return godotPath
                }
                lower.contains("normalgl") || lower.contains("nor_gl") ||
                    (lower.contains("normal") && !lower.contains("normaldx") && !lower.contains("nor_dx")) -> {
                    pbrMaps["normal"] = godotPath
                }
                lower.contains("rough") -> {
                    pbrMaps["roughness"] = godotPath
                }
                lower.contains("metal") -> {
                    pbrMaps["metallic"] = godotPath
                }
                lower.contains("ambientocclusion") || lower.contains("_ao") || lower.contains("occlusion") -> {
                    pbrMaps["ao"] = godotPath
                }
            }
        }
        return null
    }

    private fun jsonStringArray(obj: JSONObject, key: String): List<String> {
        val arr = obj.optJSONArray(key) ?: return emptyList()
        return buildList {
            for (i in 0 until arr.length()) {
                arr.optString(i).trim().takeIf { it.isNotEmpty() }?.let { add(it) }
            }
        }
    }
}
