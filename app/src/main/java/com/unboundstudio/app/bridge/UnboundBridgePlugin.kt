package com.unboundstudio.app.bridge

import android.util.Log
import java.util.concurrent.CompletableFuture
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException
import java.util.concurrent.atomic.AtomicInteger
import org.godotengine.godot.Godot
import org.godotengine.godot.plugin.GodotPlugin
import org.godotengine.godot.plugin.SignalInfo
import org.godotengine.godot.plugin.UsedByGodot

/**
 * Plugin de puente Unbound Studio (spec v0.3.1 §8, PUENTE.md, Fase 0 punto 4).
 *
 * Transporte Kotlin → GDScript: la señal [TOOL_REQUEST] la recoge el autoload
 * `GodotBridge` del runtime y ejecuta la herramienta pedida contra el motor real.
 * Transporte GDScript → Kotlin: [toolResponse] (@UsedByGodot) devuelve la respuesta
 * con el contrato estándar {ok, error, evidencia, hash_estado}.
 *
 * Todo corre en el MISMO proceso (decisión v0.3.1 §4): la señal es JNI directo
 * del plugin; la latencia se mide en el spike de la pantalla Compose.
 *
 * LECCIÓN DEL TELÉFONO (11-dic-2026): en Godot 4.8.0.stable `emitSignal` lanza
 * `IllegalArgumentException("Signal X is not registered for this plugin")` si la
 * señal aún no se registró con el nativo, y el catch interno lo TRAGA con un
 * simple Log.w. El registro ocurre en onInitRenderView, DESPUÉS de initEngine, y
 * el autoload de GDScript conecta aún más tarde (durante Main::start). El ping
 * automático de la UI disparaba antes de todo eso y perdía la emisión en
 * silencio → timeout de 20 s. Arreglo: esperar a [listoBucle]
 * (onGodotMainLoopStarted) y al handshake [puenteListo] del autoload antes de
 * emitir la primera señal.
 */
class UnboundBridgePlugin(godot: Godot) : GodotPlugin(godot) {

    companion object {
        /** Señal: (id: Int, herramienta: String, argsJson: String). */
        val TOOL_REQUEST = SignalInfo(
            "tool_request",
            Int::class.javaObjectType,
            String::class.java,
            String::class.java,
        )
        const val TIMEOUT_DEFAULT_MS = 20_000L
        const val NOMBRE = "UnboundBridge"
        const val TAG = "UnboundBridge"
    }

    override fun getPluginName() = NOMBRE

    override fun getPluginSignals(): MutableSet<SignalInfo> = mutableSetOf(TOOL_REQUEST)

    /**
     * True cuando el bucle principal del motor ya arrancó: el plugin está
     * registrado con el nativo (registeredSignals lleno) y el autoload de
     * GDScript ya ejecutó _ready (conectó tool_request). Lo marca el callback
     * oficial onGodotMainLoopStarted, que Godot invoca a cada plugin después de
     * Main::start.
     */
    @Volatile
    private var listoBucle = false

    /** Versión del puente reportada por el autoload vía [puenteListo]. */
    @Volatile
    private var handshakeVersion: String? = null

    private val pendientes = ConcurrentHashMap<Int, CompletableFuture<String>>()
    private val contador = AtomicInteger(0)

    override fun onGodotMainLoopStarted() {
        super.onGodotMainLoopStarted()
        listoBucle = true
        Log.i(TAG, "bucle principal del motor arrancado; puente listo para emitir tool_request")
    }

    /** Callback desde GDScript con la respuesta JSON de la herramienta. */
    @UsedByGodot
    fun toolResponse(id: Int, respuestaJson: String) {
        pendientes.remove(id)?.complete(respuestaJson)
    }

    /**
     * Handshake: el autoload GodotBridge llama esto justo después de conectar
     * la señal tool_request. Confirma el camino GDScript → Kotlin y permite
     * diagnosticar (motor sin autoload ≠ motor sin plugin).
     */
    @UsedByGodot
    fun puenteListo(versionPuente: String) {
        handshakeVersion = versionPuente
        Log.i(TAG, "handshake del autoload GodotBridge recibido (puente $versionPuente)")
    }

    /** Estado del arranque del motor para la UI del spike. */
    fun listo(): Boolean = listoBucle

    /** Versión del puente confirmada por handshake (null si aún no conectó). */
    fun versionPuente(): String? = handshakeVersion

    /**
     * Bloquea hasta que el motor esté listo para recibir tool_request.
     * Devuelve null si está listo, o el mensaje de diagnóstico del porqué no.
     * Debe ejecutarse fuera del hilo principal (Dispatchers.IO): hace sleep.
     */
    private fun esperarMotorListo(herramienta: String, timeoutMs: Long): String? {
        val inicio = System.nanoTime()
        fun ms(): Long = (System.nanoTime() - inicio) / 1_000_000L
        while (!listoBucle) {
            if (ms() >= timeoutMs) {
                return "el motor Godot no terminó de arrancar en $timeoutMs ms (sin bucle principal)"
            }
            Thread.sleep(100)
        }
        // Gracia breve para el handshake: el autoload conecta durante Main::start,
        // justo antes de que onGodotMainLoopStarted dispare listoBucle.
        val limiteHandshake = ms() + 5_000L
        while (handshakeVersion == null && ms() < limiteHandshake && ms() < timeoutMs) {
            Thread.sleep(100)
        }
        if (handshakeVersion == null) {
            return "el motor arrancó pero el autoload GodotBridge no confirmó conexión " +
                "(handshake ausente; revisar que godot_bridge.gd esté en los autoloads del PCK)"
        }
        return null
    }

    /**
     * Llama una herramienta del puente y bloquea hasta la respuesta del motor
     * (o timeout). Debe ejecutarse fuera del hilo principal: usar Dispatchers.IO.
     */
    fun llamarHerramienta(
        herramienta: String,
        argsJson: String = "{}",
        timeoutMs: Long = TIMEOUT_DEFAULT_MS,
    ): String {
        if (!listoBucle) {
            Log.i(TAG, "esperando arranque del motor antes de $herramienta…")
        }
        val diagnostico = esperarMotorListo(herramienta, timeoutMs)
        if (diagnostico != null) {
            return errorJson("puente no listo para $herramienta: $diagnostico")
        }
        val id = contador.incrementAndGet()
        val futuro = CompletableFuture<String>()
        pendientes[id] = futuro
        emitSignal(TOOL_REQUEST.name, id, herramienta, argsJson)
        return try {
            futuro.get(timeoutMs, TimeUnit.MILLISECONDS)
        } catch (e: TimeoutException) {
            pendientes.remove(id)
            errorJson("timeout de $timeoutMs ms esperando al motor para $herramienta")
        } catch (e: Exception) {
            pendientes.remove(id)
            errorJson("error de puente en $herramienta: ${e.message}")
        }
    }

    private fun errorJson(mensaje: String): String =
        "{\"ok\":false,\"error\":\"$mensaje\",\"evidencia\":null,\"hash_estado\":null}"
}
