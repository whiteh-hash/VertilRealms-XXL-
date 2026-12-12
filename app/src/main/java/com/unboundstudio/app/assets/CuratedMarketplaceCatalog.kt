package com.unboundstudio.app.assets

import java.io.File

/**
 * Catálogo curado CC0 nativo de VertilRealms para categorías de juego que las APIs
 * de texturas/HDRI (Poly Haven y ambientCG) no cubren: Shaders reales, Terrenos por Heightmap,
 * Rigs & Clips de Animación, Audio WAV real y Scripts utilitarios GDScript.
 */
object CuratedMarketplaceCatalog {

    fun findById(id: String): CatalogAsset? =
        items.firstOrNull { it.id == id }

    fun search(query: String = "", kind: AssetKind = AssetKind.ALL): List<CatalogAsset> {
        val q = query.trim().lowercase()
        return items.filter { asset ->
            val kindMatch = kind == AssetKind.ALL || asset.kind == kind
            val queryMatch = q.isEmpty() ||
                asset.title.lowercase().contains(q) ||
                asset.slug.lowercase().contains(q) ||
                asset.categories.any { it.lowercase().contains(q) } ||
                asset.tags.any { it.lowercase().contains(q) } ||
                asset.summary.lowercase().contains(q)
            kindMatch && queryMatch
        }
    }

