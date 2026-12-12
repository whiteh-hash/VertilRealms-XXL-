package com.unboundstudio.app.assets

import android.content.Context
import java.io.File
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import org.json.JSONArray
import org.json.JSONObject

interface AssetCacheRepository {
    val cachedAssetsFlow: StateFlow<List<CatalogAsset>>
    val licenseRecordsFlow: StateFlow<List<AssetLicenseRecord>>
    val manifestFlow: StateFlow<List<ResourceManifestEntry>>

    fun assetDirectoryFor(asset: CatalogAsset): File
    fun previewDirectory(): File
    fun resolveGodotPathToFile(godotPath: String): File?
    suspend fun saveCachedAsset(asset: CatalogAsset, attachedProjectId: String? = null)
    suspend fun updateManifestEntry(entry: ResourceManifestEntry)
    suspend fun importLocalAssetBytes(
        fileName: String,
        bytes: ByteArray,
        roleHint: String = "",
        attachedProjectId: String? = null,
    ): CatalogAsset
    suspend fun toggleFavorite(assetId: String)
    suspend fun attachToProject(assetId: String, projectId: String)
    suspend fun removeCachedAsset(assetId: String)
}

class FileAssetCacheStore(context: Context) : AssetCacheRepository {

    private val storeDir = File(context.filesDir, "vertil_assets").apply { mkdirs() }
    private val godotAssetsDir = File(context.filesDir, "unbound/assets").apply { mkdirs() }
    private val previewsDir = File(godotAssetsDir, "_previews").apply { mkdirs() }
    private val cacheFile = File(storeDir, "catalog_cache.json")
    private val godotLicensesFile = File(godotAssetsDir, "licenses.json")
    private val godotManifestFile = File(godotAssetsDir, "manifest.json")
    private val mutex = Mutex()

    private val _cachedAssetsFlow = MutableStateFlow<List<CatalogAsset>>(emptyList())
    override val cachedAssetsFlow: StateFlow<List<CatalogAsset>> = _cachedAssetsFlow.asStateFlow()

    private val _licenseRecordsFlow = MutableStateFlow<List<AssetLicenseRecord>>(emptyList())
    override val licenseRecordsFlow: StateFlow<List<AssetLicenseRecord>> = _licenseRecordsFlow.asStateFlow()

    private val _manifestFlow = MutableStateFlow<List<ResourceManifestEntry>>(emptyList())
    override val manifestFlow: StateFlow<List<ResourceManifestEntry>> = _manifestFlow.asStateFlow()

    init {
        loadFromDisk()
    }

    override fun assetDirectoryFor(asset: CatalogAsset): File =
        File(godotAssetsDir, asset.safeFolderName()).apply { mkdirs() }

    override fun previewDirectory(): File = previewsDir.apply { mkdirs() }

    override fun resolveGodotPathToFile(godotPath: String): File? {
        val clean = godotPath.trim()
        if (!clean.startsWith("user://unbound/assets/")) return null
        val rel = clean.removePrefix("user://unbound/assets/")
        val f = File(godotAssetsDir, rel)
        return if (f.exists()) f else null
    }

    private fun loadFromDisk() {
        if (cacheFile.exists()) {
            runCatching {
                val root = JSONObject(cacheFile.readText())
                val assetsArr = root.optJSONArray("assets")
                val loadedAssets = buildList {
                    if (assetsArr != null) {
                        for (i in 0 until assetsArr.length()) {
                            CatalogAsset.fromJson(assetsArr.optJSONObject(i))?.let { add(it) }
                        }
                    }
                }
                val licArr = root.optJSONArray("licenses")
                val loadedLicenses = buildList {
                    if (licArr != null) {
                        for (i in 0 until licArr.length()) {
                            AssetLicenseRecord.fromJson(licArr.optJSONObject(i))?.let { add(it) }
                        }
                    }
                }
                _cachedAssetsFlow.value = loadedAssets
                _licenseRecordsFlow.value = loadedLicenses
            }
        }
        if (godotManifestFile.exists()) {
            runCatching {
                val mRoot = JSONObject(godotManifestFile.readText())
                val arr = mRoot.optJSONArray("resources")
                val loadedManifest = buildList {
                    if (arr != null) {
                        for (i in 0 until arr.length()) {
                            ResourceManifestEntry.fromJson(arr.optJSONObject(i))?.let { add(it) }
                        }
                    }
                }
                _manifestFlow.value = loadedManifest
            }
        }
    }

