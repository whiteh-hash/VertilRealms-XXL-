package com.unboundstudio.app.ui.studio

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.Send
import androidx.compose.material.icons.filled.BookmarkAdd
import androidx.compose.material.icons.filled.CenterFocusStrong
import androidx.compose.material.icons.filled.ExpandLess
import androidx.compose.material.icons.filled.ExpandMore
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Stop
import androidx.compose.material.icons.filled.Storefront
import androidx.compose.material.icons.filled.Terminal
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Slider
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.minimumInteractiveComponentSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.unboundstudio.app.ui.theme.JetBrainsMonoFontFamily

@Composable
fun WorkspacePromptPane(state: StudioUiState, vm: StudioViewModel) {
    Column(
        modifier = Modifier
            .fillMaxSize()
            .padding(horizontal = 10.dp, vertical = 8.dp)
            .verticalScroll(rememberScrollState()),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Surface(
            shape = MaterialTheme.shapes.small,
            color = MaterialTheme.colorScheme.background.copy(alpha = 0.78f),
            contentColor = MaterialTheme.colorScheme.onSurface,
            border = BorderStroke(1.dp, MaterialTheme.colorScheme.outline),
            modifier = Modifier
                .fillMaxWidth()
                .testTag("workspace_byok_banner"),
        ) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 8.dp, vertical = 2.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                Text(
                    text = if (state.llmConfig.isConfigured) {
                        "Director IA: ${state.llmConfig.provider.displayName} · ${state.llmConfig.model}"
                    } else {
                        "Sin clave BYOK · Configura tu proveedor IA"
                    },
                    style = MaterialTheme.typography.bodySmall,
                    color = if (state.llmConfig.isConfigured) {
                        MaterialTheme.colorScheme.tertiary
                    } else {
                        MaterialTheme.colorScheme.onSurfaceVariant
                    },
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f),
                )
                TextButton(
                    onClick = { vm.selectTab(StudioTab.AJUSTES) },
                    contentPadding = PaddingValues(horizontal = 8.dp, vertical = 2.dp),
                    modifier = Modifier
                        .heightIn(min = 36.dp)
                        .testTag("workspace_open_byok_settings"),
                ) {
                    Text(
                        if (state.llmConfig.isConfigured) "Ajustar" else "Configurar",
                        style = MaterialTheme.typography.labelMedium,
                    )
                }
            }
        }

        state.pendingPlan?.let { pending ->
            PlanApprovalCard(
                pending = pending,
                isBusy = state.isGeneratingPlan || state.agentRunning,
                onApprove = { vm.aprobarPlanYConstruir() },
                onAdjust = { feedback -> vm.reajustarPlan(feedback) },
                onCancel = { vm.cancelarPlanPendiente() },
            )
        }

        OutlinedTextField(
            value = state.promptInput,
            onValueChange = { vm.updatePromptInput(it) },
            placeholder = {
                Text(
                    "Ej. Construye una isla con árboles, iluminación cálida y un personaje jugable",
                    style = MaterialTheme.typography.bodySmall,
                )
            },
            textStyle = MaterialTheme.typography.bodyMedium,
            maxLines = 3,
            modifier = Modifier
                .fillMaxWidth()
                .testTag("workspace_prompt_input"),
        )

        if (state.agentRunning || state.isGeneratingPlan) {
            Button(
                onClick = { vm.detenerAgenteIa() },
                colors = ButtonDefaults.buttonColors(
                    containerColor = MaterialTheme.colorScheme.error,
                    contentColor = MaterialTheme.colorScheme.onError,
                ),
                contentPadding = PaddingValues(horizontal = 12.dp, vertical = 8.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .minimumInteractiveComponentSize()
                    .testTag("workspace_agent_stop_button"),
            ) {
                Icon(
                    imageVector = Icons.Filled.Stop,
                    contentDescription = null,
                    modifier = Modifier.padding(end = 6.dp).size(16.dp),
                )
                Text(
                    text = state.agentStatusText ?: "Detener construcción",
                    style = MaterialTheme.typography.labelMedium,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        } else {
            Button(
                onClick = { vm.enviarPromptEstudio() },
                enabled = state.motorConectado && !state.ocupado && state.promptInput.isNotBlank(),
                contentPadding = PaddingValues(horizontal = 12.dp, vertical = 8.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .minimumInteractiveComponentSize()
                    .testTag("workspace_prompt_send_button"),
            ) {
                Icon(
                    imageVector = Icons.AutoMirrored.Filled.Send,
                    contentDescription = null,
                    modifier = Modifier.padding(end = 6.dp).size(16.dp),
                )
                Text(
                    text = when {
                        state.llmConfig.isConfigured && state.llmConfig.planBeforeBuild -> "Proponer plan con Director IA"
                        state.llmConfig.isConfigured -> "Construir con Director IA"
                        else -> "Construir en viewport"
                    },
                    style = MaterialTheme.typography.labelMedium,
                )
            }
        }

        if (state.agentStepHistory.isNotEmpty()) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .horizontalScroll(rememberScrollState()),
                horizontalArrangement = Arrangement.spacedBy(5.dp),
            ) {
                state.agentStepHistory.take(5).forEach { badge ->
                    Surface(
                        shape = MaterialTheme.shapes.small,
                        color = MaterialTheme.colorScheme.surfaceVariant,
                    ) {
                        Text(
                            text = badge,
                            style = MaterialTheme.typography.labelMedium,
                            color = if (badge.startsWith("✓")) {
                                MaterialTheme.colorScheme.tertiary
                            } else {
                                MaterialTheme.colorScheme.error
                            },
                            modifier = Modifier.padding(horizontal = 7.dp, vertical = 3.dp),
                        )
                    }
                }
            }
        }

        if (!state.lastPromptStatus.isNullOrBlank() && state.agentMessages.isEmpty()) {
            Text(
                text = state.lastPromptStatus,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.secondary,
                modifier = Modifier.testTag("workspace_prompt_status"),
            )
        }

        if (state.agentMessages.isNotEmpty()) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .testTag("workspace_agent_feed"),
                verticalArrangement = Arrangement.spacedBy(5.dp),
            ) {
                state.agentMessages.take(8).forEach { msg ->
                    Surface(
                        shape = MaterialTheme.shapes.small,
                        color = MaterialTheme.colorScheme.background.copy(alpha = 0.78f),
                        contentColor = MaterialTheme.colorScheme.onSurface,
                        border = BorderStroke(
                            1.dp,
                            when {
                                msg.isError -> MaterialTheme.colorScheme.error
                                msg.isUser -> MaterialTheme.colorScheme.primary.copy(alpha = 0.45f)
                                else -> MaterialTheme.colorScheme.outline
                            },
                        ),
                    ) {
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(8.dp),
                            verticalArrangement = Arrangement.spacedBy(2.dp),
                        ) {
                            Text(
                                text = msg.title,
                                style = MaterialTheme.typography.labelMedium,
                                color = when {
                                    msg.isError -> MaterialTheme.colorScheme.error
                                    msg.isUser -> MaterialTheme.colorScheme.primary
                                    else -> MaterialTheme.colorScheme.tertiary
                                },
                            )
                            Text(
                                text = msg.body,
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurface,
                            )
                        }
                    }
                }
            }
        }

        Row(
            modifier = Modifier
                .fillMaxWidth()
                .horizontalScroll(rememberScrollState()),
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            if (state.llmConfig.isConfigured) {
                FilterChip(
                    selected = state.llmConfig.planBeforeBuild,
                    onClick = { vm.togglePlanBeforeBuild() },
                    modifier = Modifier.testTag("workspace_plan_toggle_chip"),
                    label = { Text("Plan previo", style = MaterialTheme.typography.labelMedium) },
                )
            }
            FilterChip(
                selected = false,
                onClick = { vm.crearPuntoDeControl() },
                enabled = state.motorConectado && !state.ocupado,
                modifier = Modifier.testTag("workspace_save_checkpoint_button"),
                leadingIcon = {
                    Icon(
                        imageVector = Icons.Filled.BookmarkAdd,
                        contentDescription = null,
                        modifier = Modifier.size(14.dp),
                    )
                },
                label = {
                    Text(
                        text = state.activeProject?.let { "Guardar (${it.checkpoints.size})" } ?: "Guardar punto",
                        style = MaterialTheme.typography.labelMedium,
                    )
                },
            )
            FilterChip(
                selected = false,
                onClick = { vm.construirMundoStreamingFase3() },
                enabled = state.motorConectado && !state.ocupado,
                modifier = Modifier.testTag("prompt_chip_world_f3"),
                label = { Text("Mundo 3D", style = MaterialTheme.typography.labelMedium) },
            )
            FilterChip(
                selected = false,
                onClick = { vm.construirShowcasePresentacionFase2() },
                enabled = state.motorConectado && !state.ocupado,
                modifier = Modifier.testTag("prompt_chip_fx_f2"),
                label = { Text("FX 3D", style = MaterialTheme.typography.labelMedium) },
            )
            val attachedCount = state.activeProject?.assetIds?.size ?: 0
            FilterChip(
                selected = attachedCount > 0,
                onClick = { vm.selectTab(StudioTab.ASSETS) },
                modifier = Modifier.testTag("workspace_open_assets_chip"),
                leadingIcon = {
                    Icon(
                        imageVector = Icons.Filled.Storefront,
                        contentDescription = null,
                        modifier = Modifier.size(14.dp),
                    )
                },
                label = {
                    Text(
                        text = if (attachedCount > 0) "Assets ($attachedCount)" else "Assets CC0",
                        style = MaterialTheme.typography.labelMedium,
                    )
                },
            )
            FilterChip(
                selected = false,
                onClick = { vm.ejecutarEscenaGuardada("res://generado/fase3_world_showcase.tscn") },
                enabled = state.motorConectado && !state.ocupado,
                modifier = Modifier.testTag("prompt_chip_run_showcase"),
                label = { Text("Showcase", style = MaterialTheme.typography.labelMedium) },
            )
        }

        HorizontalDivider(color = MaterialTheme.colorScheme.outline.copy(alpha = 0.5f))

        // Diagnóstico técnico plegado por defecto para mantener la experiencia centrada en la creación autónoma
        Surface(
            onClick = { vm.toggleAdvancedDirectTools() },
            shape = MaterialTheme.shapes.small,
            color = MaterialTheme.colorScheme.background.copy(alpha = 0.65f),
            contentColor = MaterialTheme.colorScheme.onSurface,
            modifier = Modifier
                .fillMaxWidth()
                .testTag("workspace_toggle_advanced_tools"),
        ) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 8.dp, vertical = 6.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    Icon(
                        imageVector = Icons.Filled.Terminal,
                        contentDescription = null,
                        tint = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.size(14.dp),
                    )
                    Text(
                        text = "Diagnóstico técnico del puente",
                        style = MaterialTheme.typography.labelMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
                Icon(
                    imageVector = if (state.showAdvancedDirectTools) Icons.Filled.ExpandLess else Icons.Filled.ExpandMore,
                    contentDescription = "Mostrar u ocultar diagnóstico técnico",
                    tint = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.size(16.dp),
                )
            }
        }

        AnimatedVisibility(visible = state.showAdvancedDirectTools) {
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                OutlinedTextField(
                    value = state.customToolName,
                    onValueChange = { vm.updateCustomTool(it, state.customArgsJson) },
                    label = { Text("Herramienta") },
                    singleLine = true,
                    modifier = Modifier
                        .fillMaxWidth()
                        .testTag("workspace_tool_name_input"),
                )

                OutlinedTextField(
                    value = state.customArgsJson,
                    onValueChange = { vm.updateCustomTool(state.customToolName, it) },
                    label = { Text("Argumentos JSON") },
                    maxLines = 3,
                    modifier = Modifier
                        .fillMaxWidth()
                        .testTag("workspace_tool_args_input"),
                )

                OutlinedButton(
                    onClick = { vm.ejecutarHerramientaPersonalizada() },
                    enabled = state.motorConectado && !state.ocupado,
                    modifier = Modifier
                        .fillMaxWidth()
                        .minimumInteractiveComponentSize()
                        .testTag("workspace_execute_tool_button"),
                ) {
                    Icon(
                        imageVector = Icons.Filled.PlayArrow,
                        contentDescription = null,
                        modifier = Modifier.padding(end = 6.dp).size(16.dp),
                    )
                    Text("Ejecutar llamada directa", style = MaterialTheme.typography.labelMedium)
                }
            }
        }
    }
}

