package com.unboundstudio.app.projects

import org.json.JSONArray
import org.json.JSONObject

enum class GameOrientation(val id: String, val label: String) {
    VERTICAL("vertical", "Vertical"),
    HORIZONTAL("horizontal", "Horizontal");

    companion object {
        fun fromId(id: String?): GameOrientation =
            entries.firstOrNull { it.id.equals(id, ignoreCase = true) } ?: HORIZONTAL
    }
}

enum class GameQuality(val id: String, val label: String, val bridgeProfile: String) {
    LOW("baja", "Baja", "low"),
    MEDIUM("media", "Media", "medium"),
    HIGH("alta", "Alta", "high");

    companion object {
        fun fromId(id: String?): GameQuality =
            entries.firstOrNull {
                it.id.equals(id, ignoreCase = true) || it.bridgeProfile.equals(id, ignoreCase = true)
            } ?: MEDIUM
    }
}

enum class GameCameraPreset(val id: String, val label: String, val bridgeMode: String) {
    ORBITAL("orbital", "Orbital", "3d_orbital"),
    FIRST_PERSON("primera", "1ª persona", "3d_fixed"),
    THIRD_PERSON("tercera", "3ª persona", "3d_follow"),
    FIXED("fija", "Fija", "3d_fixed"),
    TOP_DOWN("cenital", "Cenital", "3d_top_down");

    companion object {
        fun fromId(id: String?): GameCameraPreset =
            entries.firstOrNull { it.id.equals(id, ignoreCase = true) } ?: ORBITAL
    }
}

data class GameSheet(
    val nombre: String = "Mi Juego 3D",
    val orientacion: GameOrientation = GameOrientation.HORIZONTAL,
    val camara: GameCameraPreset = GameCameraPreset.ORBITAL,
    val calidad: GameQuality = GameQuality.MEDIUM,
    val idiomas: List<String> = listOf("es"),
    val pais: String = "ES",
    val logoTexto: String = "",
) {
    fun toJson(): JSONObject = JSONObject()
        .put("nombre", nombre)
        .put("orientacion", orientacion.id)
        .put("camara", camara.id)
        .put("calidad", calidad.id)
        .put("idiomas", JSONArray(idiomas))
        .put("pais", pais)
        .put("logo", logoTexto.ifBlank { nombre })

    companion object {
        fun fromJson(json: JSONObject?): GameSheet {
            if (json == null) return GameSheet()
            val langsArr = json.optJSONArray("idiomas")
            val langs = buildList {
                if (langsArr != null) {
                    for (i in 0 until langsArr.length()) {
                        langsArr.optString(i).trim().takeIf { it.isNotEmpty() }?.let { add(it) }
                    }
                }
            }.ifEmpty { listOf("es") }
            return GameSheet(
                nombre = json.optString("nombre", "Mi Juego 3D").ifBlank { "Mi Juego 3D" },
                orientacion = GameOrientation.fromId(json.optString("orientacion")),
                camara = GameCameraPreset.fromId(json.optString("camara")),
                calidad = GameQuality.fromId(json.optString("calidad")),
                idiomas = langs,
                pais = json.optString("pais", "ES").ifBlank { "ES" },
                logoTexto = json.optString("logo", ""),
            )
        }
    }
}

