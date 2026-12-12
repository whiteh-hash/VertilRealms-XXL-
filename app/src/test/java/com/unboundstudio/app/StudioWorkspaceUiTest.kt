package com.unboundstudio.app

import androidx.activity.ComponentActivity
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeDown
import androidx.compose.ui.test.swipeUp
import com.unboundstudio.app.bridge.BridgeGateway
import com.unboundstudio.app.bridge.GodotBridgeClient
import com.unboundstudio.app.ui.studio.VertilRealmsApp
import org.json.JSONArray
import org.json.JSONObject
import java.util.concurrent.CopyOnWriteArrayList
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36], qualifiers = "w411dp-h915dp-port")
class StudioWorkspaceUiTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    private class RecordingBridgeGateway : BridgeGateway {
        val calls = CopyOnWriteArrayList<Pair<String, JSONObject>>()
        @Volatile var sandboxCreated = false

        override fun llamar(
            herramienta: String,
            args: JSONObject,
            timeoutMs: Long,
        ): GodotBridgeClient.Respuesta {
            calls.add(herramienta to args)
            if (herramienta == "node_create" && args.optString("nombre") == "VertilSandbox") {
                sandboxCreated = true
            }
            val evidencia = when (herramienta) {
                "ping" -> JSONObject()
                    .put("motor", "4.8-stable")
                    .put("version_puente", "1.0.1")

                "scene_tree_walk" -> {
                    val children = JSONArray().apply {
                        put(
                            JSONObject()
                                .put("nombre", "Main")
                                .put("clase", "Node")
                                .put("ruta", "/root/Main")
                                .put("hijos", JSONArray()),
                        )
                        if (sandboxCreated) {
                            put(
                                JSONObject()
                                    .put("nombre", "VertilSandbox")
                                    .put("clase", "Node3D")
                                    .put("ruta", "/root/VertilSandbox")
                                    .put("hijos", JSONArray()),
                            )
                        }
                    }
                    JSONObject()
                        .put("nombre", "root")
                        .put("clase", "Window")
                        .put("ruta", "/root")
                        .put("hijos", children)
                }

                "node_get_property" -> {
                    val prop = args.optString("propiedad")
                    when (prop) {
                        "position" -> JSONObject().put(
                            "valor",
                            JSONObject().put("\$type", "Vector3").put("x", 1.0).put("y", 2.0).put("z", 3.0),
                        )
                        "rotation_degrees" -> JSONObject().put(
                            "valor",
                            JSONObject().put("\$type", "Vector3").put("x", 0.0).put("y", 45.0).put("z", 0.0),
                        )
                        else -> JSONObject().put("valor", true)
                    }
                }

                else -> JSONObject().put("ok", true)
            }
            return GodotBridgeClient.Respuesta(
                ok = true,
                error = null,
                evidencia = evidencia,
                hashEstado = "abc123",
                latenciaMs = 4.2,
                json = "{\"ok\":true}",
            )
        }
    }

    private fun launchStudio(gateway: RecordingBridgeGateway = RecordingBridgeGateway()): RecordingBridgeGateway {
        composeRule.setContent {
            VertilRealmsApp(
                cliente = gateway,
                puenteListo = { true },
            )
        }
        composeRule.waitUntil(timeoutMillis = 5_000) {
            gateway.calls.any { it.first == "scene_tree_walk" }
        }
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("nav_estudio").performClick()
        composeRule.waitForIdle()
        return gateway
    }

    @Test
    fun panel_switches_between_compacto_expandido_and_oculto_preserving_godot_state() {
        val gateway = launchStudio()

        // Estado inicial en Estudio: COMPACTO con prompt rápido sobre viewport abierto
        composeRule.onNodeWithTag("studio_panel_compacto").assertIsDisplayed()
        composeRule.onNodeWithTag("compact_prompt_input").assertIsDisplayed()

        // Enviar instrucción desde modo compacto ejecuta llamadas reales en el puente
        composeRule.onNodeWithTag("compact_prompt_input").performTextInput("torre")
        composeRule.onNodeWithTag("compact_prompt_send").performClick()
        composeRule.waitUntil(timeoutMillis = 5_000) {
            gateway.calls.any { it.first == "node_set_property" }
        }
        composeRule.waitForIdle()

        // Cambiar a EXPANDIDO con control visual
        composeRule.onNodeWithTag("panel_state_expandido").performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("studio_panel_expandido").assertIsDisplayed()
        composeRule.onNodeWithTag("workspace_subtab_prompt").assertIsDisplayed()
        composeRule.onNodeWithTag("workspace_subtab_registro").assertIsDisplayed()
        composeRule.onNodeWithTag("workspace_subtab_escena").assertIsDisplayed()
        composeRule.onNodeWithTag("workspace_subtab_inspector").assertIsDisplayed()

        // Cambiar a OCULTO con control visual -> solo queda el tirador discreto
        composeRule.onNodeWithTag("panel_state_oculto").performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("panel_reveal_handle").assertIsDisplayed()
        composeRule.onNodeWithTag("studio_panel_expandido").assertDoesNotExist()
        composeRule.onNodeWithTag("studio_panel_compacto").assertDoesNotExist()

        // Recuperar panel tocando el tirador -> vuelve a COMPACTO sin reiniciar la escena
        composeRule.onNodeWithTag("panel_reveal_handle").performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("studio_panel_compacto").assertIsDisplayed()
        assertFalse(gateway.calls.any { it.first == "game_stop" })
    }

    @Test
    fun drag_gestures_transition_between_all_three_panel_states() {
        launchStudio()

        // COMPACTO -> swipeUp -> EXPANDIDO
        composeRule.onNodeWithTag("studio_panel_drag_handle").performTouchInput { swipeUp() }
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("studio_panel_expandido").assertIsDisplayed()

        // EXPANDIDO -> swipeDown -> COMPACTO
        composeRule.onNodeWithTag("studio_panel_drag_handle").performTouchInput { swipeDown() }
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("studio_panel_compacto").assertIsDisplayed()

        // COMPACTO -> swipeDown -> OCULTO
        composeRule.onNodeWithTag("studio_panel_drag_handle").performTouchInput { swipeDown() }
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("panel_reveal_handle").assertIsDisplayed()

        // OCULTO -> swipeUp -> COMPACTO
        composeRule.onNodeWithTag("panel_reveal_handle").performTouchInput { swipeUp() }
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("studio_panel_compacto").assertIsDisplayed()
    }

    @Test
    fun expanded_subtabs_prompt_registro_escena_inspector_execute_real_bridge_tools() {
        val gateway = launchStudio()
        composeRule.onNodeWithTag("panel_state_expandido").performClick()
        composeRule.waitForIdle()

        // 1. Prompt -> genera mundo streaming real en Godot
        composeRule.onNodeWithTag("workspace_prompt_input").performTextInput("mundo streaming")
        composeRule.onNodeWithTag("workspace_prompt_send_button").performClick()
        composeRule.waitUntil(timeoutMillis = 5_000) {
            gateway.calls.any { it.first == "chunk_stream_configure" }
        }
        composeRule.waitForIdle()

        // 2. Registro de herramientas -> muestra bitácora viva
        composeRule.onNodeWithTag("workspace_subtab_registro").performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("workspace_logs_list").assertIsDisplayed()
        composeRule.onNodeWithText("OK · Fase 3 World Blueprint").assertIsDisplayed()

        // 3. Escena -> muestra VertilSandbox y abre Inspector al seleccionar
        composeRule.onNodeWithTag("workspace_subtab_escena").performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("scene_node_VertilSandbox").performClick()
        composeRule.waitUntil(timeoutMillis = 5_000) {
            gateway.calls.any { it.first == "node_get_property" }
        }
        composeRule.waitForIdle()

        // 4. Inspector -> modifica propiedad real vía node_set_property
        composeRule.onNodeWithTag("workspace_inspector_content").assertIsDisplayed()
        composeRule.onNodeWithTag("inspector_visible_switch").performScrollTo().performClick()
        composeRule.onNodeWithTag("inspector_apply_button").performClick()
        composeRule.waitUntil(timeoutMillis = 5_000) {
            gateway.calls.any { it.first == "node_set_property" }
        }
        assertTrue(gateway.calls.any { it.first == "node_set_property" })
    }

    @Test
    fun immersive_mode_hides_editor_ui_preserves_running_scene_and_exits_cleanly() {
        val gateway = launchStudio()
        composeRule.onNodeWithTag("panel_state_expandido").performClick()
        composeRule.waitForIdle()

        // Arrancar escena real antes de entrar en inmersivo
        composeRule.onNodeWithTag("prompt_chip_run_showcase").performScrollTo().performClick()
        composeRule.waitUntil(timeoutMillis = 5_000) {
            gateway.calls.any { it.first == "game_run" }
        }
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("workspace_stop_scene").assertIsDisplayed()

        // Entrar en modo inmersivo -> oculta navegación y paneles sin detener la escena
        composeRule.onNodeWithTag("immersive_mode_button").performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("immersive_mode_overlay").assertIsDisplayed()
        composeRule.onNodeWithTag("immersive_exit_button").assertIsDisplayed()
        composeRule.onNodeWithTag("studio_panel_expandido").assertDoesNotExist()
        composeRule.onNodeWithTag("nav_estudio").assertDoesNotExist()
        assertFalse(gateway.calls.any { it.first == "game_stop" })

        // Salir por botón discreto -> vuelve al Estudio preservando estado expandido y escena activa
        composeRule.onNodeWithTag("immersive_exit_button").performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("studio_panel_expandido").assertIsDisplayed()
        composeRule.onNodeWithTag("workspace_stop_scene").assertIsDisplayed()

        // Re-entrar y salir con Back nativo
        composeRule.onNodeWithTag("immersive_mode_button").performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("immersive_mode_overlay").assertIsDisplayed()
        composeRule.activityRule.scenario.onActivity { activity ->
            activity.onBackPressedDispatcher.onBackPressed()
        }
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("studio_panel_expandido").assertIsDisplayed()
    }

    @Test
    @Config(qualifiers = "w840dp-h390dp-land")
    fun landscape_phone_layout_renders_studio_dock_and_immersive_controls() {
        launchStudio()

        composeRule.onNodeWithTag("studio_panel_compacto").assertIsDisplayed()
        composeRule.onNodeWithTag("immersive_mode_button").assertIsDisplayed()

        composeRule.onNodeWithTag("panel_state_expandido").performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("studio_panel_expandido").assertIsDisplayed()
        composeRule.onNodeWithTag("workspace_subtab_prompt").assertIsDisplayed()
        composeRule.onNodeWithTag("workspace_subtab_escena").assertIsDisplayed()
    }

    @Test
    fun tab_switches_preserve_studio_viewport_and_camera_controls_and_escena_without_ruta_never_crashes() {
        val gateway = object : BridgeGateway {
            val calls = CopyOnWriteArrayList<Pair<String, JSONObject>>()
            override fun llamar(herramienta: String, args: JSONObject, timeoutMs: Long): GodotBridgeClient.Respuesta {
                calls.add(herramienta to args)
                val evidencia = when (herramienta) {
                    "ping" -> JSONObject().put("motor", "4.8-stable").put("version_puente", "1.0.1")
                    "scene_tree_walk" -> JSONObject()
                        .put("nombre", "root")
                        .put("clase", "Window")
                        // Simula nodos sin campo "ruta" para validar reconstrucción segura de rutas únicas
                        .put(
                            "hijos",
                            JSONArray()
                                .put(JSONObject().put("nombre", "Principal").put("clase", "Node3D").put("hijos", JSONArray()))
                                .put(JSONObject().put("nombre", "VertilSandbox").put("clase", "Node3D").put("hijos", JSONArray())),
                        )
                    else -> JSONObject().put("ok", true)
                }
                return GodotBridgeClient.Respuesta(true, null, evidencia, "h1", 2.0, "{\"ok\":true}")
            }
        }

        composeRule.setContent {
            VertilRealmsApp(cliente = gateway, puenteListo = { true })
        }
        composeRule.waitUntil(timeoutMillis = 5_000) {
            gateway.calls.any { it.first == "scene_tree_walk" }
        }
        composeRule.waitForIdle()

        // El Estudio 3D abre por defecto con controles de cámara orbital
        composeRule.onNodeWithTag("workspace_root").assertIsDisplayed()
        composeRule.onNodeWithTag("studio_cam_focus").performClick()
        composeRule.onNodeWithTag("studio_cam_preset").performClick()
        composeRule.onNodeWithTag("studio_cam_grid").performClick()
        composeRule.waitUntil(timeoutMillis = 5_000) {
            gateway.calls.count { it.first == "studio_camera_control" } >= 3
        }

        // Cambiar a otras pestañas mantiene el viewport montado debajo del overlay
        composeRule.onNodeWithTag("nav_inicio").performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("secondary_tab_overlay").assertIsDisplayed()
        composeRule.onNodeWithTag("nav_estudio").performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("secondary_tab_overlay").assertDoesNotExist()

        // Abrir Escena aunque falte "ruta" en nodos del motor no debe crashear
        composeRule.onNodeWithTag("panel_state_expandido").performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("workspace_subtab_escena").performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("workspace_scene_list").assertIsDisplayed()
        composeRule.onNodeWithTag("scene_node_VertilSandbox").assertIsDisplayed()
    }

    @Test
    fun official_vertil_logo_and_launcher_resources_render_across_studio() {
        val context = composeRule.activity
        assertTrue(context.resources.getDrawable(R.drawable.vertil_logo_mark, context.theme) != null)
        assertTrue(context.resources.getDrawable(R.drawable.vertil_logo_full, context.theme) != null)
        assertTrue(context.resources.getDrawable(R.drawable.ic_launcher_foreground, context.theme) != null)
        assertTrue(context.resources.getDrawable(R.drawable.ic_launcher_monochrome, context.theme) != null)
        assertTrue(context.resources.getDrawable(R.mipmap.ic_launcher, context.theme) != null)
        assertTrue(context.resources.getDrawable(R.mipmap.ic_launcher_round, context.theme) != null)

        launchStudio()
        composeRule.onNodeWithTag("workspace_brand_mark").assertIsDisplayed()

        composeRule.onNodeWithTag("nav_inicio").performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("home_brand_mark").assertIsDisplayed()

        composeRule.onNodeWithTag("nav_ajustes").performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("settings_list")
            .performScrollToNode(hasTestTag("settings_brand_full_logo"))
        composeRule.onNodeWithTag("settings_brand_full_logo").assertIsDisplayed()
    }

    @Test
    fun scenes_tab_displays_cards_and_streaming_world_uses_terrain_trees_and_grass() {
        val gateway = launchStudio()

        composeRule.onNodeWithTag("nav_inicio").performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("secondary_tab_overlay").assertIsDisplayed()
        composeRule.onNodeWithTag("blueprint_fase3_world").assertIsDisplayed()
        composeRule.onNodeWithTag("blueprint_fase2_visual").assertIsDisplayed()

        composeRule.onNodeWithTag("blueprint_fase3_world").performClick()
        composeRule.waitUntil(timeoutMillis = 5_000) {
            gateway.calls.any { it.first == "multimesh_populate" && it.second.optString("shape") == "grass" }
        }
        assertTrue(gateway.calls.any { it.first == "multimesh_populate" && it.second.optString("shape") == "tree" })
        assertTrue(gateway.calls.any { it.first == "multimesh_populate" && it.second.optString("shape") == "pine" })
        assertTrue(gateway.calls.any { it.first == "multimesh_populate" && it.second.optString("shape") == "rock" })
        assertTrue(gateway.calls.any { it.first == "biome_define" && it.second.optString("id") == "pradera" })
        assertFalse(gateway.calls.any { it.first == "camera_rig_attach" })
    }
}
