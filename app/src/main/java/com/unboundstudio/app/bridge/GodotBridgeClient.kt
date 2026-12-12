package com.unboundstudio.app.bridge

import org.json.JSONObject

/**
 * Contrato de acceso al puente Godot para ViewModel, orquestador y pruebas unitarias.
 */
interface BridgeGateway {
    fun llamar(
        herramienta: String,
        args: JSONObject = JSONObject(),
        timeoutMs: Long = UnboundBridgePlugin.TIMEOUT_DEFAULT_MS,
    ): GodotBridgeClient.Respuesta

    fun ping(eco: String = "spike"): GodotBridgeClient.Respuesta =
        llamar("ping", JSONObject().put("eco", eco))
}

/**
 * Cliente tipado del puente para el lado Kotlin (Fase 0: spike; Fase 4: agente).
 * Parsea el contrato estándar de PUENTE.md §0 y mide latencia con nanotime.
 */
class GodotBridgeClient(private val plugin: UnboundBridgePlugin) : BridgeGateway {

    /** Respuesta con el contrato estándar del puente. */
    data class Respuesta(
        val ok: Boolean,
        val error: String?,
        val evidencia: JSONObject?,
        val hashEstado: String?,
        val latenciaMs: Double,
        val json: String,
    )

    /**
     * Ejecuta una herramienta y espera la respuesta del motor real.
     * Bloqueante: llamar desde un hilo de trabajo (Dispatchers.IO).
     */
    override fun llamar(herramienta: String, args: JSONObject, timeoutMs: Long): Respuesta {
        val inicio = System.nanoTime()
        val json = plugin.llamarHerramienta(herramienta, args.toString(), timeoutMs)
        val latenciaMs = (System.nanoTime() - inicio) / 1_000_000.0
        return parsear(json, latenciaMs)
    }

    fun parsear(json: String, latenciaMs: Double = 0.0): Respuesta = try {
        val obj = JSONObject(json)
        Respuesta(
            ok = obj.optBoolean("ok", false),
            // org.json coacciona JSON null a "null" (string): leer con opt() y tratar NULL.
            error = cadena(obj, "error"),
            evidencia = obj.optJSONObject("evidencia"),
            hashEstado = cadena(obj, "hash_estado"),
            latenciaMs = latenciaMs,
            json = json,
        )
    } catch (e: Exception) {
        Respuesta(ok = false, error = "respuesta no parseable: ${e.message}", evidencia = null, hashEstado = null, latenciaMs = latenciaMs, json = json)
    }

    private fun cadena(obj: JSONObject, clave: String): String? {
        val valor = obj.opt(clave) ?: return null
        return if (valor == JSONObject.NULL) null else valor.toString()
    }

    /** Ping del spike (Fase 0 punto 4): eco con versiones del motor. */
    override fun ping(eco: String): Respuesta {
        val args = JSONObject().put("eco", eco)
        return llamar("ping", args)
    }
}
