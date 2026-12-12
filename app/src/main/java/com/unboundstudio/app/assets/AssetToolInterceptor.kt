package com.unboundstudio.app.assets

import com.unboundstudio.app.bridge.BridgeGateway
import com.unboundstudio.app.bridge.GodotBridgeClient
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.runBlocking
import org.json.JSONArray
import org.json.JSONObject

/**
 * Intercepta en Kotlin las herramientas de red de la Tienda CC0 (asset_search, asset_info,
 * asset_resolve, store_cache_list, asset_register_license) manteniendo la red fuera del
 * sandbox GDScript (PUENTE.md §5) y delegando a GodotBridge las operaciones de motor/glTF.
 */
class AgentAssetBridgeGateway(
    private val delegate: BridgeGateway,
    private val storeClient: AssetStoreClient? = null,
    private val cacheStore: AssetCacheRepository? = null,
    private val activeProjectIdProvider: () -> String? = { null },
    private val onAssetResolved: ((CatalogAsset) -> Unit)? = null,
) : BridgeGateway {

    private val discoveredAssets = ConcurrentHashMap<String, CatalogAsset>()

    override fun llamar(
        herramienta: String,
        args: JSONObject,
        timeoutMs: Long,
    ): GodotBridgeClient.Respuesta {
        val inicio = System.nanoTime()
        return when (herramienta) {
            "asset_search" -> handleSearch(args, inicio)
            "asset_info" -> handleInfo(args, inicio)
            "asset_resolve" -> handleResolve(args, inicio)
            "asset_register_license" -> handleRegisterLicense(args, inicio, timeoutMs)
            "store_cache_list" -> handleCacheList(args, inicio, timeoutMs)
            else -> delegate.llamar(herramienta, args, timeoutMs)
        }
    }

    private fun handleSearch(args: JSONObject, inicio: Long): GodotBridgeClient.Respuesta {
        val client = storeClient ?: return delegate.llamar("asset_search", args)
        val query = args.optString("consulta", args.optString("query", "")).trim()
        val kind = AssetKind.fromId(args.optString("tipo", args.optString("kind", "all")))
        val sourceRaw = args.optString("fuente", args.optString("source", "all")).lowercase()
        val lodOnly = args.optBoolean("lod_only", false)

        val collected = mutableListOf<CatalogAsset>()
        val errors = mutableListOf<String>()

        if (sourceRaw == "all" || sourceRaw == "vertil_fx" || sourceRaw == "curated") {
            collected.addAll(CuratedMarketplaceCatalog.search(query = query, kind = kind))
        }
        if (sourceRaw == "all" || sourceRaw == "polyhaven") {
            client.searchPolyHaven(query = query, kind = kind, lodOnly = lodOnly, limit = 10)
                .onSuccess { collected.addAll(it) }
                .onFailure { errors.add("PolyHaven: ${it.message}") }
        }
        if (sourceRaw == "all" || sourceRaw == "ambientcg") {
            client.searchAmbientCg(query = query, kind = kind, limit = 10)
                .onSuccess { collected.addAll(it) }
                .onFailure { errors.add("ambientCG: ${it.message}") }
        }

        val cachedMatches = cacheStore?.cachedAssetsFlow?.value.orEmpty().filter { item ->
            (kind == AssetKind.ALL || item.kind == kind) &&
                (query.isBlank() || item.title.contains(query, ignoreCase = true) || item.id.contains(query, ignoreCase = true))
        }
        val merged = (cachedMatches + collected).distinctBy { it.id }
        merged.forEach { discoveredAssets[it.id] = it }

        if (merged.isEmpty() && errors.isNotEmpty()) {
            return failResp(errors.joinToString(" | "), inicio)
        }

        val itemsArr = JSONArray()
        merged.take(18).forEach { asset ->
            itemsArr.put(
                JSONObject()
                    .put("id", asset.id)
                    .put("title", asset.title)
                    .put("source", asset.source.id)
                    .put("kind", asset.kind.id)
                    .put("category", asset.resourceCategory.id)
                    .put("subtype", asset.resourceSubtype.id)
                    .put("author", asset.author)
                    .put("license", asset.license)
                    .put("has_lods", asset.hasLods)
                    .put("cached", asset.isCached)
                    .put("godot_entry_path", asset.godotEntryPath),
            )
        }
        val ev = JSONObject()
            .put("query", query)
            .put("total", merged.size)
            .put("items", itemsArr)
        return okResp(ev, inicio)
    }

    private fun handleInfo(args: JSONObject, inicio: Long): GodotBridgeClient.Respuesta {
        val assetId = args.optString("id", "").trim()
        if (assetId.isEmpty()) return failResp("Falta 'id' del asset", inicio)
        val cached = cacheStore?.cachedAssetsFlow?.value?.firstOrNull { it.id == assetId }
        val curated = CuratedMarketplaceCatalog.findById(assetId)
        val known = cached ?: curated ?: discoveredAssets[assetId] ?: inferAssetFromId(assetId)
        val resolved = if (known.source == AssetSource.POLY_HAVEN && known.downloadFiles.isEmpty() && storeClient != null) {
            storeClient.resolvePolyHavenFiles(known).getOrNull()?.let { files ->
                known.copy(downloadFiles = files)
            } ?: known
        } else {
            known
        }
        discoveredAssets[resolved.id] = resolved
        return okResp(resolved.toJson(), inicio)
    }

    private fun handleResolve(args: JSONObject, inicio: Long): GodotBridgeClient.Respuesta {
        val assetId = args.optString("id", "").trim()
        if (assetId.isEmpty()) return failResp("Falta 'id' del asset para asset_resolve", inicio)
        val cache = cacheStore ?: return failResp("AssetCacheStore no disponible", inicio)

        val existing = cache.cachedAssetsFlow.value.firstOrNull { it.id == assetId }
        val targetAsset = existing ?: CuratedMarketplaceCatalog.findById(assetId) ?: discoveredAssets[assetId] ?: inferAssetFromId(assetId)

        if (!AssetLicensePolicy.isAllowed(targetAsset.license)) {
            return failResp("Licencia rechazada por política §10.2: ${targetAsset.license}", inicio)
        }

        val resolvedAsset = if (existing != null && existing.isCached && existing.godotEntryPath.isNotBlank()) {
            existing
        } else if (targetAsset.source == AssetSource.VERTIL_CURATED) {
            val destDir = cache.assetDirectoryFor(targetAsset)
            val saved = CuratedMarketplaceCatalog.materializeCuratedAsset(targetAsset, destDir, cache.previewDirectory())
            runBlocking {
                cache.saveCachedAsset(saved, activeProjectIdProvider())
            }
            saved
        } else {
            val client = storeClient ?: return failResp("AssetStoreClient no disponible", inicio)
            val files = if (targetAsset.downloadFiles.isNotEmpty()) {
                targetAsset.downloadFiles
            } else if (targetAsset.source == AssetSource.POLY_HAVEN) {
                client.resolvePolyHavenFiles(targetAsset).getOrElse { err ->
                    return failResp(err.message ?: "No se pudieron obtener archivos de Poly Haven", inicio)
                }
            } else {
                val found = client.searchAmbientCg(query = targetAsset.slug, kind = targetAsset.kind, limit = 1)
                    .getOrNull()?.firstOrNull()
                found?.downloadFiles.orEmpty()
            }

            val destDir = cache.assetDirectoryFor(targetAsset)
            val bundle = client.downloadAssetFiles(targetAsset, destDir, files).getOrElse { err ->
                return failResp(err.message ?: "Error descargando asset CC0", inicio)
            }
            val saved = targetAsset.copy(
                downloadFiles = files,
                godotEntryPath = bundle.primaryGodotPath,
                godotPbrMaps = bundle.pbrMaps,
                isCached = true,
                cachedSizeBytes = bundle.totalBytes,
            )
            runBlocking {
                cache.saveCachedAsset(saved, activeProjectIdProvider())
            }
            saved
        }

        val licArgs = JSONObject()
            .put("id", resolvedAsset.id)
            .put("title", resolvedAsset.title)
            .put("source", resolvedAsset.source.id)
            .put("author", resolvedAsset.author)
            .put("license", resolvedAsset.license)
            .put("url", resolvedAsset.sourceUrl)
            .put("godot_path", resolvedAsset.godotEntryPath)
        delegate.llamar("asset_register_license", licArgs)
        onAssetResolved?.invoke(resolvedAsset)

        val ev = JSONObject()
            .put("id", resolvedAsset.id)
            .put("title", resolvedAsset.title)
            .put("kind", resolvedAsset.kind.id)
            .put("category", resolvedAsset.resourceCategory.id)
            .put("subtype", resolvedAsset.resourceSubtype.id)
            .put("license", resolvedAsset.license)
            .put("author", resolvedAsset.author)
            .put("godot_entry_path", resolvedAsset.godotEntryPath)
            .put("godot_pbr_maps", JSONObject(resolvedAsset.godotPbrMaps))
            .put("cached", true)
        return okResp(ev, inicio)
    }

    private fun handleRegisterLicense(
        args: JSONObject,
        inicio: Long,
        timeoutMs: Long,
    ): GodotBridgeClient.Respuesta {
        val license = args.optString("license", "")
        if (!AssetLicensePolicy.isAllowed(license)) {
            return failResp("Licencia rechazada por política §10.2 (solo CC0/CC-BY): $license", inicio)
        }
        return delegate.llamar("asset_register_license", args, timeoutMs)
    }

    private fun handleCacheList(
        args: JSONObject,
        inicio: Long,
        timeoutMs: Long,
    ): GodotBridgeClient.Respuesta {
        val localAssets = cacheStore?.cachedAssetsFlow?.value.orEmpty()
        val manifest = cacheStore?.manifestFlow?.value.orEmpty()
        val godotResp = delegate.llamar("store_cache_list", args, timeoutMs)
        val ev = JSONObject()
            .put("local_cached_count", localAssets.size)
            .put("manifest_count", manifest.size)
            .put(
                "assets",
                JSONArray().apply {
                    localAssets.forEach { a ->
                        put(
                            JSONObject()
                                .put("id", a.id)
                                .put("title", a.title)
                                .put("kind", a.kind.id)
                                .put("category", a.resourceCategory.id)
                                .put("subtype", a.resourceSubtype.id)
                                .put("license", a.license)
                                .put("author", a.author)
                                .put("godot_entry_path", a.godotEntryPath)
                                .put("godot_pbr_maps", JSONObject(a.godotPbrMaps)),
                        )
                    }
                },
            )
            .put(
                "manifest",
                JSONArray().apply {
                    manifest.forEach { put(it.toJson()) }
                },
            )
            .put("godot_cache", godotResp.evidencia ?: JSONObject.NULL)
        return okResp(ev, inicio)
    }

    private fun inferAssetFromId(rawId: String): CatalogAsset {
        CuratedMarketplaceCatalog.findById(rawId)?.let { return it }
        val parts = rawId.split(":", limit = 2)
        val source = if (parts.size == 2) AssetSource.fromId(parts[0]) else AssetSource.POLY_HAVEN
        val slug = if (parts.size == 2) parts[1] else rawId
        return CatalogAsset(
            id = "${source.id}:$slug",
            slug = slug,
            source = source,
            kind = AssetKind.MODEL_3D,
            title = slug,
            author = source.label,
            license = "CC0",
            sourceUrl = if (source == AssetSource.POLY_HAVEN) "https://polyhaven.com/a/$slug" else "https://ambientcg.com/view?id=$slug",
        )
    }

    private fun okResp(evidencia: JSONObject, inicioNs: Long): GodotBridgeClient.Respuesta {
        val ms = (System.nanoTime() - inicioNs) / 1_000_000.0
        return GodotBridgeClient.Respuesta(
            ok = true,
            error = null,
            evidencia = evidencia,
            hashEstado = null,
            latenciaMs = ms,
            json = JSONObject().put("ok", true).put("evidencia", evidencia).toString(),
        )
    }

    private fun failResp(error: String, inicioNs: Long): GodotBridgeClient.Respuesta {
        val ms = (System.nanoTime() - inicioNs) / 1_000_000.0
        return GodotBridgeClient.Respuesta(
            ok = false,
            error = error,
            evidencia = null,
            hashEstado = null,
            latenciaMs = ms,
            json = JSONObject().put("ok", false).put("error", error).toString(),
        )
    }
}
