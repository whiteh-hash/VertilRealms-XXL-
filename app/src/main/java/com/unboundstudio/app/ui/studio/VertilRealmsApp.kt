package com.unboundstudio.app.ui.studio

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Build
import androidx.compose.material.icons.filled.CloseFullscreen
import androidx.compose.material.icons.filled.Explore
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Storefront
import androidx.compose.material.icons.outlined.Build
import androidx.compose.material.icons.outlined.Explore
import androidx.compose.material.icons.outlined.Home
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material.icons.outlined.Storefront
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.NavigationBarItemDefaults
import androidx.compose.material3.NavigationRail
import androidx.compose.material3.NavigationRailItem
import androidx.compose.material3.NavigationRailItemDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.minimumInteractiveComponentSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.unboundstudio.app.R
import androidx.lifecycle.viewmodel.compose.viewModel
import com.unboundstudio.app.agent.LlmProviderClient
import com.unboundstudio.app.agent.LlmSettingsRepository
import com.unboundstudio.app.assets.AssetCacheRepository
import com.unboundstudio.app.assets.AssetStoreClient
import com.unboundstudio.app.bridge.BridgeGateway
import com.unboundstudio.app.projects.ProjectRepository
import com.unboundstudio.app.ui.theme.VertilRealmsMark
import com.unboundstudio.app.ui.theme.VertilRealmsTheme