data class DesignDocument(
    val vision: String,
    val estadosFlujo: List<String> = listOf("portada", "partida", "pausa", "resultado"),
    val estadoInicial: String = "partida",
    val transicionesClave: List<String> = emptyList(),
    val interaccionYControles: String = "",
    val mecanicasYReglas: List<String> = emptyList(),
    val modulosSugeridos: List<String> = emptyList(),
    val criteriosAceptacion: List<String> = emptyList(),
) {
    fun toJson(): JSONObject = JSONObject()
        .put("vision", vision)
        .put(
            "flujo_deseado",
            JSONObject()
                .put("estados", JSONArray(estadosFlujo))
                .put("estado_inicial", estadoInicial)
                .put("transiciones_clave", JSONArray(transicionesClave)),
        )
        .put("interaccion_y_controles", interaccionYControles)
        .put("mecanicas_y_reglas_narrativas", JSONArray(mecanicasYReglas))
        .put("modulos_opcionales_sugeridos", JSONArray(modulosSugeridos))
        .put("criterios_de_aceptacion", JSONArray(criteriosAceptacion))

    fun resumenLegible(): String = buildString {
        appendLine(vision)
        if (mecanicasYReglas.isNotEmpty()) {
            appendLine("Mecánicas: ${mecanicasYReglas.joinToString(" · ")}")
        }
        if (interaccionYControles.isNotBlank()) {
            appendLine("Controles: $interaccionYControles")
        }
        if (criteriosAceptacion.isNotEmpty()) {
            append("Verificación: ${criteriosAceptacion.joinToString(" · ")}")
        }
    }.trim()

    companion object {
        fun fromJson(json: JSONObject?): DesignDocument? {
            if (json == null) return null
            val vision = json.optString("vision", "").trim()
            if (vision.isEmpty()) return null
            val flujo = json.optJSONObject("flujo_deseado")
            return DesignDocument(
                vision = vision,
                estadosFlujo = jsonArrayToList(flujo?.optJSONArray("estados")).ifEmpty {
                    listOf("portada", "partida", "pausa", "resultado")
                },
                estadoInicial = flujo?.optString("estado_inicial", "partida")?.ifBlank { "partida" } ?: "partida",
                transicionesClave = jsonArrayToList(flujo?.optJSONArray("transiciones_clave")),
                interaccionYControles = json.optString("interaccion_y_controles", "").trim(),
                mecanicasYReglas = jsonArrayToList(json.optJSONArray("mecanicas_y_reglas_narrativas")),
                modulosSugeridos = jsonArrayToList(json.optJSONArray("modulos_opcionales_sugeridos")),
                criteriosAceptacion = jsonArrayToList(json.optJSONArray("criterios_de_aceptacion")),
            )
        }

        private fun jsonArrayToList(arr: JSONArray?): List<String> {
            if (arr == null) return emptyList()
            return buildList {
                for (i in 0 until arr.length()) {
                    arr.optString(i).trim().takeIf { it.isNotEmpty() }?.let { add(it) }
                }
            }
        }
    }
}

data class ProjectCheckpoint(
    val id: String,
    val label: String,
    val phaseLabel: String,
    val stepCount: Int,
    val createdAtMs: Long,
    val scenePath: String,
    val designDoc: DesignDocument? = null,
    val approvedPlanSummary: String? = null,
) {
    fun toJson(): JSONObject = JSONObject()
        .put("id", id)
        .put("label", label)
        .put("phase_label", phaseLabel)
        .put("step_count", stepCount)
        .put("created_at_ms", createdAtMs)
        .put("scene_path", scenePath)
        .put("design_doc", designDoc?.toJson() ?: JSONObject.NULL)
        .put("approved_plan_summary", approvedPlanSummary ?: JSONObject.NULL)

    companion object {
        fun fromJson(json: JSONObject?): ProjectCheckpoint? {
            if (json == null) return null
            val id = json.optString("id", "").trim()
            val scenePath = json.optString("scene_path", "").trim()
            if (id.isEmpty() || scenePath.isEmpty()) return null
            return ProjectCheckpoint(
                id = id,
                label = json.optString("label", "Punto de control").ifBlank { "Punto de control" },
                phaseLabel = json.optString("phase_label", "Estudio").ifBlank { "Estudio" },
                stepCount = json.optInt("step_count", 0),
                createdAtMs = json.optLong("created_at_ms", 0L),
                scenePath = scenePath,
                designDoc = DesignDocument.fromJson(json.optJSONObject("design_doc")),
                approvedPlanSummary = json.optString("approved_plan_summary", "").takeIf { it.isNotBlank() && it != "null" },
            )
        }
    }
}

