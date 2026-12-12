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
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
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
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.unboundstudio.app.projects.GameCameraPreset
import com.unboundstudio.app.projects.GameOrientation
import com.unboundstudio.app.projects.GameQuality
import com.unboundstudio.app.projects.GameSheet
import com.unboundstudio.app.projects.StudioProject

@Composable
fun ProjectSheetDialog(
    editingProject: StudioProject?,
    defaultCountry: String,
    onDismiss: () -> Unit,
    onSave: (sheet: GameSheet, initialPrompt: String?) -> Unit,
) {
    val initial = editingProject?.sheet ?: GameSheet(pais = defaultCountry)
    var nombre by remember(editingProject?.id) { mutableStateOf(initial.nombre) }
    var orientacion by remember(editingProject?.id) { mutableStateOf(initial.orientacion) }
    var camara by remember(editingProject?.id) { mutableStateOf(initial.camara) }
    var calidad by remember(editingProject?.id) { mutableStateOf(initial.calidad) }
    var idiomasText by remember(editingProject?.id) { mutableStateOf(initial.idiomas.joinToString(", ")) }
    var pais by remember(editingProject?.id) { mutableStateOf(initial.pais) }
    var initialPrompt by remember(editingProject?.id) { mutableStateOf("") }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color.Black.copy(alpha = 0.68f))
            .statusBarsPadding()
            .navigationBarsPadding()
            .imePadding()
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = null,
                onClick = onDismiss,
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
                .widthIn(max = 520.dp)
                .heightIn(max = 620.dp)
                .clickable(
                    interactionSource = remember { MutableInteractionSource() },
                    indication = null,
                    onClick = {},
                )
                .testTag("project_sheet_dialog"),
        ) {
            Column(
                modifier = Modifier.padding(14.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Text(
                    text = if (editingProject == null) "Nuevo proyecto" else "Ficha del proyecto",
                    style = MaterialTheme.typography.titleMedium,
                )

                Column(
                    modifier = Modifier
                        .weight(1f, fill = false)
                        .verticalScroll(rememberScrollState()),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    OutlinedTextField(
                        value = nombre,
                        onValueChange = { nombre = it },
                        label = { Text("Nombre del juego") },
                        singleLine = true,
                        modifier = Modifier
                            .fillMaxWidth()
                            .testTag("project_sheet_name_input"),
                    )

                    Text("Orientación", style = MaterialTheme.typography.labelMedium)
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        GameOrientation.entries.forEach { opt ->
                            FilterChip(
                                selected = orientacion == opt,
                                onClick = { orientacion = opt },
                                modifier = Modifier
                                    .weight(1f)
                                    .testTag("project_sheet_orient_${opt.id}"),
                                label = { Text(opt.label, style = MaterialTheme.typography.labelMedium) },
                            )
                        }
                    }

                    Text("Cámara de referencia (opcional)", style = MaterialTheme.typography.labelMedium)
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .horizontalScroll(rememberScrollState()),
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        GameCameraPreset.entries.forEach { preset ->
                            FilterChip(
                                selected = camara == preset,
                                onClick = { camara = preset },
                                modifier = Modifier.testTag("project_sheet_cam_${preset.id}"),
                                label = { Text(preset.label, style = MaterialTheme.typography.labelMedium) },
                            )
                        }
                    }

                    Text("Calidad objetivo", style = MaterialTheme.typography.labelMedium)
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        GameQuality.entries.forEach { q ->
                            FilterChip(
                                selected = calidad == q,
                                onClick = { calidad = q },
                                modifier = Modifier
                                    .weight(1f)
                                    .testTag("project_sheet_quality_${q.id}"),
                                label = { Text(q.label, style = MaterialTheme.typography.labelMedium) },
                            )
                        }
                    }

                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        OutlinedTextField(
                            value = idiomasText,
                            onValueChange = { idiomasText = it },
                            label = { Text("Idiomas") },
                            singleLine = true,
                            modifier = Modifier
                                .weight(1f)
                                .testTag("project_sheet_languages_input"),
                        )
                        OutlinedTextField(
                            value = pais,
                            onValueChange = { pais = it.uppercase().take(4) },
                            label = { Text("País") },
                            singleLine = true,
                            modifier = Modifier
                                .weight(0.6f)
                                .testTag("project_sheet_country_input"),
                        )
                    }

                    if (editingProject == null) {
                        OutlinedTextField(
                            value = initialPrompt,
                            onValueChange = { initialPrompt = it },
                            label = { Text("Qué quieres crear (opcional)") },
                            placeholder = {
                                Text(
                                    "Describe tu mundo o juego sin restricciones de género",
                                    style = MaterialTheme.typography.bodySmall,
                                )
                            },
                            maxLines = 3,
                            modifier = Modifier
                                .fillMaxWidth()
                                .testTag("project_sheet_initial_prompt"),
                        )
                    }
                }

                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.End,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    TextButton(
                        onClick = onDismiss,
                        modifier = Modifier
                            .minimumInteractiveComponentSize()
                            .testTag("project_sheet_cancel_button"),
                    ) {
                        Text("Cancelar")
                    }
                    Button(
                        onClick = {
                            val langs = idiomasText.split(",")
                                .map { it.trim() }
                                .filter { it.isNotEmpty() }
                                .ifEmpty { listOf("es") }
                            onSave(
                                GameSheet(
                                    nombre = nombre.trim().ifEmpty { "Mi Juego 3D" },
                                    orientacion = orientacion,
                                    camara = camara,
                                    calidad = calidad,
                                    idiomas = langs,
                                    pais = pais.trim().ifEmpty { defaultCountry },
                                    logoTexto = nombre.trim().ifEmpty { "Mi Juego 3D" },
                                ),
                                initialPrompt.trim().takeIf { it.isNotEmpty() },
                            )
                        },
                        modifier = Modifier
                            .minimumInteractiveComponentSize()
                            .testTag("project_sheet_confirm_button"),
                    ) {
                        Text(if (editingProject == null) "Crear" else "Guardar")
                    }
                }
            }
        }
    }
}

