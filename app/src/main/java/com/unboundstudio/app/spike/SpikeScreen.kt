package com.unboundstudio.app.spike

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.minimumInteractiveComponentSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.unboundstudio.app.R
import com.unboundstudio.app.bridge.GodotBridgeClient
import com.unboundstudio.app.ui.theme.VertilRealmsMark
import com.unboundstudio.app.ui.theme.VertilRealmsTheme
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * Pantalla del spike del puente (Fase 0, punto 4) con identidad visual VertilRealms.
 * Mide la latencia Kotlin → JNI → GodotBridge.ping() y prueba herramientas
 * reales contra el motor vivo. El motor corre detrás de este panel.
 */
@Composable
fun SpikeScreen(cliente: GodotBridgeClient, puenteListo: () -> Boolean = { true }) {
    VertilRealmsTheme {
        val scope = rememberCoroutineScope()
        var lineas by remember { mutableStateOf(listOf("Esperando primer ping...")) }
        var ocupado by remember { mutableStateOf(false) }

        fun ejecutar(bloque: suspend () -> String) {
            if (ocupado) return
            ocupado = true
            scope.launch {
                val salida = withContext(Dispatchers.IO) { bloque() }
                lineas = lineas + salida
                ocupado = false
            }
        }

        LaunchedEffect(Unit) {
            if (!puenteListo()) {
                lineas = listOf("Arrancando el motor… el ping se dispara cuando esté listo")
            }
            while (!puenteListo()) {
                delay(400)
            }
            val salida = withContext(Dispatchers.IO) { cliente.ping().resumen() }
            lineas = listOf(salida)
        }

        Box(
            modifier = Modifier
                .fillMaxSize()
                .windowInsetsPadding(WindowInsets.safeDrawing),
        ) {
            Surface(
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .fillMaxWidth()
                    .widthIn(max = 640.dp)
                    .navigationBarsPadding()
                    .padding(horizontal = 12.dp, vertical = 8.dp),
                shape = MaterialTheme.shapes.large,
                color = MaterialTheme.colorScheme.surface.copy(alpha = 0.94f),
                border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
                tonalElevation = 6.dp,
            ) {
                Column(
                    modifier = Modifier.padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        VertilRealmsMark(
                            modifier = Modifier.size(36.dp),
                            contentDescription = stringResource(R.string.app_name),
                        )
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = stringResource(R.string.app_name),
                                style = MaterialTheme.typography.titleMedium,
                                color = MaterialTheme.colorScheme.primary,
                            )
                            Text(
                                text = stringResource(R.string.brand_tagline),
                                style = MaterialTheme.typography.labelMedium,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                    }

                    Row(
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        modifier = Modifier.fillMaxWidth(),
                    ) {
                        Button(
                            onClick = { ejecutar { cliente.ping().resumen() } },
                            modifier = Modifier
                                .weight(1f)
                                .minimumInteractiveComponentSize()
                                .testTag("spike_ping_button"),
                            contentPadding = PaddingValues(horizontal = 8.dp, vertical = 10.dp),
                        ) {
                            Text("Ping", maxLines = 1, overflow = TextOverflow.Ellipsis)
                        }
                        FilledTonalButton(
                            onClick = {
                                ejecutar {
                                    val tiempos = mutableListOf<Double>()
                                    repeat(10) { tiempos.add(cliente.ping("t$it").latenciaMs) }
                                    tiempos.sort()
                                    "Latencia ping x10 — media %.2f ms · mín %.2f · máx %.2f"
                                        .format(tiempos.average(), tiempos.first(), tiempos.last())
                                }
                            },
                            modifier = Modifier
                                .weight(1f)
                                .minimumInteractiveComponentSize()
                                .testTag("spike_latency_button"),
                            colors = ButtonDefaults.filledTonalButtonColors(
                                containerColor = MaterialTheme.colorScheme.surfaceVariant,
                                contentColor = MaterialTheme.colorScheme.onSurface,
                            ),
                            contentPadding = PaddingValues(horizontal = 8.dp, vertical = 10.dp),
                        ) {
                            Text("Latencia x10", maxLines = 1, overflow = TextOverflow.Ellipsis)
                        }
                        FilledTonalButton(
                            onClick = {
                                ejecutar {
                                    val r = cliente.llamar("list_allowed_apis")
                                    r.resumen() + " · lista negra: " +
                                        (r.evidencia?.optJSONArray("lista_negra")?.unir(", ") ?: "?")
                                }
                            },
                            modifier = Modifier
                                .weight(1f)
                                .minimumInteractiveComponentSize()
                                .testTag("spike_allowed_apis_button"),
                            colors = ButtonDefaults.filledTonalButtonColors(
                                containerColor = MaterialTheme.colorScheme.surfaceVariant,
                                contentColor = MaterialTheme.colorScheme.onSurface,
                            ),
                            contentPadding = PaddingValues(horizontal = 8.dp, vertical = 10.dp),
                        ) {
                            Text("APIs", maxLines = 1, overflow = TextOverflow.Ellipsis)
                        }
                    }

                    Row(
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        modifier = Modifier.fillMaxWidth(),
                    ) {
                        FilledTonalButton(
                            onClick = {
                                ejecutar {
                                    val r = cliente.llamar(
                                        "classdb_list",
                                        org.json.JSONObject().put("filtro", "CharacterBody"),
                                    )
                                    "classdb_list(CharacterBody): " +
                                        (r.evidencia?.optJSONArray("clases")?.unir(", ") ?: r.error ?: "?")
                                }
                            },
                            modifier = Modifier
                                .weight(1f)
                                .minimumInteractiveComponentSize()
                                .testTag("spike_classdb_button"),
                            colors = ButtonDefaults.filledTonalButtonColors(
                                containerColor = MaterialTheme.colorScheme.surfaceVariant,
                                contentColor = MaterialTheme.colorScheme.onSurface,
                            ),
                            contentPadding = PaddingValues(horizontal = 8.dp, vertical = 10.dp),
                        ) {
                            Text("classdb_list", maxLines = 1, overflow = TextOverflow.Ellipsis)
                        }
                        FilledTonalButton(
                            onClick = {
                                ejecutar {
                                    val crear = cliente.llamar(
                                        "node_create",
                                        org.json.JSONObject()
                                            .put("padre", "/root")
                                            .put("clase", "Label")
                                            .put("nombre", "NodoDelSpike"),
                                    )
                                    val borrar = cliente.llamar(
                                        "node_delete",
                                        org.json.JSONObject().put("ruta", "/root/NodoDelSpike"),
                                    )
                                    "node_create+delete: crear ${crear.ok} (${crear.evidencia?.optString("ruta", "?")}) · borrar ${borrar.ok}"
                                }
                            },
                            modifier = Modifier
                                .weight(1f)
                                .minimumInteractiveComponentSize()
                                .testTag("spike_node_create_button"),
                            colors = ButtonDefaults.filledTonalButtonColors(
                                containerColor = MaterialTheme.colorScheme.surfaceVariant,
                                contentColor = MaterialTheme.colorScheme.onSurface,
                            ),
                            contentPadding = PaddingValues(horizontal = 8.dp, vertical = 10.dp),
                        ) {
                            Text("node_create", maxLines = 1, overflow = TextOverflow.Ellipsis)
                        }
                        FilledTonalButton(
                            onClick = {
                                ejecutar {
                                    val r = cliente.llamar("game_errors")
                                    "game_errors: total ${r.evidencia?.optInt("total", -1)}"
                                }
                            },
                            modifier = Modifier
                                .weight(1f)
                                .minimumInteractiveComponentSize()
                                .testTag("spike_errors_button"),
                            colors = ButtonDefaults.filledTonalButtonColors(
                                containerColor = MaterialTheme.colorScheme.surfaceVariant,
                                contentColor = MaterialTheme.colorScheme.onSurface,
                            ),
                            contentPadding = PaddingValues(horizontal = 8.dp, vertical = 10.dp),
                        ) {
                            Text("game_errors", maxLines = 1, overflow = TextOverflow.Ellipsis)
                        }
                    }

                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .heightIn(min = 56.dp, max = 148.dp)
                            .background(
                                MaterialTheme.colorScheme.background,
                                RoundedCornerShape(10.dp),
                            )
                            .verticalScroll(rememberScrollState())
                            .padding(10.dp),
                    ) {
                        for (linea in lineas.takeLast(12)) {
                            Text(
                                text = linea,
                                fontSize = 12.sp,
                                lineHeight = 16.sp,
                                fontFamily = FontFamily.Monospace,
                                color = MaterialTheme.colorScheme.onSurface,
                            )
                        }
                    }
                }
            }
        }
    }
}

private fun GodotBridgeClient.Respuesta.resumen(): String = if (ok) {
    "ping ok — ${String.format("%.2f", latenciaMs)} ms · ${evidencia?.optString("motor", "?")} · puente ${evidencia?.optString("version_puente", "?")}"
} else {
    "ERROR: $error"
}

private fun org.json.JSONArray.unir(separador: String): String {
    val partes = mutableListOf<String>()
    for (i in 0 until length()) partes.add(optString(i))
    return partes.joinToString(separador)
}
