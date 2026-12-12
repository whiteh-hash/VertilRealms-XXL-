package com.unboundstudio.app.assets

import org.json.JSONArray
import org.json.JSONObject

enum class AssetSource(val id: String, val label: String) {
    POLY_HAVEN("polyhaven", "Poly Haven"),
    AMBIENT_CG("ambientcg", "ambientCG"),
    VERTIL_CURATED("vertil_fx", "Shaders & Mundo"),
    COLLECTION("collection", "Mi colección");

    companion object {
        fun fromId(id: String?): AssetSource =
            entries.firstOrNull { it.id.equals(id, ignoreCase = true) } ?: POLY_HAVEN
    }
}

enum class AssetKind(val id: String, val label: String) {
    ALL("all", "Todos"),
    MODEL_3D("model", "Modelos 3D"),
    PBR_MATERIAL("material", "Materiales PBR"),
    HDRI_SKY("hdri", "Entornos HDRI"),
    SHADER("shader", "Shaders"),
    TERRAIN("terrain", "Terrenos"),
    ANIMATION("animation", "Animación"),
    AUDIO_OTHER("audio", "Audio & Otros");

    companion object {
        fun fromId(id: String?): AssetKind =
            entries.firstOrNull { it.id.equals(id, ignoreCase = true) } ?: ALL
    }
}

enum class ResourceCategory(val id: String, val label: String) {
    GEOMETRY_MODEL("geometry_model", "A. Geometría y Modelos 3D"),
    MATERIAL_TEXTURE("material_texture", "B. Materiales y Texturas"),
    SHADER("shader", "C. Shaders"),
    TERRAIN("terrain", "D. Terrenos"),
    ANIMATION("animation", "E. Animación y Rigs"),
    ENVIRONMENT("environment", "F. Entorno e Iluminación"),
    AUDIO_OTHER("audio_other", "G. Audio, Fuentes, UI y Scripts");

    companion object {
        fun fromId(id: String?): ResourceCategory =
            entries.firstOrNull { it.id.equals(id, ignoreCase = true) } ?: GEOMETRY_MODEL

        fun fromAssetKind(kind: AssetKind): ResourceCategory = when (kind) {
            AssetKind.MODEL_3D, AssetKind.ALL -> GEOMETRY_MODEL
            AssetKind.PBR_MATERIAL -> MATERIAL_TEXTURE
            AssetKind.HDRI_SKY -> ENVIRONMENT
            AssetKind.SHADER -> SHADER
            AssetKind.TERRAIN -> TERRAIN
            AssetKind.ANIMATION -> ANIMATION
            AssetKind.AUDIO_OTHER -> AUDIO_OTHER
        }
    }
}

enum class ResourceSubtype(val id: String, val label: String) {
    // A. Geometría y modelos 3D
    GLB_GLTF("glb_gltf", "GLB / glTF"),
    OBJ_MESH("obj_mesh", "Wavefront OBJ"),
    FBX_MODEL("fbx_model", "Autodesk FBX"),
    COMPOSITE_SCENE("composite_scene", "Escena Compuesta"),

    // B. Materiales y texturas
    PBR_MATERIAL("pbr_material", "Material PBR"),
    TEXTURE_ALBEDO("texture_albedo", "Textura Albedo"),
    TEXTURE_NORMAL("texture_normal", "Mapa Normal"),
    TEXTURE_ROUGHNESS("texture_roughness", "Mapa Roughness"),
    TEXTURE_METALLIC("texture_metallic", "Mapa Metallic"),
    TEXTURE_AO("texture_ao", "Mapa AO"),
    TEXTURE_HDR_EXR("texture_hdr_exr", "Imagen EXR / HDR"),

    // C. Shaders
    SHADER_SURFACE("shader_surface", "Shader de Superficie"),
    SHADER_ENVIRONMENT("shader_environment", "Shader de Entorno (Sky)"),
    SHADER_PROCEDURAL("shader_procedural", "Shader Procedural"),
    SHADER_PARTICLES("shader_particles", "Shader de Partículas"),
    SHADER_POSTPROCESS("shader_postprocess", "Shader Postproceso / 2D"),

    // D. Terrenos
    TERRAIN_HEIGHTMAP("terrain_heightmap", "Heightmap"),
    TERRAIN_MESH("terrain_mesh", "Malla de Terreno"),
    TERRAIN_CHUNKS("terrain_chunks", "Terreno por Chunks"),
    TERRAIN_VEGETATION("terrain_vegetation", "Vegetación / MultiMesh"),

