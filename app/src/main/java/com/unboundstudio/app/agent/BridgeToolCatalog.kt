package com.unboundstudio.app.agent

import org.json.JSONArray
import org.json.JSONObject

/**
 * Catálogo tipado de las 90 herramientas (Capa 0 + Capa 1 + Fase 2 + Fase 3 + Fase 5 Universal Assets) de GodotBridge (PUENTE.md v1.4):
 * - Capa 0: 34 genéricos de reflexión + ping + studio_camera_control + sandbox_restore (36)
 * - Capa 1 (§3.1): 11 compuestos universales sobre los 6 Servicios Base
 * - Capa 1 (§3.2): 5 bloques Opt-In
 * - Fase 2 (§4): 14 herramientas de presentación, shaders, PBR, animación y audio 2D/3D
 * - Fase 3 (§4): 8 herramientas de streaming, biomas, MultiMesh, occluders e impostores
 * - Fase 5 Universal Assets: 16 herramientas de Tienda CC0, glTF/OBJ/FBX, PBR, Shaders, Terrenos, Audio, Fuentes y Exportación
 */
object BridgeToolCatalog {

    val allTools: List<ToolDefinition> by lazy { buildCatalog() }

    /** Disparador por palabra completa para escenas de agua/mar/clima (barco, huracán, etc.). */
    private val seaWeatherTrigger: java.util.regex.Pattern =
        java.util.regex.Pattern.compile(
            "\\b(mar|agua|barco|ola|olas|oleaje|huracan|tormenta|clima|soleado|tiempo|viento|rio|lago|oceano|isla|pesca|velero|conducir|manejar|pilotar|vehiculo)\\b"
        )

    /** Quita diacríticos para que "huracán"/"río" disparen igual que "huracan"/"rio". */
    private fun normalizarSinAcentos(texto: String): String =
        java.text.Normalizer.normalize(texto, java.text.Normalizer.Form.NFD)
            .replace(Regex("\\p{M}+"), "")

    fun selectTools(prompt: String, scope: AgentToolScope): List<ToolDefinition> {
        val all = allTools
        return when (scope) {
            AgentToolScope.ALL_62 -> all
            AgentToolScope.CAPA0_CORE -> all.filter { it.layer == "capa0" || it.layer == "capa1_core" }
            AgentToolScope.VISUAL_FX -> all.filter {
                it.layer == "capa0" || it.layer == "fase2" || it.name in setOf("camera_rig_attach", "audio_buses_setup")
            }
            AgentToolScope.WORLD_3D -> all.filter {
                it.layer == "capa0" || it.layer == "fase3" || it.name in setOf(
                    "environment_setup",
                    "light_setup_shadows",
                    "material_create_pbr",
                    "material_assign_mesh",
                    "camera_rig_attach",
                    "touch_controls_attach", "mesh_surface_build", "mesh_lathe_build", "mesh_heightfield_build", "mesh_validate",
                )
            }
            AgentToolScope.AUTO -> selectAutoTools(prompt, all)
        }
    }

