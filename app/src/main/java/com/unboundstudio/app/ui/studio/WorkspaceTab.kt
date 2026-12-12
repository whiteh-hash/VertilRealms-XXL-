package com.unboundstudio.app.ui.studio

import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.Send
import androidx.compose.material.icons.filled.CenterFocusStrong
import androidx.compose.material.icons.filled.DragHandle
import androidx.compose.material.icons.filled.FilterCenterFocus
import androidx.compose.material.icons.filled.Fullscreen
import androidx.compose.material.icons.filled.GridOff
import androidx.compose.material.icons.filled.GridOn
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.KeyboardArrowUp
import androidx.compose.material.icons.filled.RestartAlt
import androidx.compose.material.icons.filled.Stop
import androidx.compose.material.icons.filled.VisibilityOff
import androidx.compose.material3.FilledIconButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.IconButtonDefaults
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Tab
import androidx.compose.material3.TabRow
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.minimumInteractiveComponentSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.unboundstudio.app.ui.theme.JetBrainsMonoFontFamily
import com.unboundstudio.app.ui.theme.VertilRealmsMark

@Composable
fun WorkspaceTab(state: StudioUiState, vm: StudioViewModel) {
    BoxWithConstraints(
        modifier = Modifier
            .fillMaxSize()
            .testTag("workspace_root"),
    ) {
        val isLandscape = maxWidth > maxHeight || maxWidth >= 600.dp
        val expandedPortraitHeight = (maxHeight * 0.48f).coerceIn(250.dp, 430.dp)
        val expandedLandscapeWidth = (maxWidth * 0.42f).coerceIn(280.dp, 390.dp)

        // Capa 1 (centro libre): barra HUD mínima flotante; todo el centro queda transparente
        // y sin consumidores táctiles para orbitar (1 dedo) y hacer zoom/paneo (2 dedos) en Godot.
        Column(
            modifier = Modifier
                .align(Alignment.TopCenter)
                .fillMaxWidth()
                .padding(horizontal = 8.dp, vertical = 6.dp),
            verticalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            StudioTopToolbar(
                state = state,
                onFocusCamera = { vm.enfocarObjetoSeleccionado() },
                onCycleView = { vm.ciclarVistaCamara() },
                onToggleGrid = { vm.alternarGrillaEstudio() },
                onStopScene = { vm.detenerEscenaActiva() },
                onEnterImmersive = { vm.setImmersiveMode(true) },
                modifier = Modifier.fillMaxWidth(),
            )

            CameraRecoveryControlsBar(
                enabled = state.motorConectado,
                hasSelectedTarget = !state.selectedNode?.ruta.isNullOrBlank() || !state.focusedNodePath.isNullOrBlank(),
                onFocusSelected = { vm.enfocarObjetoSeleccionado() },
                onResetFraming = { vm.restablecerEncuadreEstudio() },
                onReferenceView = { vm.volverVistaReferencia() },
                onRecenter = { vm.recentrarObjetoEstudio() },
                modifier = Modifier.fillMaxWidth(),
            )

            state.resumePromptProject?.let { interrupted ->
                Surface(
                    shape = RoundedCornerShape(12.dp),
                    color = MaterialTheme.colorScheme.surface.copy(alpha = 0.94f),
                    contentColor = MaterialTheme.colorScheme.onSurface,
                    border = BorderStroke(1.dp, MaterialTheme.colorScheme.primary.copy(alpha = 0.7f)),
                    modifier = Modifier
                        .fillMaxWidth()
                        .blockUnderlyingTouches()
                        .testTag("resume_session_banner"),
                ) {
                    Row(
                        modifier = Modifier.padding(horizontal = 10.dp, vertical = 4.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = "Continuar donde se quedó",
                                style = MaterialTheme.typography.labelMedium,
                                color = MaterialTheme.colorScheme.primary,
                            )
                            Text(
                                text = "${interrupted.sheet.nombre} · ${interrupted.journal.currentPhase}",
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                        TextButton(
                            onClick = { vm.continuarProyectoInterrumpido() },
                            modifier = Modifier
                                .minimumInteractiveComponentSize()
                                .testTag("resume_continue_button"),
                        ) {
                            Text("Reanudar", style = MaterialTheme.typography.labelMedium)
                        }
                        TextButton(
                            onClick = { vm.descartarBannerReanudacion() },
                            modifier = Modifier
                                .minimumInteractiveComponentSize()
                                .testTag("resume_dismiss_button"),
                        ) {
                            Text("Cerrar", style = MaterialTheme.typography.labelMedium)
                        }
                    }
                }
            }
        }

        // Capa 2 (panel desplegable de 3 estados: OCULTO / COMPACTO / EXPANDIDO)
        when (state.panelState) {
            StudioPanelState.OCULTO -> {
                HiddenPanelRevealPill(
                    agentRunning = state.agentRunning,
                    liveLabel = state.agentActionLabel,
                    onReveal = { vm.setPanelState(StudioPanelState.COMPACTO) },
                    modifier = Modifier
                        .align(if (isLandscape) Alignment.BottomEnd else Alignment.BottomCenter)
                        .padding(10.dp),
                )
            }

            StudioPanelState.COMPACTO -> {
                CompactStudioDock(
                    state = state,
                    vm = vm,
                    modifier = Modifier
                        .align(Alignment.BottomCenter)
                        .fillMaxWidth()
                        .widthIn(max = if (isLandscape) 560.dp else Dp.Unspecified)
                        .padding(horizontal = if (isLandscape) 12.dp else 6.dp, vertical = 6.dp)
                        .imePadding(),
                )
            }

            StudioPanelState.EXPANDIDO -> {
                if (isLandscape) {
                    ExpandedStudioDockLandscape(
                        state = state,
                        vm = vm,
                        dockWidth = expandedLandscapeWidth,
                        modifier = Modifier
                            .align(Alignment.BottomEnd)
                            .padding(top = 104.dp, end = 6.dp, bottom = 6.dp)
                            .imePadding(),
                    )
                } else {
                    ExpandedStudioSheetPortrait(
                        state = state,
                        vm = vm,
                        targetHeight = expandedPortraitHeight,
                        modifier = Modifier
                            .align(Alignment.BottomCenter)
                            .fillMaxWidth()
                            .imePadding(),
                    )
                }
            }
        }
    }
}

@Composable
private fun StudioTopToolbar(
    state: StudioUiState,
    onFocusCamera: () -> Unit,
    onCycleView: () -> Unit,
    onToggleGrid: () -> Unit,
    onStopScene: () -> Unit,
    onEnterImmersive: () -> Unit,
    modifier: Modifier = Modifier,
) {
    Row(
        modifier = modifier,
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween,
    ) {
        Surface(
            shape = RoundedCornerShape(999.dp),
            color = MaterialTheme.colorScheme.surface.copy(alpha = 0.88f),
            contentColor = MaterialTheme.colorScheme.onSurface,
            border = BorderStroke(
                1.dp,
                if (state.agentRunning) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outline,
            ),
            modifier = Modifier.blockUnderlyingTouches(),
        ) {
            Row(
                modifier = Modifier.padding(horizontal = 9.dp, vertical = 5.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                VertilRealmsMark(
                    modifier = Modifier
                        .size(20.dp)
                        .testTag("workspace_brand_mark"),
                )
                Box(
                    modifier = Modifier
                        .size(6.dp)
                        .clip(CircleShape)
                        .background(
                            when {
                                state.agentRunning -> MaterialTheme.colorScheme.primary
                                state.motorConectado -> MaterialTheme.colorScheme.tertiary
                                else -> MaterialTheme.colorScheme.secondary
                            },
                        ),
                )
                Text(
                    text = when {
                        state.agentRunning && !state.agentActionLabel.isNullOrBlank() -> state.agentActionLabel
                        state.activeGameScene != null -> state.activeGameScene.substringAfterLast('/')
                        state.motorConectado -> "Godot ${state.versionMotor.substringBefore('-')}"
                        else -> "Iniciando…"
                    },
                    style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.onSurface,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.widthIn(max = 155.dp),
                )
            }
        }

        Row(
            horizontalArrangement = Arrangement.spacedBy(5.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            // Controles compactos de cámara orbital 3D (Encuadrar, Perspectiva/Top/Front/Side, Grilla)
            Surface(
                shape = RoundedCornerShape(999.dp),
                color = MaterialTheme.colorScheme.surface.copy(alpha = 0.88f),
                contentColor = MaterialTheme.colorScheme.onSurface,
                border = BorderStroke(1.dp, MaterialTheme.colorScheme.outline),
                modifier = Modifier.blockUnderlyingTouches(),
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(0.dp),
                ) {
                    IconButton(
                        onClick = onFocusCamera,
                        enabled = state.motorConectado,
                        modifier = Modifier
                            .minimumInteractiveComponentSize()
                            .testTag("studio_cam_focus"),
                    ) {
                        Icon(
                            imageVector = Icons.Filled.CenterFocusStrong,
                            contentDescription = "Encuadrar escena 3D",
                            tint = MaterialTheme.colorScheme.onSurface,
                            modifier = Modifier.size(16.dp),
                        )
                    }
                    Surface(
                        onClick = onCycleView,
                        enabled = state.motorConectado,
                        modifier = Modifier
                            .minimumInteractiveComponentSize()
                            .testTag("studio_cam_preset"),
                        color = MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.55f),
                        shape = RoundedCornerShape(6.dp),
                    ) {
                        Box(
                            modifier = Modifier.padding(horizontal = 8.dp, vertical = 9.dp),
                            contentAlignment = Alignment.Center,
                        ) {
                            Text(
                                text = when (state.cameraPreset) {
                                    "top" -> "SUP"
                                    "front" -> "FRO"
                                    "side" -> "LAT"
                                    else -> "3D"
                                },
                                fontFamily = JetBrainsMonoFontFamily,
                                fontSize = 10.sp,
                                color = MaterialTheme.colorScheme.primary,
                            )
                        }
                    }
                    IconButton(
                        onClick = onToggleGrid,
                        enabled = state.motorConectado,
                        modifier = Modifier
                            .minimumInteractiveComponentSize()
                            .testTag("studio_cam_grid"),
                    ) {
                        Icon(
                            imageVector = if (state.studioGridVisible) Icons.Filled.GridOn else Icons.Filled.GridOff,
                            contentDescription = "Alternar grilla espacial",
                            tint = if (state.studioGridVisible) {
                                MaterialTheme.colorScheme.primary
                            } else {
                                MaterialTheme.colorScheme.onSurfaceVariant
                            },
                            modifier = Modifier.size(16.dp),
                        )
                    }
                }
            }

            if (state.activeGameScene != null) {
                Surface(
                    onClick = onStopScene,
                    modifier = Modifier
                        .minimumInteractiveComponentSize()
                        .blockUnderlyingTouches()
                        .testTag("workspace_stop_scene"),
                    shape = RoundedCornerShape(999.dp),
                    color = MaterialTheme.colorScheme.error.copy(alpha = 0.92f),
                ) {
                    Row(
                        modifier = Modifier.padding(horizontal = 9.dp, vertical = 7.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(3.dp),
                    ) {
                        Icon(
                            imageVector = Icons.Filled.Stop,
                            contentDescription = "Detener escena activa",
                            tint = MaterialTheme.colorScheme.onError,
                            modifier = Modifier.size(15.dp),
                        )
                        Text(
                            text = "Stop",
                            style = MaterialTheme.typography.labelMedium,
                            color = MaterialTheme.colorScheme.onError,
                        )
                    }
                }
            }

            Surface(
                onClick = onEnterImmersive,
                modifier = Modifier
                    .minimumInteractiveComponentSize()
                    .blockUnderlyingTouches()
                    .testTag("immersive_mode_button"),
                shape = RoundedCornerShape(999.dp),
                color = MaterialTheme.colorScheme.surface.copy(alpha = 0.84f),
                border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
            ) {
                Box(
                    modifier = Modifier.padding(horizontal = 9.dp, vertical = 9.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(
                        imageVector = Icons.Filled.Fullscreen,
                        contentDescription = "Modo inmersivo",
                        tint = MaterialTheme.colorScheme.primary,
                        modifier = Modifier.size(17.dp),
                    )
                }
            }
        }
    }
}

@Composable
private fun HiddenPanelRevealPill(
    agentRunning: Boolean,
    liveLabel: String?,
    onReveal: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val latestReveal by rememberUpdatedState(onReveal)
    val dragThresholdPx = with(LocalDensity.current) { 12.dp.toPx() }
    var dragAccumulated by remember { mutableFloatStateOf(0f) }
    var triggered by remember { mutableStateOf(false) }

    Surface(
        onClick = onReveal,
        modifier = modifier
            .minimumInteractiveComponentSize()
            .blockUnderlyingTouches()
            .testTag("panel_reveal_handle")
            .pointerInput(Unit) {
                detectVerticalDragGestures(
                    onDragStart = {
                        dragAccumulated = 0f
                        triggered = false
                    },
                    onVerticalDrag = { _, dragAmount ->
                        dragAccumulated += dragAmount
                        if (!triggered && dragAccumulated <= -dragThresholdPx) {
                            triggered = true
                            latestReveal()
                        }
                    },
                    onDragEnd = {
                        dragAccumulated = 0f
                        triggered = false
                    },
                )
            },
        shape = RoundedCornerShape(999.dp),
        color = MaterialTheme.colorScheme.surface.copy(alpha = 0.90f),
        contentColor = MaterialTheme.colorScheme.onSurface,
        border = BorderStroke(
            1.dp,
            if (agentRunning) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outlineVariant,
        ),
        tonalElevation = 4.dp,
    ) {
        Row(
            modifier = Modifier.padding(horizontal = 12.dp, vertical = 7.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(5.dp),
        ) {
            Icon(
                imageVector = Icons.Filled.KeyboardArrowUp,
                contentDescription = "Mostrar panel del estudio",
                tint = MaterialTheme.colorScheme.primary,
                modifier = Modifier.size(16.dp),
            )
            Text(
                text = if (agentRunning && !liveLabel.isNullOrBlank()) liveLabel else "Estudio",
                style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.onSurface,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

@Composable
private fun CompactStudioDock(
    state: StudioUiState,
    vm: StudioViewModel,
    modifier: Modifier = Modifier,
) {
    Surface(
        modifier = modifier
            .blockUnderlyingTouches()
            .testTag("studio_panel_compacto"),
        shape = RoundedCornerShape(16.dp),
        color = MaterialTheme.colorScheme.surface.copy(alpha = 0.92f),
        contentColor = MaterialTheme.colorScheme.onSurface,
        border = BorderStroke(
            1.dp,
            if (state.agentRunning) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outlineVariant,
        ),
        tonalElevation = 6.dp,
    ) {
        Column(
            modifier = Modifier.padding(horizontal = 10.dp, vertical = 5.dp),
            verticalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            PanelDragControlsHeader(
                panelState = state.panelState,
                subtitle = state.agentStatusText ?: state.lastPromptStatus ?: "Describe qué juego o escena 3D crear",
                onHide = { vm.setPanelState(StudioPanelState.OCULTO) },
                onCompact = { vm.setPanelState(StudioPanelState.COMPACTO) },
                onExpand = { vm.setPanelState(StudioPanelState.EXPANDIDO) },
                onDragUp = { vm.stepPanelUp() },
                onDragDown = { vm.stepPanelDown() },
            )

            if (state.agentRunning) {
                LinearProgressIndicator(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(2.dp)
                        .clip(RoundedCornerShape(999.dp))
                        .testTag("compact_agent_progress"),
                    color = MaterialTheme.colorScheme.primary,
                    trackColor = MaterialTheme.colorScheme.surfaceVariant,
                )
            }

            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                OutlinedTextField(
                    value = state.promptInput,
                    onValueChange = { vm.updatePromptInput(it) },
                    placeholder = {
                        Text(
                            if (state.llmConfig.isConfigured) {
                                "Describe tu juego o escena 3D…"
                            } else {
                                "Describe qué construir en el viewport…"
                            },
                            style = MaterialTheme.typography.bodySmall,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    },
                    textStyle = MaterialTheme.typography.bodyMedium,
                    singleLine = true,
                    modifier = Modifier
                        .weight(1f)
                        .testTag("compact_prompt_input"),
                )
                if (state.agentRunning) {
                    FilledIconButton(
                        onClick = { vm.detenerAgenteIa() },
                        modifier = Modifier
                            .size(44.dp)
                            .minimumInteractiveComponentSize()
                            .testTag("compact_agent_stop"),
                        colors = IconButtonDefaults.filledIconButtonColors(
                            containerColor = MaterialTheme.colorScheme.error,
                            contentColor = MaterialTheme.colorScheme.onError,
                        ),
                    ) {
                        Icon(
                            imageVector = Icons.Filled.Stop,
                            contentDescription = "Detener agente IA",
                            modifier = Modifier.size(18.dp),
                        )
                    }
                } else {
                    FilledIconButton(
                        onClick = { vm.enviarPromptEstudio() },
                        enabled = state.motorConectado && !state.ocupado && state.promptInput.isNotBlank(),
                        modifier = Modifier
                            .size(44.dp)
                            .minimumInteractiveComponentSize()
                            .testTag("compact_prompt_send"),
                        colors = IconButtonDefaults.filledIconButtonColors(
                            containerColor = MaterialTheme.colorScheme.primary,
                            contentColor = MaterialTheme.colorScheme.onPrimary,
                        ),
                    ) {
                        Icon(
                            imageVector = Icons.AutoMirrored.Filled.Send,
                            contentDescription = "Enviar instrucción al director IA",
                            modifier = Modifier.size(18.dp),
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun ExpandedStudioSheetPortrait(
    state: StudioUiState,
    vm: StudioViewModel,
    targetHeight: Dp,
    modifier: Modifier = Modifier,
) {
    val animatedHeight by animateDpAsState(
        targetValue = targetHeight,
        animationSpec = spring(stiffness = Spring.StiffnessMediumLow),
        label = "studio_sheet_height",
    )

    Surface(
        modifier = modifier
            .height(animatedHeight)
            .blockUnderlyingTouches()
            .testTag("studio_panel_expandido"),
        shape = RoundedCornerShape(topStart = 16.dp, topEnd = 16.dp),
        color = MaterialTheme.colorScheme.surface.copy(alpha = 0.96f),
        contentColor = MaterialTheme.colorScheme.onSurface,
        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
        tonalElevation = 6.dp,
    ) {
        ExpandedPanelBody(state = state, vm = vm, allowHorizontalDismiss = false)
    }
}

@Composable
private fun ExpandedStudioDockLandscape(
    state: StudioUiState,
    vm: StudioViewModel,
    dockWidth: Dp,
    modifier: Modifier = Modifier,
) {
    val animatedWidth by animateDpAsState(
        targetValue = dockWidth,
        animationSpec = spring(stiffness = Spring.StiffnessMediumLow),
        label = "studio_dock_width",
    )

    Surface(
        modifier = modifier
            .width(animatedWidth)
            .fillMaxHeight()
            .blockUnderlyingTouches()
            .testTag("studio_panel_expandido"),
        shape = MaterialTheme.shapes.medium,
        color = MaterialTheme.colorScheme.surface.copy(alpha = 0.96f),
        contentColor = MaterialTheme.colorScheme.onSurface,
        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
        tonalElevation = 6.dp,
    ) {
        ExpandedPanelBody(state = state, vm = vm, allowHorizontalDismiss = true)
    }
}

@Composable
private fun ExpandedPanelBody(
    state: StudioUiState,
    vm: StudioViewModel,
    allowHorizontalDismiss: Boolean,
) {
    Column(modifier = Modifier.fillMaxSize()) {
        Box(modifier = Modifier.padding(horizontal = 10.dp, vertical = 2.dp)) {
            PanelDragControlsHeader(
                panelState = state.panelState,
                subtitle = if (state.agentRunning) {
                    state.agentStatusText ?: "Construyendo en vivo…"
                } else {
                    "Estudio en vivo · ${state.sceneNodes.size} nodos"
                },
                onHide = { vm.setPanelState(StudioPanelState.OCULTO) },
                onCompact = { vm.setPanelState(StudioPanelState.COMPACTO) },
                onExpand = { vm.setPanelState(StudioPanelState.EXPANDIDO) },
                onDragUp = { vm.stepPanelUp() },
                onDragDown = { vm.stepPanelDown() },
                allowHorizontalDismiss = allowHorizontalDismiss,
            )
        }

        if (state.agentRunning) {
            LinearProgressIndicator(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(2.dp),
                color = MaterialTheme.colorScheme.primary,
                trackColor = MaterialTheme.colorScheme.surfaceVariant,
            )
        }

        TabRow(
            selectedTabIndex = state.workspaceSubTab.ordinal,
            containerColor = MaterialTheme.colorScheme.surface,
            contentColor = MaterialTheme.colorScheme.primary,
        ) {
            WorkspaceSubTab.entries.forEach { sub ->
                Tab(
                    selected = state.workspaceSubTab == sub,
                    onClick = { vm.selectWorkspaceSubTab(sub) },
                    modifier = Modifier
                        .heightIn(min = 40.dp)
                        .testTag("workspace_subtab_${sub.name.lowercase()}"),
                    text = {
                        Text(
                            text = sub.etiqueta,
                            style = MaterialTheme.typography.labelMedium,
                            maxLines = 1,
                        )
                    },
                )
            }
        }

        Box(modifier = Modifier.weight(1f).fillMaxWidth()) {
            when (state.workspaceSubTab) {
                WorkspaceSubTab.PROMPT -> WorkspacePromptPane(state = state, vm = vm)
                WorkspaceSubTab.REGISTRO -> WorkspaceToolsLogPane(state = state)
                WorkspaceSubTab.ESCENA -> WorkspaceSceneTreePane(state = state, vm = vm)
                WorkspaceSubTab.INSPECTOR -> WorkspaceInspectorPane(state = state, vm = vm)
            }
        }
    }
}

@Composable
private fun PanelDragControlsHeader(
    panelState: StudioPanelState,
    subtitle: String,
    onHide: () -> Unit,
    onCompact: () -> Unit,
    onExpand: () -> Unit,
    onDragUp: () -> Unit,
    onDragDown: () -> Unit,
    allowHorizontalDismiss: Boolean = false,
) {
    val latestUp by rememberUpdatedState(onDragUp)
    val latestDown by rememberUpdatedState(onDragDown)
    val thresholdPx = with(LocalDensity.current) { 12.dp.toPx() }
    var dragY by remember { mutableFloatStateOf(0f) }
    var dragX by remember { mutableFloatStateOf(0f) }
    var handled by remember { mutableStateOf(false) }

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .testTag("studio_panel_drag_handle")
            .pointerInput(Unit) {
                detectVerticalDragGestures(
                    onDragStart = {
                        dragY = 0f
                        handled = false
                    },
                    onVerticalDrag = { _, dragAmount ->
                        dragY += dragAmount
                        if (!handled && dragY <= -thresholdPx) {
                            handled = true
                            latestUp()
                        } else if (!handled && dragY >= thresholdPx) {
                            handled = true
                            latestDown()
                        }
                    },
                    onDragEnd = {
                        dragY = 0f
                        handled = false
                    },
                )
            }
            .then(
                if (allowHorizontalDismiss) {
                    Modifier.pointerInput(Unit) {
                        detectHorizontalDragGestures(
                            onDragStart = {
                                dragX = 0f
                                handled = false
                            },
                            onHorizontalDrag = { _, dragAmount ->
                                dragX += dragAmount
                                if (!handled && dragX >= thresholdPx) {
                                    handled = true
                                    latestDown()
                                }
                            },
                            onDragEnd = {
                                dragX = 0f
                                handled = false
                            },
                        )
                    }
                } else {
                    Modifier
                },
            ),
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .padding(top = 3.dp, bottom = 1.dp),
            contentAlignment = Alignment.Center,
        ) {
            Box(
                modifier = Modifier
                    .size(width = 34.dp, height = 3.dp)
                    .background(
                        MaterialTheme.colorScheme.outlineVariant,
                        RoundedCornerShape(999.dp),
                    ),
            )
        }

        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween,
        ) {
            Row(
                modifier = Modifier.weight(1f),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(5.dp),
            ) {
                Icon(
                    imageVector = Icons.Filled.DragHandle,
                    contentDescription = "Arrastrar panel",
                    tint = MaterialTheme.colorScheme.primary,
                    modifier = Modifier.size(14.dp),
                )
                Text(
                    text = subtitle,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }

            Row(verticalAlignment = Alignment.CenterVertically) {
                if (panelState != StudioPanelState.OCULTO) {
                    IconButton(
                        onClick = onHide,
                        modifier = Modifier
                            .size(36.dp)
                            .minimumInteractiveComponentSize()
                            .testTag("panel_state_oculto"),
                    ) {
                        Icon(
                            imageVector = Icons.Filled.VisibilityOff,
                            contentDescription = "Ocultar panel",
                            tint = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.size(16.dp),
                        )
                    }
                }
                if (panelState == StudioPanelState.EXPANDIDO) {
                    IconButton(
                        onClick = onCompact,
                        modifier = Modifier
                            .size(36.dp)
                            .minimumInteractiveComponentSize()
                            .testTag("panel_state_compacto"),
                    ) {
                        Icon(
                            imageVector = Icons.Filled.KeyboardArrowDown,
                            contentDescription = "Contraer panel a compacto",
                            tint = MaterialTheme.colorScheme.primary,
                            modifier = Modifier.size(18.dp),
                        )
                    }
                } else {
                    IconButton(
                        onClick = onExpand,
                        modifier = Modifier
                            .size(36.dp)
                            .minimumInteractiveComponentSize()
                            .testTag("panel_state_expandido"),
                    ) {
                        Icon(
                            imageVector = Icons.Filled.KeyboardArrowUp,
                            contentDescription = "Expandir panel del estudio",
                            tint = MaterialTheme.colorScheme.primary,
                            modifier = Modifier.size(18.dp),
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun CameraRecoveryControlsBar(
    enabled: Boolean,
    hasSelectedTarget: Boolean,
    onFocusSelected: () -> Unit,
    onResetFraming: () -> Unit,
    onReferenceView: () -> Unit,
    onRecenter: () -> Unit,
    modifier: Modifier = Modifier,
) {
    Row(
        modifier = modifier
            .horizontalScroll(rememberScrollState())
            .testTag("studio_cam_recovery_bar"),
        horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.End),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        RecoveryControlPill(
            label = if (hasSelectedTarget) "Enfocar" else "Enfocar todo",
            contentDescription = "Enfocar el objeto seleccionado",
            icon = Icons.Filled.CenterFocusStrong,
            enabled = enabled,
            onClick = onFocusSelected,
            testTag = "studio_cam_focus_selected",
        )
        RecoveryControlPill(
            label = "Reencuadrar",
            contentDescription = "Restablecer el encuadre",
            icon = Icons.Filled.RestartAlt,
            enabled = enabled,
            onClick = onResetFraming,
            testTag = "studio_cam_reset_framing",
        )
        RecoveryControlPill(
            label = "Referencia",
            contentDescription = "Volver a la vista de referencia",
            icon = Icons.Filled.Home,
            enabled = enabled,
            onClick = onReferenceView,
            testTag = "studio_cam_reference_view",
        )
        RecoveryControlPill(
            label = "Centrar",
            contentDescription = "Centrar nuevamente el objeto",
            icon = Icons.Filled.FilterCenterFocus,
            enabled = enabled,
            onClick = onRecenter,
            testTag = "studio_cam_recenter",
        )
    }
}

@Composable
private fun RecoveryControlPill(
    label: String,
    contentDescription: String,
    icon: ImageVector,
    enabled: Boolean,
    onClick: () -> Unit,
    testTag: String,
) {
    Surface(
        onClick = onClick,
        enabled = enabled,
        modifier = Modifier
            .widthIn(min = 48.dp)
            .heightIn(min = 48.dp)
            .minimumInteractiveComponentSize()
            .blockUnderlyingTouches()
            .testTag(testTag),
        shape = RoundedCornerShape(999.dp),
        color = MaterialTheme.colorScheme.surface.copy(alpha = 0.90f),
        contentColor = MaterialTheme.colorScheme.onSurface,
        border = BorderStroke(
            1.dp,
            if (enabled) MaterialTheme.colorScheme.outline else MaterialTheme.colorScheme.outlineVariant,
        ),
    ) {
        Row(
            modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            Icon(
                imageVector = icon,
                contentDescription = contentDescription,
                tint = if (enabled) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.size(14.dp),
            )
            Text(
                text = label,
                style = MaterialTheme.typography.labelMedium,
                color = if (enabled) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1,
                softWrap = false,
            )
        }
    }
}

private fun Modifier.blockUnderlyingTouches(): Modifier = pointerInput(Unit) {
    awaitPointerEventScope {
        while (true) {
            awaitPointerEvent(PointerEventPass.Initial)
        }
    }
}


