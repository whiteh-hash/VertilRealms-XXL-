package com.unboundstudio.app.ui.studio

import androidx.activity.compose.BackHandler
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
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.BookmarkAdd
import androidx.compose.material.icons.filled.ContentCopy
import androidx.compose.material.icons.filled.DeleteOutline
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.History
import androidx.compose.material.icons.filled.Landscape
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Restore
import androidx.compose.material.icons.filled.Stop
import androidx.compose.material.icons.filled.Tune
import androidx.compose.material.icons.filled.Widgets
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.minimumInteractiveComponentSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.unboundstudio.app.R
import com.unboundstudio.app.projects.StudioProject
import com.unboundstudio.app.ui.theme.VertilRealmsMark

@Composable
fun HomeTab(state: StudioUiState, vm: StudioViewModel) {
    var renamingProject by remember { mutableStateOf<StudioProject?>(null) }
    var renameText by remember { mutableStateOf("") }
    var deletingProject by remember { mutableStateOf<StudioProject?>(null) }
    var expandedHistoryProjectId by remember { mutableStateOf<String?>(null) }

    Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
        LazyColumn(
            modifier = Modifier
                .fillMaxSize()
                .widthIn(max = 640.dp),
            contentPadding = PaddingValues(12.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            item {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    VertilRealmsMark(
                        modifier = Modifier
                            .size(40.dp)
                            .testTag("home_brand_mark"),
                        contentDescription = stringResource(R.string.app_name),
                    )
                    Column(modifier = Modifier.weight(1f)) {
                        Text(
                            text = stringResource(R.string.app_name),
                            style = MaterialTheme.typography.titleLarge,
                            color = MaterialTheme.colorScheme.onBackground,
                        )
                        Text(
                            text = state.estadoMotor,
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                    Surface(
                        onClick = { vm.selectTab(StudioTab.ESTUDIO) },
                        shape = MaterialTheme.shapes.small,
                        color = MaterialTheme.colorScheme.primaryContainer,
                        border = BorderStroke(1.dp, MaterialTheme.colorScheme.primary.copy(alpha = 0.5f)),
                        modifier = Modifier
                            .minimumInteractiveComponentSize()
                            .testTag("open_live_studio_button"),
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

            item {
                val cfg = state.llmConfig
                Card(
                    colors = CardDefaults.cardColors(
                        containerColor = MaterialTheme.colorScheme.surface,
                        contentColor = MaterialTheme.colorScheme.onSurface,
                    ),
                    border = BorderStroke(1.dp, MaterialTheme.colorScheme.outline),
                ) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 12.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = if (cfg.isConfigured) {
                                    "Director IA · ${cfg.provider.displayName}"
                                } else {
                                    "Director IA BYOK"
                                },
                                style = MaterialTheme.typography.titleMedium,
                            )
                            Text(
                                text = if (cfg.isConfigured) {
                                    "${cfg.model} · máx ${cfg.normalizedMaxSteps()} pasos"
                                } else {
                                    "Conecta Gemini, OpenAI o Anthropic para crear videojuegos desde prompts."
                                },
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                maxLines = 2,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                        FilledTonalButton(
                            onClick = { vm.selectTab(StudioTab.AJUSTES) },
                            contentPadding = PaddingValues(horizontal = 12.dp, vertical = 6.dp),
                            modifier = Modifier
                                .minimumInteractiveComponentSize()
                                .testTag("home_configure_byok_button"),
                        ) {
                            Text(if (cfg.isConfigured) "Ajustar" else "Configurar", style = MaterialTheme.typography.labelMedium)
                        }
                    }
                }
            }

            item {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    Text(
                        text = "Mis proyectos (${state.projects.size})",
                        style = MaterialTheme.typography.labelMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    FilledTonalButton(
                        onClick = { vm.abrirDialogoFichaNuevoProyecto() },
                        contentPadding = PaddingValues(horizontal = 10.dp, vertical = 4.dp),
                        modifier = Modifier
                            .minimumInteractiveComponentSize()
                            .testTag("new_project_button"),
                    ) {
                        Icon(
                            imageVector = Icons.Filled.Add,
                            contentDescription = null,
                            modifier = Modifier.size(15.dp).padding(end = 3.dp),
                        )
                        Text("Nuevo proyecto", style = MaterialTheme.typography.labelMedium)
                    }
                }
            }

            if (state.projects.isEmpty()) {
                item {
                    Card(
                        colors = CardDefaults.cardColors(
                            containerColor = MaterialTheme.colorScheme.surface,
                            contentColor = MaterialTheme.colorScheme.onSurface,
                        ),
                        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outline),
                        modifier = Modifier.testTag("projects_empty_card"),
                    ) {
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(horizontal = 12.dp, vertical = 10.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.SpaceBetween,
                        ) {
                            Text(
                                text = "Crea un proyecto guiado con ficha y puntos de control.",
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                modifier = Modifier.weight(1f),
                            )
                        }
                    }
                }
            } else {
                items(state.projects, key = { it.id }) { proj ->
                    val isActive = state.activeProjectId == proj.id
                    val historyExpanded = expandedHistoryProjectId == proj.id
                    ProjectSummaryCard(
                        project = proj,
                        isActive = isActive,
                        historyExpanded = historyExpanded,
                        motorConectado = state.motorConectado,
                        onOpen = { vm.abrirProyecto(proj.id) },
                        onSaveCheckpoint = { vm.crearPuntoDeControl() },
                        onEditSheet = { vm.abrirDialogoEditarFicha(proj) },
                        onToggleHistory = {
                            expandedHistoryProjectId = if (historyExpanded) null else proj.id
                        },
                        onRestoreCheckpoint = { cpId -> vm.restaurarPuntoDeControl(proj.id, cpId) },
                        onDuplicate = { vm.duplicarProyecto(proj.id) },
                        onRename = {
                            renamingProject = proj
                            renameText = proj.sheet.nombre
                        },
                        onDelete = { deletingProject = proj },
                    )
                }
            }

            item {
                Text(
                    text = "Entornos base en vivo",
                    style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }

            item {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Card(
                        onClick = { vm.construirMundoStreamingFase3() },
                        enabled = state.motorConectado && !state.ocupado,
                        modifier = Modifier
                            .weight(1f)
                            .minimumInteractiveComponentSize()
                            .testTag("blueprint_fase3_world"),
                        colors = CardDefaults.cardColors(
                            containerColor = MaterialTheme.colorScheme.surface,
                            contentColor = MaterialTheme.colorScheme.onSurface,
                        ),
                        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outline),
                    ) {
                        Column(
                            modifier = Modifier.padding(10.dp),
                            verticalArrangement = Arrangement.spacedBy(4.dp),
                        ) {
                            Icon(
                                imageVector = Icons.Filled.Landscape,
                                contentDescription = "Mundo Streaming",
                                tint = MaterialTheme.colorScheme.primary,
                                modifier = Modifier.size(18.dp),
                            )
                            Text("Mundo Streaming", style = MaterialTheme.typography.titleMedium)
                            Text(
                                "Chunks, bioma y cielo",
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                    }

                    Card(
                        onClick = { vm.construirShowcasePresentacionFase2() },
                        enabled = state.motorConectado && !state.ocupado,
                        modifier = Modifier
                            .weight(1f)
                            .minimumInteractiveComponentSize()
                            .testTag("blueprint_fase2_visual"),
                        colors = CardDefaults.cardColors(
                            containerColor = MaterialTheme.colorScheme.surface,
                            contentColor = MaterialTheme.colorScheme.onSurface,
                        ),
                        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outline),
                    ) {
                        Column(
                            modifier = Modifier.padding(10.dp),
                            verticalArrangement = Arrangement.spacedBy(4.dp),
                        ) {
                            Icon(
                                imageVector = Icons.Filled.Widgets,
                                contentDescription = "Escena 3D + FX",
                                tint = MaterialTheme.colorScheme.secondary,
                                modifier = Modifier.size(18.dp),
                            )
                            Text("Escena 3D + FX", style = MaterialTheme.typography.titleMedium)
                            Text(
                                "Sombras y partículas",
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                    }
                }
            }

            item {
                Text(
                    text = "Escenas guardadas del runtime",
                    style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }

            item {
                SceneLaunchCard(
                    titulo = "Mundo Streaming + MultiMesh",
                    ruta = "res://generado/fase3_world_showcase.tscn",
                    activa = state.activeGameScene == "res://generado/fase3_world_showcase.tscn",
                    habilitado = state.motorConectado && !state.ocupado,
                    onRun = { vm.ejecutarEscenaGuardada("res://generado/fase3_world_showcase.tscn") },
                    onStop = { vm.detenerEscenaActiva() },
                )
            }

            item {
                SceneLaunchCard(
                    titulo = "Presentación PBR + Shader + Audio 3D",
                    ruta = "res://generado/fase2_showcase.tscn",
                    activa = state.activeGameScene == "res://generado/fase2_showcase.tscn",
                    habilitado = state.motorConectado && !state.ocupado,
                    onRun = { vm.ejecutarEscenaGuardada("res://generado/fase2_showcase.tscn") },
                    onStop = { vm.detenerEscenaActiva() },
                )
            }

            item {
                SceneLaunchCard(
                    titulo = "Endless Runner 3D",
                    ruta = "res://generado/endless_runner.tscn",
                    activa = state.activeGameScene == "res://generado/endless_runner.tscn",
                    habilitado = state.motorConectado && !state.ocupado,
                    onRun = { vm.ejecutarEscenaGuardada("res://generado/endless_runner.tscn") },
                    onStop = { vm.detenerEscenaActiva() },
                )
            }
        }

        BackHandler(enabled = renamingProject != null || deletingProject != null) {
            renamingProject = null
            deletingProject = null
        }

        renamingProject?.let { target ->
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(Color.Black.copy(alpha = 0.65f))
                    .clickable(
                        interactionSource = remember { MutableInteractionSource() },
                        indication = null,
                        onClick = { renamingProject = null },
                    )
                    .padding(16.dp),
                contentAlignment = Alignment.Center,
            ) {
                Surface(
                    shape = MaterialTheme.shapes.large,
                    color = MaterialTheme.colorScheme.surface,
                    border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
                    tonalElevation = 8.dp,
                    modifier = Modifier
                        .fillMaxWidth()
                        .widthIn(max = 420.dp)
                        .clickable(
                            interactionSource = remember { MutableInteractionSource() },
                            indication = null,
                            onClick = {},
                        )
                        .testTag("rename_project_dialog"),
                ) {
                    Column(
                        modifier = Modifier.padding(14.dp),
                        verticalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        Text("Renombrar proyecto", style = MaterialTheme.typography.titleMedium)
                        OutlinedTextField(
                            value = renameText,
                            onValueChange = { renameText = it },
                            singleLine = true,
                            label = { Text("Nuevo nombre") },
                            modifier = Modifier
                                .fillMaxWidth()
                                .testTag("rename_project_input"),
                        )
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.End,
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            TextButton(
                                onClick = { renamingProject = null },
                                modifier = Modifier.minimumInteractiveComponentSize(),
                            ) {
                                Text("Cancelar")
                            }
                            Button(
                                onClick = {
                                    vm.renombrarProyecto(target.id, renameText)
                                    renamingProject = null
                                },
                                enabled = renameText.isNotBlank(),
                                modifier = Modifier
                                    .minimumInteractiveComponentSize()
                                    .testTag("rename_project_confirm"),
                            ) {
                                Text("Guardar")
                            }
                        }
                    }
                }
            }
        }

        deletingProject?.let { target ->
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(Color.Black.copy(alpha = 0.65f))
                    .clickable(
                        interactionSource = remember { MutableInteractionSource() },
                        indication = null,
                        onClick = { deletingProject = null },
                    )
                    .padding(16.dp),
                contentAlignment = Alignment.Center,
            ) {
                Surface(
                    shape = MaterialTheme.shapes.large,
                    color = MaterialTheme.colorScheme.surface,
                    border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
                    tonalElevation = 8.dp,
                    modifier = Modifier
                        .fillMaxWidth()
                        .widthIn(max = 420.dp)
                        .clickable(
                            interactionSource = remember { MutableInteractionSource() },
                            indication = null,
                            onClick = {},
                        )
                        .testTag("delete_project_dialog"),
                ) {
                    Column(
                        modifier = Modifier.padding(14.dp),
                        verticalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        Text("Borrar proyecto", style = MaterialTheme.typography.titleMedium)
                        Text(
                            "¿Seguro que deseas borrar \"${target.sheet.nombre}\" y su historial local?",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.End,
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            TextButton(
                                onClick = { deletingProject = null },
                                modifier = Modifier.minimumInteractiveComponentSize(),
                            ) {
                                Text("Cancelar")
                            }
                            Button(
                                onClick = {
                                    vm.eliminarProyecto(target.id)
                                    deletingProject = null
                                },
                                modifier = Modifier
                                    .minimumInteractiveComponentSize()
                                    .testTag("delete_project_confirm"),
                            ) {
                                Text("Borrar")
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun ProjectSummaryCard(
    project: StudioProject,
    isActive: Boolean,
    historyExpanded: Boolean,
    motorConectado: Boolean,
    onOpen: () -> Unit,
    onSaveCheckpoint: () -> Unit,
    onEditSheet: () -> Unit,
    onToggleHistory: () -> Unit,
    onRestoreCheckpoint: (String) -> Unit,
    onDuplicate: () -> Unit,
    onRename: () -> Unit,
    onDelete: () -> Unit,
) {
    Card(
        colors = CardDefaults.cardColors(
            containerColor = MaterialTheme.colorScheme.surface,
            contentColor = MaterialTheme.colorScheme.onSurface,
        ),
        border = BorderStroke(
            1.dp,
            if (isActive) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outline,
        ),
        modifier = Modifier
            .fillMaxWidth()
            .testTag("project_card_${project.id}"),
    ) {
        Column(
            modifier = Modifier.padding(10.dp),
            verticalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = if (isActive) "● ${project.sheet.nombre}" else project.sheet.nombre,
                        style = MaterialTheme.typography.titleMedium,
                        color = if (isActive) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurface,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    val assetsSuffix = if (project.assetIds.isNotEmpty()) " · ${project.assetIds.size} assets" else ""
                    Text(
                        text = "${project.sheet.orientacion.label} · ${project.sheet.camara.label} · ${project.sheet.calidad.label} · ${project.checkpoints.size} puntos$assetsSuffix",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
                Button(
                    onClick = onOpen,
                    contentPadding = PaddingValues(horizontal = 10.dp, vertical = 4.dp),
                    modifier = Modifier
                        .minimumInteractiveComponentSize()
                        .testTag("project_open_${project.id}"),
                ) {
                    Text(if (isActive) "Estudio" else "Abrir", style = MaterialTheme.typography.labelMedium)
                }
            }

            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .horizontalScroll(rememberScrollState()),
                horizontalArrangement = Arrangement.spacedBy(4.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                if (isActive) {
                    OutlinedButton(
                        onClick = onSaveCheckpoint,
                        enabled = motorConectado,
                        contentPadding = PaddingValues(horizontal = 8.dp, vertical = 4.dp),
                        modifier = Modifier.testTag("project_checkpoint_${project.id}"),
                    ) {
                        Icon(
                            imageVector = Icons.Filled.BookmarkAdd,
                            contentDescription = "Guardar punto de control",
                            modifier = Modifier.size(14.dp).padding(end = 3.dp),
                        )
                        Text("Punto", style = MaterialTheme.typography.labelMedium)
                    }
                }
                OutlinedButton(
                    onClick = onToggleHistory,
                    contentPadding = PaddingValues(horizontal = 8.dp, vertical = 4.dp),
                    modifier = Modifier.testTag("project_history_${project.id}"),
                ) {
                    Icon(
                        imageVector = Icons.Filled.History,
                        contentDescription = "Historial de versiones",
                        modifier = Modifier.size(14.dp).padding(end = 3.dp),
                    )
                    Text("Versiones (${project.checkpoints.size})", style = MaterialTheme.typography.labelMedium)
                }
                IconButton(
                    onClick = onEditSheet,
                    modifier = Modifier.size(38.dp).testTag("project_edit_sheet_${project.id}"),
                ) {
                    Icon(
                        imageVector = Icons.Filled.Tune,
                        contentDescription = "Editar ficha",
                        tint = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.size(16.dp),
                    )
                }
                IconButton(
                    onClick = onDuplicate,
                    modifier = Modifier.size(38.dp).testTag("project_duplicate_${project.id}"),
                ) {
                    Icon(
                        imageVector = Icons.Filled.ContentCopy,
                        contentDescription = "Duplicar proyecto",
                        tint = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.size(16.dp),
                    )
                }
                IconButton(
                    onClick = onRename,
                    modifier = Modifier.size(38.dp).testTag("project_rename_${project.id}"),
                ) {
                    Icon(
                        imageVector = Icons.Filled.Edit,
                        contentDescription = "Renombrar proyecto",
                        tint = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.size(16.dp),
                    )
                }
                IconButton(
                    onClick = onDelete,
                    modifier = Modifier.size(38.dp).testTag("project_delete_${project.id}"),
                ) {
                    Icon(
                        imageVector = Icons.Filled.DeleteOutline,
                        contentDescription = "Borrar proyecto",
                        tint = MaterialTheme.colorScheme.error,
                        modifier = Modifier.size(16.dp),
                    )
                }
            }

            if (historyExpanded) {
                Column(
                    modifier = Modifier.fillMaxWidth().padding(top = 4.dp),
                    verticalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    if (project.checkpoints.isEmpty()) {
                        Text(
                            text = "Sin puntos de control guardados todavía.",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    } else {
                        project.checkpoints.forEach { cp ->
                            Surface(
                                shape = MaterialTheme.shapes.small,
                                color = MaterialTheme.colorScheme.surfaceVariant,
                                contentColor = MaterialTheme.colorScheme.onSurface,
                                border = BorderStroke(1.dp, MaterialTheme.colorScheme.outline),
                            ) {
                                Row(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .padding(horizontal = 8.dp, vertical = 6.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.SpaceBetween,
                                ) {
                                    Column(modifier = Modifier.weight(1f)) {
                                        Text(
                                            text = cp.label,
                                            style = MaterialTheme.typography.labelMedium,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis,
                                        )
                                        Text(
                                            text = cp.phaseLabel,
                                            style = MaterialTheme.typography.bodySmall,
                                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                                        )
                                    }
                                    TextButton(
                                        onClick = { onRestoreCheckpoint(cp.id) },
                                        enabled = motorConectado,
                                        modifier = Modifier
                                            .minimumInteractiveComponentSize()
                                            .testTag("checkpoint_restore_${cp.id}"),
                                    ) {
                                        Icon(
                                            imageVector = Icons.Filled.Restore,
                                            contentDescription = "Restaurar versión",
                                            modifier = Modifier.size(15.dp).padding(end = 3.dp),
                                        )
                                        Text("Restaurar", style = MaterialTheme.typography.labelMedium)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun SceneLaunchCard(
    titulo: String,
    ruta: String,
    activa: Boolean,
    habilitado: Boolean,
    onRun: () -> Unit,
    onStop: () -> Unit,
) {
    Card(
        colors = CardDefaults.cardColors(
            containerColor = MaterialTheme.colorScheme.surface,
            contentColor = MaterialTheme.colorScheme.onSurface,
        ),
        border = BorderStroke(
            1.dp,
            if (activa) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outline,
        ),
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 10.dp, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    titulo,
                    style = MaterialTheme.typography.titleMedium,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Text(
                    ruta,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            Button(
                onClick = if (activa) onStop else onRun,
                enabled = habilitado,
                contentPadding = PaddingValues(horizontal = 10.dp, vertical = 4.dp),
                modifier = Modifier.minimumInteractiveComponentSize(),
            ) {
                Icon(
                    imageVector = if (activa) Icons.Filled.Stop else Icons.Filled.PlayArrow,
                    contentDescription = if (activa) "Detener escena" else "Ejecutar escena",
                    modifier = Modifier.size(15.dp),
                )
                Text(
                    text = if (activa) "Detener" else "Abrir",
                    style = MaterialTheme.typography.labelMedium,
                    modifier = Modifier.padding(start = 3.dp),
                )
            }
        }
    }
}

