package com.unboundstudio.app.ui.studio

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
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.ErrorOutline
import androidx.compose.material.icons.filled.Key
import androidx.compose.material.icons.filled.Visibility
import androidx.compose.material.icons.filled.VisibilityOff
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Slider
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.minimumInteractiveComponentSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.unboundstudio.app.R
import com.unboundstudio.app.agent.AgentToolScope
import com.unboundstudio.app.agent.LlmProviderType
import com.unboundstudio.app.ui.theme.JetBrainsMonoFontFamily
import com.unboundstudio.app.ui.theme.VertilRealmsFullLogo

@Composable
fun SettingsTab(state: StudioUiState, vm: StudioViewModel) {
    var showApiKey by remember { mutableStateOf(false) }

    Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
        LazyColumn(
            modifier = Modifier
                .fillMaxSize()
                .widthIn(max = 640.dp)
                .testTag("settings_list"),
            contentPadding = PaddingValues(12.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            item {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    Column(modifier = Modifier.weight(1f)) {
                        Text(
                            text = "Director IA y Motor",
                            style = MaterialTheme.typography.titleLarge,
                            color = MaterialTheme.colorScheme.onBackground,
                        )
                        Text(
                            text = "Proveedor BYOK y ajustes de Godot 4.8",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                    Surface(
                        onClick = { vm.selectTab(StudioTab.ESTUDIO) },
                        shape = MaterialTheme.shapes.small,
                        color = MaterialTheme.colorScheme.primaryContainer,
                        modifier = Modifier.minimumInteractiveComponentSize(),
                    ) {
                        Text(
                            text = "Volver al 3D",
                            style = MaterialTheme.typography.labelMedium,
                            color = MaterialTheme.colorScheme.onPrimaryContainer,
                            modifier = Modifier.padding(horizontal = 10.dp, vertical = 7.dp),
                        )
                    }
                }
            }

            item {
                ByokLlmConfigCard(
                    state = state,
                    vm = vm,
                    showApiKey = showApiKey,
                    onToggleShowKey = { showApiKey = !showApiKey },
                )
            }

            item {
                PlanningAndRegionCard(state = state, vm = vm)
            }

            item {
                Card(
                    colors = CardDefaults.cardColors(
                        containerColor = MaterialTheme.colorScheme.surface,
                        contentColor = MaterialTheme.colorScheme.onSurface,
                    ),
                    border = BorderStroke(1.dp, MaterialTheme.colorScheme.outline),
                ) {
                    Column(
                        modifier = Modifier.padding(12.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        Text("Rendimiento del Viewport", style = MaterialTheme.typography.titleMedium)

                        Row(
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                            modifier = Modifier.fillMaxWidth(),
                        ) {
                            listOf("low" to "Baja", "medium" to "Media", "high" to "Alta").forEach { (id, label) ->
                                FilterChip(
                                    selected = state.qualityProfile == id,
                                    onClick = { vm.aplicarCalidad(id, state.adaptiveFps, state.targetFps) },
                                    enabled = state.motorConectado,
                                    modifier = Modifier
                                        .weight(1f)
                                        .minimumInteractiveComponentSize()
                                        .testTag("quality_chip_$id"),
                                    label = { Text(label, style = MaterialTheme.typography.labelMedium) },
                                )
                            }
                        }

                        Row(
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                            modifier = Modifier.fillMaxWidth(),
                        ) {
                            listOf(30, 60).forEach { fps ->
                                FilterChip(
                                    selected = state.targetFps == fps,
                                    onClick = { vm.aplicarCalidad(state.qualityProfile, state.adaptiveFps, fps) },
                                    enabled = state.motorConectado,
                                    modifier = Modifier
                                        .weight(1f)
                                        .minimumInteractiveComponentSize()
                                        .testTag("fps_chip_$fps"),
                                    label = { Text("$fps FPS", style = MaterialTheme.typography.labelMedium) },
                                )
                            }
                        }

                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.SpaceBetween,
                        ) {
                            Column(modifier = Modifier.weight(1f)) {
                                Text("Escala adaptativa por FPS", style = MaterialTheme.typography.bodyMedium)
                                Text(
                                    "Ajusta calidad si cae bajo el objetivo",
                                    style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                )
                            }
                            Switch(
                                checked = state.adaptiveFps,
                                onCheckedChange = { vm.aplicarCalidad(state.qualityProfile, it, state.targetFps) },
                                enabled = state.motorConectado,
                                modifier = Modifier.testTag("adaptive_fps_switch"),
                            )
                        }
                    }
                }
            }

            item {
                Card(
                    colors = CardDefaults.cardColors(
                        containerColor = MaterialTheme.colorScheme.surface,
                        contentColor = MaterialTheme.colorScheme.onSurface,
                    ),
                    border = BorderStroke(1.dp, MaterialTheme.colorScheme.outline),
                ) {
                    Column(
                        modifier = Modifier.padding(12.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        Text("Buses de Audio", style = MaterialTheme.typography.titleMedium)

                        AudioBusRow(
                            label = "Música",
                            volume = state.musicVolume,
                            muted = state.musicMuted,
                            enabled = state.motorConectado,
                            onVolumeChange = {
                                vm.aplicarAudio(it, state.sfxVolume, state.uiVolume, state.musicMuted, state.sfxMuted)
                            },
                            onMuteChange = {
                                vm.aplicarAudio(state.musicVolume, state.sfxVolume, state.uiVolume, it, state.sfxMuted)
                            },
                        )

                        AudioBusRow(
                            label = "Efectos (SFX)",
                            volume = state.sfxVolume,
                            muted = state.sfxMuted,
                            enabled = state.motorConectado,
                            onVolumeChange = {
                                vm.aplicarAudio(state.musicVolume, it, state.uiVolume, state.musicMuted, state.sfxMuted)
                            },
                            onMuteChange = {
                                vm.aplicarAudio(state.musicVolume, state.sfxVolume, state.uiVolume, state.musicMuted, it)
                            },
                        )

                        AudioBusRow(
                            label = "Interfaz (UI)",
                            volume = state.uiVolume,
                            muted = false,
                            showMute = false,
                            enabled = state.motorConectado,
                            onVolumeChange = {
                                vm.aplicarAudio(state.musicVolume, state.sfxVolume, it, state.musicMuted, state.sfxMuted)
                            },
                            onMuteChange = {},
                        )
                    }
                }
            }

            item {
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
                            .padding(12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        VertilRealmsFullLogo(
                            modifier = Modifier
                                .size(76.dp)
                                .testTag("settings_brand_full_logo"),
                            contentDescription = stringResource(R.string.app_name),
                        )
                        Column(
                            modifier = Modifier.weight(1f),
                            verticalArrangement = Arrangement.spacedBy(4.dp),
                        ) {
                            Text(
                                text = stringResource(R.string.app_name),
                                style = MaterialTheme.typography.titleMedium,
                                color = MaterialTheme.colorScheme.primary,
                            )
                            Text(
                                text = stringResource(R.string.brand_tagline),
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurface,
                            )
                            Text(
                                text = "Motor: ${state.versionMotor} · Puente: ${state.versionPuente}",
                                fontFamily = JetBrainsMonoFontFamily,
                                fontSize = 11.sp,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun ByokLlmConfigCard(
    state: StudioUiState,
    vm: StudioViewModel,
    showApiKey: Boolean,
    onToggleShowKey: () -> Unit,
) {
    val cfg = state.llmConfig
    Card(
        colors = CardDefaults.cardColors(
            containerColor = MaterialTheme.colorScheme.surface,
            contentColor = MaterialTheme.colorScheme.onSurface,
        ),
        border = BorderStroke(
            1.dp,
            if (cfg.isConfigured) MaterialTheme.colorScheme.outlineVariant else MaterialTheme.colorScheme.outline,
        ),
    ) {
        Column(
            modifier = Modifier.padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Icon(
                        imageVector = Icons.Filled.Key,
                        contentDescription = null,
                        tint = MaterialTheme.colorScheme.primary,
                    )
                    Text("Orquestador IA (BYOK)", style = MaterialTheme.typography.titleMedium)
                }
                Text(
                    text = if (cfg.isConfigured) "Listo" else "Sin clave",
                    style = MaterialTheme.typography.labelMedium,
                    color = if (cfg.isConfigured) MaterialTheme.colorScheme.tertiary else MaterialTheme.colorScheme.secondary,
                )
            }

            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .horizontalScroll(rememberScrollState()),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                LlmProviderType.entries.forEach { provider ->
                    FilterChip(
                        selected = cfg.provider == provider,
                        onClick = { vm.selectLlmProvider(provider) },
                        modifier = Modifier
                            .minimumInteractiveComponentSize()
                            .testTag("byok_provider_${provider.id}"),
                        label = { Text(provider.displayName) },
                    )
                }
            }

            OutlinedTextField(
                value = cfg.apiKey,
                onValueChange = { vm.updateLlmConfig(apiKey = it) },
                label = { Text("API Key (${cfg.provider.displayName})") },
                placeholder = { Text(cfg.provider.apiKeyPlaceholder) },
                supportingText = {
                    Text(
                        if (cfg.provider == LlmProviderType.OPENROUTER) {
                            "Clave de openrouter.ai/keys (solo se guarda en tu dispositivo)"
                        } else {
                            "Se guarda solo en tu dispositivo"
                        },
                    )
                },
                singleLine = true,
                visualTransformation = if (showApiKey) VisualTransformation.None else PasswordVisualTransformation(),
                trailingIcon = {
                    IconButton(
                        onClick = onToggleShowKey,
                        modifier = Modifier.minimumInteractiveComponentSize(),
                    ) {
                        Icon(
                            imageVector = if (showApiKey) Icons.Filled.VisibilityOff else Icons.Filled.Visibility,
                            contentDescription = if (showApiKey) "Ocultar clave" else "Mostrar clave",
                        )
                    }
                },
                modifier = Modifier
                    .fillMaxWidth()
                    .testTag("byok_api_key_input"),
            )

            OutlinedTextField(
                value = cfg.model,
                onValueChange = { vm.updateLlmConfig(model = it) },
                label = { Text("Modelo (${cfg.provider.displayName})") },
                placeholder = { Text(cfg.provider.defaultModel) },
                isError = cfg.model.isBlank(),
                supportingText = {
                    Text(
                        if (cfg.model.isBlank()) {
                            "Escribe cualquier modelo o elige un preset (predeterminado: ${cfg.provider.defaultModel})"
                        } else {
                            cfg.provider.modelHint
                        },
                    )
                },
                trailingIcon = {
                    if (cfg.model.isNotEmpty()) {
                        IconButton(
                            onClick = { vm.updateLlmConfig(model = "") },
                            modifier = Modifier
                                .minimumInteractiveComponentSize()
                                .testTag("byok_model_clear_button"),
                        ) {
                            Icon(
                                imageVector = Icons.Filled.Close,
                                contentDescription = "Limpiar modelo",
                            )
                        }
                    }
                },
                singleLine = true,
                modifier = Modifier
                    .fillMaxWidth()
                    .testTag("byok_model_input"),
            )

            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text("Modelos sugeridos (predeterminado o personalizado)", style = MaterialTheme.typography.labelMedium)
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .horizontalScroll(rememberScrollState()),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    cfg.provider.suggestedModels.forEach { preset ->
                        val sanitizedTag = preset.replace("/", "_").replace(":", "_")
                        FilterChip(
                            selected = cfg.model.trim() == preset,
                            onClick = { vm.updateLlmConfig(model = preset) },
                            modifier = Modifier
                                .minimumInteractiveComponentSize()
                                .testTag("byok_model_preset_$sanitizedTag"),
                            label = {
                                Text(
                                    text = if (preset == cfg.provider.defaultModel) "$preset ★" else preset,
                                    style = MaterialTheme.typography.labelMedium,
                                )
                            },
                        )
                    }
                }
            }

            OutlinedTextField(
                value = cfg.baseUrl,
                onValueChange = { vm.updateLlmConfig(baseUrl = it) },
                label = { Text("Dirección endpoint (URL)") },
                placeholder = { Text(cfg.provider.defaultEndpoint) },
                singleLine = true,
                modifier = Modifier
                    .fillMaxWidth()
                    .testTag("byok_baseurl_input"),
            )

            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text("Herramientas expuestas al LLM", style = MaterialTheme.typography.labelMedium)
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .horizontalScroll(rememberScrollState()),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    AgentToolScope.entries.forEach { scope ->
                        FilterChip(
                            selected = cfg.toolScope == scope,
                            onClick = { vm.updateLlmConfig(toolScope = scope) },
                            modifier = Modifier
                                .minimumInteractiveComponentSize()
                                .testTag("byok_scope_${scope.id}"),
                            label = { Text(scope.label) },
                        )
                    }
                }
            }

            Column {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    Text("Límite de pasos por construcción", style = MaterialTheme.typography.bodyMedium)
                    Text(
                        "${cfg.normalizedMaxSteps()}",
                        fontFamily = JetBrainsMonoFontFamily,
                        fontSize = 12.sp,
                        color = MaterialTheme.colorScheme.primary,
                    )
                }
                Slider(
                    value = cfg.normalizedMaxSteps().toFloat(),
                    onValueChange = { vm.updateLlmConfig(maxSteps = ((it / 25f).toInt() * 25).coerceIn(50, 500)) },
                    valueRange = 50f..500f,
                )
            }

            Button(
                onClick = { vm.probarConexionLlm() },
                enabled = cfg.isConfigured && !state.testingLlmConnection,
                modifier = Modifier
                    .fillMaxWidth()
                    .minimumInteractiveComponentSize()
                    .testTag("byok_test_connection_button"),
            ) {
                if (state.testingLlmConnection) {
                    CircularProgressIndicator(
                        modifier = Modifier
                            .padding(end = 8.dp)
                            .size(16.dp),
                        strokeWidth = 2.dp,
                        color = MaterialTheme.colorScheme.onPrimary,
                    )
                    Text("Probando tool-calling…")
                } else {
                    Text("Probar conexión (tool-calling)")
                }
            }

            state.connectionTestResult?.let { res ->
                Surface(
                    shape = MaterialTheme.shapes.small,
                    color = MaterialTheme.colorScheme.background,
                    border = BorderStroke(
                        1.dp,
                        if (res.ok && res.supportsToolCalling) {
                            MaterialTheme.colorScheme.tertiary
                        } else if (res.ok) {
                            MaterialTheme.colorScheme.secondary
                        } else {
                            MaterialTheme.colorScheme.error
                        },
                    ),
                    modifier = Modifier
                        .fillMaxWidth()
                        .testTag("byok_test_result"),
                ) {
                    Row(
                        modifier = Modifier.padding(10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        Icon(
                            imageVector = if (res.ok) Icons.Filled.CheckCircle else Icons.Filled.ErrorOutline,
                            contentDescription = null,
                            tint = when {
                                res.ok && res.supportsToolCalling -> MaterialTheme.colorScheme.tertiary
                                res.ok -> MaterialTheme.colorScheme.secondary
                                else -> MaterialTheme.colorScheme.error
                            },
                        )
                        Text(
                            text = res.message,
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurface,
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun AudioBusRow(
    label: String,
    volume: Float,
    muted: Boolean,
    enabled: Boolean,
    showMute: Boolean = true,
    onVolumeChange: (Float) -> Unit,
    onMuteChange: (Boolean) -> Unit,
) {
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween,
        ) {
            Text(label, style = MaterialTheme.typography.bodyMedium)
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Text(
                    "${(volume * 100).toInt()}%",
                    fontFamily = JetBrainsMonoFontFamily,
                    fontSize = 12.sp,
                    color = MaterialTheme.colorScheme.primary,
                )
                if (showMute) {
                    Switch(
                        checked = !muted,
                        onCheckedChange = { active -> onMuteChange(!active) },
                        enabled = enabled,
                    )
                }
            }
        }
        Slider(
            value = volume,
            onValueChange = onVolumeChange,
            enabled = enabled,
            valueRange = 0f..1f,
        )
    }
}

@Composable
private fun PlanningAndRegionCard(state: StudioUiState, vm: StudioViewModel) {
    val cfg = state.llmConfig
    Card(
        colors = CardDefaults.cardColors(
            containerColor = MaterialTheme.colorScheme.surface,
            contentColor = MaterialTheme.colorScheme.onSurface,
        ),
        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outline),
    ) {
        Column(
            modifier = Modifier.padding(12.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Text("Flujo del Director y Región", style = MaterialTheme.typography.titleMedium)

            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                Column(modifier = Modifier.weight(1f)) {
                    Text("Proponer plan antes de construir", style = MaterialTheme.typography.bodyMedium)
                    Text(
                        "Muestra el diseño para aprobarlo antes de modificar Godot",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
                Switch(
                    checked = cfg.planBeforeBuild,
                    onCheckedChange = { vm.updateLlmConfig(planBeforeBuild = it) },
                    modifier = Modifier.testTag("byok_plan_before_build_switch"),
                )
            }

            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text("País (licencia de generadores 3D)", style = MaterialTheme.typography.labelMedium)
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .horizontalScroll(rememberScrollState()),
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    listOf("ES", "MX", "AR", "CO", "US", "GB", "FR").forEach { code ->
                        FilterChip(
                            selected = cfg.userCountry.equals(code, ignoreCase = true),
                            onClick = { vm.updateLlmConfig(userCountry = code) },
                            modifier = Modifier.testTag("settings_country_$code"),
                            label = { Text(code, style = MaterialTheme.typography.labelMedium) },
                        )
                    }
                }
            }
        }
    }
}