    // E. Animación
    SKELETON_3D("skeleton_3d", "Skeleton3D"),
    SKIN_BINDING("skin_binding", "Skin"),
    ANIMATION_PLAYER("animation_player", "AnimationPlayer"),
    ANIMATION_LIBRARY("animation_library", "AnimationLibrary"),
    ANIMATION_TREE("animation_tree", "AnimationTree"),
    ANIMATION_CLIP("animation_clip", "Clip de Animación"),

    // F. Entorno
    ENV_HDRI("env_hdri", "HDRI Panorama"),
    ENV_SKY("env_sky", "Sky / Procedural"),
    ENV_SKYBOX("env_skybox", "Skybox"),
    ENV_WORLD_ENVIRONMENT("env_world_environment", "WorldEnvironment"),
    ENV_LIGHTING("env_lighting", "Iluminación / Atmósfera"),

    // G. Audio y otros recursos
    AUDIO_STREAM("audio_stream", "Audio WAV/OGG/MP3"),
    FONT_DYNAMIC("font_dynamic", "Fuente TTF/OTF"),
    UI_RESOURCE("ui_resource", "Recurso UI / Theme"),
    SCRIPT_GD("script_gd", "Script GDScript"),
    FULL_SCENE("full_scene", "Escena Completa"),
    UNKNOWN("unknown", "Desconocido");

    companion object {
        fun fromId(id: String?): ResourceSubtype =
            entries.firstOrNull { it.id.equals(id, ignoreCase = true) } ?: UNKNOWN
    }
}

enum class PreviewSourceType(val id: String, val badgeLabel: String) {
    PROVIDER_THUMBNAIL("provider_thumbnail", "Vista real"),
    EXTRACTED_TEXTURE("extracted_texture", "Textura real"),
    HDRI_TONEMAPPED("hdri_tonemapped", "Panorama HDRI"),
    SHADER_SPHERE_RENDER("shader_sphere_render", "Muestra Shader"),
    TERRAIN_HEIGHTMAP_RENDER("terrain_heightmap_render", "Relieve real"),
    ENGINE_CAPTURE("engine_capture", "Captura 3D"),
    AUDIO_WAVEFORM("audio_waveform", "Onda de audio"),
    FONT_SPECIMEN("font_specimen", "Tipografía real"),
    ILLUSTRATIVE_BADGED("illustrative_badged", "Vista ilustrativa");

    companion object {
        fun fromId(id: String?): PreviewSourceType =
            entries.firstOrNull { it.id.equals(id, ignoreCase = true) } ?: ILLUSTRATIVE_BADGED
    }
}

enum class ImportStatus(val id: String, val label: String) {
    DISCOVERED("discovered", "Catálogo"),
    DOWNLOADED("downloaded", "En caché"),
    IMPORTED_IN_ENGINE("imported", "Importado"),
    EXPORTED("exported", "Exportado"),
    INCOMPATIBLE("incompatible", "Incompatible"),
    ERROR("error", "Error");

    companion object {
        fun fromId(id: String?): ImportStatus =
            entries.firstOrNull { it.id.equals(id, ignoreCase = true) } ?: DISCOVERED
    }
}

object AssetLicensePolicy {
    fun isAllowed(license: String?): Boolean {
        val norm = license?.trim()?.uppercase().orEmpty()
        if (norm.isEmpty()) return false
        if (norm.contains("NC") || norm.contains("ND") || norm.contains("PERSONAL") || norm.contains("PROPRIETARY")) {
            return false
        }
        return norm.contains("CC0") || norm.contains("CC-BY") || norm.contains("CC BY") || norm.contains("MIT")
    }
}

data class AssetDownloadFile(
    val relativePath: String,
    val url: String,
    val role: String = "primary",
    val isZipArchive: Boolean = false,
    val sizeBytes: Long = 0L,
) {
    fun toJson(): JSONObject = JSONObject()
        .put("relative_path", relativePath)
        .put("url", url)
        .put("role", role)
        .put("is_zip", isZipArchive)
        .put("size_bytes", sizeBytes)

    companion object {
        fun fromJson(json: JSONObject?): AssetDownloadFile? {
            if (json == null) return null
            val rel = json.optString("relative_path", "").trim()
            val url = json.optString("url", "").trim()
            if (rel.isEmpty() || url.isEmpty()) return null
            return AssetDownloadFile(
                relativePath = rel,
                url = url,
                role = json.optString("role", "primary"),
                isZipArchive = json.optBoolean("is_zip", false),
                sizeBytes = json.optLong("size_bytes", 0L),
            )
        }
    }
}

