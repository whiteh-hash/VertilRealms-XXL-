package com.unboundstudio.app.agent

import com.unboundstudio.app.bridge.BridgeGateway
import com.unboundstudio.app.projects.DesignDocument
import com.unboundstudio.app.projects.GameSheet
import kotlin.coroutines.coroutineContext
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.withContext
import org.json.JSONObject

/**
 * Orquestador Tool-Calling BYOK de Fases 4–5 (plan.md §§8.2, 9 & 12):
 * Soporta propuesta previa de Documento de Diseño y ciclo inspect -> plan -> act -> verify -> save.
 */
class AgentOrchestrator(
    private val bridge: BridgeGateway,
    private val llmClient: LlmProviderClient = LlmProviderClient(),
) {

    suspend fun proposeDesignPlan(
        prompt: String,
        config: LlmConfig,
        sheet: GameSheet? = null,
        feedback: String? = null,
        previousDoc: DesignDocument? = null,
    ): Result<DesignDocument> {
        val cleanPrompt = prompt.trim()
        if (cleanPrompt.isEmpty()) {
            return Result.failure(IllegalArgumentException("El prompt está vacío."))
        }
        if (!config.isConfigured) {
            return Result.failure(IllegalStateException("Configura tu API Key BYOK en IA y Motor."))
        }

        val sheetContext = sheet?.let {
            """
            Ficha del juego del usuario (sin género bloqueado):
            - Nombre: ${it.nombre}
            - Orientación: ${it.orientacion.id}
            - Cámara: ${it.camara.id}
            - Calidad objetivo: ${it.calidad.id}
            - Idiomas: ${it.idiomas.joinToString(", ")}
            """.trimIndent()
        } ?: "Sin ficha explícita; infiere configuración equilibrada."

        val previousSection = if (previousDoc != null && !feedback.isNullOrBlank()) {
            """
            Plan previo propuesto:
            ${previousDoc.toJson()}

            Ajuste pedido por el usuario:
            $feedback
            """.trimIndent()
        } else {
            ""
        }

        val planningSystemPrompt = """
            Eres el director de diseño de videojuegos de VertilRealms.
            Idioma de respuesta: ${config.responseLanguage}.
            Devuelve ÚNICAMENTE un objeto JSON válido siguiendo la estructura descriptiva agnóstica de plan.md §12 (sin bloqueos de género ni texto fuera del JSON):
            {
              "vision": "descripción clara y atractiva de la experiencia, estética y ritmo",
              "flujo_deseado": {
                "estados": ["lista libre de estados del juego"],
                "estado_inicial": "estado inicial",
                "transiciones_clave": ["transiciones clave"]
              },
              "interaccion_y_controles": "cómo juega e interactúa el usuario",
              "mecanicas_y_reglas_narrativas": ["reglas o mecánicas en lenguaje claro"],
              "modulos_opcionales_sugeridos": ["ej. camera_rig, touch_controls, stat_bag si aplican"],
              "criterios_de_aceptacion": ["qué debe probarse en Godot para darlo por bueno"]
            }
        """.trimIndent()

        val userMsg = buildString {
            appendLine(sheetContext)
            appendLine("Solicitud del usuario:")
            appendLine(cleanPrompt)
            if (previousSection.isNotBlank()) {
                appendLine()
                appendLine(previousSection)
            }
        }.trim()

        return runCatching {
            val turn = withContext(Dispatchers.IO) {
                llmClient.generateTurn(
                    config = config,
                    systemPrompt = planningSystemPrompt,
                    messages = listOf(LlmMessage.User(userMsg)),
                    tools = emptyList(),
                )
            }
            val rawText = turn.text?.trim().orEmpty()
            parseDesignDocument(rawText, cleanPrompt)
        }
    }

    fun run(
        prompt: String,
        config: LlmConfig,
        sheet: GameSheet? = null,
        approvedDesign: DesignDocument? = null,
        attachedAssets: List<com.unboundstudio.app.assets.CatalogAsset> = emptyList(),
    ): Flow<AgentEvent> = flow {
        val cleanPrompt = prompt.trim()
        if (cleanPrompt.isEmpty()) {
            emit(AgentEvent.Failed("El prompt está vacío.", 0))
            return@flow
        }
        if (!config.isConfigured) {
            emit(AgentEvent.Failed("Configura tu API Key BYOK y modelo en Ajustes para usar el Agente IA.", 0))
            return@flow
        }

        val maxSteps = config.normalizedMaxSteps()
        val effectiveQuery = if (attachedAssets.isNotEmpty()) "$cleanPrompt asset gltf pbr hdri" else cleanPrompt
        val tools = BridgeToolCatalog.selectTools(effectiveQuery, config.toolScope)
        emit(
            AgentEvent.Started(
                prompt = cleanPrompt,
                provider = config.provider,
                model = config.model,
                toolCount = tools.size,
                maxSteps = maxSteps,
            ),
        )

        val systemPrompt = buildSystemPrompt(config, sheet, approvedDesign, attachedAssets)
        val history = mutableListOf<LlmMessage>(
            LlmMessage.User(cleanPrompt),
        )

        var stepsUsed = 0
        var toolCallsExecuted = 0

        try {
            while (stepsUsed < maxSteps) {
                coroutineContext.ensureActive()
                stepsUsed++
                emit(AgentEvent.Thinking(step = stepsUsed, maxSteps = maxSteps))

                val turn = withContext(Dispatchers.IO) {
                    llmClient.generateTurn(
                        config = config,
                        systemPrompt = systemPrompt,
                        messages = history,
                        tools = tools,
                    )
                }

                if (!turn.text.isNullOrBlank()) {
                    emit(AgentEvent.AssistantThought(step = stepsUsed, text = turn.text))
                }

                history.add(LlmMessage.Assistant(text = turn.text, toolCalls = turn.toolCalls))

                if (turn.toolCalls.isEmpty()) {
                    val summary = turn.text?.takeIf { it.isNotBlank() }
                        ?: "Construcción completada en Godot ($toolCallsExecuted llamadas al puente)."
                    emit(
                        AgentEvent.Completed(
                            finalMessage = summary,
                            stepsUsed = stepsUsed,
                            toolCallsExecuted = toolCallsExecuted,
                        ),
                    )
                    return@flow
                }

                for (call in turn.toolCalls) {
                    coroutineContext.ensureActive()
                    val argsText = call.arguments.toString()
                    emit(
                        AgentEvent.ToolExecuting(
                            step = stepsUsed,
                            toolName = call.name,
                            argsSummary = argsText.take(120),
                        ),
                    )

                    val effectiveArgs = if (call.name == "studio_camera_control" && !call.arguments.has("source")) {
                        JSONObject(call.arguments.toString()).put("source", "ai")
                    } else {
                        call.arguments
                    }
                    val resp = withContext(Dispatchers.IO) {
                        bridge.llamar(call.name, effectiveArgs)
                    }
                    toolCallsExecuted++

                    val resultSummary = if (resp.ok) {
                        resp.evidencia?.toString()?.take(140) ?: "ok"
                    } else {
                        resp.error ?: "Error en ${call.name}"
                    }
                    emit(
                        AgentEvent.ToolCompleted(
                            step = stepsUsed,
                            toolName = call.name,
                            ok = resp.ok,
                            summary = resultSummary,
                            latencyMs = resp.latenciaMs,
                        ),
                    )

                    val toolPayload = JSONObject()
                        .put("ok", resp.ok)
                        .put("error", resp.error ?: JSONObject.NULL)
                        .put("evidencia", resp.evidencia ?: JSONObject.NULL)
                        .put("hash_estado", resp.hashEstado ?: JSONObject.NULL)
                        .toString()
                    history.add(
                        LlmMessage.ToolResult(
                            toolCallId = call.id,
                            toolName = call.name,
                            contentJson = toolPayload,
                        ),
                    )
                }

                compactHistoryIfNeeded(history)
            }

            emit(
                AgentEvent.Failed(
                    error = "Se alcanzó el límite configurado de $maxSteps pasos.",
                    stepsUsed = stepsUsed,
                ),
            )
        } catch (_: CancellationException) {
            emit(AgentEvent.Cancelled(stepsUsed = stepsUsed))
        } catch (e: Exception) {
            emit(
                AgentEvent.Failed(
                    error = e.message ?: "Error en el orquestador LLM",
                    stepsUsed = stepsUsed,
                ),
            )
        }
    }

    /**
     * Mantiene la ventana de historial manejable conservando siempre el prompt original
     * y los turnos más recientes para no exceder el contexto en sesiones largas (plan.md §8.6).
     */
    private fun compactHistoryIfNeeded(history: MutableList<LlmMessage>) {
        val maxMessages = 36
        if (history.size <= maxMessages) return
        val firstPrompt = history.first()
        var cutIndex = history.size - 24
        while (cutIndex < history.size && history[cutIndex] is LlmMessage.ToolResult) {
            cutIndex++
        }
        if (cutIndex <= 1 || cutIndex >= history.size) return
        val tail = history.subList(cutIndex, history.size).toList()
        history.clear()
        history.add(firstPrompt)
        history.add(
            LlmMessage.User(
                "[Resumen de contexto: continúa desde el estado actual de Godot; si necesitas revisar el árbol usa scene_tree_walk.]",
            ),
        )
        history.addAll(tail)
    }

    private fun parseDesignDocument(rawText: String, fallbackPrompt: String): DesignDocument {
        val cleaned = rawText
            .removePrefix("```json")
            .removePrefix("```")
            .removeSuffix("```")
            .trim()
        val startIdx = cleaned.indexOf('{')
        val endIdx = cleaned.lastIndexOf('}')
        if (startIdx >= 0 && endIdx > startIdx) {
            val jsonCandidate = cleaned.substring(startIdx, endIdx + 1)
            val parsed = runCatching { DesignDocument.fromJson(JSONObject(jsonCandidate)) }.getOrNull()
            if (parsed != null) return parsed
        }
        val fallbackVision = cleaned.ifBlank { "Experiencia interactiva 3D para: $fallbackPrompt" }
        return DesignDocument(
            vision = fallbackVision.take(400),
            interaccionYControles = "Interacción táctil directa y cámara 3D adaptada",
            mecanicasYReglas = listOf("Construcción progresiva en /root/VertilSandbox"),
            criteriosAceptacion = listOf("Sin errores en game_errors", "Geometría con material PBR visible"),
        )
    }

    private fun buildSystemPrompt(
        config: LlmConfig,
        sheet: GameSheet?,
        approvedDesign: DesignDocument?,
        attachedAssets: List<com.unboundstudio.app.assets.CatalogAsset> = emptyList(),
    ): String {
        val sheetBlock = sheet?.let {
            """
            REFERENCIAS DEL PROYECTO (preferencias iniciales editables; NO limitan geometría ni fuerzan bloques primitivos):
            - Nombre: ${it.nombre} · Orientación: ${it.orientacion.id} · Cámara base: ${it.camara.id} (${it.camara.bridgeMode}) · Calidad: ${it.calidad.bridgeProfile} · Idiomas: ${it.idiomas.joinToString(", ")}
            """.trimIndent()
        }.orEmpty()

        val planBlock = approvedDesign?.let {
            """
            PLAN APROBADO POR EL USUARIO (plan.md §12):
            ${it.toJson()}
            """.trimIndent()
        }.orEmpty()

        val assetsBlock = if (attachedAssets.isNotEmpty()) {
            val lines = attachedAssets.joinToString("\n") { a ->
                "- ${a.id} (${a.resourceCategory.label}/${a.resourceSubtype.label}, ${a.license}): entry=${a.godotEntryPath.ifBlank { "sin descargar" }} maps=${a.godotPbrMaps}"
            }
            """
            ASSETS CC0 SELECCIONADOS POR EL USUARIO (respeta su categoría real: modelos con asset_import_gltf/asset_import_universal, materiales/shaders con asset_preview_material_or_shader o asset_apply_pbr_maps sobre malla destino, terrenos con asset_import_heightmap, HDRI con asset_apply_hdri, audio con asset_import_audio, fuentes con asset_import_font):
            $lines
            REGLA CRÍTICA: Nunca conviertas audio, fuentes, HDRIs o materiales sueltos en cubos genéricos. Respeta la elevación real de terrenos aunque crucen Y=0.
            """.trimIndent()
        } else {
            ""
        }

        return """
            Eres el director autónomo de producción de videojuegos 3D de VertilRealms sobre Godot 4.8 real.
            Idioma de respuesta para el usuario: ${config.responseLanguage}.
            $sheetBlock
            $planBlock
            $assetsBlock

            PRINCIPIO DE CONSTRUCCIÓN PROGRESIVA EN VIVO:
            El usuario observa el viewport 3D nativo de Godot en tiempo real sobre una grilla infinita sin límites de terreno (desde escenas pequeñas hasta mundos abiertos de kilómetros). Construye por capas ordenadas bajo /root/VertilSandbox para que cada elemento aparezca inmediatamente en pantalla:
            1. Inspecciona /root (scene_tree_walk) y asegura el nodo raíz /root/VertilSandbox (node_create padre="/root", clase="Node3D", nombre="VertilSandbox").
            2. Entorno e iluminación primero: environment_setup(background_mode="sky", glow_enabled=true, fog_enabled=true) + light_setup_shadows(tipo="directional", shadows=true) + terreno/suelo bajo /root/VertilSandbox.
            3. Geometría y mundo visibles paso a paso:
               - PARA MUNDOS ABIERTOS, BOSQUES, PRADERAS O TERRENOS INFINITOS:
                 * NUNCA crees un PlaneMesh gigante plano verde neón ni bloques primitivos repetidos como suelo único.
                 * Usa SIEMPRE el mismo nodo TerrainStreamer en orden: procedural_seed_set(padre="/root/VertilSandbox", nombre="TerrainStreamer", seed=..., frequency=0.025, height_amplitude=6.0) -> biome_define(streamer="/root/VertilSandbox/TerrainStreamer", id="pradera", min_height=-8.0, max_height=4.0, ground_color=...) + biome_define(streamer="/root/VertilSandbox/TerrainStreamer", id="colina", min_height=4.0, max_height=20.0, ground_color=...) -> chunk_stream_configure(streamer="/root/VertilSandbox/TerrainStreamer", chunk_size=32.0, active_radius=1, step_now=true) para generar chunks 3D con relieve real y sombreado orgánico.
                 * Puebla vegetación y rocas sobre el terreno real con multimesh_populate: Trees (shape="tree", count=40..70, area_size={"${'$'}type":"Vector2","x":84,"y":84}, use_colors=true), Grass (shape="grass", count=90..140, area_size={"${'$'}type":"Vector2","x":64,"y":64}, use_colors=true) y Rocks (shape="rock", count=18..30, use_colors=true), pasando streamer="/root/VertilSandbox/TerrainStreamer".
                 * Solo añade touch_controls_attach o CharacterBody3D si el usuario pide personaje o controles; si dice "sin personaje", no añadas controles táctiles ni avatar.
               - PARA PROPS, ARQUITECTURA O OBJETOS INDIVIDUALES:
                 * Usa CSGBox3D / CSGSphere3D / CSGCylinder3D (ajustando size/radius/height y position) o MeshInstance3D asignando su propiedad "mesh" con {"${'$'}type":"BoxMesh","size":{"${'$'}type":"Vector3","x":2,"y":1,"z":2}} (o SphereMesh, CylinderMesh, CapsuleMesh, PlaneMesh). Nunca dejes un MeshInstance3D vacío sin malla.
                 * Aplica materiales PBR (material_create_pbr pasando "nombre" explícito + material_assign_mesh usando el id devuelto res_mem://<nombre> o pasando albedo_color inline). Si pasas un Mesh en caché o un Node3D agrupador a material_assign_mesh, también se aplica automáticamente.
            4. Mecánicas, partículas, animaciones y controles: animation_add_clip + animation_play_control, particles_emit_setup, touch_controls_attach (solo si procede), y scripts GDScript (script_write -> script_compile -> script_attach) respetando el sandbox (sin OS, HTTPRequest, WebSocketPeer, Thread ni DirAccess/FileAccess fuera de res://).
            5. Encuadra y verifica antes de entregar (plan.md §9.2): cuando crees o importes modelos, puedes solicitar studio_camera_control(accion="focus", ruta="<nodo_importado>", source="ai") — el motor respeta automáticamente si el usuario está navegando manualmente la cámara —, ejecuta test_run_design_checks y game_errors (y corrige si algo falla), y guarda la escena con resource_save.

            REGLAS ESTRICTAS DE GODOT 4.8 (OBLIGATORIAS):
            - SISTEMA DE COORDENADAS Y-UP: +Y es hacia arriba (cielo). Apoya los objetos y construcciones sobre el suelo (Y >= altura del terreno, nunca debajo de la malla ni con rotaciones invertidas en X/Z).
            - PROHIBIDO usar clases heredadas de Godot 3 que no existen en Godot 4.8: nunca uses Spatial, SpatialMaterial, StandardMaterial, UnshadedMaterial3D, FixedSpatialMaterial, ParticlesMaterial, KinematicBody3D, Particles, NavigationMeshInstance, GIProbe ni BakedLightmap.
            - Usa exclusivamente clases reales de Godot 4.8: Node3D, StandardMaterial3D (con shading_mode=0 para SHADING_MODE_UNSHADED), ShaderMaterial, Shader, CharacterBody3D, GPUParticles3D, NavigationRegion3D, MeshInstance3D y CSGBox3D/CSGSphere3D/CSGCylinder3D.
            - NUNCA uses node_create para Resources (StandardMaterial3D, ShaderMaterial, Shader, Material, BoxMesh). Usa resource_create (o material_create_pbr / shader_create) para crear recursos y material_assign_mesh o node_set_property para asignarlos.
            - En node_set_property envía tipos reales: {"${'$'}type":"Vector3","x":0,"y":1,"z":0} para Vector3, {"${'$'}type":"Color","r":1,"g":0.5,"b":0,"a":1} para Color, números reales para floats/ints (no strings como "45") y nunca uses scale con componentes 0.
            - Antes de script_attach, asegúrate de que script_compile haya pasado y de que el 'extends <Clase>' del script .gd coincida con la clase real del nodo destino (ej. extends Node3D para Node3D, extends CharacterBody3D para CharacterBody3D). Usa project_file_list y script_read para inspeccionar scripts o archivos existentes antes de modificarlos.
            - Para clonar o reutilizar prefabs usa node_duplicate o scene_instantiate; para grupos usa node_group_manage; para recursos en caché usa resource_manage; en node_connect_signal / node_disconnect_signal / audio_attach_sfx usa el parámetro "senal" (sin ñ).

            REGLAS DEL PUENTE:
            - Todo cambio debe ejecutarse llamando herramientas reales; nunca asumas que algo existe sin confirmarlo con {ok, error, evidencia, hash_estado}.
            - Si una herramienta responde ok=false, lee el campo 'error' y corrígelo en el siguiente paso.
            - Al finalizar, responde brevemente en lenguaje natural qué mundo o juego construiste y verificaste.
        """.trimIndent()
    }
}