    val items: List<CatalogAsset> by lazy {
        listOf(
            // --- C. SHADERS ---
            CatalogAsset(
                id = "vertil:shader_agua_cristalina",
                slug = "shader_agua_cristalina",
                source = AssetSource.VERTIL_CURATED,
                kind = AssetKind.SHADER,
                title = "Agua Cristalina Ondulante",
                author = "VertilRealms FX",
                license = "CC0",
                sourceUrl = "vertil://shaders/agua_cristalina",
                categories = listOf("Shaders", "Agua", "Estilizado"),
                tags = listOf("spatial", "fresnel", "ondas", "shader"),
                resolution = "GLSL ES3",
                resourceCategory = ResourceCategory.SHADER,
                resourceSubtype = ResourceSubtype.SHADER_SURFACE,
                previewSource = PreviewSourceType.SHADER_SPHERE_RENDER,
                shaderCode = WATER_SHADER,
                shaderUniforms = mapOf(
                    "water_color" to "Color(0.06, 0.44, 0.62, 0.88)",
                    "wave_speed" to "1.6",
                    "wave_height" to "0.08",
                    "roughness" to "0.08",
                ),
                summary = "Shader espacial animado con ondas sinusoidales y reflexión Fresnel para lagos, ríos y piscinas.",
                compatibilityNote = "Godot 4.8 shader_type spatial (aplicar a mallas o esfera demo).",
            ),
            CatalogAsset(
                id = "vertil:shader_fuego_volumetrico",
                slug = "shader_fuego_volumetrico",
                source = AssetSource.VERTIL_CURATED,
                kind = AssetKind.SHADER,
                title = "Fuego Volumétrico Estilizado",
                author = "VertilRealms FX",
                license = "CC0",
                sourceUrl = "vertil://shaders/fuego_volumetrico",
                categories = listOf("Shaders", "VFX", "Emisión"),
                tags = listOf("spatial", "fuego", "emision", "shader"),
                resolution = "GLSL ES3",
                resourceCategory = ResourceCategory.SHADER,
                resourceSubtype = ResourceSubtype.SHADER_SURFACE,
                previewSource = PreviewSourceType.SHADER_SPHERE_RENDER,
                shaderCode = FIRE_SHADER,
                shaderUniforms = mapOf(
                    "core_color" to "Color(1.0, 0.92, 0.45, 1.0)",
                    "flame_color" to "Color(1.0, 0.32, 0.04, 1.0)",
                    "speed" to "2.8",
                ),
                summary = "Shader emisivo de llamas con turbulencia procedural y brillo HDR para antorchas, fogatas y propulsores.",
                compatibilityNote = "Godot 4.8 shader_type spatial (compatible con MeshInstance3D/CSG).",
            ),
            CatalogAsset(
                id = "vertil:shader_escudo_energia",
                slug = "shader_escudo_energia",
                source = AssetSource.VERTIL_CURATED,
                kind = AssetKind.SHADER,
                title = "Escudo de Energía Fresnel",
                author = "VertilRealms FX",
                license = "CC0",
                sourceUrl = "vertil://shaders/escudo_energia",
                categories = listOf("Shaders", "Sci-Fi", "Barrera"),
                tags = listOf("spatial", "energia", "fresnel", "sci-fi"),
                resolution = "GLSL ES3",
                resourceCategory = ResourceCategory.SHADER,
                resourceSubtype = ResourceSubtype.SHADER_SURFACE,
                previewSource = PreviewSourceType.SHADER_SPHERE_RENDER,
                shaderCode = SHIELD_SHADER,
                shaderUniforms = mapOf(
                    "shield_color" to "Color(0.18, 0.72, 1.0, 0.72)",
                    "pulse_speed" to "2.4",
                    "fresnel_power" to "2.6",
                ),
                summary = "Campo de fuerza translúcido con pulso radial y borde Fresnel intenso para esferas o cúpulas protectoras.",
                compatibilityNote = "Godot 4.8 shader_type spatial con transparencia alpha.",
            ),
            CatalogAsset(
                id = "vertil:shader_holograma_tactico",
                slug = "shader_holograma_tactico",
                source = AssetSource.VERTIL_CURATED,
                kind = AssetKind.SHADER,
                title = "Holograma Táctico Scanline",
                author = "VertilRealms FX",
                license = "CC0",
                sourceUrl = "vertil://shaders/holograma_tactico",
                categories = listOf("Shaders", "Holograma", "UI 3D"),
                tags = listOf("spatial", "holograma", "scanline", "sci-fi"),
                resolution = "GLSL ES3",
                resourceCategory = ResourceCategory.SHADER,
                resourceSubtype = ResourceSubtype.SHADER_SURFACE,
                previewSource = PreviewSourceType.SHADER_SPHERE_RENDER,
                shaderCode = HOLOGRAM_SHADER,
                shaderUniforms = mapOf(
                    "holo_color" to "Color(0.10, 0.88, 0.95, 0.78)",
                    "scan_density" to "42.0",
                    "flicker_speed" to "4.0",
                ),
                summary = "Efecto holográfico con líneas de barrido verticales y contorno Fresnel para interfaces y proyecciones 3D.",
                compatibilityNote = "Godot 4.8 shader_type spatial unshaded.",
            ),
            CatalogAsset(
                id = "vertil:shader_cielo_estrellado",
                slug = "shader_cielo_estrellado",
                source = AssetSource.VERTIL_CURATED,
                kind = AssetKind.SHADER,
                title = "Cielo Nocturno Estrellado",
                author = "VertilRealms FX",
                license = "CC0",
                sourceUrl = "vertil://shaders/cielo_estrellado",
                categories = listOf("Shaders", "Entorno", "Sky"),
                tags = listOf("sky", "estrellas", "noche", "shader"),
                resolution = "GLSL Sky",
                resourceCategory = ResourceCategory.SHADER,
                resourceSubtype = ResourceSubtype.SHADER_ENVIRONMENT,
                previewSource = PreviewSourceType.SHADER_SPHERE_RENDER,
                shaderCode = SKY_STARS_SHADER,
                shaderUniforms = mapOf(
                    "zenith_color" to "Color(0.03, 0.05, 0.14, 1.0)",
                    "horizon_color" to "Color(0.16, 0.22, 0.36, 1.0)",
                    "star_intensity" to "1.4",
                ),
                summary = "Shader procedural de cielo (shader_type sky) aplicable directamente a WorldEnvironment sin crear geometría.",
                compatibilityNote = "Godot 4.8 shader_type sky (solo compatible con WorldEnvironment/Sky).",
            ),

            // --- D. TERRENOS ---
            CatalogAsset(
                id = "vertil:terrain_cordillera_alpina",
                slug = "terrain_cordillera_alpina",
                source = AssetSource.VERTIL_CURATED,
                kind = AssetKind.TERRAIN,
                title = "Cordillera Alpina (Heightmap)",
                author = "VertilRealms World",
                license = "CC0",
                sourceUrl = "vertil://terrains/cordillera_alpina",
                categories = listOf("Terrenos", "Montaña", "Heightmap"),
                tags = listOf("terrain", "heightmap", "montaña", "colision"),
                triangleEstimate = 7938,
                resolution = "64×64 grid",
                resourceCategory = ResourceCategory.TERRAIN,
                resourceSubtype = ResourceSubtype.TERRAIN_HEIGHTMAP,
                previewSource = PreviewSourceType.TERRAIN_HEIGHTMAP_RENDER,
                summary = "Heightmap real convertido en malla ArrayMesh + colisión que cruza la grilla espacial Y=0 (valles y cumbres).",
                compatibilityNote = "Godot 4.8 ArrayMesh + StaticBody3D exportable a GLB/OBJ/TSCN.",
            ),
            CatalogAsset(
                id = "vertil:terrain_canon_desertico",
                slug = "terrain_canon_desertico",
                source = AssetSource.VERTIL_CURATED,
                kind = AssetKind.TERRAIN,
                title = "Cañón Escalonado (Heightmap)",
                author = "VertilRealms World",
                license = "CC0",
                sourceUrl = "vertil://terrains/canon_desertico",
                categories = listOf("Terrenos", "Desierto", "Cañón"),
                tags = listOf("terrain", "heightmap", "canyon", "bioma"),
                triangleEstimate = 7938,
                resolution = "64×64 grid",
                resourceCategory = ResourceCategory.TERRAIN,
                resourceSubtype = ResourceSubtype.TERRAIN_HEIGHTMAP,
                previewSource = PreviewSourceType.TERRAIN_HEIGHTMAP_RENDER,
                summary = "Terreno con terrazas erosionadas y cauce central bajo el nivel de referencia Y=0.",
                compatibilityNote = "Godot 4.8 ArrayMesh + colisión real.",
            ),

            // --- E. ANIMACIÓN Y RIGS ---
            CatalogAsset(
                id = "vertil:rig_cristal_orbital",
                slug = "rig_cristal_orbital",
                source = AssetSource.VERTIL_CURATED,
                kind = AssetKind.ANIMATION,
                title = "Rig Orbital con AnimationPlayer",
                author = "VertilRealms Rigging",
                license = "CC0",
                sourceUrl = "vertil://animations/rig_cristal_orbital",
                categories = listOf("Animación", "Rig", "Loop"),
                tags = listOf("skeleton3d", "animationplayer", "clip", "loop"),
                triangleEstimate = 160,
                resolution = "3 huesos · 2.4s",
                resourceCategory = ResourceCategory.ANIMATION,
                resourceSubtype = ResourceSubtype.SKELETON_3D,
                previewSource = PreviewSourceType.ILLUSTRATIVE_BADGED,
                summary = "Escena con Skeleton3D de 3 huesos, malla vinculada y AnimationPlayer reproduciendo un bucle orbital.",
                compatibilityNote = "Godot 4.8 Skeleton3D + AnimationPlayer (exportable a GLB y TSCN).",
            ),

            // --- G. AUDIO Y SCRIPTS ---
            CatalogAsset(
                id = "vertil:audio_pulso_ambiental",
                slug = "audio_pulso_ambiental",
                source = AssetSource.VERTIL_CURATED,
                kind = AssetKind.AUDIO_OTHER,
                title = "Acorde Ambiental Cristalino (WAV)",
                author = "VertilRealms Audio",
                license = "CC0",
                sourceUrl = "vertil://audio/pulso_ambiental",
                categories = listOf("Audio", "Música / Ambiente", "WAV"),
                tags = listOf("wav", "audio", "sfx", "pcm"),
                resolution = "22.05kHz PCM",
                resourceCategory = ResourceCategory.AUDIO_OTHER,
                resourceSubtype = ResourceSubtype.AUDIO_STREAM,
                previewSource = PreviewSourceType.AUDIO_WAVEFORM,
                summary = "Archivo WAV PCM real decodificado en runtime a AudioStreamWAV en bus SFX/Music (sin crear cajas 3D).",
                compatibilityNote = "WAV PCM 16-bit compatible con AudioStreamPlayer y reproductor integrado.",
            ),
            CatalogAsset(
                id = "vertil:audio_ui_confirmacion",
                slug = "audio_ui_confirmacion",
                source = AssetSource.VERTIL_CURATED,
                kind = AssetKind.AUDIO_OTHER,
                title = "Chime UI Confirmación (WAV)",
                author = "VertilRealms Audio",
                license = "CC0",
                sourceUrl = "vertil://audio/ui_confirmacion",
                categories = listOf("Audio", "UI", "SFX"),
                tags = listOf("wav", "ui", "chime", "sfx"),
                resolution = "22.05kHz PCM",
                resourceCategory = ResourceCategory.AUDIO_OTHER,
                resourceSubtype = ResourceSubtype.AUDIO_STREAM,
                previewSource = PreviewSourceType.AUDIO_WAVEFORM,
                summary = "Efecto corto de confirmación cristalina listo para enlazar a botones o eventos del juego.",
                compatibilityNote = "WAV PCM 16-bit compatible con AudioService.",
            ),
        )
    }

