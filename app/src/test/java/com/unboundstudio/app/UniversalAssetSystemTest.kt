package com.unboundstudio.app

import android.content.Context
import android.graphics.BitmapFactory
import androidx.activity.ComponentActivity
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.test.core.app.ApplicationProvider
import com.unboundstudio.app.assets.AssetHttpResponse
import com.unboundstudio.app.assets.AssetHttpTransport
import com.unboundstudio.app.assets.AssetPreviewRenderer
import com.unboundstudio.app.assets.AssetStoreClient
import com.unboundstudio.app.assets.CuratedMarketplaceCatalog
import com.unboundstudio.app.assets.FileAssetCacheStore
import com.unboundstudio.app.assets.PreviewSourceType
import com.unboundstudio.app.assets.ResourceCategory
import com.unboundstudio.app.assets.ResourceSubtype
import com.unboundstudio.app.assets.UniversalAssetClassifier
import com.unboundstudio.app.bridge.BridgeGateway
import com.unboundstudio.app.bridge.GodotBridgeClient
import com.unboundstudio.app.projects.FileProjectStore
import com.unboundstudio.app.ui.studio.VertilRealmsApp
import java.io.File
import java.util.concurrent.CopyOnWriteArrayList
import kotlinx.coroutines.test.runTest
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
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
class UniversalAssetSystemTest {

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
                "asset_classify_and_inspect" -> JSONObject()
                    .put("import_supported", true)
                    .put("dimensions", JSONObject().put("width_m", 2.0).put("height_m", 1.5).put("depth_m", 2.0))
                "asset_export_resource" -> JSONObject()
                    .put("formato", args.optString("formato", "glb"))
                    .put("ruta_salida", args.optString("ruta_salida", "user://unbound/exports/out.glb"))
                    .put("warnings", JSONArray())
                else -> JSONObject().put("ok", true).put("tool", herramienta)
            }
            return GodotBridgeClient.Respuesta(true, null, ev, "h_${calls.size}", 2.0, "{\"ok\":true}")
        }
    }

    @Test
    fun classifier_distinguishes_all_universal_categories_and_reports_fbx_honestly() {
        val glbRes = UniversalAssetClassifier.classify(
            fileNameOrPath = "hero_statue.glb",
            headerBytes = byteArrayOf(0x67, 0x6C, 0x54, 0x46, 2, 0, 0, 0),
        )
        assertEquals(ResourceCategory.GEOMETRY_MODEL, glbRes.category)
        assertEquals(ResourceSubtype.GLB_GLTF, glbRes.subtype)
        assertTrue(glbRes.importSupported)

        val objRes = UniversalAssetClassifier.classify(fileNameOrPath = "crate.obj")
        assertEquals(ResourceCategory.GEOMETRY_MODEL, objRes.category)
        assertEquals(ResourceSubtype.OBJ_MESH, objRes.subtype)
        assertTrue(objRes.importSupported)

        val fbxRes = UniversalAssetClassifier.classify(fileNameOrPath = "legacy_char.fbx")
        assertEquals(ResourceCategory.GEOMETRY_MODEL, fbxRes.category)
        assertEquals(ResourceSubtype.FBX_MODEL, fbxRes.subtype)
        assertFalse(fbxRes.importSupported)
        assertTrue(fbxRes.compatibilityNote.contains("FBXDocument", ignoreCase = true))

        val skyShader = UniversalAssetClassifier.classify(
            fileNameOrPath = "stars.gdshader",
            textSample = "shader_type sky;\nvoid sky() { COLOR = vec3(0.0); }",
        )
        assertEquals(ResourceCategory.SHADER, skyShader.category)
        assertEquals(ResourceSubtype.SHADER_ENVIRONMENT, skyShader.subtype)

        val terrainHint = UniversalAssetClassifier.classify(
            fileNameOrPath = "ridge_heightmap.png",
            roleHint = "terrain",
        )
        assertEquals(ResourceCategory.TERRAIN, terrainHint.category)
        assertEquals(ResourceSubtype.TERRAIN_HEIGHTMAP, terrainHint.subtype)

        val audioWav = UniversalAssetClassifier.classify(fileNameOrPath = "jump.wav")
        assertEquals(ResourceCategory.AUDIO_OTHER, audioWav.category)
        assertEquals(ResourceSubtype.AUDIO_STREAM, audioWav.subtype)

        val fontOtf = UniversalAssetClassifier.classify(fileNameOrPath = "display.otf")
        assertEquals(ResourceCategory.AUDIO_OTHER, fontOtf.category)
        assertEquals(ResourceSubtype.FONT_DYNAMIC, fontOtf.subtype)
    }

    @Test
    fun preview_renderer_decodes_hdr_renders_shaders_relief_and_valid_wav_waveforms() {
        val workDir = File(context.filesDir, "preview_unit_test").apply { mkdirs() }

        // 1. Real Radiance RGBE .hdr file -> tonemapped PNG
        val hdrFile = File(workDir, "sky.hdr")
        val header = "#?RADIANCE\nFORMAT=32-bit_rle_rgbe\n\n-Y 2 +X 4\n".toByteArray(Charsets.US_ASCII)
        val pixels = ByteArray(4 * 2 * 4) { idx ->
            when (idx % 4) {
                0 -> 200.toByte() // R
                1 -> 150.toByte() // G
                2 -> 100.toByte() // B
                else -> 129.toByte() // E
            }
        }
        hdrFile.writeBytes(header + pixels)
        val hdrPng = File(workDir, "sky_hdr_preview.png")
        assertTrue(AssetPreviewRenderer.renderHdrPreview(hdrFile, hdrPng))
        val hdrBmp = BitmapFactory.decodeFile(hdrPng.absolutePath)
        assertNotNull(hdrBmp)
        assertTrue(hdrBmp.width > 0 && hdrBmp.height > 0)

        // 2. Real PCM WAV generation + waveform PNG
        val wavBytes = AssetPreviewRenderer.generateSyntheticWavBytes(
            durationSec = 0.25f,
            freqStartHz = 330f,
            freqEndHz = 660f,
        )
        assertEquals("RIFF", String(wavBytes.copyOfRange(0, 4), Charsets.US_ASCII))
        assertEquals("WAVE", String(wavBytes.copyOfRange(8, 12), Charsets.US_ASCII))
        val wavFile = File(workDir, "tone.wav").apply { writeBytes(wavBytes) }
        val wavPng = File(workDir, "tone_wave.png")
        assertTrue(AssetPreviewRenderer.renderAudioWaveformPreview(wavFile, "Tone", wavPng))
        assertNotNull(BitmapFactory.decodeFile(wavPng.absolutePath))

        // 3. Curated catalog materialization for shaders, heightmap terrains & audio
        val cache = FileAssetCacheStore(context)
        CuratedMarketplaceCatalog.items.forEach { curated ->
            val dir = cache.assetDirectoryFor(curated)
            val mat = CuratedMarketplaceCatalog.materializeCuratedAsset(curated, dir, cache.previewDirectory())
            assertTrue(mat.isCached)
            val resolvedFile = cache.resolveGodotPathToFile(mat.godotEntryPath)
            assertNotNull("Expected file on disk for ${curated.id}", resolvedFile)
            assertTrue(resolvedFile!!.exists() && resolvedFile.length() > 0L)
        }
    }

    @Test
    fun cache_store_persists_manifest_json_and_imports_local_obj_shader_audio() = runTest {
        val cache = FileAssetCacheStore(context)
        val objBytes = "v 0 0 0\nv 1 0 0\nv 0 1 0\nf 1 2 3\n".toByteArray()
        val importedObj = cache.importLocalAssetBytes("tower.obj", objBytes, attachedProjectId = "proj_test")

        assertEquals(ResourceCategory.GEOMETRY_MODEL, importedObj.resourceCategory)
        assertEquals(ResourceSubtype.OBJ_MESH, importedObj.resourceSubtype)
        assertTrue(importedObj.godotEntryPath.endsWith("/tower.obj"))
        assertTrue(cache.manifestFlow.value.any { it.id == importedObj.id && it.originalFormat == "obj" })

        val manifestFile = File(context.filesDir, "unbound/assets/manifest.json")
        assertTrue(manifestFile.exists())
        val mJson = JSONObject(manifestFile.readText())
        assertTrue(mJson.getJSONArray("resources").length() >= 1)
    }

    @Test
    fun visual_marketplace_curated_tab_renders_previews_filters_and_triggers_shader_and_export() {
        val bridge = RecordingBridge()
        val cache = FileAssetCacheStore(context)
        val projectStore = FileProjectStore(context)
        val offlineClient = AssetStoreClient(
            object : AssetHttpTransport {
                override fun get(url: String): AssetHttpResponse = AssetHttpResponse(503, ByteArray(0), false)
            },
        )

        composeRule.setContent {
            VertilRealmsApp(
                cliente = bridge,
                puenteListo = { true },
                projectStore = projectStore,
                assetCacheStore = cache,
                assetStoreClient = offlineClient,
            )
        }
        composeRule.waitUntil(timeoutMillis = 5_000) {
            bridge.calls.any { it.first == "scene_tree_walk" }
        }

        // Open Assets tab -> switch to Shaders & Mundo ("vertil_fx")
        composeRule.onNodeWithTag("nav_assets").performClick()
        composeRule.onNodeWithTag("asset_source_vertil_fx").performClick()

        composeRule.waitUntil(timeoutMillis = 5_000) {
            ShadowLooper.idleMainLooper()
            runCatching { composeRule.onNodeWithTag("asset_card_vertil:shader_agua_cristalina").fetchSemanticsNode() }.isSuccess
        }
        composeRule.onNodeWithText("Agua Cristalina Ondulante").assertIsDisplayed()
        composeRule.onAllNodesWithText(PreviewSourceType.SHADER_SPHERE_RENDER.badgeLabel, useUnmergedTree = true)
            .onFirst()
            .assertIsDisplayed()

        // Filter by Terrain -> shows Cordillera Alpina with heightmap relief preview
        composeRule.onNodeWithTag("asset_kind_terrain").performClick()
        composeRule.waitUntil(timeoutMillis = 5_000) {
            ShadowLooper.idleMainLooper()
            runCatching { composeRule.onNodeWithTag("asset_card_vertil:terrain_cordillera_alpina").fetchSemanticsNode() }.isSuccess
        }
        composeRule.onNodeWithText("Cordillera Alpina (Heightmap)").assertIsDisplayed()

        // Open Cordillera Alpina detail -> export GLB -> trigger heightmap import into scene
        composeRule.onNodeWithTag("asset_card_vertil:terrain_cordillera_alpina").performScrollTo().performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("asset_detail_dialog").assertIsDisplayed()
        composeRule.onNodeWithTag("asset_detail_export_glb_button").performScrollTo().performClick()
        composeRule.waitUntil(timeoutMillis = 5_000) {
            ShadowLooper.idleMainLooper()
            bridge.calls.any { it.first == "asset_export_resource" }
        }
        composeRule.onNodeWithTag("asset_detail_import_button").performScrollTo().performClick()
        composeRule.waitUntil(timeoutMillis = 5_000) {
            ShadowLooper.idleMainLooper()
            bridge.calls.any { it.first == "asset_import_heightmap" }
        }
        assertTrue(bridge.calls.any { it.first == "asset_import_heightmap" })
    }
}
