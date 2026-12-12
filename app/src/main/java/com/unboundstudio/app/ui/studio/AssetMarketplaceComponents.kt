package com.unboundstudio.app.ui.studio

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AccessibilityNew
import androidx.compose.material.icons.filled.AddCircleOutline
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.DeleteOutline
import androidx.compose.material.icons.filled.Download
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.FavoriteBorder
import androidx.compose.material.icons.filled.GraphicEq
import androidx.compose.material.icons.filled.Landscape
import androidx.compose.material.icons.filled.Layers
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Public
import androidx.compose.material.icons.filled.Stop
import androidx.compose.material.icons.filled.Terrain
import androidx.compose.material.icons.filled.TextFields
import androidx.compose.material.icons.filled.VerifiedUser
import androidx.compose.material.icons.filled.ViewInAr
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
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.minimumInteractiveComponentSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.SubcomposeAsyncImage
import coil.request.ImageRequest
import com.unboundstudio.app.assets.AssetLicenseRecord
import com.unboundstudio.app.assets.CatalogAsset
import com.unboundstudio.app.assets.PreviewSourceType
import com.unboundstudio.app.assets.ResourceCategory
import com.unboundstudio.app.assets.ResourceManifestEntry
import com.unboundstudio.app.assets.ResourceSubtype
import com.unboundstudio.app.ui.theme.JetBrainsMonoFontFamily

@Composable
fun iconForCategory(asset: CatalogAsset): ImageVector = when (asset.resourceCategory) {
    ResourceCategory.GEOMETRY_MODEL -> Icons.Filled.ViewInAr
    ResourceCategory.MATERIAL_TEXTURE -> Icons.Filled.Layers
    ResourceCategory.SHADER -> Icons.Filled.AutoAwesome
    ResourceCategory.TERRAIN -> Icons.Filled.Terrain
    ResourceCategory.ANIMATION -> Icons.Filled.AccessibilityNew
    ResourceCategory.ENVIRONMENT -> Icons.Filled.Public
    ResourceCategory.AUDIO_OTHER -> when (asset.resourceSubtype) {
        ResourceSubtype.AUDIO_STREAM -> Icons.Filled.GraphicEq
        ResourceSubtype.FONT_DYNAMIC -> Icons.Filled.TextFields
        else -> Icons.Filled.Landscape
    }
}

fun primaryActionLabelForAsset(asset: CatalogAsset, hasTargetNode: Boolean): String =
    when (asset.resourceCategory) {
        ResourceCategory.GEOMETRY_MODEL -> "Importar 3D"
        ResourceCategory.MATERIAL_TEXTURE -> if (hasTargetNode) "Aplicar PBR" else "Probar PBR"
        ResourceCategory.SHADER -> when (asset.resourceSubtype) {
            ResourceSubtype.SHADER_ENVIRONMENT -> "Aplicar Cielo"
            ResourceSubtype.SHADER_PARTICLES -> "Ver Parámetros"
            else -> if (hasTargetNode) "Aplicar Shader" else "Probar Shader"
        }
        ResourceCategory.TERRAIN -> "Cargar Terreno"
        ResourceCategory.ANIMATION -> "Cargar Rig"
        ResourceCategory.ENVIRONMENT -> "Aplicar HDRI"
        ResourceCategory.AUDIO_OTHER -> when (asset.resourceSubtype) {
            ResourceSubtype.AUDIO_STREAM -> "Cargar Audio"
            ResourceSubtype.FONT_DYNAMIC -> "Cargar Fuente"
            else -> "Inspeccionar"
        }
    }