data class ProjectJournal(
    val currentPhase: String = "Inicial",
    val pendingPrompt: String = "",
    val approvedPlan: DesignDocument? = null,
    val lastScenePath: String? = null,
    val wasInterrupted: Boolean = false,
    val updatedAtMs: Long = 0L,
) {
    fun toJson(): JSONObject = JSONObject()
        .put("current_phase", currentPhase)
        .put("pending_prompt", pendingPrompt)
        .put("approved_plan", approvedPlan?.toJson() ?: JSONObject.NULL)
        .put("last_scene_path", lastScenePath ?: JSONObject.NULL)
        .put("was_interrupted", wasInterrupted)
        .put("updated_at_ms", updatedAtMs)

    companion object {
        fun fromJson(json: JSONObject?): ProjectJournal {
            if (json == null) return ProjectJournal()
            return ProjectJournal(
                currentPhase = json.optString("current_phase", "Inicial").ifBlank { "Inicial" },
                pendingPrompt = json.optString("pending_prompt", ""),
                approvedPlan = DesignDocument.fromJson(json.optJSONObject("approved_plan")),
                lastScenePath = json.optString("last_scene_path", "").takeIf { it.isNotBlank() && it != "null" },
                wasInterrupted = json.optBoolean("was_interrupted", false),
                updatedAtMs = json.optLong("updated_at_ms", 0L),
            )
        }
    }
}

data class StudioProject(
    val id: String,
    val sheet: GameSheet,
    val designDoc: DesignDocument? = null,
    val checkpoints: List<ProjectCheckpoint> = emptyList(),
    val journal: ProjectJournal = ProjectJournal(),
    val assetIds: List<String> = emptyList(),
    val createdAtMs: Long,
    val updatedAtMs: Long,
) {
    val latestScenePath: String?
        get() = checkpoints.firstOrNull()?.scenePath ?: journal.lastScenePath

    fun toJson(): JSONObject {
        val cps = JSONArray().apply {
            checkpoints.forEach { put(it.toJson()) }
        }
        return JSONObject()
            .put("id", id)
            .put("sheet", sheet.toJson())
            .put("design_doc", designDoc?.toJson() ?: JSONObject.NULL)
            .put("checkpoints", cps)
            .put("journal", journal.toJson())
            .put("asset_ids", JSONArray(assetIds))
            .put("created_at_ms", createdAtMs)
            .put("updated_at_ms", updatedAtMs)
    }

    companion object {
        fun fromJson(json: JSONObject?): StudioProject? {
            if (json == null) return null
            val id = json.optString("id", "").trim()
            if (id.isEmpty()) return null
            val cpsArr = json.optJSONArray("checkpoints")
            val cps = buildList {
                if (cpsArr != null) {
                    for (i in 0 until cpsArr.length()) {
                        ProjectCheckpoint.fromJson(cpsArr.optJSONObject(i))?.let { add(it) }
                    }
                }
            }
            val assetsArr = json.optJSONArray("asset_ids")
            val assets = buildList {
                if (assetsArr != null) {
                    for (i in 0 until assetsArr.length()) {
                        assetsArr.optString(i).trim().takeIf { it.isNotEmpty() }?.let { add(it) }
                    }
                }
            }
            return StudioProject(
                id = id,
                sheet = GameSheet.fromJson(json.optJSONObject("sheet")),
                designDoc = DesignDocument.fromJson(json.optJSONObject("design_doc")),
                checkpoints = cps,
                journal = ProjectJournal.fromJson(json.optJSONObject("journal")),
                assetIds = assets,
                createdAtMs = json.optLong("created_at_ms", 0L),
                updatedAtMs = json.optLong("updated_at_ms", 0L),
            )
        }
    }
}