data class ResourceDimensions(
    val widthMeters: Float = 0f,
    val heightMeters: Float = 0f,
    val depthMeters: Float = 0f,
    val minY: Float = 0f,
    val pixelWidth: Int = 0,
    val pixelHeight: Int = 0,
) {
    fun summary(): String = when {
        widthMeters > 0f || heightMeters > 0f || depthMeters > 0f ->
            "%.2fm × %.2fm × %.2fm".format(widthMeters, heightMeters, depthMeters)
        pixelWidth > 0 && pixelHeight > 0 ->
            "${pixelWidth}×${pixelHeight} px"
        else -> "N/D"
    }

    fun toJson(): JSONObject = JSONObject()
        .put("width_m", widthMeters.toDouble())
        .put("height_m", heightMeters.toDouble())
        .put("depth_m", depthMeters.toDouble())
        .put("min_y", minY.toDouble())
        .put("pixel_width", pixelWidth)
        .put("pixel_height", pixelHeight)

    companion object {
        fun fromJson(json: JSONObject?): ResourceDimensions {
            if (json == null) return ResourceDimensions()
            return ResourceDimensions(
                widthMeters = json.optDouble("width_m", 0.0).toFloat(),
                heightMeters = json.optDouble("height_m", 0.0).toFloat(),
                depthMeters = json.optDouble("depth_m", 0.0).toFloat(),
                minY = json.optDouble("min_y", 0.0).toFloat(),
                pixelWidth = json.optInt("pixel_width", 0),
                pixelHeight = json.optInt("pixel_height", 0),
            )
        }
    }
}

data class ExportCompatibility(
    val supportedFormats: List<String> = listOf("tscn"),
    val preservesGeometry: Boolean = false,
    val preservesMaterials: Boolean = false,
    val preservesTextures: Boolean = false,
    val preservesSkeleton: Boolean = false,
    val preservesAnimations: Boolean = false,
    val requiresSidecarFiles: Boolean = false,
    val warnings: List<String> = emptyList(),
) {
    fun toJson(): JSONObject = JSONObject()
        .put("supported_formats", JSONArray(supportedFormats))
        .put("preserves_geometry", preservesGeometry)
        .put("preserves_materials", preservesMaterials)
        .put("preserves_textures", preservesTextures)
        .put("preserves_skeleton", preservesSkeleton)
        .put("preserves_animations", preservesAnimations)
        .put("requires_sidecar_files", requiresSidecarFiles)
        .put("warnings", JSONArray(warnings))

    companion object {
        fun fromJson(json: JSONObject?): ExportCompatibility {
            if (json == null) return ExportCompatibility()
            val fmts = buildList {
                val arr = json.optJSONArray("supported_formats")
                if (arr != null) for (i in 0 until arr.length()) {
                    arr.optString(i).takeIf { it.isNotBlank() }?.let { add(it) }
                }
            }
            val warns = buildList {
                val arr = json.optJSONArray("warnings")
                if (arr != null) for (i in 0 until arr.length()) {
                    arr.optString(i).takeIf { it.isNotBlank() }?.let { add(it) }
                }
            }
            return ExportCompatibility(
                supportedFormats = fmts.ifEmpty { listOf("tscn") },
                preservesGeometry = json.optBoolean("preserves_geometry", false),
                preservesMaterials = json.optBoolean("preserves_materials", false),
                preservesTextures = json.optBoolean("preserves_textures", false),
                preservesSkeleton = json.optBoolean("preserves_skeleton", false),
                preservesAnimations = json.optBoolean("preserves_animations", false),
                requiresSidecarFiles = json.optBoolean("requires_sidecar_files", false),
                warnings = warns,
            )
        }
    }
}