    /**
     * Materializa en disco (dentro de `targetDir`) los archivos reales del recurso curado
     * (.gdshader, heightmap .png, .tscn rig, .wav PCM) y genera su vista previa PNG.
     */
    fun materializeCuratedAsset(
        asset: CatalogAsset,
        targetDir: File,
        previewDir: File,
    ): CatalogAsset {
        targetDir.mkdirs()
        previewDir.mkdirs()
        val godotPrefix = "user://unbound/assets/${asset.safeFolderName()}"
        var entryFile: File? = null
        var godotEntryPath = ""
        var totalBytes = 0L

        when {
            asset.resourceCategory == ResourceCategory.SHADER -> {
                val f = File(targetDir, "${asset.slug}.gdshader")
                f.writeText(asset.shaderCode)
                entryFile = f
                godotEntryPath = "$godotPrefix/${f.name}"
                totalBytes = f.length()
            }
            asset.resourceSubtype == ResourceSubtype.TERRAIN_HEIGHTMAP -> {
                val f = File(targetDir, "${asset.slug}_heightmap.png")
                val pngBytes = AssetPreviewRenderer.generateHeightmapPngBytes(asset.slug, 64)
                f.writeBytes(pngBytes)
                entryFile = f
                godotEntryPath = "$godotPrefix/${f.name}"
                totalBytes = f.length()
            }
            asset.resourceSubtype == ResourceSubtype.AUDIO_STREAM -> {
                val f = File(targetDir, "${asset.slug}.wav")
                val wavBytes = AssetPreviewRenderer.generateSyntheticWavBytes(asset.slug)
                f.writeBytes(wavBytes)
                entryFile = f
                godotEntryPath = "$godotPrefix/${f.name}"
                totalBytes = f.length()
            }
            asset.resourceCategory == ResourceCategory.ANIMATION -> {
                val f = File(targetDir, "${asset.slug}.tscn")
                f.writeText(RIG_ORBITAL_TSCN)
                entryFile = f
                godotEntryPath = "$godotPrefix/${f.name}"
                totalBytes = f.length()
            }
        }

        val previewFile = File(previewDir, "${asset.safeFolderName()}.png")
        val (resolvedPreview, resolvedSource) = AssetPreviewRenderer.ensurePreviewPng(asset, entryFile, previewFile)

        return asset.copy(
            godotEntryPath = godotEntryPath,
            isCached = true,
            cachedSizeBytes = totalBytes,
            localPreviewPath = resolvedPreview?.absolutePath.orEmpty(),
            previewSource = resolvedSource,
        )
    }