    /**
     * Selecciona las herramientas relevantes por turno priorizando la Capa 0 esencial
     * y todas las herramientas de dominio/assets activadas por el prompt. Sin recorte
     * arbitrario: el límite anterior (34) dejaba fuera las 16 herramientas de assets
     * y el agente no podía importar modelos ni poblar mundos con semilla.
     */
    private fun selectAutoTools(prompt: String, all: List<ToolDefinition>): List<ToolDefinition> {
        val lower = prompt.lowercase()
        val essentialCapa0 = listOf(
            "ping",
            "classdb_list",
            "classdb_describe",
            "scene_tree_walk",
            "node_create",
            "node_delete",
            "node_reparent",
            "node_set_property",
            "node_get_property",
            "node_call_method",
            "node_connect_signal",
            "script_write",
            "script_compile",
            "script_attach",
            "resource_create",
            "resource_load",
            "resource_save",
            "game_run",
            "game_stop",
            "game_errors",
            "run_headless_test",
        )
        val triggeredNames = LinkedHashSet<String>()

        val asksNoCharacter = lower.contains("sin personaje") || lower.contains("sin jugador")
        if ((lower.contains("tactil") || lower.contains("táctil") || lower.contains("joystick") ||
                lower.contains("control") || lower.contains("runner") ||
                (lower.contains("jugador") && !asksNoCharacter) ||
                (lower.contains("personaje") && !asksNoCharacter))
        ) {
            triggeredNames.add("touch_controls_attach")
        }
        if (lower.contains("ui") || lower.contains("menu") || lower.contains("menú") ||
            lower.contains("hud") || lower.contains("pausa")
        ) {
            triggeredNames.add("ui_template_build")
            triggeredNames.add("stat_bag_attach")
        }
        if (lower.contains("tablero") || lower.contains("carta") || lower.contains("ajedrez") ||
            lower.contains("puzzle") || lower.contains("clic") || lower.contains("raycast")
        ) {
            triggeredNames.add("pointer_selector_attach")
            triggeredNames.add("save_write_read")
        }
        if (lower.contains("shader") || lower.contains("fx") || lower.contains("particula") ||
            lower.contains("partícula") || lower.contains("anima") || lower.contains("audio") ||
            lower.contains("sonido") || lower.contains("lod")
        ) {
            triggeredNames.addAll(
                listOf(
                    "shader_create",
                    "shader_set_param",
                    "particles_emit_setup",
                    "animation_add_clip",
                    "animation_play_control",
                    "audio_play_2d3d",
                    "audio_attach_sfx",
                    "mesh_lod_generate",
                ),
            )
        }
        if (lower.contains("luz") || lower.contains("luces") || lower.contains("ilumin") ||
            lower.contains("sol") || lower.contains("cielo") || lower.contains("ambiente") ||
            lower.contains("niebla") || lower.contains("atardecer") || lower.contains("noche") ||
            lower.contains("sombra") || lower.contains("glow")
        ) {
            triggeredNames.addAll(
                listOf(
                    "environment_setup",
                    "light_setup_shadows",
                    "material_create_pbr",
                    "material_assign_mesh",
                ),
            )
        }
        if (lower.contains("mundo") || lower.contains("abierto") || lower.contains("streaming") ||
            lower.contains("bioma") || lower.contains("terreno") || lower.contains("bosque") ||
            lower.contains("chunk") || lower.contains("infinit") || lower.contains("arbol") ||
            lower.contains("árbol") || lower.contains("arbor") || lower.contains("vegeta") ||
            lower.contains("pasto") || lower.contains("cesped") || lower.contains("césped") ||
            lower.contains("hierba") || lower.contains("paisaje") || lower.contains("naturaleza") ||
            lower.contains("isla") || lower.contains("montaña") || lower.contains("montana") ||
            lower.contains("pradera") || lower.contains("selva")
        ) {
            triggeredNames.addAll(
                listOf(
                    "procedural_seed_set",
                    "biome_define",
                    "chunk_stream_configure",
                    "multimesh_populate",
                    "entity_density_define",
                    "impostor_assign",
                    "environment_setup",
                    "light_setup_shadows",
                    "material_create_pbr",
                    "material_assign_mesh",
                ),
            )
            if (lower.contains("optim") || lower.contains("occlud") || lower.contains("ciudad") ||
                lower.contains("edificio") || lower.contains("pool")
            ) {
                triggeredNames.addAll(listOf("occluder_generate", "pool_configure"))
            }
        }
        if (seaWeatherTrigger.matcher(normalizarSinAcentos(lower)).find()) {
            triggeredNames.addAll(
                listOf(
                    "chunk_stream_configure",
                    "biome_define",
                    "procedural_seed_set",
                    "multimesh_populate",
                    "entity_density_define",
                    "environment_setup",
                    "light_setup_shadows",
                    "shader_create",
                    "shader_set_param",
                    "touch_controls_attach",
                    "input_action_bind",
                ),
            )
        }
        if (lower.contains("asset") || lower.contains("modelo") || lower.contains("gltf") ||
            lower.contains("glb") || lower.contains("obj") || lower.contains("fbx") ||
            lower.contains("textura") || lower.contains("hdri") || lower.contains("cielo") ||
            lower.contains("pbr") || lower.contains("poly haven") || lower.contains("ambientcg") ||
            lower.contains("cc0") || lower.contains("coleccion") || lower.contains("colección") ||
            lower.contains("heightmap") || lower.contains("terreno") || lower.contains("rig") ||
            lower.contains("skeleton") || lower.contains("fuente") || lower.contains("font") ||
            lower.contains("export")
        ) {
            triggeredNames.addAll(
                listOf(
                    "asset_search",
                    "asset_resolve",
                    "asset_classify_and_inspect",
                    "asset_import_universal",
                    "asset_import_gltf",
                    "asset_import_heightmap",
                    "asset_preview_material_or_shader",
                    "asset_apply_pbr_maps",
                    "asset_apply_hdri",
                    "asset_import_audio",
                    "asset_import_font",
                    "asset_export_resource",
                    "store_cache_list",
                ),
            )
        }

        if (lower.contains("script") || lower.contains("gdscript") || lower.contains("codigo") ||
            lower.contains("código") || lower.contains("leer") || lower.contains("archivo") ||
            lower.contains("proyecto") || lower.contains("carpeta") || lower.contains("depurar") ||
            lower.contains("debug") || lower.contains("error")
        ) {
            triggeredNames.addAll(listOf("script_read", "script_detach", "project_file_list"))
        }
        if (lower.contains("duplica") || lower.contains("clon") || lower.contains("escena") ||
            lower.contains("prefab") || lower.contains("instanc") || lower.contains("grupo") ||
            lower.contains("group") || lower.contains("señal") || lower.contains("senal") ||
            lower.contains("desconect")
        ) {
            triggeredNames.addAll(
                listOf("node_duplicate", "scene_instantiate", "node_group_manage", "node_disconnect_signal"),
            )
        }
        if (lower.contains("malla") || lower.contains("geometr") || lower.contains("vertice") ||
            lower.contains("vértice") || lower.contains("modelar") || lower.contains("modelado") ||
            lower.contains("escultura") || lower.contains("procedural") ||
            lower.contains("personaje") || lower.contains("criatura") || lower.contains("3d")
        ) {
            triggeredNames.addAll(listOf("mesh_surface_build", "mesh_lathe_build", "mesh_heightfield_build", "mesh_validate"))
        }

        if (lower.contains("material") || lower.contains("recurso") || lower.contains("resource") ||
            lower.contains("color") || lower.contains("pbr") || lower.contains("cache") ||
            lower.contains("caché")
        ) {
            triggeredNames.addAll(listOf("material_set_param", "resource_manage"))
        }
        if (lower.contains("captura") || lower.contains("visual") || lower.contains("ver") ||
            lower.contains("input") || lower.contains("prueba") || lower.contains("probar") ||
            lower.contains("flujo") || lower.contains("estado")
        ) {
            triggeredNames.addAll(listOf("game_capture", "game_input", "flow_transition_define"))
        }
        if (lower.contains("ajuste") || lower.contains("config") || lower.contains("project") ||
            lower.contains("ventana") || lower.contains("orientacion") || lower.contains("fps")
        ) {
            triggeredNames.addAll(listOf("project_settings_get", "project_settings_set", "project_metadata_set"))
        }
        if (lower.contains("restaurar") || lower.contains("checkpoint") || lower.contains("sandbox") ||
            lower.contains("revertir")
        ) {
            triggeredNames.add("sandbox_restore")
        }

        val recommendedDefaults = listOf(
            "studio_camera_control",
            "game_capture",
            "environment_setup",
            "light_setup_shadows",
            "material_create_pbr",
            "material_assign_mesh",
            "scene_instantiate",
            "node_duplicate",
            "script_read",
            "project_file_list",
            "material_set_param",
            "resource_manage",
            "node_group_manage",
            "test_run_design_checks",
            "camera_rig_attach",
            "flow_state_register",
            "flow_go",
            "input_action_bind",
            "audio_buses_setup",
            "quality_profile_configure",
            "mesh_surface_build",
            "mesh_lathe_build",
            "mesh_heightfield_build",
            "mesh_validate",
        )

        val selectedNames = LinkedHashSet<String>(essentialCapa0)
        selectedNames.addAll(triggeredNames)
        for (defName in recommendedDefaults) {
            selectedNames.add(defName)
        }

        return all.filter { it.name in selectedNames }
    }