data class ResourceManifestEntry(
    val id: String,
    val name: String,
    val category: ResourceCategory,
    val subtype: ResourceSubtype,
    val originalFormat: String,
    val sourcePath: String,
    val processedPath: String,
    val dimensions: ResourceDimensions = ResourceDimensions(),
    val scale: List<Float> = listOf(1f, 1f, 1f),
    val dependencies: List<String> = emptyList(),
    val associatedMaterials: List<String> = emptyList(),
    val compatibilityNote: String = "Compatible con Godot 4.8",
    val importSupported: Boolean = true,
    val importStatus: ImportStatus = ImportStatus.DOWNLOADED,
    val exportCompatibility: ExportCompatibility = ExportCompatibility(),
    val previewPath: String = "",
    val previewSource: PreviewSourceType = PreviewSourceType.ILLUSTRATIVE_BADGED,
    val author: String = "CC0",
    val license: String = "CC0",
    val updatedAtMs: Long = System.currentTimeMillis(),
) {
    fun toJson(): JSONObject = JSONObject()
        .put("id", id)
        .put("name", name)
        .put("category", category.id)
        .put("subtype", subtype.id)
        .put("original_format", originalFormat)
        .put("source_path", sourcePath)
        .put("processed_path", processedPath)
        .put("dimensions", dimensions.toJson())
        .put("scale", JSONArray(scale.map { it.toDouble() }))
        .put("dependencies", JSONArray(dependencies))
        .put("associated_materials", JSONArray(associatedMaterials))
        .put("compatibility_note", compatibilityNote)
        .put("import_supported", importSupported)
        .put("import_status", importStatus.id)
        .put("export_compatibility", exportCompatibility.toJson())
        .put("preview_path", previewPath)
        .put("preview_source", previewSource.id)
        .put("author", author)
        .put("license", license)
        .put("updated_at_ms", updatedAtMs)

    companion object {
        fun fromJson(json: JSONObject?): ResourceManifestEntry? {
            if (json == null) return null
            val id = json.optString("id", "").trim()
            if (id.isEmpty()) return null
            val scaleArr = json.optJSONArray("scale")
            val scaleList = if (scaleArr != null && scaleArr.length() >= 3) {
                listOf(
                    scaleArr.optDouble(0, 1.0).toFloat(),
                    scaleArr.optDouble(1, 1.0).toFloat(),
                    scaleArr.optDouble(2, 1.0).toFloat(),
                )
            } else {
                listOf(1f, 1f, 1f)
            }
            return ResourceManifestEntry(
                id = id,
                name = json.optString("name", id),
                category = ResourceCategory.fromId(json.optString("category")),
                subtype = ResourceSubtype.fromId(json.optString("subtype")),
                originalFormat = json.optString("original_format", ""),
                sourcePath = json.optString("source_path", ""),
                processedPath = json.optString("processed_path", ""),
                dimensions = ResourceDimensions.fromJson(json.optJSONObject("dimensions")),
                scale = scaleList,
                dependencies = jsonArrayToStrings(json.optJSONArray("dependencies")),
                associatedMaterials = jsonArrayToStrings(json.optJSONArray("associated_materials")),
                compatibilityNote = json.optString("compatibility_note", ""),
                importSupported = json.optBoolean("import_supported", true),
                importStatus = ImportStatus.fromId(json.optString("import_status")),
                exportCompatibility = ExportCompatibility.fromJson(json.optJSONObject("export_compatibility")),
                previewPath = json.optString("preview_path", ""),
                previewSource = PreviewSourceType.fromId(json.optString("preview_source")),
                author = json.optString("author", "CC0"),
                license = json.optString("license", "CC0"),
                updatedAtMs = json.optLong("updated_at_ms", 0L),
            )
        }

        private fun jsonArrayToStrings(arr: JSONArray?): List<String> {
            if (arr == null) return emptyList()
            return buildList {
                for (i in 0 until arr.length()) {
                    arr.optString(i).trim().takeIf { it.isNotEmpty() }?.let { add(it) }
                }
            }
        }
    }
}