    private fun persistLocked() {
        val root = JSONObject()
            .put("version", 2)
            .put("assets", JSONArray().apply { _cachedAssetsFlow.value.forEach { put(it.toJson()) } })
            .put("licenses", JSONArray().apply { _licenseRecordsFlow.value.forEach { put(it.toJson()) } })
        val tmp = File(storeDir, "catalog_cache.json.tmp")
        tmp.writeText(root.toString())
        if (!tmp.renameTo(cacheFile)) {
            cacheFile.writeText(root.toString())
            tmp.delete()
        }

        val godotMap = JSONObject()
        _licenseRecordsFlow.value.forEach { rec ->
            godotMap.put(rec.id, rec.toJson())
        }
        godotLicensesFile.parentFile?.mkdirs()
        godotLicensesFile.writeText(godotMap.toString(2))

        val manifestJson = JSONObject()
            .put("version", 1)
            .put("updated_at_ms", System.currentTimeMillis())
            .put("resources", JSONArray().apply { _manifestFlow.value.forEach { put(it.toJson()) } })
        godotManifestFile.parentFile?.mkdirs()
        godotManifestFile.writeText(manifestJson.toString(2))
    }

    override suspend fun saveCachedAsset(asset: CatalogAsset, attachedProjectId: String?) {
        if (!AssetLicensePolicy.isAllowed(asset.license)) return
        mutex.withLock {
            val existing = _cachedAssetsFlow.value.firstOrNull { it.id == asset.id }
            val primaryLocalFile = resolveGodotPathToFile(asset.godotEntryPath)
                ?: asset.godotPbrMaps["albedo"]?.let { resolveGodotPathToFile(it) }
            val previewTarget = File(previewDirectory(), "${asset.safeFolderName()}.png")
            val (renderedPreview, previewSource) = if (asset.localPreviewPath.isNotBlank() && File(asset.localPreviewPath).exists()) {
                File(asset.localPreviewPath) to asset.previewSource
            } else {
                AssetPreviewRenderer.ensurePreviewPng(asset, primaryLocalFile, previewTarget)
            }

            val saved = asset.copy(
                isCached = asset.godotEntryPath.isNotBlank() || asset.godotPbrMaps.isNotEmpty() || asset.isCached,
                isFavorite = existing?.isFavorite ?: asset.isFavorite,
                localPreviewPath = renderedPreview?.absolutePath ?: existing?.localPreviewPath.orEmpty(),
                previewSource = if (renderedPreview != null) previewSource else asset.previewSource,
            )
            _cachedAssetsFlow.value = listOf(saved) + _cachedAssetsFlow.value.filterNot { it.id == saved.id }

            val existingRec = _licenseRecordsFlow.value.firstOrNull { it.id == asset.id }
            val nextProjects = if (!attachedProjectId.isNullOrBlank()) {
                ((existingRec?.attachedProjectIds ?: emptyList()) + attachedProjectId).distinct()
            } else {
                existingRec?.attachedProjectIds ?: emptyList()
            }
            val rec = AssetLicenseRecord(
                id = saved.id,
                title = saved.title,
                source = saved.source.id,
                author = saved.author,
                license = saved.license,
                sourceUrl = saved.sourceUrl,
                kind = saved.kind.id,
                godotPath = saved.godotEntryPath.ifBlank { saved.godotPbrMaps.values.firstOrNull().orEmpty() },
                resolution = saved.resolution,
                triangleCount = saved.triangleEstimate,
                attachedProjectIds = nextProjects,
                updatedAtMs = System.currentTimeMillis(),
            )
            _licenseRecordsFlow.value = listOf(rec) + _licenseRecordsFlow.value.filterNot { it.id == rec.id }

            val existingManifest = _manifestFlow.value.firstOrNull { it.id == saved.id }
            val headerBytes = primaryLocalFile?.takeIf { it.exists() && it.isFile }?.let { f ->
                runCatching {
                    val buf = ByteArray(512)
                    val read = f.inputStream().use { it.read(buf) }
                    if (read > 0) buf.copyOfRange(0, read) else null
                }.getOrNull()
            }
            val cls = UniversalAssetClassifier.classify(
                fileNameOrPath = saved.godotEntryPath.ifBlank { "${saved.slug}.tres" },
                headerBytes = headerBytes,
                textSample = saved.shaderCode.takeIf { it.isNotBlank() },
                roleHint = saved.resourceSubtype.id,
            )
            val deps = (saved.godotPbrMaps.values + saved.downloadFiles.map { "user://unbound/assets/${saved.safeFolderName()}/${it.relativePath}" })
                .distinct()
            val manifestEntry = existingManifest?.copy(
                processedPath = saved.godotEntryPath.ifBlank { existingManifest.processedPath },
                dependencies = deps.ifEmpty { existingManifest.dependencies },
                previewPath = saved.localPreviewPath,
                previewSource = saved.previewSource,
                updatedAtMs = System.currentTimeMillis(),
            ) ?: ResourceManifestEntry(
                id = saved.id,
                name = saved.title,
                category = saved.resourceCategory,
                subtype = saved.resourceSubtype,
                originalFormat = cls.originalFormat,
                sourcePath = saved.sourceUrl.ifBlank { saved.godotEntryPath },
                processedPath = saved.godotEntryPath.ifBlank { saved.godotPbrMaps.values.firstOrNull().orEmpty() },
                dependencies = deps,
                compatibilityNote = saved.compatibilityNote.ifBlank { cls.compatibilityNote },
                importSupported = cls.importSupported,
                importStatus = if (saved.isCached) ImportStatus.DOWNLOADED else ImportStatus.DISCOVERED,
                exportCompatibility = cls.exportCompatibility,
                previewPath = saved.localPreviewPath,
                previewSource = saved.previewSource,
                author = saved.author,
                license = saved.license,
            )
            _manifestFlow.value = listOf(manifestEntry) + _manifestFlow.value.filterNot { it.id == manifestEntry.id }
            persistLocked()
        }
    }