@Composable
fun AssetVisualThumbnail(
    asset: CatalogAsset,
    modifier: Modifier = Modifier,
    showProvenanceBadge: Boolean = true,
) {
    val context = LocalContext.current
    val previewModel = asset.effectivePreviewModel()
    val categoryColor = when (asset.resourceCategory) {
        ResourceCategory.SHADER -> MaterialTheme.colorScheme.primary
        ResourceCategory.TERRAIN -> MaterialTheme.colorScheme.tertiary
        ResourceCategory.ENVIRONMENT -> MaterialTheme.colorScheme.secondary
        ResourceCategory.ANIMATION -> Color(0xFF7DD3FC)
        ResourceCategory.AUDIO_OTHER -> Color(0xFFF472B6)
        else -> MaterialTheme.colorScheme.primary
    }

    Box(
        modifier = modifier
            .clip(RoundedCornerShape(topStart = 12.dp, topEnd = 12.dp))
            .background(
                Brush.linearGradient(
                    colors = listOf(
                        MaterialTheme.colorScheme.surfaceVariant,
                        MaterialTheme.colorScheme.background,
                    ),
                ),
            ),
    ) {
        if (previewModel != null) {
            SubcomposeAsyncImage(
                model = ImageRequest.Builder(context)
                    .data(previewModel)
                    .crossfade(true)
                    .build(),
                contentDescription = "Vista previa de ${asset.title}",
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize(),
                loading = {
                    ThumbnailFallbackArt(asset = asset, accent = categoryColor)
                },
                error = {
                    ThumbnailFallbackArt(asset = asset, accent = categoryColor)
                },
            )
        } else {
            ThumbnailFallbackArt(asset = asset, accent = categoryColor)
        }

        // Bottom atmospheric scrim for crisp badge legibility
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(48.dp)
                .align(Alignment.BottomCenter)
                .background(
                    Brush.verticalGradient(
                        colors = listOf(Color.Transparent, Color.Black.copy(alpha = 0.78f)),
                    ),
                ),
        )

        Row(
            modifier = Modifier
                .fillMaxWidth()
                .align(Alignment.BottomStart)
                .padding(horizontal = 8.dp, vertical = 6.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            OverlayPill(
                text = asset.resourceSubtype.label,
                background = Color.Black.copy(alpha = 0.65f),
                textColor = MaterialTheme.colorScheme.onSurface,
            )
            if (showProvenanceBadge) {
                val badgeColor = when (asset.previewSource) {
                    PreviewSourceType.PROVIDER_THUMBNAIL,
                    PreviewSourceType.EXTRACTED_TEXTURE,
                    PreviewSourceType.HDRI_TONEMAPPED,
                    PreviewSourceType.SHADER_SPHERE_RENDER,
                    PreviewSourceType.TERRAIN_HEIGHTMAP_RENDER,
                    PreviewSourceType.ENGINE_CAPTURE,
                    PreviewSourceType.AUDIO_WAVEFORM,
                    PreviewSourceType.FONT_SPECIMEN,
                    -> MaterialTheme.colorScheme.tertiary.copy(alpha = 0.24f)
                    PreviewSourceType.ILLUSTRATIVE_BADGED -> Color(0xFF3F2B0D).copy(alpha = 0.85f)
                }
                val badgeText = when (asset.previewSource) {
                    PreviewSourceType.ILLUSTRATIVE_BADGED -> MaterialTheme.colorScheme.secondary
                    else -> MaterialTheme.colorScheme.tertiary
                }
                OverlayPill(
                    text = asset.previewSource.badgeLabel,
                    background = badgeColor,
                    textColor = badgeText,
                )
            }
        }
    }
}

@Composable
private fun ThumbnailFallbackArt(asset: CatalogAsset, accent: Color) {
    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(
                Brush.radialGradient(
                    colors = listOf(
                        accent.copy(alpha = 0.28f),
                        MaterialTheme.colorScheme.surface,
                        MaterialTheme.colorScheme.background,
                    ),
                ),
            ),
        contentAlignment = Alignment.Center,
    ) {
        Icon(
            imageVector = iconForCategory(asset),
            contentDescription = asset.resourceCategory.label,
            tint = accent.copy(alpha = 0.85f),
            modifier = Modifier.size(40.dp),
        )
    }
}

@Composable
private fun OverlayPill(
    text: String,
    background: Color,
    textColor: Color,
) {
    Surface(
        shape = RoundedCornerShape(6.dp),
        color = background,
        border = BorderStroke(0.5.dp, textColor.copy(alpha = 0.35f)),
    ) {
        Text(
            text = text,
            fontSize = 9.5.sp,
            fontWeight = FontWeight.Medium,
            color = textColor,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.padding(horizontal = 6.dp, vertical = 2.dp),
        )
    }
}