data class CatalogAsset(
    val id: String,
    val slug: String,
    val source: AssetSource,
    val kind: AssetKind,
    val title: String,
    val author: String,
    val license: String,
    val sourceUrl: String,
    val thumbnailUrl: String = "",
    val categories: List<String> = emptyList(),
    val tags: List<String> = emptyList(),
    val hasLods: Boolean = false,
    val triangleEstimate: Int? = null,
    val resolution: String = "1k",
    val downloadFiles: List<AssetDownloadFile> = emptyList(),
    val godotEntryPath: String = "",
    val godotPbrMaps: Map<String, String> = emptyMap(),
    val isCached: Boolean = false,
    val isFavorite: Boolean = false,
    val cachedSizeBytes: Long = 0L,
    val resourceCategory: ResourceCategory = ResourceCategory.fromAssetKind(kind),
    val resourceSubtype: ResourceSubtype = defaultSubtypeForKind(kind),
    val previewSource: PreviewSourceType = if (thumbnailUrl.isNotBlank()) PreviewSourceType.PROVIDER_THUMBNAIL else PreviewSourceType.ILLUSTRATIVE_BADGED,
    val localPreviewPath: String = "",
    val shaderCode: String = "",
    val shaderUniforms: Map<String, String> = emptyMap(),
    val summary: String = "",
    val compatibilityNote: String = "Godot 4.8 compatible",
) {
    fun safeFolderName(): String =
        id.replace(Regex("[^a-zA-Z0-9._-]"), "_")

    fun effectivePreviewModel(): Any? = when {
        localPreviewPath.isNotBlank() -> java.io.File(localPreviewPath)
        thumbnailUrl.isNotBlank() -> thumbnailUrl
        else -> null
    }

    fun toJson(): JSONObject = JSONObject()
        .put("id", id)
        .put("slug", slug)
        .put("source", source.id)
        .put("kind", kind.id)
        .put("title", title)
        .put("author", author)
        .put("license", license)
        .put("source_url", sourceUrl)
        .put("thumbnail_url", thumbnailUrl)
        .put("categories", JSONArray(categories))
        .put("tags", JSONArray(tags))
        .put("has_lods", hasLods)
        .put("triangle_estimate", triangleEstimate ?: JSONObject.NULL)
        .put("resolution", resolution)
        .put("download_files", JSONArray().apply { downloadFiles.forEach { put(it.toJson()) } })
        .put("godot_entry_path", godotEntryPath)
        .put("godot_pbr_maps", JSONObject(godotPbrMaps))
        .put("is_cached", isCached)
        .put("is_favorite", isFavorite)
        .put("cached_size_bytes", cachedSizeBytes)
        .put("resource_category", resourceCategory.id)
        .put("resource_subtype", resourceSubtype.id)
        .put("preview_source", previewSource.id)
        .put("local_preview_path", localPreviewPath)
        .put("shader_code", shaderCode)
        .put("shader_uniforms", JSONObject(shaderUniforms))
        .put("summary", summary)
        .put("compatibility_note", compatibilityNote)

    companion object {
        fun defaultSubtypeForKind(kind: AssetKind): ResourceSubtype = when (kind) {
            AssetKind.MODEL_3D, AssetKind.ALL -> ResourceSubtype.GLB_GLTF
            AssetKind.PBR_MATERIAL -> ResourceSubtype.PBR_MATERIAL
            AssetKind.HDRI_SKY -> ResourceSubtype.ENV_HDRI
            AssetKind.SHADER -> ResourceSubtype.SHADER_SURFACE
            AssetKind.TERRAIN -> ResourceSubtype.TERRAIN_HEIGHTMAP
            AssetKind.ANIMATION -> ResourceSubtype.ANIMATION_PLAYER
            AssetKind.AUDIO_OTHER -> ResourceSubtype.AUDIO_STREAM
        }

        fun fromJson(json: JSONObject?): CatalogAsset? {
            if (json == null) return null
            val id = json.optString("id", "").trim()
            if (id.isEmpty()) return null
            val mapsObj = json.optJSONObject("godot_pbr_maps")
            val maps = buildMap {
                if (mapsObj != null) {
                    mapsObj.keys().forEach { k ->
                        mapsObj.optString(k).takeIf { it.isNotBlank() }?.let { put(k, it) }
                    }
                }
            }
            val uniformsObj = json.optJSONObject("shader_uniforms")
            val uniforms = buildMap {
                if (uniformsObj != null) {
                    uniformsObj.keys().forEach { k ->
                        uniformsObj.optString(k).takeIf { it.isNotBlank() }?.let { put(k, it) }
                    }
                }
            }
            val filesArr = json.optJSONArray("download_files")
            val files = buildList {
                if (filesArr != null) {
                    for (i in 0 until filesArr.length()) {
                        AssetDownloadFile.fromJson(filesArr.optJSONObject(i))?.let { add(it) }
                    }
                }
            }
            val kind = AssetKind.fromId(json.optString("kind"))
            val thumb = json.optString("thumbnail_url", "")
            return CatalogAsset(
                id = id,
                slug = json.optString("slug", id),
                source = AssetSource.fromId(json.optString("source")),
                kind = kind,
                title = json.optString("title", id),
                author = json.optString("author", "CC0 Author"),
                license = json.optString("license", "CC0"),
                sourceUrl = json.optString("source_url", ""),
                thumbnailUrl = thumb,
                categories = jsonArrayToList(json.optJSONArray("categories")),
                tags = jsonArrayToList(json.optJSONArray("tags")),
                hasLods = json.optBoolean("has_lods", false),
                triangleEstimate = if (json.isNull("triangle_estimate")) null else json.optInt("triangle_estimate"),
                resolution = json.optString("resolution", "1k"),
                downloadFiles = files,
                godotEntryPath = json.optString("godot_entry_path", ""),
                godotPbrMaps = maps,
                isCached = json.optBoolean("is_cached", false),
                isFavorite = json.optBoolean("is_favorite", false),
                cachedSizeBytes = json.optLong("cached_size_bytes", 0L),
                resourceCategory = json.optString("resource_category", "").takeIf { it.isNotBlank() }
                    ?.let { ResourceCategory.fromId(it) }
                    ?: ResourceCategory.fromAssetKind(kind),
                resourceSubtype = json.optString("resource_subtype", "").takeIf { it.isNotBlank() }
                    ?.let { ResourceSubtype.fromId(it) }
                    ?: defaultSubtypeForKind(kind),
                previewSource = json.optString("preview_source", "").takeIf { it.isNotBlank() }
                    ?.let { PreviewSourceType.fromId(it) }
                    ?: if (thumb.isNotBlank()) PreviewSourceType.PROVIDER_THUMBNAIL else PreviewSourceType.ILLUSTRATIVE_BADGED,
                localPreviewPath = json.optString("local_preview_path", ""),
                shaderCode = json.optString("shader_code", ""),
                shaderUniforms = uniforms,
                summary = json.optString("summary", ""),
                compatibilityNote = json.optString("compatibility_note", "Godot 4.8 compatible"),
            )
        }

        private fun jsonArrayToList(arr: JSONArray?): List<String> {
            if (arr == null) return emptyList()
            return buildList {
                for (i in 0 until arr.length()) {
                    arr.optString(i).trim().takeIf { it.isNotEmpty() }?.let { add(it) }
                }
            }
        }
    }
}