    override suspend fun updateManifestEntry(entry: ResourceManifestEntry) {
        mutex.withLock {
            _manifestFlow.value = listOf(entry) + _manifestFlow.value.filterNot { it.id == entry.id }
            persistLocked()
        }
    }

    override suspend fun importLocalAssetBytes(
        fileName: String,
        bytes: ByteArray,
        roleHint: String,
        attachedProjectId: String?,
    ): CatalogAsset {
        val cleanName = fileName.trim().ifBlank { "asset_${System.currentTimeMillis()}.bin" }
            .replace(Regex("[^a-zA-Z0-9._-]"), "_")
        val slug = cleanName.substringBeforeLast('.').ifBlank { cleanName }
        val assetId = "local:${slug}_${System.currentTimeMillis() % 100000}"
        val cls = UniversalAssetClassifier.classify(
            fileNameOrPath = cleanName,
            headerBytes = bytes.copyOfRange(0, minOf(512, bytes.size)),
            roleHint = roleHint,
        )
        val draft = CatalogAsset(
            id = assetId,
            slug = slug,
            source = AssetSource.COLLECTION,
            kind = cls.kind,
            title = slug.replace('_', ' '),
            author = "Archivo local",
            license = "CC0",
            sourceUrl = "local://$cleanName",
            categories = listOf(cls.category.label, cls.subtype.label),
            tags = listOf(cls.originalFormat, cls.subtype.id),
            resolution = cls.originalFormat.uppercase(),
            resourceCategory = cls.category,
            resourceSubtype = cls.subtype,
            previewSource = cls.previewSource,
            compatibilityNote = cls.compatibilityNote,
            summary = cls.viewportBehavior,
        )
        val dir = assetDirectoryFor(draft)
        val outFile = File(dir, cleanName)
        outFile.writeBytes(bytes)
        val godotPath = "user://unbound/assets/${draft.safeFolderName()}/$cleanName"

        val pbrMaps = if (cls.category == ResourceCategory.MATERIAL_TEXTURE) {
            val mapRole = when (cls.subtype) {
                ResourceSubtype.TEXTURE_NORMAL -> "normal"
                ResourceSubtype.TEXTURE_ROUGHNESS -> "roughness"
                ResourceSubtype.TEXTURE_METALLIC -> "metallic"
                ResourceSubtype.TEXTURE_AO -> "ao"
                else -> "albedo"
            }
            mapOf(mapRole to godotPath)
        } else {
            emptyMap()
        }

        val shaderCode = if (cls.originalFormat == "gdshader") bytes.toString(Charsets.UTF_8) else ""
        val previewTarget = File(previewDirectory(), "${draft.safeFolderName()}.png")
        val (previewFile, previewSrc) = AssetPreviewRenderer.ensurePreviewPng(draft, outFile, previewTarget)

        val finalized = draft.copy(
            godotEntryPath = godotPath,
            godotPbrMaps = pbrMaps,
            isCached = true,
            cachedSizeBytes = bytes.size.toLong(),
            localPreviewPath = previewFile?.absolutePath.orEmpty(),
            previewSource = previewSrc,
            shaderCode = shaderCode,
        )
        saveCachedAsset(finalized, attachedProjectId)
        val manifest = ResourceManifestEntry(
            id = finalized.id,
            name = finalized.title,
            category = cls.category,
            subtype = cls.subtype,
            originalFormat = cls.originalFormat,
            sourcePath = outFile.absolutePath,
            processedPath = godotPath,
            compatibilityNote = cls.compatibilityNote,
            importSupported = cls.importSupported,
            importStatus = if (cls.importSupported) ImportStatus.DOWNLOADED else ImportStatus.INCOMPATIBLE,
            exportCompatibility = cls.exportCompatibility,
            previewPath = finalized.localPreviewPath,
            previewSource = finalized.previewSource,
            author = finalized.author,
            license = finalized.license,
        )
        updateManifestEntry(manifest)
        return finalized
    }