    private fun buildCatalog(): List<ToolDefinition> = listOf(
        // --- Capa 0 (24 + ping) ---
        tool("ping", "capa0", "Verifica conexión y versiones activas del motor Godot.", obj("eco" to strProp("Texto de eco opcional"))),
        tool("classdb_list", "capa0", "Lista clases disponibles en ClassDB filtrando por texto.", obj("filtro" to strProp("Subcadena opcional de filtro"))),
        tool("classdb_describe", "capa0", "Inspecciona propiedades, métodos y señales de una clase de Godot.", obj("clase" to strProp("Nombre de clase en ClassDB")), req("clase")),
        tool("scene_tree_walk", "capa0", "Devuelve el subárbol vivo de nodos desde /root o una ruta.", obj("ruta" to strProp("Ruta inicial, por defecto /root"))),
        tool(
            "node_create",
            "capa0",
            "Crea un nodo real (subclase de Node) en el árbol de escenas bajo el nodo padre. NUNCA uses clases de Godot 3 (Spatial, SpatialMaterial, UnshadedMaterial3D, KinematicBody3D, Particles). Para materiales o shaders usa resource_create o material_create_pbr.",
            obj(
                "padre" to strProp("Ruta del padre, ej. /root o /root/VertilSandbox"),
                "clase" to strProp("Clase Node de Godot 4.8: Node3D, CSGBox3D, CSGSphere3D, CSGCylinder3D, MeshInstance3D, CharacterBody3D, StaticBody3D, GPUParticles3D"),
                "nombre" to strProp("Nombre único del nodo"),
            ),
            req("padre", "clase", "nombre"),
        ),
        tool("node_delete", "capa0", "Elimina un nodo existente del árbol de escena.", obj("ruta" to strProp("Ruta completa del nodo")), req("ruta")),
        tool("node_reparent", "capa0", "Mueve un nodo a otro nodo padre.", obj("ruta" to strProp("Ruta del nodo"), "nuevo_padre" to strProp("Ruta del nuevo padre")), req("ruta", "nuevo_padre")),
        tool(
            "node_duplicate",
            "capa0",
            "Duplica un nodo existente en el árbol conservando hijos, señales, grupos y scripts.",
            obj(
                "ruta" to strProp("Ruta del nodo origen"),
                "nuevo_padre" to strProp("Ruta del padre destino opcional (por defecto mismo padre)"),
                "nuevo_nombre" to strProp("Nombre opcional para la copia"),
            ),
            req("ruta"),
        ),
        tool(
            "scene_instantiate",
            "capa0",
            "Instancia una subescena .tscn/.scn dentro del árbol vivo (por defecto bajo /root/VertilSandbox).",
            obj(
                "ruta_escena" to strProp("Ruta de la escena .tscn/.scn"),
                "padre" to strProp("Ruta del padre opcional (por defecto /root/VertilSandbox)"),
                "nombre" to strProp("Nombre opcional de la instancia"),
                "position" to anyProp("Vector3 opcional de posición inicial"),
                "rotation_degrees" to anyProp("Vector3 opcional de rotación en grados"),
                "scale" to anyProp("Vector3 opcional de escala"),
            ),
            req("ruta_escena"),
        ),
        tool(
            "node_set_property",
            "capa0",
            "Asigna una propiedad en un nodo vivo o recurso en caché (res_mem://<nombre>) y verifica su lectura. Convierte strings/arrays/\$type a Vector3, Vector2, Color, Quaternion, BoxMesh, SphereMesh, CylinderMesh, CapsuleMesh, PlaneMesh, StandardMaterial3D, ShaderMaterial o Shader.",
            obj(
                "ruta" to strProp("Ruta del nodo o ID de recurso en caché (res_mem://<nombre> o alias)"),
                "propiedad" to strProp("Nombre de propiedad Godot 4 (position, rotation_degrees, scale, size, radius, height, visible, mesh, material_override, albedo_color, shading_mode, etc.)"),
                "valor" to anyProp("Valor JSON, \$type, array [x,y,z], color '#rrggbb' o ID de recurso en caché"),
            ),
            req("ruta", "propiedad", "valor"),
        ),
        tool("node_get_property", "capa0", "Lee el valor real de una propiedad en un nodo o recurso en caché.", obj("ruta" to strProp("Ruta del nodo o ID de recurso"), "propiedad" to strProp("Nombre de propiedad")), req("ruta", "propiedad")),
        tool(
            "node_call_method",
            "capa0",
            "Invoca un método en un nodo del árbol o recurso en caché.",
            obj(
                "ruta" to strProp("Ruta del nodo o ID de recurso"),
                "metodo" to strProp("Nombre del método"),
                "args" to arrAnyProp("Lista de argumentos"),
            ),
            req("ruta", "metodo"),
        ),
        tool(
            "node_connect_signal",
            "capa0",
            "Conecta una señal entre emisor y receptor.",
            obj(
                "emisor" to strProp("Ruta del nodo emisor"),
                "senal" to strProp("Nombre de la señal (sin ñ)"),
                "receptor" to strProp("Ruta del nodo receptor"),
                "metodo" to strProp("Método destino en el receptor"),
            ),
            req("emisor", "senal", "receptor", "metodo"),
        ),
        tool(
            "node_disconnect_signal",
            "capa0",
            "Desconecta una señal activa o lista conexiones de una señal (listar=true).",
            obj(
                "emisor" to strProp("Ruta del nodo emisor"),
                "senal" to strProp("Nombre de la señal"),
                "receptor" to strProp("Ruta del nodo receptor"),
                "metodo" to strProp("Método destino en el receptor"),
                "listar" to boolProp("Si es true, lista las conexiones activas de esa señal sin desconectar"),
            ),
            req("emisor", "senal"),
        ),
        tool(
            "node_group_manage",
            "capa0",
            "Gestiona grupos de nodos en Godot (add, remove, list, find).",
            obj(
                "accion" to strProp("add|remove|list|find"),
                "ruta" to strProp("Ruta del nodo (para add|remove|list)"),
                "grupo" to strProp("Nombre del grupo (para add|remove|find)"),
                "persistente" to boolProp("Si es true al añadir, persiste al empaquetar escena"),
            ),
            req("accion"),
        ),
        tool(
            "script_write",
            "capa0",
            "Escribe un script GDScript (.gd) tras pasar análisis estático de seguridad (sin OS, HTTPRequest ni DirAccess fuera de res://).",
            obj("ruta" to strProp("Ruta en res://scripts/...gd"), "fuente" to strProp("Código GDScript completo")),
            req("ruta", "fuente"),
        ),
        tool("script_read", "capa0", "Lee el contenido de un archivo .gd/.gdshader/.tres/.tscn/.json del proyecto.", obj("ruta" to strProp("Ruta en res:// o user://unbound/")), req("ruta")),
        tool("script_compile", "capa0", "Compila un script GDScript y devuelve errores reales de línea y columna si existen.", obj("ruta" to strProp("Ruta del .gd")), req("ruta")),
        tool("script_attach", "capa0", "Adjunta un script GDScript compilado a un nodo existente.", obj("nodo" to strProp("Ruta del nodo"), "ruta_script" to strProp("Ruta del .gd")), req("nodo", "ruta_script")),
        tool("script_detach", "capa0", "Quita el script adjunto de un nodo del árbol.", obj("nodo" to strProp("Ruta del nodo")), req("nodo")),
        tool(
            "project_file_list",
            "capa0",
            "Lista archivos dentro de res:// o user://unbound/ (incluyendo scripts/escenas en el espejo).",
            obj(
                "ruta" to strProp("Directorio inicial (por defecto res://)"),
                "extension" to strProp("Filtro opcional de extensión, ej. gd, tscn, glb"),
                "recursivo" to boolProp("Recorrer subdirectorios (por defecto true)"),
                "max_items" to intProp("Límite máximo de resultados (por defecto 200)"),
            ),
        ),
        tool("list_allowed_apis", "capa0", "Devuelve la lista negra vigente del sandbox GDScript.", obj()),
        tool(
            "resource_create",
            "capa0",
            "Instancia un Resource de Godot 4.8 en caché en memoria (_resource_cache) sin añadirlo al SceneTree. Úsalo para StandardMaterial3D, ShaderMaterial, Shader, BoxMesh, SphereMesh, etc.",
            obj(
                "clase" to strProp("Clase Resource válida de Godot 4.8: StandardMaterial3D, ShaderMaterial, Shader, BoxMesh, SphereMesh, CylinderMesh, CapsuleMesh, PlaneMesh, ParticleProcessMaterial"),
                "nombre" to strProp("Alias único del recurso en caché (devuelve res_mem://<nombre>)"),
                "propiedades" to objProp("Propiedades iniciales opcionales (ej. albedo_color, shading_mode, metallic, roughness, code)"),
                "ruta" to strProp("Ruta opcional res://...tres o .gdshader para persistir en disco"),
            ),
            req("clase", "nombre"),
        ),
        tool(
            "resource_manage",
            "capa0",
            "Lista, inspecciona o elimina recursos cacheados en _resource_cache.",
            obj(
                "accion" to strProp("list|inspect|delete|clear"),
                "id" to strProp("ID o alias del recurso (para inspect|delete)"),
            ),
            req("accion"),
        ),
        tool("resource_load", "capa0", "Carga un recurso .tscn/.tres/.gd del proyecto.", obj("ruta" to strProp("Ruta del recurso"), "tipo" to strProp("Tipo esperado opcional")), req("ruta")),
        tool("resource_save", "capa0", "Guarda una escena (.tscn) o recurso a disco y verifica re-carga.", obj("ruta" to strProp("Ruta destino res://...tscn"), "nodo" to strProp("Ruta del nodo raíz a empaquetar")), req("ruta")),
        tool("sandbox_restore", "capa0", "Restaura /root/VertilSandbox desde una escena checkpoint .tscn.", obj("ruta" to strProp("Ruta .tscn del checkpoint")), req("ruta")),
        tool("project_settings_get", "capa0", "Lee un ajuste de ProjectSettings.", obj("clave" to strProp("Clave de ProjectSettings")), req("clave")),
        tool("project_settings_set", "capa0", "Modifica un ajuste en ProjectSettings.", obj("clave" to strProp("Clave"), "valor" to anyProp("Valor")), req("clave", "valor")),
        tool("game_run", "capa0", "Instancia y ejecuta una escena .tscn en vivo.", obj("escena" to strProp("Ruta .tscn"), "segundos_max" to numProp("Límite opcional en segundos"))),
        tool("game_stop", "capa0", "Detiene la partida/escena ejecutada por game_run.", obj()),
        tool("game_errors", "capa0", "Devuelve el registro de errores capturados por el puente y el motor.", obj("desde" to intProp("Índice inicial opcional"))),
        tool("game_capture", "capa0", "Captura imagen del viewport actual y analiza histograma.", obj("ruta" to strProp("Ruta opcional PNG"))),
        tool("game_input", "capa0", "Inyecta una acción de entrada virtual sobre el motor en ejecución.", obj("accion" to strProp("Nombre de acción"), "params" to objProp("Parámetros opcionales")), req("accion")),
        tool("run_headless_test", "capa0", "Ejecuta una escena durante N segundos midiendo frames y errores.", obj("escena" to strProp("Ruta .tscn"), "segundos" to numProp("Duración en segundos"), "objetivo_fps" to numProp("FPS objetivo opcional")), req("escena")),
        tool(
            "studio_camera_control",
            "capa0",
            "Controla la cámara orbital 3D del viewport del Estudio (focus, reset_framing, reference_view, recenter, orbit, zoom, pan, preset [perspective|top|front|side], toggle_grid, camera_mode [studio|game]).",
            obj(
                "accion" to strProp("focus|reset_framing|reference_view|recenter|orbit|zoom|pan|preset|toggle_grid|camera_mode"),
                "vista" to strProp("Para preset: perspective|top|front|side"),
                "ruta" to strProp("Para focus/reset_framing/recenter: ruta de nodo a encuadrar (opcional)"),
                "factor" to numProp("Para zoom: factor multiplicativo (<1 acerca, >1 aleja)"),
                "dyaw" to numProp("Para orbit: delta yaw en radianes"),
                "dpitch" to numProp("Para orbit: delta pitch en radianes"),
                "visible" to boolProp("Para toggle_grid: mostrar u ocultar grilla"),
                "modo" to strProp("Para camera_mode: studio|game"),
                "source" to strProp("Origen del comando: ai|user (en 'ai' respeta si el usuario está manipulando la cámara)"),
            ),
            req("accion"),
        ),

        // --- Capa 1 Core (11) ---
        tool("flow_state_register", "capa1_core", "Registra un estado de juego en GameFlow.", obj("state_id" to strProp("ID del estado"), "scene_path" to strProp("Escena asociada opcional"), "pauses_tree" to boolProp("Si pausa el árbol")), req("state_id")),
        tool("flow_transition_define", "capa1_core", "Define una transición entre estados en GameFlow.", obj("from_state" to strProp("Origen o *"), "to_state" to strProp("Destino"), "trigger" to strProp("Nombre del trigger"), "strict" to boolProp("Modo estricto opcional")), req("from_state", "to_state")),
        tool("flow_go", "capa1_core", "Cambia el estado actual de GameFlow por state_id o trigger.", obj("state_id" to strProp("Estado destino"), "trigger" to strProp("Trigger alternativo"), "instantiate_scene" to boolProp("Instanciar escena"))),
        tool("save_slot_configure", "capa1_core", "Configura esquema y cuota de SaveService.", obj("schema_version" to intProp("Versión"), "max_slots" to intProp("Máximo de slots"))),
        tool("save_write_read", "capa1_core", "Escribe, lee, lista o borra un slot JSON en SaveService.", obj("mode" to strProp("write|read|list|delete"), "slot_id" to strProp("ID del slot"), "payload" to objProp("Datos JSON"), "metadata" to objProp("Metadatos")), req("mode")),
        tool("event_bus_emit", "capa1_core", "Emite o inspecciona eventos en EventBus.", obj("mode" to strProp("emit|recent|stats"), "event" to strProp("Nombre del evento"), "scope" to strProp("Ámbito"), "payload" to objProp("Carga JSON"))),
        tool("input_action_bind", "capa1_core", "Registra una acción en InputRouter / InputMap.", obj("action" to strProp("Nombre de acción"), "bindings" to arrObjProp("Lista de bindings"), "deadzone" to numProp("Zona muerta"), "trigger_virtual" to boolProp("Disparar virtualmente")), req("action")),
        tool("audio_buses_setup", "capa1_core", "Configura buses Master/Music/SFX/UI en AudioService.", obj("ensure_defaults" to boolProp("Crear buses por defecto"), "volumes" to objProp("Mapa bus->0..1"), "muted" to objProp("Mapa bus->bool"))),
        tool("quality_profile_configure", "capa1_core", "Aplica perfil gráfico low/medium/high y adaptación de FPS.", obj("profile" to strProp("low|medium|high"), "adaptive_enabled" to boolProp("Degradación automática"), "target_fps" to numProp("FPS objetivo"))),
        tool("project_metadata_set", "capa1_core", "Actualiza nombre u orientación en ProjectSettings.", obj("name" to strProp("Nombre del juego"), "orientation" to strProp("portrait|landscape"))),
        tool("test_run_design_checks", "capa1_core", "Ejecuta validaciones automáticas agnósticas sobre una escena.", obj("escena" to strProp("Ruta .tscn"), "node" to strProp("Ruta de nodo alternativa"))),

        // --- Capa 1 Opt-In Modules (5) ---
        tool("touch_controls_attach", "capa1_module", "Adjunta joystick/botones táctiles virtuales conectados a InputRouter.", obj("padre" to strProp("Ruta del padre"), "nombre" to strProp("Nombre del nodo"), "config" to objProp("Configuración de joystick/botones")), req("padre")),
        tool("camera_rig_attach", "capa1_module", "Adjunta cámara activa 2D/3D (2d_fixed, 2d_follow, 3d_fixed, 3d_follow, 3d_orbital, 3d_top_down).", obj("padre" to strProp("Ruta del padre"), "nombre" to strProp("Nombre del rig"), "config" to objProp("Objeto con mode, target, offset3d, distance")), req("padre")),
        tool("stat_bag_attach", "capa1_module", "Adjunta contenedor reactivo genérico de atributos clave-valor.", obj("padre" to strProp("Ruta del padre"), "nombre" to strProp("Nombre"), "stats" to objProp("Diccionario inicial de atributos")), req("padre")),
        tool("ui_template_build", "capa1_module", "Genera pantallas base opcionales (menu, pause, options, credits, hud).", obj("template" to strProp("menu|pause|options|credits|hud"), "padre" to strProp("Padre opcional"), "ruta" to strProp("Ruta .tscn opcional"), "config" to objProp("Opciones de texto/botones")), req("template")),
        tool("pointer_selector_attach", "capa1_module", "Adjunta selector táctil 2D/3D/grid para juegos de tablero, cartas o puzle.", obj("padre" to strProp("Ruta del padre"), "nombre" to strProp("Nombre"), "config" to objProp("Modo grid/2d/3d")), req("padre")),

        // --- Fase 2 Presentation & Feedback (14) ---
        tool("shader_create", "fase2", "Crea y valida un shader .gdshader en caché (_resource_cache) y opcionalmente ShaderMaterial.", obj("nombre" to strProp("Alias único opcional en caché"), "codigo" to strProp("Código completo del shader"), "ruta" to strProp("Ruta .gdshader opcional"), "ruta_material" to strProp("Ruta .tres opcional"), "create_material" to boolProp("Crear también ShaderMaterial en caché")), req("codigo")),
        tool("shader_set_param", "fase2", "Modifica un uniforme de un ShaderMaterial.", obj("ruta_material" to strProp("Ruta .tres o res_mem://..."), "nodo" to strProp("O ruta de nodo"), "parametro" to strProp("Nombre del uniforme"), "valor" to anyProp("Valor")), req("parametro", "valor")),
        tool("material_create_pbr", "fase2", "Crea un StandardMaterial3D PBR en caché (_resource_cache) y devuelve su id res_mem://<nombre>.", obj("nombre" to strProp("Alias único en caché (ej. GrassMat)"), "ruta" to strProp("Ruta .tres opcional"), "albedo_color" to objProp("Color r,g,b,a"), "albedo" to objProp("Alias de albedo_color"), "color" to objProp("Alias de albedo_color"), "metallic" to numProp("0..1"), "roughness" to numProp("0..1"), "emission_color" to objProp("Color emisión opcional"), "emission" to objProp("Alias de emission_color"))),
        tool("material_set_param", "fase2", "Modifica una propiedad de un StandardMaterial3D.", obj("ruta_material" to strProp("Ruta .tres o res_mem://..."), "nodo" to strProp("O nodo"), "propiedad" to strProp("Propiedad"), "valor" to anyProp("Valor")), req("propiedad", "valor")),
        tool("material_assign_mesh", "fase2", "Asigna un Material (.tres o res_mem://...) o PBR inline a GeometryInstance3D, grupo Node3D o Mesh/PrimitiveMesh en caché.", obj("nodo" to strProp("Ruta del nodo 3D, padre Node3D o res_mem://Mesh"), "material" to strProp("ID res_mem://... o ruta .tres opcional"), "material_id" to strProp("Alias de material"), "ruta_material" to strProp("Ruta .tres o res_mem://... opcional"), "material_override" to strProp("Alias de material"), "albedo_color" to objProp("Color inline opcional r,g,b,a"), "albedo" to objProp("Alias de albedo_color"), "color" to objProp("Alias de albedo_color"), "metallic" to numProp("0..1 opcional"), "roughness" to numProp("0..1 opcional"), "emission_color" to objProp("Color emisión opcional"), "emission" to objProp("Alias de emission_color")), req("nodo")),
        tool("environment_setup", "fase2", "Crea/actualiza WorldEnvironment con cielo, glow, niebla y tonemap ACES.", obj("padre" to strProp("Padre"), "nombre" to strProp("Nombre"), "background_mode" to strProp("sky|color"), "glow_enabled" to boolProp("Glow"), "fog_enabled" to boolProp("Niebla")), req("padre")),
        tool("light_setup_shadows", "fase2", "Configura luz DirectionalLight3D, OmniLight3D o SpotLight3D con sombras.", obj("padre" to strProp("Padre"), "nombre" to strProp("Nombre"), "tipo" to strProp("directional|omni|spot"), "shadows" to boolProp("Activar sombras"), "energy" to numProp("Energía"), "rotation_deg" to objProp("Vector3 rotación")), req("padre")),
        tool("animation_add_clip", "fase2", "Crea clip procedural en AnimationPlayer con pistas clave.", obj("nodo" to strProp("Nodo objetivo"), "nombre_clip" to strProp("Nombre del clip"), "duracion" to numProp("Segundos"), "loop" to boolProp("Bucle"), "tracks" to arrObjProp("Lista de tracks")), req("nodo", "nombre_clip")),
        tool("animation_play_control", "fase2", "Controla reproducción en AnimationPlayer (play, pause, stop, seek, speed).", obj("nodo" to strProp("Ruta AnimationPlayer"), "accion" to strProp("play|pause|stop|seek|speed"), "clip" to strProp("Nombre del clip"), "speed" to numProp("Velocidad")), req("nodo", "accion")),
        tool("particles_emit_setup", "fase2", "Configura emisor de partículas 3d_cpu, 3d_gpu o 2d_cpu.", obj("padre" to strProp("Padre"), "nombre" to strProp("Nombre"), "mode" to strProp("3d_cpu|3d_gpu|2d_cpu"), "amount" to intProp("Cantidad"), "emitting" to boolProp("Emitiendo"), "color" to objProp("Color r,g,b,a")), req("padre")),
        tool("audio_play_2d3d", "fase2", "Crea/actualiza AudioStreamPlayer2D o 3D en un bus real.", obj("padre" to strProp("Padre"), "nombre" to strProp("Nombre"), "dimension" to strProp("2d|3d"), "bus" to strProp("SFX|Music|UI"), "autoplay" to boolProp("Reproducir")), req("padre")),
        tool("audio_attach_sfx", "fase2", "Conecta reproducción SFX a una señal de nodo.", obj("emisor" to strProp("Ruta del emisor"), "senal" to strProp("Nombre de señal"), "bus" to strProp("Bus")), req("emisor", "senal")),
        tool("mesh_lod_generate", "fase2", "Configura visibility_range y LOD bias en GeometryInstance3D.", obj("nodo" to strProp("Ruta GeometryInstance3D"), "visibility_range_begin" to numProp("Inicio"), "visibility_range_end" to numProp("Fin"), "lod_bias" to numProp("Sesgo LOD")), req("nodo")),
        tool("mesh_import_validate", "fase2", "Valida presupuesto móvil de triángulos y normales sin mutar estado.", obj("ruta" to strProp("Ruta Mesh/.tscn"), "nodo" to strProp("O ruta de nodo"), "budget_triangles" to intProp("Presupuesto máximo"), "require_normals" to boolProp("Exigir normales"))),

        // --- Fase 3 World & Streaming (8) ---
        tool("chunk_stream_configure", "fase3", "Configura streaming de chunks por foco alrededor del jugador; el terreno sale desplazado con ruido y sin costuras entre chunks.", obj("padre" to strProp("Padre"), "nombre" to strProp("Nombre"), "streamer" to strProp("Ruta existente opcional"), "chunk_size" to numProp("Tamaño de chunk"), "active_radius" to intProp("Radio en chunks"), "ground_subdivisions" to intProp("Subdivisiones de la malla del suelo por chunk (0 = plano)"), "focus_position" to objProp("Vector3 x,y,z del foco inicial"), "target" to strProp("Ruta del nodo foco opcional"), "create_ground_mesh" to boolProp("Crear malla de suelo"), "auto_step" to boolProp("Seguir al foco cada frame"), "step_now" to boolProp("Actualizar ahora"))),
        tool("biome_define", "fase3", "Define un bioma procedural por rango de altura, color PBR y multiplicador de densidad.", obj("streamer" to strProp("Ruta UnboundWorldStreaming"), "padre" to strProp("Padre si crea nuevo"), "id" to strProp("ID del bioma"), "min_height" to numProp("Altura mín"), "max_height" to numProp("Altura máx"), "ground_color" to objProp("Color r,g,b,a"), "roughness" to numProp("0..1"), "metallic" to numProp("0..1"), "density_multiplier" to numProp("Multiplicador de densidad de decoración 0..4")), req("id")),
        tool("procedural_seed_set", "fase3", "Fija semilla determinista y FastNoiseLite en el streamer.", obj("streamer" to strProp("Ruta UnboundWorldStreaming"), "padre" to strProp("Padre si crea nuevo"), "seed" to intProp("Semilla numérica"), "frequency" to numProp("Frecuencia de ruido"), "height_amplitude" to numProp("Amplitud de altura")), req("seed")),
        tool("multimesh_populate", "fase3", "Puebla un MultiMeshInstance3D con instancias sembradas y acopladas a la altura del terreno si existe UnboundWorldStreaming.", obj("padre" to strProp("Padre"), "nombre" to strProp("Nombre"), "streamer" to strProp("Ruta opcional de UnboundWorldStreaming"), "shape" to strProp("tree|grass|rock|box|sphere|cylinder"), "mesh_path" to strProp("Ruta o id res_mem:// de la Mesh a instanciar (opcional)"), "count" to intProp("Número de instancias"), "area_size" to objProp("Vector2 x,y"), "seed" to intProp("Semilla determinista opcional"), "ground_y" to numProp("Altura base Y si no hay streamer"), "use_colors" to boolProp("Variación orgánica de color por instancia"), "min_scale" to numProp("Escala mínima opcional"), "max_scale" to numProp("Escala máxima opcional"), "albedo_color" to objProp("Color PBR opcional r,g,b,a"), "lod_end" to numProp("Fin de rango de visibilidad opcional")), req("padre")),
        tool("occluder_generate", "fase3", "Genera OccluderInstance3D (box, quad, array) para oclusión.", obj("padre" to strProp("Padre"), "nombre" to strProp("Nombre"), "kind" to strProp("box|quad|array"), "size" to objProp("Vector3 tamaño")), req("padre")),
        tool("impostor_assign", "fase3", "Asigna rango cercano al detalle y proxy billboard lejano.", obj("padre" to strProp("Padre"), "detail_node" to strProp("Nodo detalle"), "impostor_name" to strProp("Nombre del impostor"), "switch_distance" to numProp("Distancia de cambio")), req("detail_node")),
        tool("pool_configure", "fase3", "Crea y pre-calienta un pool reutilizable UnboundNodePool.", obj("padre" to strProp("Padre"), "nombre" to strProp("Nombre"), "node_class" to strProp("Clase de nodo"), "prewarm" to intProp("Instancias iniciales"), "max_capacity" to intProp("Capacidad máxima")), req("padre")),
        tool("entity_density_define", "fase3", "Define presupuesto de densidad por chunk y genera decoración procedural (árboles, pasto, rocas) anclada al terreno.", obj("streamer" to strProp("Ruta UnboundWorldStreaming"), "category" to strProp("Categoría (ej. arboles, pasto, rocas)"), "per_chunk_max" to intProp("Máximo por chunk"), "total_cap" to intProp("Tope global"), "min_spacing" to numProp("Espaciado mínimo"), "mesh" to strProp("Primitiva: caja|cilindro|esfera (si no se pasa mesh_res)"), "mesh_res" to strProp("Id res_mem:// o ruta de la Mesh (opcional)"), "color" to objProp("Color r,g,b,a"), "min_scale" to numProp("Escala mínima"), "max_scale" to numProp("Escala máxima"), "y_offset" to numProp("Desplazamiento vertical"), "random_rotation" to boolProp("Rotación aleatoria"), "lod_end" to numProp("Fin de rango de visibilidad")), req("category")),

        // --- Fase 5 Bloque B + Sistema Universal: Assets CC0, glTF/OBJ/FBX, PBR, Shaders, Terrenos, Animación, Audio, Fuentes y Exportación ---
        tool("asset_search", "fase5_assets", "Busca assets CC0 en Poly Haven, ambientCG, Shaders & Mundo curado y la colección local.", obj("consulta" to strProp("Término de búsqueda"), "tipo" to strProp("all|model|material|hdri|shader|terrain|animation|audio_other"), "fuente" to strProp("all|polyhaven|ambientcg|vertil_fx"), "lod_only" to boolProp("Filtrar modelos con LODs"))),
        tool("asset_info", "fase5_assets", "Consulta metadatos, licencia y archivos disponibles de un asset.", obj("id" to strProp("ID del asset")), req("id")),
        tool("asset_resolve", "fase5_assets", "Descarga o materializa recurso CC0/CC-BY y guarda en caché user://unbound/assets/.", obj("id" to strProp("ID del asset")), req("id")),
        tool("asset_classify_and_inspect", "fase5_assets", "Clasifica archivo o subárbol vivo y extrae dimensiones AABB, triángulos, Skeleton3D, clips de animación, uniforms de shader y compatibilidad.", obj("ruta" to strProp("Ruta del recurso"), "nodo" to strProp("O ruta de nodo vivo"))),
        tool("asset_import_universal", "fase5_assets", "Importa .glb/.gltf/.obj/.tscn (y .fbx si FBXDocument está compilado) ajustando base al suelo salvo role='terrain' y activando animaciones.", obj("ruta" to strProp("Ruta del recurso"), "padre" to strProp("Padre, por defecto /root/VertilSandbox"), "nombre" to strProp("Nombre del nodo"), "role" to strProp("prop|terrain|character"), "budget_triangles" to intProp("Límite móvil"), "position" to objProp("Vector3 opcional"), "scale" to objProp("Vector3 opcional"), "autoplay_animations" to boolProp("Reproducir animación inicial")), req("ruta")),
        tool("asset_import_gltf", "fase5_assets", "Importa un modelo .glb/.gltf/.obj/.tscn en tiempo real validando presupuesto móvil de triángulos.", obj("ruta" to strProp("Ruta user://unbound/assets/... o res://..."), "padre" to strProp("Padre, por defecto /root/VertilSandbox"), "nombre" to strProp("Nombre del nodo"), "role" to strProp("prop|terrain"), "budget_triangles" to intProp("Límite de triángulos (25000)"), "position" to objProp("Vector3 opcional")), req("ruta")),
        tool("asset_import_heightmap", "fase5_assets", "Convierte un heightmap (.png/.jpg/.hdr/.exr) en malla de terreno 3D + colisión trimesh cruzando Y=0 naturalmente.", obj("ruta" to strProp("Ruta de la imagen heightmap"), "padre" to strProp("Padre, por defecto /root/VertilSandbox"), "nombre" to strProp("Nombre del terreno"), "subdivisions" to intProp("Subdivisiones 8..96"), "size_xz" to numProp("Tamaño horizontal en metros"), "height_scale" to numProp("Amplitud vertical en metros"), "sea_level" to numProp("Nivel de corte Y=0 (0..1)")), req("ruta")),
        tool("asset_preview_material_or_shader", "fase5_assets", "Previsualiza un material PBR o .gdshader en una esfera de prueba o lo aplica a un nodo objetivo (o cielo WorldEnvironment si shader_type sky).", obj("shader_path" to strProp("Ruta .gdshader opcional"), "shader_code" to strProp("Código GDScript shader opcional"), "target_node" to strProp("Nodo objetivo opcional"), "padre" to strProp("Padre por defecto /root/VertilSandbox"), "nombre" to strProp("Nombre del escenario de prueba"), "uniforms" to objProp("Uniforms clave->valor"), "albedo_path" to strProp("Mapa albedo opcional"), "normal_path" to strProp("Mapa normal opcional"), "roughness_path" to strProp("Mapa roughness opcional"), "metallic_path" to strProp("Mapa metallic opcional"), "ao_path" to strProp("Mapa AO opcional"), "max_texture_size" to intProp("1024 o 2048"))),
        tool("asset_apply_pbr_maps", "fase5_assets", "Aplica mapas PBR (albedo/normal/roughness/metallic/ao) en caché a un nodo 3D con límite de resolución.", obj("nodo" to strProp("Ruta del nodo 3D"), "albedo_path" to strProp("Ruta mapa albedo"), "normal_path" to strProp("Ruta mapa normal opcional"), "roughness_path" to strProp("Ruta mapa roughness opcional"), "metallic_path" to strProp("Ruta mapa metallic opcional"), "ao_path" to strProp("Ruta mapa AO opcional"), "max_texture_size" to intProp("1024 o 2048")), req("nodo")),
        tool("asset_apply_hdri", "fase5_assets", "Configura WorldEnvironment con cielo HDRI PanoramaSkyMaterial y tonemap ACES.", obj("ruta" to strProp("Ruta .hdr/.exr/.jpg"), "padre" to strProp("Padre, por defecto /root/VertilSandbox"), "nombre" to strProp("Nombre WorldEnvironment"), "max_texture_size" to intProp("1024 o 2048")), req("ruta")),
        tool("asset_import_audio", "fase5_assets", "Carga .wav/.ogg/.mp3 en AudioStreamPlayer global/2D/3D sobre buses de AudioService sin crear geometría falsa.", obj("ruta" to strProp("Ruta audio .wav/.ogg/.mp3"), "padre" to strProp("Padre por defecto /root/VertilSandbox"), "nombre" to strProp("Nombre del reproductor"), "dimension" to strProp("global|2d|3d"), "bus" to strProp("SFX|Music|UI"), "autoplay_now" to boolProp("Reproducir inmediatamente")), req("ruta")),
        tool("asset_import_font", "fase5_assets", "Carga fuente dinámica .ttf/.otf mediante FontFile y opcionalmente la aplica a un Label/Label3D/Button.", obj("ruta" to strProp("Ruta .ttf/.otf"), "target_node" to strProp("Nodo Label/Label3D/Control opcional")), req("ruta")),
        tool("asset_export_resource", "fase5_assets", "Exporta un nodo/escena a .glb/.gltf (GLTFDocument), .tscn (PackedScene) u .obj+.mtl, informando qué rasgos se conservan o pierden.", obj("formato" to strProp("glb|gltf|tscn|obj"), "nodo" to strProp("Ruta del nodo a exportar"), "ruta_salida" to strProp("Ruta salida user://unbound/exports/...")), req("formato")),
        tool("asset_validate_budget", "fase5_assets", "Valida triángulos, vértices y materiales contra presupuesto móvil sin mutar escena.", obj("ruta" to strProp("Ruta .glb/.gltf/.tscn"), "nodo" to strProp("O ruta de nodo vivo"), "budget_triangles" to intProp("Presupuesto máximo"))),
        tool("asset_register_license", "fase5_assets", "Registra atribución CC0/CC-BY en el manifiesto persistente de licencias.", obj("id" to strProp("ID"), "title" to strProp("Título"), "source" to strProp("polyhaven|ambientcg|vertil_fx|collection"), "author" to strProp("Autor"), "license" to strProp("CC0|CC-BY"), "godot_path" to strProp("Ruta Godot")), req("id", "license")),
        tool("mesh_surface_build", "procedural_geometry", "Construye una malla triangular ArrayMesh editable a partir de vértices, índices y UV opcionales. Valida rangos y genera normales.", obj(
            "vertices" to arrValueProp("Vértices como [x,y,z] o {x,y,z}"),
            "indices" to arrValueProp("Índices de triángulos, múltiplo de 3"),
            "uvs" to arrValueProp("UV opcionales [u,v], uno por vértice"),
            "padre" to strProp("Nodo padre, por defecto /root/VertilSandbox"),
            "nombre" to strProp("Nombre del MeshInstance3D"),
            "posicion" to anyProp("Vector3 opcional")
        ), req("vertices", "indices")),
        tool("mesh_lathe_build", "procedural_geometry", "Genera una superficie de revolución 3D desde un perfil radio-altura, con segmentos configurables y UV.", obj(
            "profile" to arrValueProp("Puntos ordenados [[radio, altura], ...]"),
            "segments" to intProp("Resolución angular entre 3 y 256"),
            "padre" to strProp("Nodo padre"),
            "nombre" to strProp("Nombre del objeto")
        ), req("profile")),
        tool("mesh_heightfield_build", "procedural_geometry", "Genera terreno 3D editable desde una cuadrícula de alturas rectangular con UV y normales.", obj(
            "heights" to arrValueProp("Matriz de alturas numéricas"),
            "size_x" to numProp("Ancho del terreno"),
            "size_z" to numProp("Profundidad del terreno"),
            "padre" to strProp("Nodo padre"),
            "nombre" to strProp("Nombre del terreno")
        ), req("heights")),
        tool("mesh_validate", "procedural_geometry", "Valida geometría de una malla viva: vértices finitos, índices, superficies y presupuesto de triángulos.", obj(
            "nodo" to strProp("Ruta del MeshInstance3D"),
            "budget_triangles" to intProp("Presupuesto máximo de triángulos")
        ), req("nodo")),
        tool("store_cache_list", "fase5_assets", "Lista assets cacheados, licencias y manifiesto universal de recursos.", obj()),
    )