@Composable
fun VertilRealmsApp(
    cliente: BridgeGateway,
    puenteListo: () -> Boolean,
    settingsStore: LlmSettingsRepository? = null,
    llmClient: LlmProviderClient = LlmProviderClient(),
    projectStore: ProjectRepository? = null,
    assetCacheStore: AssetCacheRepository? = null,
    assetStoreClient: AssetStoreClient = AssetStoreClient(),
) {
    val vm: StudioViewModel = viewModel(
        factory = StudioViewModelFactory(
            cliente = cliente,
            puenteListo = puenteListo,
            settingsStore = settingsStore,
            llmClient = llmClient,
            projectStore = projectStore,
            assetCacheStore = assetCacheStore,
            assetStoreClient = assetStoreClient,
        ),
    )
    val state by vm.uiState.collectAsStateWithLifecycle()

    val view = LocalView.current
    DisposableEffect(state.immersiveMode, view) {
        val activity = view.context.findActivity()
        val window = activity?.window
        if (window != null) {
            val controller = WindowCompat.getInsetsController(window, view)
            controller.systemBarsBehavior =
                WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            if (state.immersiveMode) {
                controller.hide(WindowInsetsCompat.Type.systemBars())
            } else {
                controller.show(WindowInsetsCompat.Type.systemBars())
            }
        }
        onDispose {
            val restoreWindow = view.context.findActivity()?.window
            if (restoreWindow != null && state.immersiveMode) {
                WindowCompat.getInsetsController(restoreWindow, view)
                    .show(WindowInsetsCompat.Type.systemBars())
            }
        }
    }

    VertilRealmsTheme {
        BackHandler(enabled = state.showProjectSheetDialog || state.immersiveMode || state.activeTab != StudioTab.ESTUDIO) {
            when {
                state.showProjectSheetDialog -> vm.cerrarDialogoFicha()
                state.immersiveMode -> vm.setImmersiveMode(false)
                else -> vm.selectTab(StudioTab.ESTUDIO)
            }
        }

        if (state.immersiveMode) {
            // Modo Inmersivo: oculta navegación y herramientas para observar o jugar en Godot a pantalla completa.
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .statusBarsPadding()
                    .navigationBarsPadding()
                    .padding(10.dp)
                    .testTag("immersive_mode_overlay"),
            ) {
                Surface(
                    onClick = { vm.setImmersiveMode(false) },
                    modifier = Modifier
                        .align(Alignment.TopEnd)
                        .minimumInteractiveComponentSize()
                        .testTag("immersive_exit_button"),
                    shape = MaterialTheme.shapes.small,
                    color = MaterialTheme.colorScheme.surface.copy(alpha = 0.92f),
                    contentColor = MaterialTheme.colorScheme.onSurface,
                    border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
                ) {
                    Row(
                        modifier = Modifier.padding(horizontal = 10.dp, vertical = 8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(5.dp),
                    ) {
                        Icon(
                            imageVector = Icons.Filled.CloseFullscreen,
                            contentDescription = "Salir del modo inmersivo",
                            tint = MaterialTheme.colorScheme.primary,
                            modifier = Modifier.size(16.dp),
                        )
                        Text(
                            text = "Salir inmersivo",
                            style = MaterialTheme.typography.labelMedium,
                            color = MaterialTheme.colorScheme.onSurface,
                        )
                    }
                }
            }
            return@VertilRealmsTheme
        }

        BoxWithConstraints(modifier = Modifier.fillMaxSize()) {
            val isWide = maxWidth >= 600.dp || maxWidth > maxHeight

            if (isWide) {
                Row(modifier = Modifier.fillMaxSize()) {
                    NavigationRail(
                        containerColor = MaterialTheme.colorScheme.surface,
                        contentColor = MaterialTheme.colorScheme.onSurface,
                        header = {
                            VertilRealmsMark(
                                modifier = Modifier
                                    .padding(vertical = 8.dp)
                                    .size(34.dp)
                                    .testTag("rail_brand_mark"),
                                contentDescription = stringResource(R.string.app_name),
                            )
                        },
                    ) {
                        StudioTab.entries.forEach { tab ->
                            val selected = state.activeTab == tab
                            NavigationRailItem(
                                selected = selected,
                                onClick = { vm.selectTab(tab) },
                                modifier = Modifier.testTag("nav_${tab.name.lowercase()}"),
                                icon = { TabIcon(tab = tab, selected = selected) },
                                label = { Text(tab.etiqueta, style = MaterialTheme.typography.labelMedium) },
                                colors = NavigationRailItemDefaults.colors(
                                    selectedIconColor = MaterialTheme.colorScheme.primary,
                                    selectedTextColor = MaterialTheme.colorScheme.primary,
                                    indicatorColor = MaterialTheme.colorScheme.primaryContainer,
                                    unselectedIconColor = MaterialTheme.colorScheme.onSurfaceVariant,
                                    unselectedTextColor = MaterialTheme.colorScheme.onSurfaceVariant,
                                ),
                            )
                        }
                    }
                    Box(
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxHeight()
                            .statusBarsPadding()
                            .navigationBarsPadding(),
                    ) {
                        PersistentStudioViewportLayer(state = state, vm = vm)
                    }
                }
            } else {
                Column(modifier = Modifier.fillMaxSize()) {
                    Box(
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxWidth()
                            .statusBarsPadding(),
                    ) {
                        PersistentStudioViewportLayer(state = state, vm = vm)
                    }
                    CompactStudioBottomBar(
                        activeTab = state.activeTab,
                        onSelectTab = { vm.selectTab(it) },
                    )
                }
            }
        }

        if (state.showProjectSheetDialog) {
            ProjectSheetDialog(
                editingProject = state.editingProjectForSheet,
                defaultCountry = state.llmConfig.userCountry,
                onDismiss = { vm.cerrarDialogoFicha() },
                onSave = { sheet, initialPrompt ->
                    val editing = state.editingProjectForSheet
                    if (editing == null) {
                        vm.crearProyectoDesdeFicha(sheet, initialPrompt)
                    } else {
                        vm.actualizarFichaProyecto(editing.id, sheet)
                    }
                },
            )
        }
    }
}

