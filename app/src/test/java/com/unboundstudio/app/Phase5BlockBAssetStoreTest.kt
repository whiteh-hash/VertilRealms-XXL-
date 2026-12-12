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
import com.unboundstudio.app.agent.AgentEvent
import com.unboundstudio.app.agent.AgentOrchestrator
import com.unboundstudio.app.agent.LlmConfig
import com.unboundstudio.app.agent.LlmProviderClient
import com.unboundstudio.app.agent.LlmProviderType
import com.unboundstudio.app.agent.LlmTransport
import com.unboundstudio.app.agent.TransportResponse
import com.unboundstudio.app.assets.AgentAssetBridgeGateway
import com.unboundstudio.app.assets.AssetHttpResponse
import com.unboundstudio.app.assets.AssetHttpTransport
import com.unboundstudio.app.assets.AssetKind
import com.unboundstudio.app.assets.AssetLicensePolicy
import com.unboundstudio.app.assets.AssetSource
import com.unboundstudio.app.assets.AssetStoreClient
import com.unboundstudio.app.assets.CatalogAsset
import com.unboundstudio.app.assets.FileAssetCacheStore
import com.unboundstudio.app.bridge.BridgeGateway
import com.unboundstudio.app.bridge.GodotBridgeClient
import com.unboundstudio.app.projects.FileProjectStore
import com.unboundstudio.app.projects.GameSheet
import com.unboundstudio.app.ui.studio.VertilRealmsApp
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.CopyOnWriteArrayList
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.test.runTest
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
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
class Phase5BlockBAssetStoreTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    private lateinit var context: Context

    @Before
    fun cleanDirs() {
        context = ApplicationProvider.getApplicationContext()
        File(context.filesDir, "vertil_assets").deleteRecursively()
        File(context.filesDir, "vertil_projects").deleteRecursively()
        File(context.filesDir, "unbound/assets").deleteRecursively()
    }

    private class FakeAssetTransport(
        private val handler: (url: String) -> AssetHttpResponse,
    ) : AssetHttpTransport {
        val requestedUrls = CopyOnWriteArrayList<String>()
        override fun get(url: String): AssetHttpResponse {
            requestedUrls.add(url)
            return handler(url)
        }
    }

    private class RecordingBridge : BridgeGateway {
        val calls = CopyOnWriteArrayList<Pair<String, JSONObject>>()
        override fun llamar(herramienta: String, args: JSONObject, timeoutMs: Long): GodotBridgeClient.Respuesta {
            calls.add(herramienta to args)
            val ev = when (herramienta) {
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
                else -> JSONObject().put("ok", true).put("tool", herramienta)
            }
            return GodotBridgeClient.Respuesta(true, null, ev, "h_${calls.size}", 2.0, "{\"ok\":true}")
        }
    }

    @Test
    fun license_policy_allows_cc0_and_cc_by_and_rejects_nc_nd_proprietary() {
        assertTrue(AssetLicensePolicy.isAllowed("CC0"))
        assertTrue(AssetLicensePolicy.isAllowed("CC0 1.0"))
        assertTrue(AssetLicensePolicy.isAllowed("CC-BY 4.0"))
        assertTrue(AssetLicensePolicy.isAllowed("CC BY 4.0"))

        assertFalse(AssetLicensePolicy.isAllowed("CC-BY-NC"))
        assertFalse(AssetLicensePolicy.isAllowed("CC-BY-ND"))
        assertFalse(AssetLicensePolicy.isAllowed("Personal Use Only"))
        assertFalse(AssetLicensePolicy.isAllowed("Proprietary"))
        assertFalse(AssetLicensePolicy.isAllowed(""))
        assertFalse(AssetLicensePolicy.isAllowed(null))
    }

    @Test
    fun asset_store_client_parses_polyhaven_ambientcg_and_blocks_zip_slip() {
        val evilDir = File(context.filesDir, "outside_target").apply { deleteRecursively() }
        val pbrZipBytes = buildZipBytes(
            "Bricks01_1K_Color.jpg" to byteArrayOf(1, 2, 3),
            "Bricks01_1K_NormalGL.jpg" to byteArrayOf(4, 5, 6),
            "Bricks01_1K_NormalDX.jpg" to byteArrayOf(4, 5, 6),
            "Bricks01_1K_Roughness.jpg" to byteArrayOf(7, 8, 9),
            "../../outside_target/pwned.txt" to "bad".toByteArray(),
        )
        val polyHavenAssetsJson = JSONObject()
            .put(
                "wooden_crate_01",
                JSONObject()
                    .put("name", "Wooden Crate 01")
                    .put("type", 2)
                    .put("authors", JSONObject().put("Kuutti Siitonen", "Asset Creator"))
                    .put("categories", JSONArray().put("props").put("furniture"))
                    .put("tags", JSONArray().put("crate").put("lod")),
            )
            .put(
                "kloofendal_48d",
                JSONObject()
                    .put("name", "Kloofendal Clear Sky")
                    .put("type", 0)
                    .put("authors", JSONObject().put("Greg Zaal", "HDRI"))
                    .put("categories", JSONArray().put("outdoor"))
                    .put("tags", JSONArray().put("sun")),
            )
            .toString()

        val polyHavenFilesJson = JSONObject()
            .put(
                "gltf",
                JSONObject().put(
                    "1k",
                    JSONObject().put(
                        "gltf",
                        JSONObject()
                            .put("url", "https://dl.polyhaven.org/file/ph-assets/Models/gltf/1k/wooden_crate_01.gltf")
                            .put("size", 2048)
                            .put(
                                "include",
                                JSONObject().put(
                                    "wooden_crate_01.bin",
                                    JSONObject()
                                        .put("url", "https://dl.polyhaven.org/file/ph-assets/Models/gltf/1k/wooden_crate_01.bin")
                                        .put("size", 1024),
                                ),
                            ),
                    ),
                ),
            )
            .toString()

        val ambientCgJson = JSONObject()
            .put(
                "foundAssets",
                JSONArray().put(
                    JSONObject()
                        .put("assetId", "Bricks01")
                        .put("dataType", "Material")
                        .put("displayCategory", "Bricks")
                        .put("tags", JSONArray().put("brick").put("wall"))
                        .put(
                            "downloadFolders",
                            JSONObject().put(
                                "default",
                                JSONObject().put(
                                    "downloadFiletypeCategories",
                                    JSONObject().put(
                                        "zip",
                                        JSONObject().put(
                                            "downloads",
                                            JSONArray().put(
                                                JSONObject()
                                                    .put("attribute", "1K-JPG")
                                                    .put("fullDownloadPath", "https://ambientcg.com/get?file=Bricks01_1K-JPG.zip")
                                                    .put("size", pbrZipBytes.size),
                                            ),
                                        ),
                                    ),
                                ),
                            ),
                        ),
                ),
            )
            .toString()

        val transport = FakeAssetTransport { url ->
            when {
                url.startsWith("https://api.polyhaven.com/assets") ->
                    AssetHttpResponse(200, polyHavenAssetsJson.toByteArray(), true)
                url.startsWith("https://api.polyhaven.com/files/wooden_crate_01") ->
                    AssetHttpResponse(200, polyHavenFilesJson.toByteArray(), true)
                url.endsWith("wooden_crate_01.gltf") ->
                    AssetHttpResponse(200, "{\"asset\":{\"version\":\"2.0\"}}".toByteArray(), true)
                url.endsWith("wooden_crate_01.bin") ->
                    AssetHttpResponse(200, byteArrayOf(9, 8, 7), true)
                url.startsWith("https://ambientcg.com/api/v2/full_json") ->
                    AssetHttpResponse(200, ambientCgJson.toByteArray(), true)
                url.endsWith("Bricks01_1K-JPG.zip") ->
                    AssetHttpResponse(200, pbrZipBytes, true)
                else -> AssetHttpResponse(404, ByteArray(0), false)
            }
        }

        val client = AssetStoreClient(transport)
        val phModels = client.searchPolyHaven(query = "crate", kind = AssetKind.MODEL_3D, lodOnly = true).getOrThrow()
        assertEquals(1, phModels.size)
        assertEquals("polyhaven:wooden_crate_01", phModels.first().id)
        assertTrue(phModels.first().hasLods)

        val phFiles = client.resolvePolyHavenFiles(phModels.first(), "1k").getOrThrow()
        assertEquals(2, phFiles.size)
        val cache = FileAssetCacheStore(context)
        val modelBundle = client.downloadAssetFiles(
            phModels.first(),
            cache.assetDirectoryFor(phModels.first()),
            phFiles,
        ).getOrThrow()
        assertEquals("user://unbound/assets/polyhaven_wooden_crate_01/wooden_crate_01.gltf", modelBundle.primaryGodotPath)

        val acgList = client.searchAmbientCg(query = "Bricks", kind = AssetKind.PBR_MATERIAL).getOrThrow()
        assertEquals(1, acgList.size)
        val bricks = acgList.first()
        val pbrBundle = client.downloadAssetFiles(bricks, cache.assetDirectoryFor(bricks), bricks.downloadFiles).getOrThrow()
        assertTrue(pbrBundle.pbrMaps["albedo"]?.contains("Bricks01_1K_Color.jpg") == true)
        assertTrue(pbrBundle.pbrMaps["normal"]?.contains("Bricks01_1K_NormalGL.jpg") == true)
        assertTrue(pbrBundle.pbrMaps["roughness"]?.contains("Bricks01_1K_Roughness.jpg") == true)
        assertFalse(File(evilDir, "pwned.txt").exists())
    }

    @Test
    fun file_cache_store_persists_assets_favorites_and_godot_licenses_mirror() = runTest {
        val store1 = FileAssetCacheStore(context)
        val asset = CatalogAsset(
            id = "polyhaven:lantern_01",
            slug = "lantern_01",
            source = AssetSource.POLY_HAVEN,
            kind = AssetKind.MODEL_3D,
            title = "Lantern 01",
            author = "Poly Haven",
            license = "CC0",
            sourceUrl = "https://polyhaven.com/a/lantern_01",
            godotEntryPath = "user://unbound/assets/polyhaven_lantern_01/lantern_01.gltf",
            isCached = true,
            cachedSizeBytes = 1234L,
        )
        store1.saveCachedAsset(asset, attachedProjectId = "proj_1")
        store1.toggleFavorite(asset.id)

        val godotLicensesFile = File(context.filesDir, "unbound/assets/licenses.json")
        assertTrue(godotLicensesFile.exists())
        val mirrorJson = JSONObject(godotLicensesFile.readText())
        assertTrue(mirrorJson.has("polyhaven:lantern_01"))
        assertEquals("CC0", mirrorJson.getJSONObject("polyhaven:lantern_01").getString("license"))

        val store2 = FileAssetCacheStore(context)
        assertEquals(1, store2.cachedAssetsFlow.value.size)
        assertTrue(store2.cachedAssetsFlow.value.first().isFavorite)
        assertEquals(listOf("proj_1"), store2.licenseRecordsFlow.value.first().attachedProjectIds)

        store2.removeCachedAsset(asset.id)
        assertTrue(store2.cachedAssetsFlow.value.isEmpty())
    }

    @Test
    fun agent_asset_bridge_gateway_resolves_cc0_asset_and_orchestrator_uses_attached_assets() = runTest {
        val bridge = RecordingBridge()
        val cache = FileAssetCacheStore(context)
        val polyHavenAssetsJson = JSONObject()
            .put(
                "moss_rock_01",
                JSONObject()
                    .put("name", "Moss Rock 01")
                    .put("type", 2)
                    .put("authors", JSONObject().put("Alex", "Author"))
                    .put("categories", JSONArray().put("nature"))
                    .put("tags", JSONArray().put("rock")),
            )
            .toString()
        val polyHavenFilesJson = JSONObject()
            .put(
                "gltf",
                JSONObject().put(
                    "1k",
                    JSONObject().put(
                        "glb",
                        JSONObject()
                            .put("url", "https://dl.polyhaven.org/file/ph-assets/Models/gltf/1k/moss_rock_01.glb")
                            .put("size", 512),
                    ),
                ),
            )
            .toString()
        val storeClient = AssetStoreClient(
            FakeAssetTransport { url ->
                when {
                    url.startsWith("https://api.polyhaven.com/assets") ->
                        AssetHttpResponse(200, polyHavenAssetsJson.toByteArray(), true)
                    url.startsWith("https://api.polyhaven.com/files/moss_rock_01") ->
                        AssetHttpResponse(200, polyHavenFilesJson.toByteArray(), true)
                    url.endsWith("moss_rock_01.glb") ->
                        AssetHttpResponse(200, byteArrayOf(0x67, 0x6C, 0x54, 0x46), true)
                    url.startsWith("https://ambientcg.com/api/v2/full_json") ->
                        AssetHttpResponse(200, "{\"foundAssets\":[]}".toByteArray(), true)
                    else -> AssetHttpResponse(404, ByteArray(0), false)
                }
            },
        )
        val resolvedIds = CopyOnWriteArrayList<String>()
        val gateway = AgentAssetBridgeGateway(
            delegate = bridge,
            storeClient = storeClient,
            cacheStore = cache,
            activeProjectIdProvider = { "proj_rock" },
            onAssetResolved = { resolvedIds.add(it.id) },
        )

        var step = 0
        val llmTransport = object : LlmTransport {
            override fun postJson(url: String, headers: Map<String, String>, jsonBody: String): TransportResponse {
                step++
                val body = JSONObject(jsonBody)
                return when (step) {
                    1 -> {
                        // Verifica que attachedAssets se inyecte en systemInstruction
                        val sysText = body.getJSONObject("systemInstruction").toString()
                        assertTrue(sysText.contains("ASSETS CC0 SELECCIONADOS POR EL USUARIO"))
                        assertTrue(sysText.contains("polyhaven:moss_rock_01"))
                        TransportResponse(
                            200,
                            geminiToolCallJson("asset_search", JSONObject().put("consulta", "rock").put("fuente", "polyhaven")),
                            true,
                        )
                    }
                    2 -> TransportResponse(
                        200,
                        geminiToolCallJson("asset_resolve", JSONObject().put("id", "polyhaven:moss_rock_01")),
                        true,
                    )
                    3 -> TransportResponse(
                        200,
                        geminiToolCallJson(
                            "asset_import_gltf",
                            JSONObject()
                                .put("ruta", "user://unbound/assets/polyhaven_moss_rock_01/moss_rock_01.glb")
                                .put("padre", "/root/VertilSandbox")
                                .put("nombre", "RocaCC0"),
                        ),
                        true,
                    )
                    else -> TransportResponse(200, geminiTextJson("Roca CC0 importada y verificada."), true)
                }
            }
        }

        val attachedPreview = CatalogAsset(
            id = "polyhaven:moss_rock_01",
            slug = "moss_rock_01",
            source = AssetSource.POLY_HAVEN,
            kind = AssetKind.MODEL_3D,
            title = "Moss Rock 01",
            author = "Alex",
            license = "CC0",
            sourceUrl = "https://polyhaven.com/a/moss_rock_01",
        )
        val events = AgentOrchestrator(gateway, LlmProviderClient(llmTransport)).run(
            prompt = "Coloca una roca en el bosque",
            config = LlmConfig(provider = LlmProviderType.GEMINI, apiKey = "gk-test", model = "gemini-2.5-flash"),
            attachedAssets = listOf(attachedPreview),
        ).toList()

        assertTrue(events.any { it is AgentEvent.Completed })
        assertEquals(listOf("polyhaven:moss_rock_01"), resolvedIds.toList())
        assertTrue(bridge.calls.any { it.first == "asset_register_license" })
        assertTrue(bridge.calls.any { it.first == "asset_import_gltf" })
        assertFalse(bridge.calls.any { it.first == "asset_search" || it.first == "asset_resolve" })
        assertTrue(cache.cachedAssetsFlow.value.any { it.id == "polyhaven:moss_rock_01" && it.isCached })
    }

    @Test
    fun asset_store_tab_searches_downloads_attaches_and_imports_in_ui() {
        val bridge = RecordingBridge()
        val cache = FileAssetCacheStore(context)
        val projectStore = FileProjectStore(context)
        var createdProjId = ""
        runTest {
            createdProjId = projectStore.createProject(GameSheet(nombre = "Aldea Medieval")).id
        }

        var failFirstSearch = true
        val polyHavenAssetsJson = JSONObject()
            .put(
                "stone_well",
                JSONObject()
                    .put("name", "Stone Well")
                    .put("type", 2)
                    .put("authors", JSONObject().put("Polly", "Artist"))
                    .put("categories", JSONArray().put("props"))
                    .put("tags", JSONArray().put("lod").put("well")),
            )
            .toString()
        val polyHavenFilesJson = JSONObject()
            .put(
                "gltf",
                JSONObject().put(
                    "1k",
                    JSONObject().put(
                        "glb",
                        JSONObject()
                            .put("url", "https://dl.polyhaven.org/file/ph-assets/Models/gltf/1k/stone_well.glb")
                            .put("size", 256),
                    ),
                ),
            )
            .toString()

        val transport = FakeAssetTransport { url ->
            when {
                url.startsWith("https://api.polyhaven.com/assets") -> {
                    if (failFirstSearch) {
                        failFirstSearch = false
                        AssetHttpResponse(503, ByteArray(0), false)
                    } else {
                        AssetHttpResponse(200, polyHavenAssetsJson.toByteArray(), true)
                    }
                }
                url.startsWith("https://api.polyhaven.com/files/stone_well") ->
                    AssetHttpResponse(200, polyHavenFilesJson.toByteArray(), true)
                url.endsWith("stone_well.glb") ->
                    AssetHttpResponse(200, byteArrayOf(0x67, 0x6C, 0x54, 0x46), true)
                else -> AssetHttpResponse(404, ByteArray(0), false)
            }
        }

        composeRule.setContent {
            VertilRealmsApp(
                cliente = bridge,
                puenteListo = { true },
                projectStore = projectStore,
                assetCacheStore = cache,
                assetStoreClient = AssetStoreClient(transport),
            )
        }
        composeRule.waitUntil(timeoutMillis = 5_000) {
            bridge.calls.any { it.first == "scene_tree_walk" }
        }

        // Navegar a Assets -> primero muestra error HTTP 503 con botón Reintentar
        composeRule.onNodeWithTag("nav_assets").performClick()
        composeRule.waitUntil(timeoutMillis = 5_000) {
            ShadowLooper.idleMainLooper()
            runCatching { composeRule.onNodeWithTag("asset_retry_button").fetchSemanticsNode() }.isSuccess
        }
        composeRule.onNodeWithTag("asset_retry_button").performClick()

        composeRule.waitUntil(timeoutMillis = 5_000) {
            ShadowLooper.idleMainLooper()
            runCatching { composeRule.onNodeWithTag("asset_card_polyhaven:stone_well").fetchSemanticsNode() }.isSuccess
        }
        composeRule.onNodeWithText("Stone Well").assertIsDisplayed()

        // Buscar explícitamente + adjuntar al proyecto activo (descarga + caché + vincula + licencia)
        composeRule.onNodeWithTag("asset_search_input").performTextClearance()
        composeRule.onNodeWithTag("asset_search_input").performTextInput("well")
        composeRule.onNodeWithTag("asset_search_button").performClick()
        composeRule.waitForIdle()

        composeRule.onNodeWithTag("asset_attach_polyhaven:stone_well").performClick()
        composeRule.waitUntil(timeoutMillis = 5_000) {
            ShadowLooper.idleMainLooper()
            cache.cachedAssetsFlow.value.any { it.id == "polyhaven:stone_well" && it.isCached } &&
                projectStore.projectsFlow.value.first { it.id == createdProjId }.assetIds.contains("polyhaven:stone_well")
        }

        // Verificar Mi colección + manifiesto de licencias
        composeRule.onNodeWithTag("asset_source_collection").performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("asset_fav_polyhaven:stone_well").performClick()
        composeRule.onNodeWithTag("asset_license_manifest_card").performScrollTo().assertIsDisplayed()

        // Abrir ficha de detalle -> muestra tamaño/triángulos y botón favorito en caché
        composeRule.onNodeWithTag("asset_card_polyhaven:stone_well").performScrollTo().performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("asset_detail_dialog").assertIsDisplayed()
        composeRule.onNodeWithTag("asset_detail_favorite_button").assertIsDisplayed()
        composeRule.onNodeWithTag("asset_detail_import_button").performClick()

        composeRule.waitUntil(timeoutMillis = 5_000) {
            ShadowLooper.idleMainLooper()
            bridge.calls.any { it.first == "asset_import_gltf" }
        }
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("workspace_root").assertIsDisplayed()
        assertTrue(bridge.calls.any { it.first == "asset_import_gltf" })

        // En Estudio -> Prompt muestra el chip de Assets (1) y navega de vuelta a la tienda
        composeRule.onNodeWithTag("panel_state_expandido").performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("workspace_open_assets_chip").performScrollTo().assertIsDisplayed().performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("asset_store_list").assertIsDisplayed()
    }

    private fun buildZipBytes(vararg entries: Pair<String, ByteArray>): ByteArray {
        val baos = ByteArrayOutputStream()
        ZipOutputStream(baos).use { zos ->
            entries.forEach { (name, data) ->
                zos.putNextEntry(ZipEntry(name))
                zos.write(data)
                zos.closeEntry()
            }
        }
        return baos.toByteArray()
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