    private fun tool(
        name: String,
        layer: String,
        description: String,
        properties: JSONObject,
        required: List<String> = emptyList(),
    ): ToolDefinition {
        val schema = JSONObject().put("type", "object").put("properties", properties)
        if (required.isNotEmpty()) {
            schema.put("required", JSONArray(required))
        }
        return ToolDefinition(name = name, layer = layer, description = description, parametersSchema = schema)
    }

    private fun obj(vararg pairs: Pair<String, JSONObject>): JSONObject {
        val o = JSONObject()
        pairs.forEach { (k, v) -> o.put(k, v) }
        return o
    }

    private fun req(vararg names: String): List<String> = names.toList()
    private fun strProp(desc: String) = JSONObject().put("type", "string").put("description", desc)
    private fun numProp(desc: String) = JSONObject().put("type", "number").put("description", desc)
    private fun intProp(desc: String) = JSONObject().put("type", "integer").put("description", desc)
    private fun boolProp(desc: String) = JSONObject().put("type", "boolean").put("description", desc)
    private fun objProp(desc: String) = JSONObject().put("type", "object").put("description", desc)
    private fun anyProp(desc: String) = JSONObject().put("description", desc)
    private fun arrAnyProp(desc: String) = JSONObject().put("type", "array").put("items", JSONObject().put("type", "string")).put("description", desc)
    private fun arrObjProp(desc: String) = JSONObject().put("type", "array").put("items", JSONObject().put("type", "object")).put("description", desc)
    private fun arrValueProp(desc: String) = JSONObject().put("type", "array").put("items", JSONObject()).put("description", desc)
}