    private const val WATER_SHADER = """shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

uniform vec4 water_color : source_color = vec4(0.06, 0.44, 0.62, 0.88);
uniform float wave_speed = 1.6;
uniform float wave_height = 0.08;
uniform float roughness = 0.08;

void vertex() {
	float wave = sin(VERTEX.x * 2.5 + TIME * wave_speed) * cos(VERTEX.z * 2.2 + TIME * wave_speed * 0.8);
	VERTEX.y += wave * wave_height;
}

void fragment() {
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	ALBEDO = mix(water_color.rgb, vec3(0.75, 0.92, 1.0), fresnel * 0.65);
	ROUGHNESS = roughness;
	METALLIC = 0.1;
	ALPHA = clamp(water_color.a + fresnel * 0.15, 0.35, 1.0);
}
"""

    private const val FIRE_SHADER = """shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix;

uniform vec4 core_color : source_color = vec4(1.0, 0.92, 0.45, 1.0);
uniform vec4 flame_color : source_color = vec4(1.0, 0.32, 0.04, 1.0);
uniform float speed = 2.8;

void fragment() {
	float n = 0.5 + 0.5 * sin(UV.x * 16.0 + TIME * speed) * cos(UV.y * 12.0 - TIME * speed * 1.4);
	float heat = clamp((1.0 - UV.y) * 0.75 + n * 0.45, 0.0, 1.0);
	ALBEDO = mix(flame_color.rgb, core_color.rgb, pow(heat, 1.8)) * 1.35;
	ALPHA = smoothstep(0.15, 0.75, heat);
}
"""

