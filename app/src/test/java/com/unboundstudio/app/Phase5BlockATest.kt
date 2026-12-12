package com.unboundstudio.app

import android.content.Context
import androidx.activity.ComponentActivity
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextClearance
import androidx.compose.ui.test.performTextInput
import androidx.test.core.app.ApplicationProvider
import com.unboundstudio.app.agent.AgentOrchestrator
import com.unboundstudio.app.agent.LlmConfig
import com.unboundstudio.app.agent.LlmProviderClient
import com.unboundstudio.app.agent.LlmProviderType
import com.unboundstudio.app.agent.LlmSettingsRepository
import com.unboundstudio.app.agent.LlmTransport
import com.unboundstudio.app.agent.TransportResponse
import com.unboundstudio.app.bridge.BridgeGateway
import com.unboundstudio.app.bridge.GodotBridgeClient
import com.unboundstudio.app.projects.DesignDocument
import com.unboundstudio.app.projects.FileProjectStore
import com.unboundstudio.app.projects.GameCameraPreset
import com.unboundstudio.app.projects.GameOrientation
import com.unboundstudio.app.projects.GameQuality
import com.unboundstudio.app.projects.GameSheet
import com.unboundstudio.app.projects.ProjectCheckpoint
import com.unboundstudio.app.projects.ProjectJournal
import com.unboundstudio.app.ui.studio.VertilRealmsApp
import java.io.File
import java.util.concurrent.CopyOnWriteArrayList
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.test.runTest
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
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
class Phase5BlockATest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    private lateinit var context: Context

    @Before
    fun cleanProjectsDir() {
        context = ApplicationProvider.getApplicationContext()
        File(context.filesDir, "vertil_projects").deleteRecursively()
    }

    private class FakeTransport(
        private val handler: (url: String, headers: Map<String, String>, body: JSONObject) -> TransportResponse,
    ) : LlmTransport {
        val requests = CopyOnWriteArrayList<JSONObject>()
        override fun postJson(url: String, headers: Map<String, String>, jsonBody: String): TransportResponse {
            val json = JSONObject(jsonBody)
            requests.add(json)
            return handler(url, headers, json)
        }
    }

    private class FakeBridge : BridgeGateway {
        val calls = CopyOnWriteArrayList<Pair<String, JSONObject>>()
        override fun llamar(herramienta: String, args: JSONObject, timeoutMs: Long): GodotBridgeClient.Respuesta {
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
                                .put("hijos", JSONArray()),
                        ),
                    )
                else -> JSONObject().put("ok", true)
            }
            return GodotBridgeClient.Respuesta(true, null, evidencia, "h_${calls.size}", 2.5, "{\"ok\":true}")
        }
    }

    private class InMemorySettingsRepo(initial: LlmConfig) : LlmSettingsRepository {
        private val flow = MutableStateFlow(initial)
        override val configFlow: Flow<LlmConfig> = flow
        override suspend fun save(config: LlmConfig) {
            flow.value = config
        }
    }

    @Test
    fun file_project_store_persists_projects_checkpoints_and_journal_across_restarts() = runTest {
        val store1 = FileProjectStore(context)
        val created = store1.createProject(
            GameSheet(
                nombre = "Islas Flotantes",
                orientacion = GameOrientation.VERTICAL,
                camara = GameCameraPreset.ORBITAL,
                calidad = GameQuality.HIGH,
                pais = "MX",
            ),
        )
        store1.addCheckpoint(
            projectId = created.id,
            checkpoint = ProjectCheckpoint(
                id = "cp_1",
                label = "Terreno inicial",
                phaseLabel = "Terreno",
                stepCount = 4,
                createdAtMs = 1000L,
                scenePath = "res://unbound/projects/${created.id}/cp_1.tscn",
            ),
            designDoc = DesignDocument(vision = "Explorar islas en el cielo"),
        )
        store1.updateJournal(
            created.id,
            ProjectJournal(
                currentPhase = "Construcción",
                pendingPrompt = "Añade puentes colgantes",
                wasInterrupted = true,
            ),
        )
        val duplicated = store1.duplicateProject(created.id, "Islas v2")
        assertNotNull(duplicated)
        store1.renameProject(duplicated!!.id, "Islas Definitivo")

        val store2 = FileProjectStore(context)
        assertEquals(2, store2.projectsFlow.value.size)
        val reloaded = store2.projectsFlow.value.first { it.id == created.id }
        assertEquals("Islas Flotantes", reloaded.sheet.nombre)
        assertEquals(GameOrientation.VERTICAL, reloaded.sheet.orientacion)
        assertEquals(1, reloaded.checkpoints.size)
        assertTrue(reloaded.journal.wasInterrupted)
        assertEquals("Añade puentes colgantes", reloaded.journal.pendingPrompt)
        assertEquals("Explorar islas en el cielo", reloaded.designDoc?.vision)
        val renamed = store2.projectsFlow.value.first { it.id == duplicated.id }
        assertEquals("Islas Definitivo", renamed.sheet.nombre)

        store2.deleteProject(duplicated.id)
        assertEquals(1, store2.projectsFlow.value.size)
    }

    @Test
    fun orchestrator_proposes_design_document_json_stripping_markdown_fences() = runTest {
        val bridge = FakeBridge()
        val transport = FakeTransport { _, _, _ ->
            val rawPlan = """
                ```json
                {
                  "vision": "Un santuario solar con cristales flotantes",
                  "flujo_deseado": {
                    "estados": ["portada", "exploracion", "pausa"],
                    "estado_inicial": "exploracion",
                    "transiciones_clave": ["portada -> exploracion"]
                  },
                  "interaccion_y_controles": "Cámara orbital libre y toque en cristales",
                  "mecanicas_y_reglas_narrativas": ["Activar 3 cristales enciende el portal"],
                  "modulos_opcionales_sugeridos": ["camera_rig"],
                  "criterios_de_aceptacion": ["Sin errores en game_errors", "Materiales PBR asignados"]
                }
                ```
            """.trimIndent()
            TransportResponse(
                200,
                JSONObject().put(
                    "candidates",
                    JSONArray().put(
                        JSONObject().put(
                            "content",
                            JSONObject().put("parts", JSONArray().put(JSONObject().put("text", rawPlan))),
                        ),
                    ),
                ).toString(),
                true,
            )
        }

        val orchestrator = AgentOrchestrator(bridge, LlmProviderClient(transport))
        val res = orchestrator.proposeDesignPlan(
            prompt = "Crea un santuario solar",
            config = LlmConfig(provider = LlmProviderType.GEMINI, apiKey = "gk-plan", model = "gemini-2.5-flash"),
            sheet = GameSheet(nombre = "Santuario", orientacion = GameOrientation.HORIZONTAL),
        )
        assertTrue(res.isSuccess)
        val doc = res.getOrThrow()
        assertEquals("Un santuario solar con cristales flotantes", doc.vision)
        assertEquals("exploracion", doc.estadoInicial)
        assertTrue(doc.mecanicasYReglas.first().contains("cristales"))
    }

    @Test
    fun guided_sheet_plan_approval_auto_checkpoint_and_restore_work_end_to_end() {
        val bridge = FakeBridge()
        val projectStore = FileProjectStore(context)
        val settingsRepo = InMemorySettingsRepo(
            LlmConfig(
                provider = LlmProviderType.GEMINI,
                apiKey = "gk-phase5",
                model = "gemini-2.5-flash",
                planBeforeBuild = true,
            ),
        )
        var buildStarted = false
        val transport = FakeTransport { _, _, body ->
            val bodyStr = body.toString()
            if (bodyStr.contains("director de diseño de videojuegos")) {
                val vision = if (bodyStr.contains("puente")) {
                    "Faro nocturno con puente colgante y niebla"
                } else {
                    "Faro nocturno junto al mar"
                }
                val planJson = JSONObject()
                    .put("vision", vision)
                    .put("interaccion_y_controles", "Órbita táctil 360")
                    .put("mecanicas_y_reglas_narrativas", JSONArray().put("Faro rotatorio"))
                    .put("criterios_de_aceptacion", JSONArray().put("Sin errores en Godot"))
                    .toString()
                TransportResponse(200, geminiTextJson(planJson), true)
            } else if (!buildStarted) {
                buildStarted = true
                TransportResponse(
                    200,
                    geminiToolCallJson(
                        "node_create",
                        JSONObject().put("padre", "/root/VertilSandbox").put("clase", "MeshInstance3D").put("nombre", "Faro"),
                    ),
                    true,
                )
            } else {
                TransportResponse(200, geminiTextJson("Faro construido y verificado."), true)
            }
        }

        composeRule.setContent {
            VertilRealmsApp(
                cliente = bridge,
                puenteListo = { true },
                settingsStore = settingsRepo,
                llmClient = LlmProviderClient(transport),
                projectStore = projectStore,
            )
        }
        composeRule.waitUntil(timeoutMillis = 5_000) {
            bridge.calls.any { it.first == "scene_tree_walk" }
        }
        composeRule.waitForIdle()

        // 1. Abrir Escenas -> Nuevo proyecto (Ficha Guiada sin género)
        composeRule.onNodeWithTag("nav_inicio").performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("new_project_button").performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("project_sheet_dialog").assertIsDisplayed()

        composeRule.onNodeWithTag("project_sheet_name_input").performTextClearance()
        composeRule.onNodeWithTag("project_sheet_name_input").performTextInput("Faro 3D")
        composeRule.onNodeWithTag("project_sheet_orient_vertical").performClick()
        composeRule.onNodeWithTag("project_sheet_quality_alta").performClick()
        composeRule.onNodeWithTag("project_sheet_initial_prompt").performTextInput("Construye un faro en la costa")
        composeRule.onNodeWithTag("project_sheet_confirm_button").performClick()

        // 2. PlanApprovalCard aparece en Prompt
        composeRule.waitUntil(timeoutMillis = 8_000) {
            ShadowLooper.idleMainLooper()
            transport.requests.isNotEmpty() &&
                runCatching { composeRule.onNodeWithTag("plan_approval_card").fetchSemanticsNode() }.isSuccess
        }
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("plan_approval_card").assertIsDisplayed()
        composeRule.onNodeWithText("Faro nocturno junto al mar").assertIsDisplayed()

        // 3. Ajustar el plan y luego aprobarlo -> ejecuta build + resource_save automático
        composeRule.onNodeWithTag("plan_adjust_button").performScrollTo().performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("plan_adjust_input").performScrollTo().performTextInput("Añade un puente")
        composeRule.onNodeWithTag("plan_adjust_send_button").performScrollTo().performClick()
        composeRule.waitUntil(timeoutMillis = 8_000) {
            ShadowLooper.idleMainLooper()
            transport.requests.size >= 2 &&
                runCatching { composeRule.onNodeWithText("Faro nocturno con puente colgante y niebla").fetchSemanticsNode() }.isSuccess
        }
        composeRule.waitForIdle()
        composeRule.onNodeWithText("Faro nocturno con puente colgante y niebla").assertIsDisplayed()

        composeRule.onNodeWithTag("plan_approve_button").performScrollTo().performClick()
        composeRule.waitUntil(timeoutMillis = 8_000) {
            ShadowLooper.idleMainLooper()
            bridge.calls.any { it.first == "resource_save" } &&
                projectStore.projectsFlow.value.firstOrNull()?.checkpoints?.isNotEmpty() == true
        }
        composeRule.waitForIdle()

        // 4. Ver historial y restaurar punto de control desde Escenas -> llama sandbox_restore
        val cpId = projectStore.projectsFlow.value.first().checkpoints.first().id
        val projId = projectStore.projectsFlow.value.first().id
        composeRule.onNodeWithTag("nav_inicio").performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("project_history_$projId").performScrollTo().performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("checkpoint_restore_$cpId").performScrollTo().performClick()
        composeRule.waitUntil(timeoutMillis = 5_000) {
            ShadowLooper.idleMainLooper()
            bridge.calls.any { it.first == "sandbox_restore" }
        }
        assertTrue(bridge.calls.any { it.first == "sandbox_restore" })
    }

    @Test
    fun interrupted_project_shows_resume_banner_on_relaunch() = runTest {
        val store = FileProjectStore(context)
        val proj = store.createProject(GameSheet(nombre = "Templo Perdido"))
        store.updateJournal(
            proj.id,
            ProjectJournal(
                currentPhase = "Construyendo",
                pendingPrompt = "Añade antorchas en la entrada",
                wasInterrupted = true,
            ),
        )
        val bridge = FakeBridge()
        composeRule.setContent {
            VertilRealmsApp(
                cliente = bridge,
                puenteListo = { true },
                projectStore = FileProjectStore(context),
            )
        }
        composeRule.waitUntil(timeoutMillis = 5_000) {
            bridge.calls.any { it.first == "scene_tree_walk" }
        }
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("resume_session_banner").assertIsDisplayed()
        composeRule.onNodeWithTag("resume_continue_button").performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("resume_session_banner").assertDoesNotExist()
        composeRule.onNodeWithText("Añade antorchas en la entrada").assertIsDisplayed()
    }

    @Test
    fun project_duplicate_rename_and_delete_work_in_home_tab() = runTest {
        val store = FileProjectStore(context)
        val proj = store.createProject(GameSheet(nombre = "Isla Original"))
        val bridge = FakeBridge()
        composeRule.setContent {
            VertilRealmsApp(
                cliente = bridge,
                puenteListo = { true },
                projectStore = store,
            )
        }
        composeRule.waitUntil(timeoutMillis = 5_000) {
            bridge.calls.any { it.first == "scene_tree_walk" }
        }
        composeRule.waitForIdle()

        composeRule.onNodeWithTag("nav_inicio").performClick()
        composeRule.waitForIdle()

        // Duplicar
        composeRule.onNodeWithTag("project_duplicate_${proj.id}").performClick()
        composeRule.waitUntil(timeoutMillis = 5_000) {
            ShadowLooper.idleMainLooper()
            store.projectsFlow.value.size == 2
        }
        composeRule.waitForIdle()
        val copyProj = store.projectsFlow.value.first { it.id != proj.id }
        assertTrue(copyProj.sheet.nombre.contains("copia"))

        // Renombrar
        composeRule.onNodeWithTag("project_rename_${copyProj.id}").performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("rename_project_input").performTextClearance()
        composeRule.onNodeWithTag("rename_project_input").performTextInput("Isla Renombrada")
        composeRule.onNodeWithTag("rename_project_confirm").performClick()
        composeRule.waitUntil(timeoutMillis = 5_000) {
            ShadowLooper.idleMainLooper()
            store.projectsFlow.value.any { it.id == copyProj.id && it.sheet.nombre == "Isla Renombrada" }
        }

        // Borrar con confirmación
        composeRule.onNodeWithTag("project_delete_${copyProj.id}").performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("delete_project_confirm").performClick()
        composeRule.waitUntil(timeoutMillis = 5_000) {
            ShadowLooper.idleMainLooper()
            store.projectsFlow.value.size == 1
        }
        assertEquals(1, store.projectsFlow.value.size)
    }

    private fun geminiTextJson(text: String): String =
        JSONObject().put(
            "candidates",
            JSONArray().put(
                JSONObject().put(
                    "content",
                    JSONObject().put("parts", JSONArray().put(JSONObject().put("text", text))),
                ),
            ),
        ).toString()

    private fun geminiToolCallJson(name: String, args: JSONObject): String =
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
                                JSONObject().put("name", name).put("args", args),
                            ),
                        ),
                    ),
                ),
            ),
        ).toString()
}