data class AssetLicenseRecord(
    val id: String,
    val title: String,
    val source: String,
    val author: String,
    val license: String,
    val sourceUrl: String,
    val kind: String,
    val godotPath: String,
    val resolution: String = "1k",
    val triangleCount: Int? = null,
    val attachedProjectIds: List<String> = emptyList(),
    val updatedAtMs: Long = 0L,
) {
    fun toJson(): JSONObject = JSONObject()
        .put("id", id)
        .put("title", title)
        .put("source", source)
        .put("author", author)
        .put("license", license)
        .put("url", sourceUrl)
        .put("kind", kind)
        .put("godot_path", godotPath)
        .put("resolution", resolution)
        .put("triangle_count", triangleCount ?: JSONObject.NULL)
        .put("attached_project_ids", JSONArray(attachedProjectIds))
        .put("updated_at_ms", updatedAtMs)

    companion object {
        fun fromJson(json: JSONObject?): AssetLicenseRecord? {
            if (json == null) return null
            val id = json.optString("id", "").trim()
            if (id.isEmpty()) return null
            val projArr = json.optJSONArray("attached_project_ids")
            val projs = buildList {
                if (projArr != null) {
                    for (i in 0 until projArr.length()) {
                        projArr.optString(i).trim().takeIf { it.isNotEmpty() }?.let { add(it) }
                    }
                }
            }
            return AssetLicenseRecord(
                id = id,
                title = json.optString("title", id),
                source = json.optString("source", "polyhaven"),
                author = json.optString("author", "Unknown"),
                license = json.optString("license", "CC0"),
                sourceUrl = json.optString("url", ""),
                kind = json.optString("kind", "model"),
                godotPath = json.optString("godot_path", ""),
                resolution = json.optString("resolution", "1k"),
                triangleCount = if (json.isNull("triangle_count")) null else json.optInt("triangle_count"),
                attachedProjectIds = projs,
                updatedAtMs = json.optLong("updated_at_ms", 0L),
            )
        }
    }
}