@Composable
private fun PersistentStudioViewportLayer(state: StudioUiState, vm: StudioViewModel) {
    // WorkspaceTab permanece siempre montado sobre GodotFragment para nunca cerrar ni perder el viewport 3D.
    Box(modifier = Modifier.fillMaxSize()) {
        WorkspaceTab(state = state, vm = vm)

        if (state.activeTab != StudioTab.ESTUDIO) {
            Surface(
                modifier = Modifier
                    .fillMaxSize()
                    .pointerInput(Unit) {
                        awaitPointerEventScope {
                            while (true) {
                                awaitPointerEvent(PointerEventPass.Initial)
                            }
                        }
                    }
                    .testTag("secondary_tab_overlay"),
                color = MaterialTheme.colorScheme.background,
                contentColor = MaterialTheme.colorScheme.onBackground,
            ) {
                when (state.activeTab) {
                    StudioTab.INICIO -> HomeTab(state = state, vm = vm)
                    StudioTab.ASSETS -> AssetStoreTab(state = state, vm = vm)
                    StudioTab.HERRAMIENTAS -> ToolsLabTab(state = state, vm = vm)
                    StudioTab.AJUSTES -> SettingsTab(state = state, vm = vm)
                    StudioTab.ESTUDIO -> Unit
                }
            }
        }
    }
}

@Composable
private fun CompactStudioBottomBar(
    activeTab: StudioTab,
    onSelectTab: (StudioTab) -> Unit,
) {
    Surface(
        modifier = Modifier.pointerInput(Unit) {
            awaitPointerEventScope {
                while (true) {
                    awaitPointerEvent(PointerEventPass.Initial)
                }
            }
        },
        color = MaterialTheme.colorScheme.surface,
        contentColor = MaterialTheme.colorScheme.onSurface,
        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outline.copy(alpha = 0.65f)),
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .navigationBarsPadding()
                .padding(horizontal = 6.dp, vertical = 2.dp),
            horizontalArrangement = Arrangement.SpaceEvenly,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            StudioTab.entries.forEach { tab ->
                val selected = activeTab == tab
                val tint = if (selected) {
                    MaterialTheme.colorScheme.primary
                } else {
                    MaterialTheme.colorScheme.onSurfaceVariant
                }
                Surface(
                    onClick = { onSelectTab(tab) },
                    modifier = Modifier
                        .weight(1f)
                        .minimumInteractiveComponentSize()
                        .testTag("nav_${tab.name.lowercase()}"),
                    shape = MaterialTheme.shapes.small,
                    color = if (selected) {
                        MaterialTheme.colorScheme.primaryContainer.copy(alpha = 0.7f)
                    } else {
                        Color.Transparent
                    },
                ) {
                    Column(
                        modifier = Modifier.padding(vertical = 4.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(2.dp),
                    ) {
                        TabIcon(tab = tab, selected = selected, tint = tint)
                        Text(
                            text = tab.etiqueta,
                            style = MaterialTheme.typography.labelMedium,
                            fontSize = 10.sp,
                            color = tint,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            softWrap = false,
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun TabIcon(tab: StudioTab, selected: Boolean, tint: Color = Color.Unspecified) {
    val icon = when (tab) {
        StudioTab.ESTUDIO -> if (selected) Icons.Filled.Explore else Icons.Outlined.Explore
        StudioTab.INICIO -> if (selected) Icons.Filled.Home else Icons.Outlined.Home
        StudioTab.ASSETS -> if (selected) Icons.Filled.Storefront else Icons.Outlined.Storefront
        StudioTab.HERRAMIENTAS -> if (selected) Icons.Filled.Build else Icons.Outlined.Build
        StudioTab.AJUSTES -> if (selected) Icons.Filled.Settings else Icons.Outlined.Settings
    }
    Icon(
        imageVector = icon,
        contentDescription = tab.etiqueta,
        tint = tint,
        modifier = Modifier.size(18.dp),
    )
}

private tailrec fun Context.findActivity(): Activity? = when (this) {
    is Activity -> this
    is ContextWrapper -> baseContext.findActivity()
    else -> null
}