@Composable
fun PlanApprovalCard(
    pending: PendingPlanState,
    isBusy: Boolean,
    onApprove: () -> Unit,
    onAdjust: (String) -> Unit,
    onCancel: () -> Unit,
) {
    var showAdjustInput by remember(pending.prompt) { mutableStateOf(false) }
    var adjustText by remember { mutableStateOf("") }

    Surface(
        shape = MaterialTheme.shapes.medium,
        color = MaterialTheme.colorScheme.surfaceVariant,
        contentColor = MaterialTheme.colorScheme.onSurface,
        border = BorderStroke(1.dp, MaterialTheme.colorScheme.primary.copy(alpha = 0.75f)),
        modifier = Modifier
            .fillMaxWidth()
            .testTag("plan_approval_card"),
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
                Icon(
                    imageVector = Icons.Filled.AutoAwesome,
                    contentDescription = null,
                    tint = MaterialTheme.colorScheme.primary,
                    modifier = Modifier.size(16.dp),
                )
                Text(
                    text = "Plan del Director IA (por aprobar)",
                    style = MaterialTheme.typography.titleMedium,
                    color = MaterialTheme.colorScheme.primary,
                    modifier = Modifier.weight(1f),
                )
                if (isBusy) {
                    CircularProgressIndicator(
                        modifier = Modifier.size(15.dp),
                        strokeWidth = 2.dp,
                    )
                }
            }

            Text(
                text = pending.designDoc.vision,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurface,
            )

            if (pending.designDoc.interaccionYControles.isNotBlank()) {
                Text(
                    text = "Controles: ${pending.designDoc.interaccionYControles}",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
            }

            if (pending.designDoc.mecanicasYReglas.isNotEmpty()) {
                Text(
                    text = "Mecánicas: ${pending.designDoc.mecanicasYReglas.joinToString(" · ")}",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 3,
                    overflow = TextOverflow.Ellipsis,
                )
            }

            if (pending.designDoc.criteriosAceptacion.isNotEmpty()) {
                Text(
                    text = "Verificación: ${pending.designDoc.criteriosAceptacion.joinToString(" · ")}",
                    style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.tertiary,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
            }

            if (showAdjustInput) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    OutlinedTextField(
                        value = adjustText,
                        onValueChange = { adjustText = it },
                        placeholder = { Text("Ej. Añade niebla y un puente") },
                        singleLine = true,
                        modifier = Modifier
                            .weight(1f)
                            .testTag("plan_adjust_input"),
                    )
                    Button(
                        onClick = {
                            onAdjust(adjustText)
                            adjustText = ""
                            showAdjustInput = false
                        },
                        enabled = !isBusy && adjustText.isNotBlank(),
                        contentPadding = PaddingValues(horizontal = 10.dp, vertical = 6.dp),
                        modifier = Modifier
                            .minimumInteractiveComponentSize()
                            .testTag("plan_adjust_send_button"),
                    ) {
                        Text("Aplicar", style = MaterialTheme.typography.labelMedium)
                    }
                }
            }

            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Button(
                    onClick = onApprove,
                    enabled = !isBusy,
                    contentPadding = PaddingValues(horizontal = 10.dp, vertical = 6.dp),
                    modifier = Modifier
                        .weight(1f)
                        .minimumInteractiveComponentSize()
                        .testTag("plan_approve_button"),
                ) {
                    Icon(
                        imageVector = Icons.Filled.Check,
                        contentDescription = null,
                        modifier = Modifier.size(15.dp).padding(end = 3.dp),
                    )
                    Text("Aprobar", style = MaterialTheme.typography.labelMedium)
                }

                OutlinedButton(
                    onClick = { showAdjustInput = !showAdjustInput },
                    enabled = !isBusy,
                    contentPadding = PaddingValues(horizontal = 10.dp, vertical = 6.dp),
                    modifier = Modifier
                        .minimumInteractiveComponentSize()
                        .testTag("plan_adjust_button"),
                ) {
                    Icon(
                        imageVector = Icons.Filled.Edit,
                        contentDescription = "Ajustar plan",
                        modifier = Modifier.size(15.dp).padding(end = 3.dp),
                    )
                    Text("Ajustar", style = MaterialTheme.typography.labelMedium)
                }

                TextButton(
                    onClick = onCancel,
                    enabled = !isBusy,
                    contentPadding = PaddingValues(horizontal = 8.dp, vertical = 6.dp),
                    modifier = Modifier
                        .minimumInteractiveComponentSize()
                        .testTag("plan_cancel_button"),
                ) {
                    Icon(
                        imageVector = Icons.Filled.Close,
                        contentDescription = "Descartar plan",
                        tint = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.size(15.dp),
                    )
                }
            }
        }
    }
}
