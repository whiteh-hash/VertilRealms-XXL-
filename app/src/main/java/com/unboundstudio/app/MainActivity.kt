package com.unboundstudio.app

import android.graphics.Color
import android.os.Bundle
import androidx.activity.SystemBarStyle
import androidx.activity.enableEdgeToEdge
import androidx.appcompat.app.AppCompatActivity
import com.unboundstudio.app.agent.LlmSettingsStore
import com.unboundstudio.app.assets.FileAssetCacheStore
import com.unboundstudio.app.bridge.GodotBridgeClient
import com.unboundstudio.app.bridge.UnboundBridgePlugin
import com.unboundstudio.app.projects.FileProjectStore
import com.unboundstudio.app.ui.studio.VertilRealmsApp
import org.godotengine.godot.Godot
import org.godotengine.godot.GodotFragment
import org.godotengine.godot.GodotHost
import org.godotengine.godot.plugin.GodotPlugin
import org.godotengine.godot.plugin.GodotPluginRegistry

/**
 * Host del motor Godot embebido (Godot 4.8) + interfaz principal VertilRealms Studio.
 *
 * Nota de rotación: el manifest declara configChanges para que el motor sobreviva
 * a la rotación sin recrear la Activity.
 */
class MainActivity : AppCompatActivity(), GodotHost {

    private var godotFragment: GodotFragment? = null
    private var bridgePlugin: UnboundBridgePlugin? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge(
            statusBarStyle = SystemBarStyle.dark(Color.TRANSPARENT),
            navigationBarStyle = SystemBarStyle.dark(Color.TRANSPARENT),
        )
        super.onCreate(savedInstanceState)
        setContentView(R.layout.activity_main)

        val actual = supportFragmentManager.findFragmentById(R.id.godot_fragment_container)
        if (actual is GodotFragment) {
            godotFragment = actual
        } else {
            val fragmento = GodotFragment()
            godotFragment = fragmento
            supportFragmentManager.beginTransaction()
                .replace(R.id.godot_fragment_container, fragmento)
                .commitNowAllowingStateLoss()
        }

        // GodotFragment.getGodot() tras commitNow ya está inicializado; si no,
        // Godot.getInstance(Context) devuelve el singleton del motor embebido.
        iniciarPluginSiHaceFalta(godotFragment?.godot ?: Godot.getInstance(applicationContext))

        val overlay = findViewById<androidx.compose.ui.platform.ComposeView>(R.id.compose_overlay)
        overlay.setContent {
            VertilRealmsApp(
                cliente = GodotBridgeClient(bridgePlugin!!),
                puenteListo = { bridgePlugin?.listo() ?: false },
                settingsStore = LlmSettingsStore(applicationContext),
                projectStore = FileProjectStore(applicationContext),
                assetCacheStore = FileAssetCacheStore(applicationContext),
            )
        }
    }

    private fun iniciarPluginSiHaceFalta(godot: Godot) {
        if (bridgePlugin != null) return
        val existente = runCatching {
            GodotPluginRegistry.getPluginRegistry().getPlugin(UnboundBridgePlugin.NOMBRE)
        }.getOrNull() as? UnboundBridgePlugin
        bridgePlugin = existente ?: UnboundBridgePlugin(godot)
    }

    override fun getActivity() = this

    override fun getGodot(): Godot? = godotFragment?.godot

    /** El registro del plugin en Engine lo hace la biblioteca: GDScript lo ve
     *  como Engine.get_singleton("UnboundBridge") y conecta tool_request. */
    override fun getHostPlugins(godot: Godot): Set<GodotPlugin> {
        iniciarPluginSiHaceFalta(godot)
        return bridgePlugin?.let { setOf(it) } ?: emptySet()
    }
}