@Composable
fun MarketplaceAssetCard(
    asset: CatalogAsset,
    manifestEntry: ResourceManifestEntry?,
    isDownloading: Boolean,
    isAttachedToProject: Boolean,
    hasTargetNode: Boolean,
    motorConectado: Boolean,
    onOpenDetail: () -> Unit,
    onDownload: () -> Unit,
    onAttachProject: () -> Unit,
    onPrimaryUse: () -> Unit,
    onToggleFavorite: () -> Unit,
    onRemoveCached: (() -> Unit)?,
) {
    Card(
        onClick = onOpenDetail,
        colors = CardDefaults.cardColors(
            containerColor = MaterialTheme.colorScheme.surface,
            contentColor = MaterialTheme.colorScheme.onSurface,
        ),
        border = BorderStroke(
            1.dp,
            if (isAttachedToProject) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outline,
        ),
        modifier = Modifier
            .fillMaxWidth()
            .testTag("asset_card_${asset.id}"),
    ) {
        Column(modifier = Modifier.fillMaxWidth()) {
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(124.dp),
            ) {
                AssetVisualThumbnail(
                    asset = asset,
                    modifier = Modifier.fillMaxSize(),
                )
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 6.dp, vertical = 4.dp),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.Top,
                ) {
                    Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                        OverlayPill(
                            text = asset.license,
                            background = Color.Black.copy(alpha = 0.65f),
                            textColor = MaterialTheme.colorScheme.primary,
                        )
                        if (isAttachedToProject) {
                            OverlayPill(
                                text = "Proyecto",
                                background = MaterialTheme.colorScheme.primaryContainer.copy(alpha = 0.9f),
                                textColor = MaterialTheme.colorScheme.primary,
                            )
                        }
                    }
                    if (asset.isCached) {
                        Surface(
                            shape = RoundedCornerShape(10.dp),
                            color = Color.Black.copy(alpha = 0.55f),
                        ) {
                            IconButton(
                                onClick = onToggleFavorite,
                                modifier = Modifier
                                    .minimumInteractiveComponentSize()
                                    .testTag("asset_fav_${asset.id}"),
                            ) {
                                Icon(
                                    imageVector = if (asset.isFavorite) Icons.Filled.Favorite else Icons.Filled.FavoriteBorder,
                                    contentDescription = "Favorito",
                                    tint = if (asset.isFavorite) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurface,
                                    modifier = Modifier.size(18.dp),
                                )
                            }
                        }
                    }
                }
            }

            Column(
                modifier = Modifier.padding(horizontal = 10.dp, vertical = 8.dp),
                verticalArrangement = Arrangement.spacedBy(5.dp),
            ) {
                Text(
                    text = asset.title,
                    style = MaterialTheme.typography.titleMedium,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Text(
                    text = "${asset.source.label} · ${asset.resolution.uppercase()}",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                val dimSummary = manifestEntry?.dimensions?.summary()?.takeIf { it != "N/D" }
                if (dimSummary != null || asset.hasLods) {
                    Text(
                        text = listOfNotNull(
                            dimSummary,
                            if (asset.hasLods) "LODs" else null,
                        ).joinToString(" · "),
                        fontFamily = JetBrainsMonoFontFamily,
                        fontSize = 10.sp,
                        color = MaterialTheme.colorScheme.secondary,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }

                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    if (!asset.isCached) {
                        OutlinedButton(
                            onClick = onDownload,
                            enabled = !isDownloading,
                            contentPadding = PaddingValues(horizontal = 6.dp, vertical = 2.dp),
                            modifier = Modifier
                                .minimumInteractiveComponentSize()
                                .testTag("asset_download_${asset.id}"),
                        ) {
                            if (isDownloading) {
                                CircularProgressIndicator(modifier = Modifier.size(14.dp), strokeWidth = 2.dp)
                            } else {
                                Icon(
                                    imageVector = Icons.Filled.Download,
                                    contentDescription = "Descargar ${asset.title}",
                                    modifier = Modifier.size(15.dp),
                                )
                            }
                        }
                    } else if (onRemoveCached != null) {
                        IconButton(
                            onClick = onRemoveCached,
                            modifier = Modifier
                                .minimumInteractiveComponentSize()
                                .testTag("asset_delete_${asset.id}"),
                        ) {
                            Icon(
                                imageVector = Icons.Filled.DeleteOutline,
                                contentDescription = "Borrar caché",
                                tint = MaterialTheme.colorScheme.error,
                                modifier = Modifier.size(16.dp),
                            )
                        }
                    }

                    FilledTonalButton(
                        onClick = onAttachProject,
                        enabled = !isDownloading,
                        contentPadding = PaddingValues(horizontal = 6.dp, vertical = 2.dp),
                        modifier = Modifier
                            .minimumInteractiveComponentSize()
                            .testTag("asset_attach_${asset.id}"),
                    ) {
                        Icon(
                            imageVector = if (isAttachedToProject) Icons.Filled.CheckCircle else Icons.Filled.AddCircleOutline,
                            contentDescription = if (isAttachedToProject) "En proyecto" else "Al proyecto",
                            modifier = Modifier.size(15.dp),
                        )
                    }

                    Button(
                        onClick = onPrimaryUse,
                        enabled = !isDownloading && motorConectado,
                        contentPadding = PaddingValues(horizontal = 8.dp, vertical = 4.dp),
                        modifier = Modifier
                            .weight(1f)
                            .minimumInteractiveComponentSize()
                            .testTag("asset_import_${asset.id}"),
                    ) {
                        Text(
                            text = primaryActionLabelForAsset(asset, hasTargetNode),
                            style = MaterialTheme.typography.labelMedium,
                            fontSize = 10.5.sp,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }
            }
        }
    }
}

@Composable
fun LicenseManifestCard(
    licenses: List<AssetLicenseRecord>,
    manifestEntries: List<ResourceManifestEntry>,
) {
    val manifestById = remember(manifestEntries) { manifestEntries.associateBy { it.id } }
    Card(
        colors = CardDefaults.cardColors(
            containerColor = MaterialTheme.colorScheme.surface,
            contentColor = MaterialTheme.colorScheme.onSurface,
        ),
        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outline),
        modifier = Modifier
            .fillMaxWidth()
            .testTag("asset_license_manifest_card"),
    ) {
        Column(
            modifier = Modifier.padding(10.dp),
            verticalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Icon(
                    imageVector = Icons.Filled.VerifiedUser,
                    contentDescription = "Manifiesto de recursos y licencias",
                    tint = MaterialTheme.colorScheme.tertiary,
                    modifier = Modifier.size(16.dp),
                )
                Text(
                    text = "Manifiesto de Recursos y Licencias (${licenses.size})",
                    style = MaterialTheme.typography.titleMedium,
                )
            }
            licenses.forEach { rec ->
                val man = manifestById[rec.id]
                Surface(
                    shape = MaterialTheme.shapes.small,
                    color = MaterialTheme.colorScheme.surfaceVariant,
                    contentColor = MaterialTheme.colorScheme.onSurface,
                    border = BorderStroke(1.dp, MaterialTheme.colorScheme.outline),
                ) {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(8.dp),
                        verticalArrangement = Arrangement.spacedBy(2.dp),
                    ) {
                        Text(
                            text = "${rec.title} · ${rec.license}" + (man?.let { " · ${it.category.label}" }.orEmpty()),
                            style = MaterialTheme.typography.labelMedium,
                            color = MaterialTheme.colorScheme.onSurface,
                        )
                        Text(
                            text = "${rec.source} · Autor: ${rec.author}" +
                                (man?.dimensions?.summary()?.takeIf { it != "N/D" }?.let { " · $it" }.orEmpty()),
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        if (man != null) {
                            Text(
                                text = "Estado: ${man.importStatus.label} · Export: ${man.exportCompatibility.supportedFormats.joinToString(", ").uppercase()}",
                                fontSize = 10.sp,
                                color = MaterialTheme.colorScheme.tertiary,
                            )
                        }
                        if (rec.godotPath.isNotBlank()) {
                            Text(
                                text = rec.godotPath,
                                fontFamily = JetBrainsMonoFontFamily,
                                fontSize = 10.sp,
                                color = MaterialTheme.colorScheme.primary,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
fun AssetDetailModal(
    asset: CatalogAsset,
    manifestEntry: ResourceManifestEntry?,
    availableTargetNodes: List<SceneNodeItem>,
    selectedTargetNode: String?,
    isDownloading: Boolean,
    isAttached: Boolean,
    isAudioPlaying: Boolean,
    exportStatus: String?,
    motorConectado: Boolean,
    onSelectTargetNode: (String?) -> Unit,
    onDismiss: () -> Unit,
    onDownload: () -> Unit,
    onAttach: () -> Unit,
    onToggleFavorite: () -> Unit,
    onPrimaryUse: () -> Unit,
    onPreviewOnStageSphere: () -> Unit,
    onToggleAudioPreview: () -> Unit,
    onExportFormat: (String) -> Unit,
) {
    val sizeBytes = if (asset.cachedSizeBytes > 0L) {
        asset.cachedSizeBytes
    } else {
        asset.downloadFiles.sumOf { it.sizeBytes }
    }
    val sizeLabel = when {
        sizeBytes >= 1_048_576L -> "%.1f MB".format(sizeBytes / 1_048_576.0)
        sizeBytes >= 1024L -> "${sizeBytes / 1024L} KB"
        sizeBytes > 0L -> "$sizeBytes B"
        else -> "Estándar móvil (${asset.resolution})"
    }
    val trisLabel = asset.triangleEstimate?.let { "$it triángulos" } ?: "Presupuesto móvil ≤ 25k"
    val supportsMaterialTarget = asset.resourceCategory in setOf(ResourceCategory.MATERIAL_TEXTURE, ResourceCategory.SHADER) &&
        asset.resourceSubtype != ResourceSubtype.SHADER_ENVIRONMENT &&
        asset.resourceSubtype != ResourceSubtype.SHADER_PARTICLES

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color.Black.copy(alpha = 0.72f))
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = null,
                onClick = onDismiss,
            )
            .padding(14.dp),
        contentAlignment = Alignment.Center,
    ) {
        Surface(
            shape = MaterialTheme.shapes.large,
            color = MaterialTheme.colorScheme.surface,
            border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
            tonalElevation = 8.dp,
            modifier = Modifier
                .fillMaxWidth()
                .widthIn(max = 500.dp)
                .clickable(
                    interactionSource = remember { MutableInteractionSource() },
                    indication = null,
                    onClick = {},
                )
                .testTag("asset_detail_dialog"),
        ) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .verticalScroll(rememberScrollState()),
            ) {
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(176.dp),
                ) {
                    AssetVisualThumbnail(
                        asset = asset,
                        modifier = Modifier.fillMaxSize(),
                    )
                    if (asset.isCached) {
                        IconButton(
                            onClick = onToggleFavorite,
                            modifier = Modifier
                                .align(Alignment.TopEnd)
                                .padding(6.dp)
                                .minimumInteractiveComponentSize()
                                .testTag("asset_detail_favorite_button"),
                        ) {
                            Icon(
                                imageVector = if (asset.isFavorite) Icons.Filled.Favorite else Icons.Filled.FavoriteBorder,
                                contentDescription = "Alternar favorito",
                                tint = if (asset.isFavorite) MaterialTheme.colorScheme.primary else Color.White,
                            )
                        }
                    }
                }

                Column(
                    modifier = Modifier.padding(14.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Text(
                        text = asset.title,
                        style = MaterialTheme.typography.titleLarge,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                    )
                    Text(
                        text = "${asset.resourceCategory.label} · ${asset.resourceSubtype.label} · ${asset.source.label}",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.primary,
                    )
                    Text(
                        text = "Licencia: ${asset.license} · Autor: ${asset.author} · Tamaño: $sizeLabel",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.tertiary,
                    )
                    if (asset.resourceCategory == ResourceCategory.GEOMETRY_MODEL || asset.resourceCategory == ResourceCategory.ANIMATION) {
                        Text(
                            text = "Geometría: $trisLabel" + (manifestEntry?.dimensions?.summary()?.takeIf { it != "N/D" }?.let { " · $it" }.orEmpty()),
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                    if (asset.summary.isNotBlank()) {
                        Text(
                            text = asset.summary,
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurface,
                        )
                    }
                    Text(
                        text = manifestEntry?.compatibilityNote?.ifBlank { asset.compatibilityNote } ?: asset.compatibilityNote,
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    if (asset.godotPbrMaps.isNotEmpty()) {
                        Text(
                            text = "Mapas PBR: ${asset.godotPbrMaps.keys.joinToString(", ")}",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.secondary,
                        )
                    }
                    if (asset.shaderUniforms.isNotEmpty()) {
                        Text(
                            text = "Parámetros shader: ${asset.shaderUniforms.entries.joinToString { "${it.key}=${it.value}" }}",
                            fontFamily = JetBrainsMonoFontFamily,
                            fontSize = 10.5.sp,
                            color = MaterialTheme.colorScheme.secondary,
                        )
                    }
                    if (asset.godotEntryPath.isNotBlank()) {
                        Text(
                            text = "Ruta Godot: ${asset.godotEntryPath}",
                            fontFamily = JetBrainsMonoFontFamily,
                            fontSize = 10.5.sp,
                            color = MaterialTheme.colorScheme.primary,
                        )
                    }

                    if (asset.resourceSubtype == ResourceSubtype.AUDIO_STREAM) {
                        FilledTonalButton(
                            onClick = onToggleAudioPreview,
                            modifier = Modifier
                                .fillMaxWidth()
                                .minimumInteractiveComponentSize()
                                .testTag("asset_detail_audio_preview_button"),
                        ) {
                            Icon(
                                imageVector = if (isAudioPlaying) Icons.Filled.Stop else Icons.Filled.PlayArrow,
                                contentDescription = null,
                                modifier = Modifier.size(16.dp).padding(end = 4.dp),
                            )
                            Text(if (isAudioPlaying) "Detener vista previa de audio" else "Escuchar muestra de audio")
                        }
                    }

                    if (supportsMaterialTarget) {
                        Text(
                            text = "Destino en escena:",
                            style = MaterialTheme.typography.labelMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .horizontalScroll(rememberScrollState())
                                .testTag("asset_target_node_selector"),
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                        ) {
                            FilterChip(
                                selected = selectedTargetNode == null,
                                onClick = { onSelectTargetNode(null) },
                                label = { Text("Esfera de prueba", style = MaterialTheme.typography.labelMedium) },
                            )
                            availableTargetNodes.forEach { node ->
                                FilterChip(
                                    selected = selectedTargetNode == node.ruta,
                                    onClick = { onSelectTargetNode(node.ruta) },
                                    label = { Text(node.nombre, style = MaterialTheme.typography.labelMedium) },
                                )
                            }
                        }
                    }

                    val exportFormats = manifestEntry?.exportCompatibility?.supportedFormats
                        ?: listOf("glb", "tscn", "obj")
                    if (asset.resourceCategory in setOf(
                            ResourceCategory.GEOMETRY_MODEL,
                            ResourceCategory.TERRAIN,
                            ResourceCategory.ANIMATION,
                            ResourceCategory.MATERIAL_TEXTURE,
                            ResourceCategory.SHADER,
                        )
                    ) {
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .horizontalScroll(rememberScrollState()),
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Text("Exportar:", style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            exportFormats.distinct().forEach { fmt ->
                                OutlinedButton(
                                    onClick = { onExportFormat(fmt) },
                                    enabled = motorConectado,
                                    contentPadding = PaddingValues(horizontal = 10.dp, vertical = 2.dp),
                                    modifier = Modifier
                                        .minimumInteractiveComponentSize()
                                        .testTag("asset_detail_export_${fmt}_button"),
                                ) {
                                    Text(fmt.uppercase(), style = MaterialTheme.typography.labelMedium)
                                }
                            }
                        }
                    }
                    exportStatus?.let { msg ->
                        Text(
                            text = msg,
                            fontFamily = JetBrainsMonoFontFamily,
                            fontSize = 10.5.sp,
                            color = MaterialTheme.colorScheme.tertiary,
                        )
                    }

                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .horizontalScroll(rememberScrollState()),
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        TextButton(
                            onClick = onDismiss,
                            modifier = Modifier
                                .minimumInteractiveComponentSize()
                                .testTag("asset_detail_close_button"),
                        ) {
                            Text("Cerrar")
                        }
                        if (!asset.isCached) {
                            OutlinedButton(
                                onClick = onDownload,
                                enabled = !isDownloading,
                                modifier = Modifier
                                    .minimumInteractiveComponentSize()
                                    .testTag("asset_detail_download_button"),
                            ) {
                                Text("Descargar")
                            }
                        }
                        FilledTonalButton(
                            onClick = onAttach,
                            enabled = !isDownloading,
                            modifier = Modifier
                                .minimumInteractiveComponentSize()
                                .testTag("asset_detail_attach_button"),
                        ) {
                            Text(if (isAttached) "Vinculado" else "Al proyecto")
                        }
                        if (supportsMaterialTarget && selectedTargetNode != null) {
                            OutlinedButton(
                                onClick = onPreviewOnStageSphere,
                                enabled = !isDownloading && motorConectado,
                                modifier = Modifier
                                    .minimumInteractiveComponentSize()
                                    .testTag("asset_detail_stage_preview_button"),
                            ) {
                                Text("Esfera 3D")
                            }
                        }
                        Button(
                            onClick = onPrimaryUse,
                            enabled = !isDownloading && motorConectado,
                            modifier = Modifier
                                .minimumInteractiveComponentSize()
                                .testTag("asset_detail_import_button"),
                        ) {
                            Text(primaryActionLabelForAsset(asset, selectedTargetNode != null))
                        }
                    }
                }
            }
        }
    }
}