@Composable
fun WorkspaceToolsLogPane(state: StudioUiState) {
    if (state.logs.isEmpty()) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .padding(12.dp)
                .testTag("workspace_logs_empty"),
            contentAlignment = Alignment.Center,
        ) {
            Text(
                text = "Aún no hay operaciones registradas en el motor.",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
        return
    }

    LazyColumn(
        modifier = Modifier
            .fillMaxSize()
            .testTag("workspace_logs_list"),
        contentPadding = PaddingValues(8.dp),
        verticalArrangement = Arrangement.spacedBy(5.dp),
    ) {
        items(state.logs) { log ->
            Surface(
                shape = MaterialTheme.shapes.small,
                color = MaterialTheme.colorScheme.background.copy(alpha = 0.78f),
                contentColor = MaterialTheme.colorScheme.onSurface,
                border = BorderStroke(
                    1.dp,
                    if (log.ok) MaterialTheme.colorScheme.outline else MaterialTheme.colorScheme.error,
                ),
            ) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(8.dp),
                    verticalArrangement = Arrangement.spacedBy(2.dp),
                ) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                    ) {
                        Text(
                            text = "${if (log.ok) "OK" else "ERR"} · ${log.herramienta}",
                            style = MaterialTheme.typography.labelMedium,
                            color = if (log.ok) MaterialTheme.colorScheme.tertiary else MaterialTheme.colorScheme.error,
                        )
                        Text(
                            text = "${"%.1f".format(log.latenciaMs)} ms",
                            fontFamily = JetBrainsMonoFontFamily,
                            fontSize = 10.sp,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                    Text(
                        text = log.resumen,
                        fontFamily = JetBrainsMonoFontFamily,
                        fontSize = 10.5.sp,
                        lineHeight = 14.sp,
                        color = MaterialTheme.colorScheme.onSurface,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
        }
    }
}

@Composable
fun WorkspaceSceneTreePane(state: StudioUiState, vm: StudioViewModel) {
    Column(modifier = Modifier.fillMaxSize()) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 10.dp, vertical = 4.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween,
        ) {
            Text(
                text = "Nodos activos (${state.sceneNodes.size})",
                style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            TextButton(
                onClick = { vm.refrescarArbolEscena() },
                enabled = state.motorConectado,
                contentPadding = PaddingValues(horizontal = 8.dp, vertical = 0.dp),
                modifier = Modifier
                    .heightIn(min = 34.dp)
                    .testTag("workspace_refresh_tree"),
            ) {
                Icon(
                    imageVector = Icons.Filled.Refresh,
                    contentDescription = "Refrescar árbol de escena",
                    modifier = Modifier.size(14.dp).padding(end = 3.dp),
                )
                Text("Refrescar", style = MaterialTheme.typography.labelMedium)
            }
        }

        if (state.sceneNodes.isEmpty()) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(12.dp)
                    .testTag("workspace_scene_empty"),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = "Toca Refrescar para leer la escena viva de Godot.",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            return
        }

        LazyColumn(
            modifier = Modifier
                .fillMaxSize()
                .testTag("workspace_scene_list"),
            contentPadding = PaddingValues(horizontal = 8.dp, vertical = 4.dp),
            verticalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            itemsIndexed(state.sceneNodes, key = { idx, node -> "${idx}_${node.ruta}" }) { _, node ->
                val selected = state.selectedNode?.ruta == node.ruta
                Surface(
                    shape = MaterialTheme.shapes.small,
                    color = if (selected) {
                        MaterialTheme.colorScheme.primaryContainer
                    } else {
                        MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.72f)
                    },
                    contentColor = MaterialTheme.colorScheme.onSurface,
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(start = (node.profundidad.coerceAtMost(5) * 10).dp)
                        .minimumInteractiveComponentSize()
                        .testTag("scene_node_${node.nombre}")
                        .clickable { vm.seleccionarNodoParaInspector(node.ruta) },
                ) {
                    Row(
                        modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween,
                    ) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = node.nombre,
                                style = MaterialTheme.typography.bodyMedium,
                                color = MaterialTheme.colorScheme.onSurface,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                            Text(
                                text = node.clase,
                                fontFamily = JetBrainsMonoFontFamily,
                                fontSize = 10.sp,
                                color = MaterialTheme.colorScheme.primary,
                            )
                        }
                        IconButton(
                            onClick = { vm.enfocarCamaraEstudio(node.ruta) },
                            modifier = Modifier
                                .minimumInteractiveComponentSize()
                                .testTag("scene_node_focus_${node.nombre}"),
                        ) {
                            Icon(
                                imageVector = Icons.Filled.CenterFocusStrong,
                                contentDescription = "Encuadrar ${node.nombre}",
                                tint = MaterialTheme.colorScheme.onSurfaceVariant,
                                modifier = Modifier.size(16.dp),
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
fun WorkspaceInspectorPane(state: StudioUiState, vm: StudioViewModel) {
    val node = state.selectedNode
    if (node == null) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .padding(12.dp)
                .testTag("workspace_inspector_empty"),
            contentAlignment = Alignment.Center,
        ) {
            Text(
                text = "Selecciona un nodo en Escena para inspeccionar o encuadrarlo.",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
        return
    }

    var x by remember(node.ruta, node.posX) { mutableFloatStateOf(node.posX) }
    var y by remember(node.ruta, node.posY) { mutableFloatStateOf(node.posY) }
    var z by remember(node.ruta, node.posZ) { mutableFloatStateOf(node.posZ) }
    var rotY by remember(node.ruta, node.rotY) { mutableFloatStateOf(node.rotY) }
    var visible by remember(node.ruta, node.visible) { mutableStateOf(node.visible) }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .padding(10.dp)
            .testTag("workspace_inspector_content"),
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Text(
            text = node.ruta,
            fontFamily = JetBrainsMonoFontFamily,
            fontSize = 11.sp,
            color = MaterialTheme.colorScheme.primary,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
        Column(
            modifier = Modifier
                .weight(1f)
                .fillMaxWidth()
                .verticalScroll(rememberScrollState()),
            verticalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            if (node.is3D) {
                TransformSliderRow("Pos X", x, -25f..25f) { x = it }
                TransformSliderRow("Pos Y", y, -10f..25f) { y = it }
                TransformSliderRow("Pos Z", z, -25f..25f) { z = it }
                TransformSliderRow("Rot Y", rotY, -180f..180f) { rotY = it }
            }
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                Text("Visible", style = MaterialTheme.typography.bodyMedium)
                Switch(
                    checked = visible,
                    onCheckedChange = { visible = it },
                    modifier = Modifier.testTag("inspector_visible_switch"),
                )
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp), modifier = Modifier.fillMaxWidth()) {
            OutlinedButton(
                onClick = { vm.enfocarCamaraEstudio(node.ruta) },
                enabled = state.motorConectado,
                contentPadding = PaddingValues(horizontal = 8.dp, vertical = 6.dp),
                modifier = Modifier
                    .weight(1f)
                    .minimumInteractiveComponentSize()
                    .testTag("inspector_focus_button"),
            ) {
                Icon(
                    imageVector = Icons.Filled.CenterFocusStrong,
                    contentDescription = null,
                    modifier = Modifier.padding(end = 4.dp).size(15.dp),
                )
                Text("Enfocar", style = MaterialTheme.typography.labelMedium, maxLines = 1)
            }
            OutlinedButton(
                onClick = { vm.seleccionarNodoParaInspector(node.ruta) },
                contentPadding = PaddingValues(horizontal = 8.dp, vertical = 6.dp),
                modifier = Modifier
                    .weight(1f)
                    .minimumInteractiveComponentSize()
                    .testTag("inspector_reload_button"),
            ) {
                Text("Releer", style = MaterialTheme.typography.labelMedium, maxLines = 1)
            }
            Button(
                onClick = { vm.aplicarTransformacionNodo(x, y, z, rotY, visible) },
                enabled = !state.ocupado,
                contentPadding = PaddingValues(horizontal = 8.dp, vertical = 6.dp),
                modifier = Modifier
                    .weight(1f)
                    .minimumInteractiveComponentSize()
                    .testTag("inspector_apply_button"),
            ) {
                Text("Aplicar", style = MaterialTheme.typography.labelMedium, maxLines = 1)
            }
        }
    }
}

@Composable
private fun TransformSliderRow(
    label: String,
    value: Float,
    range: ClosedFloatingPointRange<Float>,
    onChange: (Float) -> Unit,
) {
    Column {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
        ) {
            Text(label, style = MaterialTheme.typography.labelMedium)
            Text(
                "%.2f".format(value),
                fontFamily = JetBrainsMonoFontFamily,
                fontSize = 11.sp,
                color = MaterialTheme.colorScheme.secondary,
            )
        }
        Slider(value = value.coerceIn(range), onValueChange = onChange, valueRange = range)
    }
}

