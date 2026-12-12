package com.unboundstudio.app

import android.content.Context
import androidx.activity.ComponentActivity
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertTextContains
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextClearance
import androidx.compose.ui.test.performTextInput
import androidx.test.core.app.ApplicationProvider
import com.unboundstudio.app.agent.AgentEvent
import com.unboundstudio.app.agent.AgentOrchestrator
import com.unboundstudio.app.agent.AgentToolScope
import com.unboundstudio.app.agent.BridgeToolCatalog
import com.unboundstudio.app.agent.LlmConfig
import com.unboundstudio.app.agent.LlmMessage
import com.unboundstudio.app.agent.LlmProviderClient
import com.unboundstudio.app.agent.LlmProviderException
import com.unboundstudio.app.agent.LlmProviderType
import com.unboundstudio.app.agent.LlmSettingsRepository
import com.unboundstudio.app.agent.LlmSettingsStore
import com.unboundstudio.app.agent.LlmToolCall
import com.unboundstudio.app.agent.LlmTransport
import com.unboundstudio.app.agent.TransportResponse
import com.unboundstudio.app.bridge.BridgeGateway
import com.unboundstudio.app.bridge.GodotBridgeClient
import com.unboundstudio.app.ui.studio.VertilRealmsApp
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.test.runTest
import org.json.JSONArray
import org.json.JSONObject
import java.util.concurrent.CopyOnWriteArrayList
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowLooper

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36], qualifiers = "w411dp-h915dp-port")
class AgentOrchestratorTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    private class FakeTransport(
        private val handler: (url: String, headers: Map<String, String>, body: JSONObject) -> TransportResponse,
    ) : LlmTransport {
        val requests = CopyOnWriteArrayList<Triple<String, Map<String, String>, JSONObject>>()
        override fun postJson(url: String, headers: Map<String, String>, jsonBody: String): TransportResponse {
            val json = JSONObject(jsonBody)
            requests.add(Triple(url, headers, json))
            return handler(url, headers, json)
        }
    }

    private class FakeBridge : BridgeGateway {
        val calls = CopyOnWriteArrayList<Pair<String, JSONObject>>()
        var failFirstNodeCreate = false

        override fun llamar(herramienta: String, args: JSONObject, timeoutMs: Long): GodotBridgeClient.Respuesta {
            calls.add(herramienta to args)
            if (herramienta == "node_create" && failFirstNodeCreate) {
                failFirstNodeCreate = false
                return GodotBridgeClient.Respuesta(
                    ok = false,
                    error = "El nodo padre no existe: /root/Missing",
                    evidencia = null,
                    hashEstado = "h0",
                    latenciaMs = 2.0,
                    json = "{\"ok\":false}",
                )
            }
            val evidencia = when (herramienta) {
                "ping" -> JSONObject().put("motor", "4.8-stable").put("version_puente", "1.0.1")
                "scene_tree_walk" -> JSONObject()
                    .put("nombre", "root")
                    .put("clase", "Window")
                    .put("ruta", "/root")
                    .put("hijos", JSONArray())
                else -> JSONObject().put("ok", true).put("tool", herramienta)
            }
            return GodotBridgeClient.Respuesta(
                ok = true,
                error = null,
                evidencia = evidencia,
                hashEstado = "h_${calls.size}",
                latenciaMs = 3.5,
                json = "{\"ok\":true}",
            )
        }
    }

    private class InMemorySettingsRepo(initial: LlmConfig = LlmConfig()) : LlmSettingsRepository {
        private val flow = MutableStateFlow(initial)
        override val configFlow: Flow<LlmConfig> = flow
        override suspend fun save(config: LlmConfig) {
            flow.value = config
        }
    }

    @Test
    fun tool_catalog_covers_all_94_tools_and_auto_scope_bounds_selection() {
        assertEquals(94, BridgeToolCatalog.allTools.size)
        val expectedNewTools = listOf(
            "resource_create",
            "node_duplicate",
            "scene_instantiate",
            "node_disconnect_signal",
            "node_group_manage",
            "script_read",
            "script_detach",
            "project_file_list",
            "resource_manage",
            "sandbox_restore",
        )
        for (toolName in expectedNewTools) {
            assertTrue("Missing tool: $toolName", BridgeToolCatalog.allTools.any { it.name == toolName })
        }

        val connectSig = BridgeToolCatalog.allTools.first { it.name == "node_connect_signal" }
        val connectProps = connectSig.parametersSchema.getJSONObject("properties")
        assertTrue(connectProps.has("senal"))
        assertFalse(connectProps.has("señal"))
        assertTrue(connectSig.parametersSchema.getJSONArray("required").toString().contains("\"senal\""))

        val autoWorldTools = BridgeToolCatalog.selectTools("Crea un mundo streaming con biomas", AgentToolScope.AUTO)
        assertTrue(autoWorldTools.size in 20 until BridgeToolCatalog.allTools.size)
        assertTrue(autoWorldTools.any { it.name == "chunk_stream_configure" })
        assertTrue(autoWorldTools.any { it.name == "scene_tree_walk" })
        assertTrue(autoWorldTools.any { it.name == "studio_camera_control" })
        assertTrue(autoWorldTools.any { it.name == "resource_create" })
        assertTrue(autoWorldTools.any { it.name == "game_capture" })

        val autoAssetTools = BridgeToolCatalog.selectTools("Importa modelo gltf con cielo hdri", AgentToolScope.AUTO)
        assertTrue(autoAssetTools.size in 20 until BridgeToolCatalog.allTools.size)
        assertTrue(autoAssetTools.any { it.name == "asset_import_gltf" })
        assertTrue(autoAssetTools.any { it.name == "asset_import_universal" })
        assertTrue(autoAssetTools.any { it.name == "asset_apply_hdri" })
        assertTrue(autoAssetTools.any { it.name == "resource_create" })

        val autoDebugTools = BridgeToolCatalog.selectTools(
            "Lee el script del jugador, duplica la escena, gestiona grupos, ajusta material y restaura sandbox",
            AgentToolScope.AUTO,
        )
        assertTrue(autoDebugTools.size in 20 until BridgeToolCatalog.allTools.size)
        assertTrue(autoDebugTools.any { it.name == "script_read" })
        assertTrue(autoDebugTools.any { it.name == "project_file_list" })
        assertTrue(autoDebugTools.any { it.name == "node_duplicate" })
        assertTrue(autoDebugTools.any { it.name == "scene_instantiate" })
        assertTrue(autoDebugTools.any { it.name == "node_group_manage" })
        assertTrue(autoDebugTools.any { it.name == "material_set_param" })
        assertTrue(autoDebugTools.any { it.name == "resource_manage" })
        assertTrue(autoDebugTools.any { it.name == "sandbox_restore" })

        val openWorldPrompt = "Crea un mundo abierto todavía sin personaje con árboles infinitos con vegetación luces y pasto"
        val openWorldTools = BridgeToolCatalog.selectTools(openWorldPrompt, AgentToolScope.AUTO)
        assertTrue(openWorldTools.size in 24 until BridgeToolCatalog.allTools.size)
        assertTrue(openWorldTools.any { it.name == "environment_setup" })
        assertTrue(openWorldTools.any { it.name == "light_setup_shadows" })
        assertTrue(openWorldTools.any { it.name == "material_create_pbr" })
        assertTrue(openWorldTools.any { it.name == "material_assign_mesh" })
        assertTrue(openWorldTools.any { it.name == "procedural_seed_set" })
        assertTrue(openWorldTools.any { it.name == "biome_define" })
        assertTrue(openWorldTools.any { it.name == "chunk_stream_configure" })
        assertTrue(openWorldTools.any { it.name == "multimesh_populate" })
        assertFalse(openWorldTools.any { it.name == "touch_controls_attach" })

        assertEquals(94, BridgeToolCatalog.selectTools("cualquiera", AgentToolScope.ALL_62).size)
    }

    @Test
    fun openai_anthropic_and_gemini_adapters_execute_tool_calling_and_test_connection() {
        val openAiTransport = FakeTransport { _, headers, _ ->
            assertEquals("Bearer sk-test", headers["Authorization"])
            TransportResponse(
                200,
                JSONObject().put(
                    "choices",
                    JSONArray().put(
                        JSONObject().put(
                            "message",
                            JSONObject()
                                .put("role", "assistant")
                                .put("content", JSONObject.NULL)
                                .put(
                                    "tool_calls",
                                    JSONArray().put(
                                        JSONObject()
                                            .put("id", "call_1")
                                            .put("type", "function")
                                            .put(
                                                "function",
                                                JSONObject()
                                                    .put("name", "ping")
                                                    .put("arguments", "{\"eco\":\"byok_check\"}"),
                                            ),
                                    ),
                                ),
                        ),
                    ),
                ).toString(),
                true,
            )
        }
        val openAiRes = LlmProviderClient(openAiTransport).testConnection(
            LlmConfig(provider = LlmProviderType.OPENAI_COMPATIBLE, apiKey = "sk-test", model = "gpt-4o-mini"),
        )
        assertTrue(openAiRes.ok)
        assertTrue(openAiRes.supportsToolCalling)

        val anthropicTransport = FakeTransport { _, headers, _ ->
            assertEquals("ak-test", headers["x-api-key"])
            assertEquals("2023-06-01", headers["anthropic-version"])
            TransportResponse(
                200,
                JSONObject().put(
                    "content",
                    JSONArray().put(
                        JSONObject()
                            .put("type", "tool_use")
                            .put("id", "toolu_1")
                            .put("name", "ping")
                            .put("input", JSONObject().put("eco", "ok")),
                    ),
                ).toString(),
                true,
            )
        }
        val anthRes = LlmProviderClient(anthropicTransport).testConnection(
            LlmConfig(provider = LlmProviderType.ANTHROPIC, apiKey = "ak-test", model = "claude-3-5-sonnet-latest"),
        )
        assertTrue(anthRes.ok)
        assertTrue(anthRes.supportsToolCalling)

        val geminiTransport = FakeTransport { url, headers, _ ->
            assertTrue(url.endsWith("/gemini-2.5-flash:generateContent"))
            assertEquals("gk-test", headers["x-goog-api-key"])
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
                                            .put("name", "ping")
                                            .put("args", JSONObject().put("eco", "ok")),
                                    ),
                                ),
                            ),
                        ),
                    ),
                ).toString(),
                true,
            )
        }
        val gemRes = LlmProviderClient(geminiTransport).testConnection(
            LlmConfig(provider = LlmProviderType.GEMINI, apiKey = "gk-test", model = "gemini-2.5-flash"),
        )
        assertTrue(gemRes.ok)
        assertTrue(gemRes.supportsToolCalling)
    }

    @Test
    fun orchestrator_runs_inspect_act_error_recovery_and_completes() = runTest {
        val bridge = FakeBridge().apply { failFirstNodeCreate = true }
        var turn = 0
        val transport = FakeTransport { _, _, body ->
            turn++
            when (turn) {
                1 -> TransportResponse(
                    200,
                    geminiToolCallJson("scene_tree_walk", JSONObject().put("ruta", "/root"), "Inspeccionando escena"),
                    true,
                )
                2 -> TransportResponse(
                    200,
                    geminiToolCallJson(
                        "node_create",
                        JSONObject().put("padre", "/root/Missing").put("clase", "Node3D").put("nombre", "Arena"),
                    ),
                    true,
                )
                3 -> {
                    val contentsStr = body.getJSONArray("contents").toString()
                    assertTrue(contentsStr.contains("El nodo padre no existe"))
                    TransportResponse(
                        200,
                        geminiToolCallJson(
                            "node_create",
                            JSONObject().put("padre", "/root").put("clase", "Node3D").put("nombre", "Arena"),
                        ),
                        true,
                    )
                }
                else -> TransportResponse(
                    200,
                    JSONObject().put(
                        "candidates",
                        JSONArray().put(
                            JSONObject().put(
                                "content",
                                JSONObject().put(
                                    "parts",
                                    JSONArray().put(JSONObject().put("text", "Arena creada y verificada en /root/Arena.")),
                                ),
                            ),
                        ),
                    ).toString(),
                    true,
                )
            }
        }

        val orchestrator = AgentOrchestrator(bridge, LlmProviderClient(transport))
        val events = orchestrator.run(
            "Crea una arena 3D",
            LlmConfig(provider = LlmProviderType.GEMINI, apiKey = "gk-demo", model = "gemini-2.5-flash"),
        ).toList()

        val completed = events.filterIsInstance<AgentEvent.Completed>().firstOrNull()
        assertTrue(completed != null)
        assertEquals(4, completed!!.stepsUsed)
        assertEquals(3, completed.toolCallsExecuted)
        assertEquals(listOf("scene_tree_walk", "node_create", "node_create"), bridge.calls.map { it.first })
        assertFalse(events.any { it is AgentEvent.Failed })
    }

    @Test
    fun settings_byok_config_and_studio_ai_prompt_execute_real_orchestrator_in_ui() {
        val bridge = FakeBridge()
        val repo = InMemorySettingsRepo()
        var llmStep = 0
        val transport = FakeTransport { _, _, body ->
            llmStep++
            val bodyStr = body.toString()
            if (bodyStr.contains("byok_check") || bodyStr.contains("comprobación rápida")) {
                TransportResponse(200, geminiToolCallJson("ping", JSONObject().put("eco", "byok_check")), true)
            } else if (llmStep <= 2) {
                TransportResponse(
                    200,
                    geminiToolCallJson(
                        "node_create",
                        JSONObject().put("padre", "/root").put("clase", "Node3D").put("nombre", "ByokArena"),
                    ),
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
                                    JSONArray().put(JSONObject().put("text", "Listo: ByokArena añadido en Godot.")),
                                ),
                            ),
                        ),
                    ).toString(),
                    true,
                )
            }
        }

        composeRule.setContent {
            VertilRealmsApp(
                cliente = bridge,
                puenteListo = { true },
                settingsStore = repo,
                llmClient = LlmProviderClient(transport),
            )
        }
        composeRule.waitUntil(timeoutMillis = 5_000) {
            bridge.calls.any { it.first == "scene_tree_walk" }
        }

        // Configurar BYOK desde Ajustes y probar conexión tool-calling
        composeRule.onNodeWithTag("nav_ajustes").performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("byok_api_key_input").performTextInput("gk-live-demo")
        composeRule.onNodeWithTag("byok_test_connection_button").performScrollTo().performClick()
        composeRule.waitUntil(timeoutMillis = 5_000) {
            transport.requests.isNotEmpty()
        }
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("byok_test_result").performScrollTo().assertIsDisplayed()

        // Ejecutar prompt en Estudio usando el Orquestador BYOK
        composeRule.onNodeWithTag("nav_estudio").performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("panel_state_expandido").performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("workspace_prompt_input").performTextInput("Crea arena BYOK")
        composeRule.onNodeWithTag("workspace_prompt_send_button").performClick()

        composeRule.waitUntil(timeoutMillis = 5_000) {
            ShadowLooper.idleMainLooper()
            bridge.calls.any { it.first == "node_create" && it.second.optString("nombre") == "ByokArena" } &&
                transport.requests.size >= 3
        }
        composeRule.waitForIdle()
        ShadowLooper.idleMainLooper()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("workspace_agent_feed").assertIsDisplayed()
        composeRule.onNodeWithText("Resumen (2 pasos)").assertIsDisplayed()
        composeRule.onAllNodesWithText("Listo: ByokArena añadido en Godot.").onFirst().assertIsDisplayed()
    }

    private fun geminiToolCallJson(name: String, args: JSONObject, thoughtText: String? = null): String {
        val parts = JSONArray()
        if (!thoughtText.isNullOrBlank()) {
            parts.put(JSONObject().put("text", thoughtText))
        }
        parts.put(
            JSONObject().put(
                "functionCall",
                JSONObject().put("name", name).put("args", args),
            ),
        )
        return JSONObject().put(
            "candidates",
            JSONArray().put(
                JSONObject().put(
                    "content",
                    JSONObject().put("parts", parts),
                ),
            ),
        ).toString()
    }

    @Test
    fun openrouter_adapter_sends_headers_normalizes_urls_handles_tool_roundtrip_and_errors() {
        val client = LlmProviderClient()
        assertEquals(
            "https://openrouter.ai/api/v1/chat/completions",
            client.resolveOpenAiEndpoint(LlmConfig(provider = LlmProviderType.OPENROUTER, baseUrl = "https://openrouter.ai")),
        )
        assertEquals(
            "https://openrouter.ai/api/v1/chat/completions",
            client.resolveOpenAiEndpoint(LlmConfig(provider = LlmProviderType.OPENROUTER, baseUrl = "https://openrouter.ai/api")),
        )
        assertEquals(
            "https://openrouter.ai/api/v1/chat/completions",
            client.resolveOpenAiEndpoint(LlmConfig(provider = LlmProviderType.OPENROUTER, baseUrl = "https://openrouter.ai/api/v1")),
        )

        val roundtripTransport = FakeTransport { url, headers, body ->
            assertEquals("https://openrouter.ai/api/v1/chat/completions", url)
            assertEquals("Bearer sk-or-v1-test", headers["Authorization"])
            assertEquals("https://vertilrealms.app", headers["HTTP-Referer"])
            assertEquals("VertilRealms", headers["X-Title"])
            assertEquals("google/gemini-2.5-flash", body.getString("model"))

            val msgs = body.getJSONArray("messages")
            val assistantMsg = msgs.getJSONObject(2)
            assertEquals("", assistantMsg.getString("content"))
            val toolMsg = msgs.getJSONObject(3)
            assertEquals("tool", toolMsg.getString("role"))
            assertEquals("ping", toolMsg.getString("name"))
            assertEquals("call_or_1", toolMsg.getString("tool_call_id"))

            TransportResponse(
                200,
                JSONObject().put(
                    "choices",
                    JSONArray().put(
                        JSONObject().put(
                            "finish_reason",
                            "stop",
                        ).put(
                            "message",
                            JSONObject()
                                .put("role", "assistant")
                                .put("content", "Completado vía OpenRouter"),
                        ),
                    ),
                ).toString(),
                true,
            )
        }
        val orConfig = LlmConfig(
            provider = LlmProviderType.OPENROUTER,
            apiKey = "sk-or-v1-test",
            model = LlmProviderType.OPENROUTER.defaultModel,
            baseUrl = LlmProviderType.OPENROUTER.defaultEndpoint,
        )
        val turn = LlmProviderClient(roundtripTransport).generateTurn(
            config = orConfig,
            systemPrompt = "Eres VertilRealms",
            messages = listOf(
                LlmMessage.User("Comprueba ping"),
                LlmMessage.Assistant(
                    text = null,
                    toolCalls = listOf(LlmToolCall(id = "call_or_1", name = "ping", arguments = JSONObject().put("eco", "ok"))),
                ),
                LlmMessage.ToolResult(toolCallId = "call_or_1", toolName = "ping", contentJson = "{\"ok\":true}"),
            ),
            tools = listOf(BridgeToolCatalog.allTools.first { it.name == "ping" }),
        )
        assertEquals(LlmProviderType.OPENROUTER, turn.provider)
        assertEquals("Completado vía OpenRouter", turn.text)

        // OpenRouter HTTP 200 con bloque error + metadata upstream
        val embeddedErrorTransport = FakeTransport { _, _, _ ->
            TransportResponse(
                200,
                JSONObject().put(
                    "error",
                    JSONObject()
                        .put("code", 404)
                        .put("message", "Provider returned error")
                        .put(
                            "metadata",
                            JSONObject()
                                .put("provider_name", "DeepInfra")
                                .put("raw", "No endpoints found that support tool use"),
                        ),
                ).toString(),
                true,
            )
        }
        var capturedError = ""
        try {
            LlmProviderClient(embeddedErrorTransport).generateTurn(
                config = orConfig,
                systemPrompt = "sys",
                messages = listOf(LlmMessage.User("hola")),
                tools = emptyList(),
            )
        } catch (e: LlmProviderException) {
            capturedError = e.message.orEmpty()
        }
        assertTrue(capturedError.contains("DeepInfra"))
        assertTrue(capturedError.contains("No endpoints found"))
        assertTrue(capturedError.contains("tool-calling"))
    }

    @Test
    fun settings_openrouter_provider_allows_clearing_and_customizing_model_with_datastore() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val store = LlmSettingsStore(context)
        val bridge = FakeBridge()
        val transport = FakeTransport { url, headers, body ->
            assertEquals("https://openrouter.ai/api/v1/chat/completions", url)
            assertEquals("VertilRealms", headers["X-Title"])
            assertEquals("qwen/qwen3-coder:free", body.getString("model"))
            TransportResponse(
                200,
                JSONObject().put(
                    "choices",
                    JSONArray().put(
                        JSONObject().put(
                            "message",
                            JSONObject()
                                .put("role", "assistant")
                                .put("content", "")
                                .put(
                                    "tool_calls",
                                    JSONArray().put(
                                        JSONObject()
                                            .put("id", "call_or_ping")
                                            .put("type", "function")
                                            .put(
                                                "function",
                                                JSONObject()
                                                    .put("name", "ping")
                                                    .put("arguments", "{\"eco\":\"byok_check\"}"),
                                            ),
                                    ),
                                ),
                        ),
                    ),
                ).toString(),
                true,
            )
        }

        composeRule.setContent {
            VertilRealmsApp(
                cliente = bridge,
                puenteListo = { true },
                settingsStore = store,
                llmClient = LlmProviderClient(transport),
            )
        }
        composeRule.waitUntil(timeoutMillis = 5_000) {
            bridge.calls.any { it.first == "scene_tree_walk" }
        }

        composeRule.onNodeWithTag("nav_ajustes").performClick()
        composeRule.waitForIdle()

        // Cambiar a OpenRouter asigna endpoint y modelo predeterminado
        composeRule.onNodeWithTag("byok_provider_openrouter").performScrollTo().performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("byok_model_input").assertTextContains("google/gemini-2.5-flash")
        composeRule.onNodeWithTag("byok_baseurl_input").assertTextContains("https://openrouter.ai/api/v1/chat/completions")

        // Limpiar por completo el modelo NO debe rebotar al predeterminado
        composeRule.onNodeWithTag("byok_model_clear_button").performScrollTo().performClick()
        composeRule.waitForIdle()
        ShadowLooper.idleMainLooper()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("byok_model_input").assertTextContains("")

        // También usando performTextClearance + escritura libre con DataStore real
        composeRule.onNodeWithTag("byok_model_input").performScrollTo().performTextInput("qwen/qwen3-coder:free")
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("byok_model_input").assertTextContains("qwen/qwen3-coder:free")

        // Introducir API Key OpenRouter y probar conexión real
        composeRule.onNodeWithTag("byok_api_key_input").performScrollTo().performTextClearance()
        composeRule.onNodeWithTag("byok_api_key_input").performTextInput("sk-or-v1-demo")
        composeRule.onNodeWithTag("byok_test_connection_button").performScrollTo().performClick()
        composeRule.waitUntil(timeoutMillis = 5_000) {
            transport.requests.isNotEmpty()
        }
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("byok_test_result").performScrollTo().assertIsDisplayed()

        // Probar selección rápida con chip de preset
        composeRule.onNodeWithTag("byok_model_preset_openai_gpt-4o-mini").performScrollTo().performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("byok_model_input").assertTextContains("openai/gpt-4o-mini")
    }
}