    override suspend fun toggleFavorite(assetId: String) {
        mutex.withLock {
            _cachedAssetsFlow.value = _cachedAssetsFlow.value.map { item ->
                if (item.id == assetId) item.copy(isFavorite = !item.isFavorite) else item
            }
            persistLocked()
        }
    }

    override suspend fun attachToProject(assetId: String, projectId: String) {
        mutex.withLock {
            _licenseRecordsFlow.value = _licenseRecordsFlow.value.map { rec ->
                if (rec.id == assetId) {
                    rec.copy(
                        attachedProjectIds = (rec.attachedProjectIds + projectId).distinct(),
                        updatedAtMs = System.currentTimeMillis(),
                    )
                } else {
                    rec
                }
            }
            persistLocked()
        }
    }

    override suspend fun removeCachedAsset(assetId: String) {
        mutex.withLock {
            val target = _cachedAssetsFlow.value.firstOrNull { it.id == assetId }
            if (target != null) {
                File(godotAssetsDir, target.safeFolderName()).deleteRecursively()
                File(previewsDir, "${target.safeFolderName()}.png").delete()
            }
            _cachedAssetsFlow.value = _cachedAssetsFlow.value.filterNot { it.id == assetId }
            _licenseRecordsFlow.value = _licenseRecordsFlow.value.filterNot { it.id == assetId }
            _manifestFlow.value = _manifestFlow.value.filterNot { it.id == assetId }
            persistLocked()
        }
    }
}