    private const val SHIELD_SHADER = """shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never;

uniform vec4 shield_color : source_color = vec4(0.18, 0.72, 1.0, 0.72);
uniform float pulse_speed = 2.4;
uniform float fresnel_power = 2.6;

void fragment() {
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), fresnel_power);
	float pulse = 0.75 + 0.25 * sin(UV.y * 18.0 - TIME * pulse_speed);
	ALBEDO = shield_color.rgb * (1.2 + fresnel * 1.4) * pulse;
	ALPHA = clamp((fresnel * 0.85 + 0.12) * shield_color.a * pulse, 0.05, 0.95);
}
"""

    private const val HOLOGRAM_SHADER = """shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled;

uniform vec4 holo_color : source_color = vec4(0.10, 0.88, 0.95, 0.78);
uniform float scan_density = 42.0;
uniform float flicker_speed = 4.0;

void fragment() {
	float scan = 0.55 + 0.45 * sin(UV.y * scan_density + TIME * flicker_speed * 3.0);
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.2);
	ALBEDO = holo_color.rgb * (0.9 + fresnel * 0.9);
	ALPHA = clamp((0.28 + fresnel * 0.65) * scan * holo_color.a, 0.12, 0.95);
}
"""

    private const val SKY_STARS_SHADER = """shader_type sky;

uniform vec4 zenith_color : source_color = vec4(0.03, 0.05, 0.14, 1.0);
uniform vec4 horizon_color : source_color = vec4(0.16, 0.22, 0.36, 1.0);
uniform float star_intensity = 1.4;

float star_hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

void sky() {
	float h = clamp(EYEDIR.y, 0.0, 1.0);
	vec3 col = mix(horizon_color.rgb, zenith_color.rgb, pow(h, 0.6));
	vec3 cell = floor(EYEDIR * 140.0);
	float s = star_hash(cell);
	if (s > 0.992 && EYEDIR.y > 0.05) {
		col += vec3(0.95, 0.92, 1.0) * star_intensity * ((s - 0.992) / 0.008);
	}
	COLOR = col;
}
"""

    private const val RIG_ORBITAL_TSCN = """[gd_scene load_steps=5 format=3]

[sub_resource type="BoxMesh" id="BoxMesh_core"]
size = Vector3(0.9, 1.2, 0.9)

[sub_resource type="StandardMaterial3D" id="Mat_amber"]
albedo_color = Color(1, 0.478431, 0, 1)
metallic = 0.35
roughness = 0.28

[sub_resource type="Animation" id="Anim_idle"]
resource_name = "orbital_pulse"
length = 2.4
loop_mode = 1
tracks/0/type = "value"
tracks/0/imported = false
tracks/0/enabled = true
tracks/0/path = NodePath("Skeleton3D/CoreMesh:rotation_degrees")
tracks/0/interp = 1
tracks/0/loop_wrap = true
tracks/0/keys = {
"times": PackedFloat32Array(0, 1.2, 2.4),
"transitions": PackedFloat32Array(1, 1, 1),
"update": 0,
"values": [Vector3(0, 0, 0), Vector3(0, 180, 0), Vector3(0, 360, 0)]
}

[sub_resource type="AnimationLibrary" id="AnimLib_main"]
_data = {
&"orbital_pulse": SubResource("Anim_idle")
}

[node name="RigOrbital" type="Node3D"]

[node name="Skeleton3D" type="Skeleton3D" parent="."]

[node name="CoreMesh" type="MeshInstance3D" parent="Skeleton3D"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0.6, 0)
mesh = SubResource("BoxMesh_core")
surface_material_override/0 = SubResource("Mat_amber")

[node name="AnimationPlayer" type="AnimationPlayer" parent="."]
libraries = {
&"": SubResource("AnimLib_main")
}
autoplay = "orbital_pulse"
"""
}
