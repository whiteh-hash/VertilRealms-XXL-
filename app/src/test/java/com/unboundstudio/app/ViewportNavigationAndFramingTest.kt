package com.unboundstudio.app

import android.content.Context
import android.os.SystemClock
import android.view.MotionEvent
import android.view.ViewGroup
import androidx.activity.ComponentActivity
import androidx.compose.ui.test.assertHeightIsAtLeast
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertWidthIsAtLeast
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.unit.dp
import androidx.test.core.app.ApplicationProvider
import com.unboundstudio.app.agent.AgentEvent
import com.unboundstudio.app.agent.AgentOrchestrator
import com.unboundstudio.app.agent.LlmConfig
import com.unboundstudio.app.agent.LlmProviderClient
import com.unboundstudio.app.agent.LlmProviderType
import com.unboundstudio.app.agent.LlmTransport
import com.unboundstudio.app.agent.TransportResponse
import com.unboundstudio.app.assets.AssetKind
import com.unboundstudio.app.assets.AssetSource
import com.unboundstudio.app.assets.AssetStoreClient
import com.unboundstudio.app.assets.CatalogAsset
import com.unboundstudio.app.assets.FileAssetCacheStore
import com.unboundstudio.app.assets.ResourceCategory
import com.unboundstudio.app.bridge.BridgeGateway
import com.unboundstudio.app.bridge.GodotBridgeClient
import com.unboundstudio.app.projects.FileProjectStore
import com.unboundstudio.app.ui.studio.StudioTab
import com.unboundstudio.app.ui.studio.StudioViewModel
import com.unboundstudio.app.ui.studio.VertilRealmsApp
import java.io.File
import java.util.concurrent.CopyOnWriteArrayList
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.test.runTest
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowLooper

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36], qualifiers = "w411dp-h915dp-port")
class ViewportNavigationAndFramingTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    @Before
    fun cleanDirs() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        File(context.filesDir, "vertil_assets").deleteRecursively()
        File(context.filesDir, "vertil_projects").deleteRecursively()
        File(context.filesDir, "unbound/assets").deleteRecursively()
    }

    private class RecordingCameraBridge : BridgeGateway {
        val calls = CopyOnWriteArrayList<Pair<String, JSONObject>>()

        override fun llamar(
            herramienta: String,
            args: JSONObject,
            timeoutMs: Long,
        ): GodotBridgeClient.Respuesta {
            calls.add(herramienta to args)
            val evidencia = when (herramienta) {
                "ping" -> JSONObject().put("motor", "4.8-stable").put("version_puente", "1.0.1")
                "scene_tree_walk" -> JSONObject()
                    .put("nombre", "root")
                    .put("clase", "Window")
                    .put("ruta", "/root")
                    .put(
                        "hijos",
                        JSONArray().put(
                            JSONObject()
                                .put("nombre", "VertilSandbox")
                                .put("clase", "Node3D")
                                .put("ruta", "/root/VertilSandbox")
                                .put(
                                    "hijos",
                                    JSONArray().put(
                                        JSONObject()
                                            .put("nombre", "SillaClasica")
                                            .put("clase", "Node3D")
                                            .put("ruta", "/root/VertilSandbox/SillaClasica")
                                            .put("hijos", JSONArray()),
                                    ),
                                ),
                        ),
                    )

                "node_get_property" -> JSONObject().put(
                    "valor",
                    JSONObject().put("\$type", "Vector3").put("x", 0.0).put("y", 0.0).put("z", 0.0),
                )

                "asset_classify_and_inspect" -> JSONObject()
                    .put("resource_category", "geometry_model")
                    .put("resource_subtype", "mesh_3d")
                    .put("meshes", 1)
                    .put("vertices", 24)
                    .put("triangles", 12)

                "asset_import_universal", "asset_import_gltf" -> {
                    val nombre = args.optString("nombre", "Modelo3D").ifBlank { "Modelo3D" }
                    JSONObject()
                        .put("nodo", "/root/VertilSandbox/$nombre")
                        .put("ruta", args.optString("ruta"))
                        .put("meshes", 1)
                        .put("triangles", 12)
                        .put(
                            "global_aabb",
                            JSONObject()
                                .put("has_bounds", true)
                                .put("width_m", 0.65)
                                .put("height_m", 0.95)
                                .put("depth_m", 0.65),
                        )
                }

                else -> JSONObject().put("ok", true)
            }
            return GodotBridgeClient.Respuesta(
                ok = true,
                error = null,
                evidencia = evidencia,
                hashEstado = "cam_${calls.size}",
                latenciaMs = 2.1,
                json = "{\"ok\":true}",
            )
        }
    }

    @Test
    fun recovery_controls_meet_touch_target_and_dispatch_exact_camera_commands() {
        val bridge = RecordingCameraBridge()
        composeRule.setContent {
            VertilRealmsApp(
                cliente = bridge,
                puenteListo = { true },
            )
        }
        composeRule.waitUntil(timeoutMillis = 5_000) {
            bridge.calls.any { it.first == "scene_tree_walk" }
        }
        composeRule.waitForIdle()

        // Barra visible y con áreas táctiles >= 48dp para todos los controles de recuperación
        val recoveryTags = listOf(
            "studio_cam_focus_selected",
            "studio_cam_reset_framing",
            "studio_cam_reference_view",
            "studio_cam_recenter",
        )
        recoveryTags.forEach { tag ->
            composeRule.onNodeWithTag(tag)
                .performScrollTo()
                .assertIsDisplayed()
                .assertWidthIsAtLeast(48.dp)
                .assertHeightIsAtLeast(48.dp)
        }

        // Seleccionar un nodo en Escena para probar "Enfocar seleccionado" y el botón del Inspector
        composeRule.onNodeWithTag("panel_state_expandido").performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("workspace_subtab_escena").performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("scene_node_SillaClasica").performClick()
        composeRule.waitUntil(timeoutMillis = 5_000) {
            bridge.calls.any { it.first == "node_get_property" }
        }
        composeRule.waitForIdle()

        // Botón Enfocar en el Inspector
        composeRule.onNodeWithTag("inspector_focus_button").assertIsDisplayed().performClick()
        composeRule.waitUntil(timeoutMillis = 5_000) {
            bridge.calls.any {
                it.first == "studio_camera_control" &&
                    it.second.optString("accion") == "focus" &&
                    it.second.optString("ruta") == "/root/VertilSandbox/SillaClasica"
            }
        }

        bridge.calls.clear()
        composeRule.onNodeWithTag("studio_cam_focus_selected").performScrollTo().performClick()
        composeRule.onNodeWithTag("studio_cam_reset_framing").performScrollTo().performClick()
        composeRule.onNodeWithTag("studio_cam_reference_view").performScrollTo().performClick()
        composeRule.onNodeWithTag("studio_cam_recenter").performScrollTo().performClick()

        composeRule.waitUntil(timeoutMillis = 5_000) {
            bridge.calls.count { it.first == "studio_camera_control" } >= 4
        }
        val camCalls = bridge.calls.filter { it.first == "studio_camera_control" }.map { it.second }
        assertTrue(camCalls.any { it.optString("accion") == "focus" && it.optString("ruta") == "/root/VertilSandbox/SillaClasica" && it.optString("source") == "user" })
        assertTrue(camCalls.any { it.optString("accion") == "reset_framing" && it.optString("ruta") == "/root/VertilSandbox/SillaClasica" && it.optString("source") == "user" })
        assertTrue(camCalls.any { it.optString("accion") == "reference_view" && it.optString("source") == "user" })
        assertTrue(camCalls.any { it.optString("accion") == "recenter" && it.optString("ruta") == "/root/VertilSandbox/SillaClasica" && it.optString("source") == "user" })
    }

    @Test
    fun manual_3d_model_import_incorporates_into_scene_tree_and_auto_frames_imported_node() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val bridge = RecordingCameraBridge()
        val vm = StudioViewModel(
            cliente = bridge,
            puenteListo = { true },
            projectStore = FileProjectStore(context),
            assetCacheStore = FileAssetCacheStore(context),
            assetStoreClient = AssetStoreClient(),
        )

        val waitStart = System.currentTimeMillis()
        while (!vm.uiState.value.motorConectado && System.currentTimeMillis() - waitStart < 3_000) {
            ShadowLooper.idleMainLooper()
            Thread.sleep(15)
        }
        assertTrue(vm.uiState.value.motorConectado)

        // Simular importación manual de un archivo físico .obj (silla 3D)
        val objBytes = (
            "v 0 0 0\nv 0.5 0 0\nv 0.5 0.9 0\nv 0 0.9 0\n" +
                "f 1 2 3\nf 1 3 4\n"
            ).toByteArray()

        vm.selectTab(StudioTab.ASSETS)
        vm.importarArchivoLocal("silla_estudio.obj", objBytes)

        val deadline = System.currentTimeMillis() + 4_000
        while (System.currentTimeMillis() < deadline) {
            ShadowLooper.idleMainLooper()
            val focused = bridge.calls.any {
                it.first == "studio_camera_control" &&
                    it.second.optString("accion") == "focus" &&
                    it.second.optString("ruta").contains("silla", ignoreCase = true)
            }
            if (focused && vm.uiState.value.activeTab == StudioTab.ESTUDIO) break
            Thread.sleep(20)
        }

        val importCall = bridge.calls.firstOrNull { it.first == "asset_import_universal" }
        assertTrue("Debe incorporar el modelo al SceneTree real", importCall != null)
        assertEquals("/root/VertilSandbox", importCall!!.second.optString("padre"))

        val focusCall = bridge.calls.lastOrNull { it.first == "studio_camera_control" && it.second.optString("accion") == "focus" }
        assertTrue("Debe encuadrar automáticamente el nodo recién importado", focusCall != null)
        assertTrue(focusCall!!.second.optString("ruta").startsWith("/root/VertilSandbox/"))
        assertEquals("user", focusCall.second.optString("source"))
        assertEquals(StudioTab.ESTUDIO, vm.uiState.value.activeTab)

        // Probar también importación de un modelo GLB desde colección ya descargada
        bridge.calls.clear()
        val glbAsset = CatalogAsset(
            id = "vehiculo_test",
            slug = "vehiculo_deportivo",
            source = AssetSource.POLY_HAVEN,
            kind = AssetKind.MODEL_3D,
            title = "Vehículo Deportivo",
            author = "Test",
            license = "CC0",
            sourceUrl = "https://example.org",
            godotEntryPath = "user://unbound/assets/vehiculo.glb",
            isCached = true,
            resourceCategory = ResourceCategory.GEOMETRY_MODEL,
        )
        vm.importarAssetEnEscena(glbAsset)

        val deadline2 = System.currentTimeMillis() + 4_000
        while (System.currentTimeMillis() < deadline2) {
            ShadowLooper.idleMainLooper()
            if (bridge.calls.any { it.first == "studio_camera_control" && it.second.optString("ruta") == "/root/VertilSandbox/vehiculo_deportivo" }) {
                break
            }
            Thread.sleep(20)
        }
        assertTrue(
            bridge.calls.any {
                it.first == "studio_camera_control" &&
                    it.second.optString("accion") == "focus" &&
                    it.second.optString("ruta") == "/root/VertilSandbox/vehiculo_deportivo"
            },
        )
    }

    @Test
    fun ai_orchestrator_tags_camera_control_requests_with_ai_source() = runTest {
        val bridge = RecordingCameraBridge()
        var turn = 0
        val transport = object : LlmTransport {
            override fun postJson(url: String, headers: Map<String, String>, jsonBody: String): TransportResponse {
                turn++
                return if (turn == 1) {
                    TransportResponse(
                        200,
                        JSONObject().put(
                            "candidates",
                            JSONArray().put(
                                JSONObject().put(
                                    "content",
                                    JSONObject().put(
                                        "parts",
                                        JSONArray().put(
                                            JSONObject().put(
                                                "functionCall",
                                                JSONObject()
                                                    .put("name", "studio_camera_control")
                                                    .put(
                                                        "args",
                                                        JSONObject()
                                                            .put("accion", "focus")
                                                            .put("ruta", "/root/VertilSandbox/SillaClasica"),
                                                    ),
                                            ),
                                        ),
                                    ),
                                ),
                            ),
                        ).toString(),
                        true,
                    )
                } else {
                    TransportResponse(
                        200,
                        JSONObject().put(
                            "candidates",
                            JSONArray().put(
                                JSONObject().put(
                                    "content",
                                    JSONObject().put(
                                        "parts",
                                        JSONArray().put(JSONObject().put("text", "Encuadre IA solicitado.")),
                                    ),
                                ),
                            ),
                        ).toString(),
                        true,
                    )
                }
            }
        }

        val events = AgentOrchestrator(bridge, LlmProviderClient(transport)).run(
            "Crea y enfoca una silla",
            LlmConfig(provider = LlmProviderType.GEMINI, apiKey = "gk-test", model = "gemini-2.5-flash"),
        ).toList()

        assertTrue(events.any { it is AgentEvent.Completed })
        val camCall = bridge.calls.firstOrNull { it.first == "studio_camera_control" }
        assertTrue(camCall != null)
        assertEquals("ai", camCall!!.second.optString("source"))
        assertEquals("/root/VertilSandbox/SillaClasica", camCall.second.optString("ruta"))
    }

    @Test
    fun compose_viewport_center_passes_touches_to_godot_while_panels_intercept_them() {
        val bridge = RecordingCameraBridge()
        composeRule.setContent {
            VertilRealmsApp(
                cliente = bridge,
                puenteListo = { true },
            )
        }
        composeRule.waitUntil(timeoutMillis = 5_000) {
            bridge.calls.any { it.first == "scene_tree_walk" }
        }
        composeRule.waitForIdle()

        val rootBounds = composeRule.onNodeWithTag("workspace_root").fetchSemanticsNode().boundsInRoot
        val dockBounds = composeRule.onNodeWithTag("studio_panel_compacto").fetchSemanticsNode().boundsInRoot
        val centerX = (rootBounds.left + rootBounds.right) * 0.5f
        val centerY = (rootBounds.top + rootBounds.bottom) * 0.5f
        val dockX = (dockBounds.left + dockBounds.right) * 0.5f
        val dockY = (dockBounds.top + dockBounds.bottom) * 0.5f

        composeRule.runOnIdle {
            val contentView = composeRule.activity.findViewById<ViewGroup>(android.R.id.content)
            val composeHost = contentView.getChildAt(0)
            val now = SystemClock.uptimeMillis()

            val downCenter = MotionEvent.obtain(now, now, MotionEvent.ACTION_DOWN, centerX, centerY, 0)
            val cancelCenter = MotionEvent.obtain(now, now + 10, MotionEvent.ACTION_CANCEL, centerX, centerY, 0)
            val consumedByCenter = composeHost.dispatchTouchEvent(downCenter)
            composeHost.dispatchTouchEvent(cancelCenter)
            downCenter.recycle()
            cancelCenter.recycle()

            val downDock = MotionEvent.obtain(now + 20, now + 20, MotionEvent.ACTION_DOWN, dockX, dockY, 0)
            val upDock = MotionEvent.obtain(now + 20, now + 30, MotionEvent.ACTION_UP, dockX, dockY, 0)
            val consumedByDock = composeHost.dispatchTouchEvent(downDock)
            composeHost.dispatchTouchEvent(upDock)
            downDock.recycle()
            upDock.recycle()

            assertTrue("El centro libre del viewport debe dejar pasar los gestos táctiles hacia Godot", !consumedByCenter)
            assertTrue("El panel inferior de Compose debe interceptar sus toques sin fugarlos a Godot", consumedByDock)
        }
    }
}
