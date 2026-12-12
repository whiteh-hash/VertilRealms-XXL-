package com.unboundstudio.app.ui.studio

import android.content.Context
import android.net.Uri
import android.provider.OpenableColumns
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.FileOpen
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.minimumInteractiveComponentSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.unboundstudio.app.assets.AssetKind
import com.unboundstudio.app.assets.AssetSource

@Composable
fun AssetStoreTab(state: StudioUiState, vm: StudioViewModel) {
    val context = LocalContext.current
    val openDocLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.OpenDocument(),
    ) { uri: Uri? ->
        if (uri != null) {
            val resolved = readPickedDocument(context, uri)
            if (resolved != null) {
                vm.importarArchivoLocal(resolved.first, resolved.second)
            }
        }
    }

    LaunchedEffect(state.assetSource) {
        if (state.assetSource != AssetSource.COLLECTION &&
            state.assetResults.none { it.source == state.assetSource } &&
            !state.assetSearching &&
            state.assetStoreError == null
        ) {
            vm.buscarAssets()
        }
    }

    val manifestById = remember(state.assetManifest) {
        state.assetManifest.associateBy { it.id }
    }
    val targetableNodes = remember(state.sceneNodes) {
        state.sceneNodes.filter {
            it.clase.contains("Mesh", ignoreCase = true) ||
                it.clase.contains("CSG", ignoreCase = true) ||
                it.clase.contains("Label", ignoreCase = true)
        }
    }
    val hasTargetNode = state.selectedTargetNodeForAsset != null || state.selectedNode?.is3D == true

    val displayedItems = if (state.assetSource == AssetSource.COLLECTION) {
        state.cachedAssets.filter { item ->
            (state.assetKind == AssetKind.ALL || item.kind == state.assetKind) &&
                (state.assetQuery.isBlank() ||
                    item.title.contains(state.assetQuery, ignoreCase = true) ||
                    item.author.contains(state.assetQuery, ignoreCase = true) ||
                    item.resourceCategory.label.contains(state.assetQuery, ignoreCase = true))
        }.sortedByDescending { it.isFavorite }
    } else {
        state.assetResults.filter { it.source == state.assetSource }
    }

    Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
        LazyVerticalGrid(
            columns = GridCells.Adaptive(minSize = 164.dp),
            modifier = Modifier
                .fillMaxSize()
                .widthIn(max = 760.dp)
                .testTag("asset_store_list"),
            contentPadding = PaddingValues(12.dp),
            horizontalArrangement = Arrangement.spacedBy(10.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            item(span = { GridItemSpan(maxLineSpan) }) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    Column(modifier = Modifier.weight(1f).padding(end = 8.dp)) {
                        Text(
                            text = "Marketplace Visual CC0",
                            style = MaterialTheme.typography.titleLarge,
                            color = MaterialTheme.colorScheme.onBackground,
                        )
                        Text(
                            text = state.activeProject?.let {
                                "Proyecto: ${it.sheet.nombre} · ${it.assetIds.size} recursos"
                            } ?: "Modelos, PBR, Shaders, Terrenos, Rigs, HDRI y Audio",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        FilledTonalButton(
                            onClick = { openDocLauncher.launch(arrayOf("*/*")) },
                            contentPadding = PaddingValues(horizontal = 10.dp, vertical = 6.dp),
                            modifier = Modifier
                                .minimumInteractiveComponentSize()
                                .testTag("asset_import_local_button"),
                        ) {
                            Icon(
                                imageVector = Icons.Filled.FileOpen,
                                contentDescription = "Importar archivo local",
                                modifier = Modifier.size(15.dp).padding(end = 4.dp),
                            )
                            Text("Archivo", style = MaterialTheme.typography.labelMedium)
                        }
                        Surface(
                            onClick = { vm.selectTab(StudioTab.ESTUDIO) },
                            shape = MaterialTheme.shapes.small,
                            color = MaterialTheme.colorScheme.primaryContainer,
                            border = BorderStroke(1.dp, MaterialTheme.colorScheme.primary.copy(alpha = 0.5f)),
                            modifier = Modifier.minimumInteractiveComponentSize(),
                        ) {
                            Row(
                                modifier = Modifier.padding(horizontal = 10.dp, vertical = 7.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(5.dp),
                            ) {
                                Icon(
                                    imageVector = Icons.Filled.AutoAwesome,
                                    contentDescription = "Volver al viewport 3D",
                                    tint = MaterialTheme.colorScheme.primary,
                                    modifier = Modifier.size(15.dp),
                                )
                                Text(
                                    text = "Viewport 3D",
                                    style = MaterialTheme.typography.labelMedium,
                                    color = MaterialTheme.colorScheme.onPrimaryContainer,
                                )
                            }
                        }
                    }
                }
            }

            item(span = { GridItemSpan(maxLineSpan) }) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .horizontalScroll(rememberScrollState()),
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    AssetSource.entries.forEach { src ->
                        val label = if (src == AssetSource.COLLECTION) {
                            "${src.label} (${state.cachedAssets.size})"
                        } else {
                            src.label
                        }
                        FilterChip(
                            selected = state.assetSource == src,
                            onClick = { vm.setAssetSource(src) },
                            modifier = Modifier
                                .minimumInteractiveComponentSize()
                                .testTag("asset_source_${src.id}"),
                            label = { Text(label, style = MaterialTheme.typography.labelMedium) },
                        )
                    }
                }
            }

            item(span = { GridItemSpan(maxLineSpan) }) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    OutlinedTextField(
                        value = state.assetQuery,
                        onValueChange = { vm.updateAssetQuery(it) },
                        singleLine = true,
                        placeholder = {
                            Text(
                                "Buscar roca, agua shader, montaña, cielo, audio…",
                                style = MaterialTheme.typography.bodySmall,
                            )
                        },
                        textStyle = MaterialTheme.typography.bodyMedium,
                        modifier = Modifier
                            .weight(1f)
                            .testTag("asset_search_input"),
                    )
                    Button(
                        onClick = { vm.buscarAssets() },
                        enabled = !state.assetSearching && state.assetSource != AssetSource.COLLECTION,
                        contentPadding = PaddingValues(horizontal = 12.dp, vertical = 10.dp),
                        modifier = Modifier
                            .minimumInteractiveComponentSize()
                            .testTag("asset_search_button"),
                    ) {
                        Icon(
                            imageVector = Icons.Filled.Search,
                            contentDescription = "Buscar assets CC0",
                            modifier = Modifier.size(16.dp),
                        )
                    }
                    if (state.assetSource != AssetSource.COLLECTION) {
                        IconButton(
                            onClick = { vm.buscarAssets(forceRefresh = true) },
                            enabled = !state.assetSearching,
                            modifier = Modifier
                                .minimumInteractiveComponentSize()
                                .testTag("asset_refresh_button"),
                        ) {
                            Icon(
                                imageVector = Icons.Filled.Refresh,
                                contentDescription = "Actualizar catálogo CC0",
                            )
                        }
                    }
                }
            }

            item(span = { GridItemSpan(maxLineSpan) }) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .horizontalScroll(rememberScrollState()),
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    AssetKind.entries.forEach { kind ->
                        FilterChip(
                            selected = state.assetKind == kind,
                            onClick = { vm.setAssetKind(kind) },
                            modifier = Modifier
                                .minimumInteractiveComponentSize()
                                .testTag("asset_kind_${kind.id}"),
                            label = { Text(kind.label, style = MaterialTheme.typography.labelMedium) },
                        )
                    }
                    if (state.assetSource == AssetSource.POLY_HAVEN) {
                        FilterChip(
                            selected = state.assetLodOnly,
                            onClick = { vm.toggleAssetLodOnly() },
                            modifier = Modifier
                                .minimumInteractiveComponentSize()
                                .testTag("asset_lod_filter"),
                            label = { Text("Solo LODs", style = MaterialTheme.typography.labelMedium) },
                        )
                    }
                }
            }

            state.assetStoreStatus?.let { status ->
                item(span = { GridItemSpan(maxLineSpan) }) {
                    Surface(
                        shape = MaterialTheme.shapes.small,
                        color = MaterialTheme.colorScheme.surfaceVariant,
                        contentColor = MaterialTheme.colorScheme.onSurface,
                        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outline),
                        modifier = Modifier.testTag("asset_store_status"),
                    ) {
                        Text(
                            text = status,
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurface,
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(horizontal = 10.dp, vertical = 7.dp),
                        )
                    }
                }
            }

            state.assetStoreError?.let { err ->
                item(span = { GridItemSpan(maxLineSpan) }) {
                    Card(
                        colors = CardDefaults.cardColors(
                            containerColor = MaterialTheme.colorScheme.surface,
                            contentColor = MaterialTheme.colorScheme.onSurface,
                        ),
                        border = BorderStroke(1.dp, MaterialTheme.colorScheme.error),
                        modifier = Modifier.testTag("asset_store_error"),
                    ) {
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(10.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.SpaceBetween,
                        ) {
                            Text(
                                text = err,
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.error,
                                modifier = Modifier.weight(1f).padding(end = 8.dp),
                            )
                            OutlinedButton(
                                onClick = { vm.buscarAssets() },
                                modifier = Modifier
                                    .minimumInteractiveComponentSize()
                                    .testTag("asset_retry_button"),
                            ) {
                                Text("Reintentar", style = MaterialTheme.typography.labelMedium)
                            }
                        }
                    }
                }
            }

            if (state.assetSearching) {
                item(span = { GridItemSpan(maxLineSpan) }) {
                    Card(
                        colors = CardDefaults.cardColors(
                            containerColor = MaterialTheme.colorScheme.surface,
                            contentColor = MaterialTheme.colorScheme.onSurface,
                        ),
                        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outline),
                        modifier = Modifier.testTag("asset_loading_card"),
                    ) {
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(14.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(12.dp),
                        ) {
                            CircularProgressIndicator(
                                modifier = Modifier.size(20.dp),
                                strokeWidth = 2.dp,
                                color = MaterialTheme.colorScheme.primary,
                            )
                            Text(
                                text = "Buscando en ${state.assetSource.label}…",
                                style = MaterialTheme.typography.bodyMedium,
                                color = MaterialTheme.colorScheme.onSurface,
                            )
                        }
                    }
                }
            } else if (displayedItems.isEmpty()) {
                item(span = { GridItemSpan(maxLineSpan) }) {
                    Card(
                        colors = CardDefaults.cardColors(
                            containerColor = MaterialTheme.colorScheme.surface,
                            contentColor = MaterialTheme.colorScheme.onSurface,
                        ),
                        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outline),
                        modifier = Modifier.testTag("asset_empty_card"),
                    ) {
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(14.dp),
                            verticalArrangement = Arrangement.spacedBy(6.dp),
                        ) {
                            Text(
                                text = if (state.assetSource == AssetSource.COLLECTION) {
                                    "Tu colección universal está vacía"
                                } else {
                                    "Sin resultados para mostrar"
                                },
                                style = MaterialTheme.typography.titleMedium,
                            )
                            Text(
                                text = if (state.assetSource == AssetSource.COLLECTION) {
                                    "Descarga desde Poly Haven, ambientCG, Shaders & Mundo o importa un archivo (.glb, .obj, .gdshader, .wav, .ttf) desde tu dispositivo."
                                } else {
                                    "Prueba otra palabra clave, cambia de fuente o explora 'Shaders & Mundo'."
                                },
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                    }
                }
            } else {
                items(displayedItems, key = { it.id }) { asset ->
                    MarketplaceAssetCard(
                        asset = asset,
                        manifestEntry = manifestById[asset.id],
                        isDownloading = state.assetDownloadingIds.contains(asset.id),
                        isAttachedToProject = state.activeProject?.assetIds?.contains(asset.id) == true,
                        hasTargetNode = hasTargetNode,
                        motorConectado = state.motorConectado,
                        onOpenDetail = { vm.abrirDetalleAsset(asset) },
                        onDownload = { vm.descargarAsset(asset) },
                        onAttachProject = { vm.adjuntarAssetAProyecto(asset) },
                        onPrimaryUse = { vm.importarAssetEnEscena(asset) },
                        onToggleFavorite = { vm.alternarFavoritoAsset(asset.id) },
                        onRemoveCached = if (asset.isCached) {
                            { vm.eliminarAssetCache(asset.id) }
                        } else {
                            null
                        },
                    )
                }
            }

            if (state.assetSource == AssetSource.COLLECTION && state.assetLicenses.isNotEmpty()) {
                item(span = { GridItemSpan(maxLineSpan) }) {
                    LicenseManifestCard(
                        licenses = state.assetLicenses,
                        manifestEntries = state.assetManifest,
                    )
                }
            }
        }

        BackHandler(enabled = state.selectedAssetForDetail != null) {
            vm.cerrarDetalleAsset()
        }

        state.selectedAssetForDetail?.let { detail ->
            val currentAsset = state.cachedAssets.firstOrNull { it.id == detail.id } ?: detail
            AssetDetailModal(
                asset = currentAsset,
                manifestEntry = manifestById[currentAsset.id],
                availableTargetNodes = targetableNodes,
                selectedTargetNode = state.selectedTargetNodeForAsset ?: state.selectedNode?.takeIf { it.is3D }?.ruta,
                isDownloading = state.assetDownloadingIds.contains(currentAsset.id),
                isAttached = state.activeProject?.assetIds?.contains(currentAsset.id) == true,
                isAudioPlaying = state.audioPreviewPlayingId == currentAsset.id,
                exportStatus = state.exportStatus,
                motorConectado = state.motorConectado,
                onSelectTargetNode = { vm.seleccionarNodoDestinoParaAsset(it) },
                onDismiss = { vm.cerrarDetalleAsset() },
                onDownload = { vm.descargarAsset(currentAsset) },
                onAttach = { vm.adjuntarAssetAProyecto(currentAsset) },
                onToggleFavorite = { vm.alternarFavoritoAsset(currentAsset.id) },
                onPrimaryUse = {
                    val target = state.selectedTargetNodeForAsset ?: state.selectedNode?.takeIf { it.is3D }?.ruta
                    vm.cerrarDetalleAsset()
                    vm.importarAssetEnEscena(currentAsset, targetNodePath = target)
                },
                onPreviewOnStageSphere = {
                    vm.cerrarDetalleAsset()
                    vm.importarAssetEnEscena(currentAsset, previewStageOnly = true)
                },
                onToggleAudioPreview = { vm.previsualizarAudioLocal(currentAsset) },
                onExportFormat = { fmt -> vm.exportarAsset(currentAsset, fmt) },
            )
        }
    }
}

private fun readPickedDocument(context: Context, uri: Uri): Pair<String, ByteArray>? {
    val name = runCatching {
        context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { cursor ->
                if (cursor.moveToFirst()) cursor.getString(0) else null
            }
    }.getOrNull() ?: uri.lastPathSegment?.substringAfterLast('/') ?: "recurso_importado.bin"

    val bytes = runCatching {
        context.contentResolver.openInputStream(uri)?.use { input ->
            input.readBytes()
        }
    }.getOrNull() ?: return null

    return name to bytes
}
