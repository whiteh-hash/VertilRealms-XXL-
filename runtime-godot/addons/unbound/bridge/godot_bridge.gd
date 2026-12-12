extends Node
## GodotBridge — singleton del puente agente ↔ motor (spec v0.3.1 §8, PUENTE.md).
##
## Capa 0: 24 herramientas genéricas de reflexión + ping del spike de Fase 0.
## Cada herramienta responde con el contrato estándar de PUENTE.md §0:
##   { "ok", "error", "evidencia", "hash_estado" }
## y cada una confirma su efecto leyendo el estado real del motor antes de
## responder (verify es parte de la herramienta, no un paso aparte).
##
## Transporte (Fase 0 §19): en Android, el plugin Kotlin UnboundBridge emite la
## señal tool_request(id, herramienta, args_json); aquí se ejecuta y se responde
## llamando a UnboundBridge.toolResponse(id, respuesta_json) (@UsedByGodot).
## En pruebas headless (CI y sandbox) las llamadas entran por dispatch_json().

const BRIDGE_VERSION := "1.1.0"
const CAPA0_VERSION := "v0.3.1-capa0"

const _BridgeAnalysis = preload("res://addons/unbound/bridge/godot_bridge_analysis.gd")
const _BridgeCapa1 = preload("res://addons/unbound/bridge/godot_bridge_capa1.gd")
const _BridgeModules = preload("res://addons/unbound/bridge/godot_bridge_modules.gd")
const _BridgeFase2Visual = preload("res://addons/unbound/bridge/godot_bridge_fase2_visual.gd")
const _BridgeFase2Media = preload("res://addons/unbound/bridge/godot_bridge_fase2_media.gd")
const _BridgeFase3World = preload("res://addons/unbound/bridge/godot_bridge_fase3_world.gd")
const _BridgeAssets = preload("res://addons/unbound/bridge/godot_bridge_assets.gd")
const _BridgeUniversal = preload("res://addons/unbound/bridge/godot_bridge_universal.gd")
const _BridgeProceduralGeometry = preload("res://addons/unbound/bridge/godot_bridge_procedural_geometry.gd")

## Rutas válidas para script_write / resource_save: dentro del proyecto.
const PREFIJO_PROYECTO := "res://"
## Espejo en user:// para dispositivos (res:// es de solo lectura en el APK).
const PREFIJO_MIRROR := "user://unbound"

var _errores: Array = []          # [{ "cuando", "fuente", "texto" }]
var _escrituras := 0              # contador de acciones que modifican estado
var _ajustes_cambiados := 0       # contador de claves de ProjectSettings cambiadas
var _contenedor_partida: Node = null
var _ruta_partida := ""
var _run_id := 0                  # invalida timers de partidas detenidas
var _plugin: Object = null        # UnboundBridge (Android) o null en headless
var _res_escribible: int = -1     # 1 sí / 0 no / -1 sin probar (cache de sonda)
var _studio_viewport: Node = null
var _resource_cache: Dictionary = {}   # cache_id ("res_mem://<nombre>") -> Resource
var _resource_aliases: Dictionary = {} # nombre/alias -> cache_id
var _resource_seq := 0


func registrar_viewport_estudio(vp: Node) -> void:
	_studio_viewport = vp


func _ready() -> void:
	_conectar_plugin()


## ---------------------------------------------------------------- transporte

## Reintentos para encontrar el plugin Kotlin (solo Android). El registro nativo
## del plugin ocurre en onInitRenderView y el autoload corre durante Main::start;
## en teoría ya está disponible, el margen cubre arranques lentos.
const INTENTOS_CONEXION := 300

func _plugin_tiene_metodo(plugin: Object, metodo: String) -> bool:
	if plugin == null:
		return false
	if plugin.has_method("has_java_method"):
		return plugin.has_java_method(metodo)
	return plugin.has_method(metodo)


func _conectar_plugin() -> void:
	if not OS.has_feature("android"):
		return  # CI / sandbox headless: el puente funciona vía dispatch_json().
	for intento in range(INTENTOS_CONEXION):
		if Engine.has_singleton("UnboundBridge"):
			var plugin: Object = Engine.get_singleton("UnboundBridge")
			if plugin != null and _plugin_tiene_metodo(plugin, "toolResponse") \
					and plugin.has_signal("tool_request"):
				var error_conexion: Error = plugin.connect("tool_request", _on_tool_request)
				if error_conexion == OK:
					# Solo marcar conectado si TODO el camino quedó armado.
					_plugin = plugin
					# Handshake a Kotlin: confirma el camino GDScript → Kotlin.
					if _plugin_tiene_metodo(plugin, "puenteListo"):
						plugin.puenteListo(BRIDGE_VERSION)
					print("[puente] conectado al plugin Kotlin (puente %s, handshake enviado)" % BRIDGE_VERSION)
					return
				else:
					printerr("[puente] connect(tool_request) falló: %s" % error_string(error_conexion))
					return
		await get_tree().process_frame
	printerr("[puente] UnboundBridge no disponible tras %d intentos; quedando en dispatch_json" % INTENTOS_CONEXION)


## Herramientas asíncronas: esperan frames del motor antes de verificar.
## dispatch_json() (síncrona) las rechaza con indicación clara; todo lo demás
## es síncrono y responde al instante.
const HERRAMIENTAS_ASYNC := ["game_input", "run_headless_test"]


func _on_tool_request(id: int, herramienta: String, args_json: String) -> void:
	var respuesta := await dispatch_json_async(herramienta, args_json)
	if _plugin != null and _plugin_tiene_metodo(_plugin, "toolResponse"):
		_plugin.toolResponse(id, respuesta)


## Punto de entrada JSON síncrono (tests, constructor, main).
func dispatch_json(herramienta: String, args_json: String) -> String:
	if HERRAMIENTAS_ASYNC.has(herramienta):
		return JSON.stringify(_fail(
			"%s es asíncrona: usa dispatch_json_async (espera frames del motor)" % herramienta,
			null, herramienta))
	var parsed = _parsear_args(args_json)
	if parsed == null:
		return JSON.stringify(_fail("args_json no es un objeto JSON válido", null, herramienta))
	return JSON.stringify(_dispatch(herramienta, parsed))


## Punto de entrada JSON asíncrono (lo usa el transporte con Kotlin).
func dispatch_json_async(herramienta: String, args_json: String) -> String:
	var parsed = _parsear_args(args_json)
	var respuesta: Dictionary
	if parsed == null:
		respuesta = _fail("args_json no es un objeto JSON válido", null, herramienta)
	elif herramienta == "run_headless_test":
		respuesta = await _t_run_headless_test(parsed)
	elif herramienta == "game_input":
		respuesta = await _t_game_input(parsed)
	else:
		respuesta = _dispatch(herramienta, parsed)
	return JSON.stringify(respuesta)


func _parsear_args(args_json: String) -> Variant:
	var texto := String(args_json)
	if texto.strip_edges() == "":
		return {}
	var parsed = JSON.parse_string(texto)
	if parsed is Dictionary:
		return parsed
	return null


func esta_conectado_al_plugin() -> bool:
	return _plugin != null


## ------------------------------------------------------------------ contrato

func _dispatch(herramienta: String, args: Dictionary) -> Dictionary:
	match herramienta:
		"ping":
			return _t_ping(args)
		"classdb_list":
			return _t_classdb_list(args)
		"classdb_describe":
			return _t_classdb_describe(args)
		"scene_tree_walk":
			return _t_scene_tree_walk(args)
		"node_create":
			return _t_node_create(args)
		"node_delete":
			return _t_node_delete(args)
		"node_reparent":
			return _t_node_reparent(args)
		"node_duplicate":
			return _t_node_duplicate(args)
		"scene_instantiate":
			return _t_scene_instantiate(args)
		"node_set_property":
			return _t_node_set_property(args)
		"node_get_property":
			return _t_node_get_property(args)
		"node_call_method":
			return _t_node_call_method(args)
		"node_connect_signal":
			return _t_node_connect_signal(args)
		"node_disconnect_signal":
			return _t_node_disconnect_signal(args)
		"node_group_manage":
			return _t_node_group_manage(args)
		"script_write":
			return _t_script_write(args)
		"script_read":
			return _t_script_read(args)
		"script_compile":
			return _t_script_compile(args)
		"script_attach":
			return _t_script_attach(args)
		"script_detach":
			return _t_script_detach(args)
		"project_file_list":
			return _t_project_file_list(args)
		"list_allowed_apis":
			return _t_list_allowed_apis(args)
		"resource_create":
			return _t_resource_create(args)
		"resource_manage":
			return _t_resource_manage(args)
		"resource_load":
			return _t_resource_load(args)
		"resource_save":
			return _t_resource_save(args)
		"project_settings_get":
			return _t_project_settings_get(args)
		"project_settings_set":
			return _t_project_settings_set(args)
		"game_run":
			return _t_game_run(args)
		"game_stop":
			return _t_game_stop(args)
		"game_errors":
			return _t_game_errors(args)
		"game_capture":
			return _t_game_capture(args)
		"studio_camera_control":
			return _t_studio_camera_control(args)
		"sandbox_restore":
			return _t_sandbox_restore(args)
		"game_input":
			return _fail("game_input es asíncrona: usa dispatch_json_async (espera frames del motor)", null, "game_input")
		"run_headless_test":
			return _fail("run_headless_test es asíncrona: usa dispatch_json_async (espera frames del motor)", null, "run_headless_test")
		_:
			var capa_res := _despachar_submodulo(herramienta, args)
			if bool(capa_res.get("handled", false)):
				return _aplicar_resultado_capa(herramienta, args, capa_res)
			return _fail("Herramienta desconocida: %s (Capa 0 + Capa 1 base)" % herramienta, null, herramienta)


func _despachar_submodulo(herramienta: String, args: Dictionary) -> Dictionary:
	if _BridgeFase2Visual.handles(herramienta):
		return _BridgeFase2Visual.dispatch(self, herramienta, args)
	if _BridgeFase2Media.handles(herramienta):
		return _BridgeFase2Media.dispatch(self, herramienta, args)
	if _BridgeFase3World.handles(herramienta):
		return _BridgeFase3World.dispatch(self, herramienta, args)
	if _BridgeAssets.handles(herramienta):
		return _BridgeAssets.dispatch(self, herramienta, args)
	if _BridgeUniversal.handles(herramienta):
		return _BridgeUniversal.dispatch(self, herramienta, args)
	if _BridgeProceduralGeometry.handles(herramienta):
		return _BridgeProceduralGeometry.dispatch(self, herramienta, args)
	if _BridgeModules.handles(herramienta):
		var core := get_tree().root.get_node_or_null(NodePath("UnboundCore"))
		if core != null:
			if core.has_method("ensure_services"):
				core.call("ensure_services")
			return _BridgeModules.dispatch(self, core, herramienta, args)
	return _BridgeCapa1.dispatch(self, herramienta, args)


func _aplicar_resultado_capa(herramienta: String, args: Dictionary, capa1: Dictionary) -> Dictionary:
	if bool(capa1.get("ok", false)):
		if bool(capa1.get("mutated", false)):
			_escrituras += 1
			_notificar_mutacion(herramienta, args, capa1.get("evidencia"))
		if bool(capa1.get("settings_mutated", false)):
			_ajustes_cambiados += 1
		return _ok(capa1.get("evidencia"))
	return _fail(String(capa1.get("error", "Error en Capa 1")), capa1.get("evidencia"), herramienta)


func _ok(evidencia: Variant) -> Dictionary:
	return {
		"ok": true,
		"error": null,
		"evidencia": _a_json(evidencia),
		"hash_estado": _hash_estado(),
	}


func _fail(error: String, evidencia: Variant, herramienta: String = "") -> Dictionary:
	_registrar_error("herramienta:%s" % (herramienta if herramienta != "" else "?"), error)
	return {
		"ok": false,
		"error": error,
		"evidencia": _a_json(evidencia),
		"hash_estado": _hash_estado(),
	}


func _registrar_error(fuente: String, texto: String) -> void:
	_errores.append({
		"cuando": Time.get_ticks_usec(),
		"fuente": fuente,
		"texto": texto,
	})
	# El diario de errores no crece sin límite.
	if _errores.size() > 500:
		_errores = _errores.slice(_errores.size() - 500)


## hash_estado cambia si y solo si la acción modificó el proyecto (PUENTE.md §0.3).
## Los contadores de escrituras y ajustes, y el número de nodos, son las tres
## señales que el puente puede leer de sí mismo sin tocar el proyecto.
func _hash_estado() -> String:
	var datos := {
		"escrituras": _escrituras,
		"ajustes": _ajustes_cambiados,
		"nodos": _contar_nodos(get_tree().root),
	}
	return str(hash(JSON.stringify(datos)))


func _contar_nodos(nodo: Node) -> int:
	var total := 0
	for hijo in nodo.get_children():
		total += 1 + _contar_nodos(hijo)
	return total


## ------------------------------------------------------- marshalling JSON↔Variant

## Mapa de clases heredadas de Godot 3 (alucinadas con frecuencia por LLMs) a sus
## equivalentes reales en Godot 4.8.
const GODOT3_CLASS_MAP := {
	"spatial": "Node3D",
	"spatialmaterial": "StandardMaterial3D",
	"standardmaterial": "StandardMaterial3D",
	"unshadedmaterial3d": "StandardMaterial3D",
	"fixedspatialmaterial": "StandardMaterial3D",
	"material": "StandardMaterial3D",
	"particlesmaterial": "ParticleProcessMaterial",
	"kinematicbody": "CharacterBody3D",
	"kinematicbody3d": "CharacterBody3D",
	"kinematicbody2d": "CharacterBody2D",
	"rigidbody": "RigidBody3D",
	"staticbody": "StaticBody3D",
	"area": "Area3D",
	"camera": "Camera3D",
	"directionallight": "DirectionalLight3D",
	"omnilight": "OmniLight3D",
	"spotlight": "SpotLight3D",
	"particles": "GPUParticles3D",
	"particles2d": "GPUParticles2D",
	"cpuparticles": "CPUParticles3D",
	"meshinstance": "MeshInstance3D",
	"collisionshape": "CollisionShape3D",
	"raycast": "RayCast3D",
	"navigationmeshinstance": "NavigationRegion3D",
	"navigation": "NavigationRegion3D",
	"immediategeometry": "ImmediateMesh",
	"animatedsprite": "AnimatedSprite2D",
	"sprite": "Sprite2D",
	"visibilitynotifier": "VisibleOnScreenNotifier3D",
	"visibilityenabler": "VisibleOnScreenEnabler3D",
	"giprobe": "VoxelGI",
	"bakedlightmap": "LightmapGI",
}


func _sanitizar_clase_godot4(clase: String) -> Dictionary:
	var original := String(clase).strip_edges()
	var lower := original.to_lower()
	var preset_unshaded := (lower == "unshadedmaterial3d")
	var legacy := GODOT3_CLASS_MAP.has(lower)
	var mapeada := String(GODOT3_CLASS_MAP.get(lower, original)) if legacy else original
	return {
		"clase": mapeada,
		"original": original,
		"legacy": legacy,
		"preset_unshaded": preset_unshaded,
	}


func _aplicar_preset_sanitizado(inst: Object, info_sanitizado: Dictionary) -> void:
	if bool(info_sanitizado.get("preset_unshaded", false)) and inst is BaseMaterial3D:
		(inst as BaseMaterial3D).shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED


func _registrar_recurso_en_cache(res: Resource, nombre_pedido: String, info_sanitizado: Dictionary = {}) -> Dictionary:
	_resource_seq += 1
	var raw_alias := nombre_pedido.strip_edges()
	var alias := raw_alias
	if alias == "":
		alias = "%s_%d" % [res.get_class(), _resource_seq]
	var cache_id := alias if alias.begins_with("res_mem://") else ("res_mem://%s" % alias)
	var base_alias := cache_id.trim_prefix("res_mem://")
	if res.resource_name == "":
		res.resource_name = base_alias
	_aplicar_preset_sanitizado(res, info_sanitizado)
	_resource_cache[cache_id] = res
	_resource_aliases[base_alias] = cache_id
	_resource_aliases[cache_id] = cache_id
	# Alias de respaldo por nombre de clase para modelos LLM que referencian res_mem://StandardMaterial3D tras crear sin nombre.
	var cls_name := res.get_class()
	_resource_aliases[cls_name] = cache_id
	_resource_aliases["res_mem://%s" % cls_name] = cache_id
	return {
		"id": cache_id,
		"nombre": base_alias,
		"clase": cls_name,
	}


func _resolver_recurso_o_cache(ref: String) -> Resource:
	var texto := String(ref).strip_edges()
	if texto == "":
		return null
	if _resource_cache.has(texto):
		var c = _resource_cache[texto]
		if c is Resource:
			return c
	if _resource_aliases.has(texto):
		var resolved_id := String(_resource_aliases[texto])
		if _resource_cache.has(resolved_id) and _resource_cache[resolved_id] is Resource:
			return _resource_cache[resolved_id]
	var sin_prefijo := texto.trim_prefix("res_mem://")
	if _resource_aliases.has(sin_prefijo):
		var resolved_id2 := String(_resource_aliases[sin_prefijo])
		if _resource_cache.has(resolved_id2) and _resource_cache[resolved_id2] is Resource:
			return _resource_cache[resolved_id2]
	if ResourceLoader.exists(texto):
		var loaded := load(texto)
		if loaded is Resource:
			return loaded
	var espejo := _ruta_escritura(texto)
	if espejo != texto and (ResourceLoader.exists(espejo) or FileAccess.file_exists(espejo)):
		var loaded_m := load(espejo)
		if loaded_m is Resource:
			return loaded_m
	return null


func _es_recurso_en_cache(ref: String) -> bool:
	var texto := String(ref).strip_edges()
	if texto == "":
		return false
	return _resource_cache.has(texto) or _resource_aliases.has(texto) or _resource_aliases.has(texto.trim_prefix("res_mem://"))


func _listar_ids_cache(maximo: int) -> String:
	var claves := _resource_cache.keys()
	if claves.is_empty():
		return " (la caché de recursos está vacía)"
	var n := mini(maximo, claves.size())
	var partes := PackedStringArray()
	for i in range(n):
		partes.append(String(claves[i]))
	var nota := "; ids en caché: " + ", ".join(partes)
	if claves.size() > n:
		nota += " (+%d más; lista completa con resource_manage list)" % (claves.size() - n)
	return nota


func _a_variant(valor: Variant) -> Variant:
	if valor == null:
		return null
	match typeof(valor):
		TYPE_BOOL, TYPE_STRING:
			return valor
		TYPE_FLOAT, TYPE_INT:
			return valor
		TYPE_ARRAY:
			var salida: Array = []
			for elemento in valor:
				salida.append(_a_variant(elemento))
			return salida
		TYPE_DICTIONARY:
			var dict: Dictionary = valor
			if dict.has("$type"):
				return _construir_desde_type_dict(dict)
			# Diccionarios sin $type que describen claramente Vector2/Vector3/Color.
			if dict.has("x") and dict.has("y") and dict.has("z") and dict.size() == 3:
				return Vector3(_num(dict["x"]), _num(dict["y"]), _num(dict["z"]))
			if dict.has("x") and dict.has("y") and dict.size() == 2:
				return Vector2(_num(dict["x"]), _num(dict["y"]))
			if dict.has("r") and dict.has("g") and dict.has("b") and dict.size() in [3, 4]:
				return Color(_num(dict["r"]), _num(dict["g"]), _num(dict["b"]), _num(dict.get("a", 1.0)))
			var salida := {}
			for clave in dict.keys():
				salida[clave] = _a_variant(dict[clave])
			return salida
		_:
			return valor


func _construir_desde_type_dict(dict: Dictionary) -> Variant:
	var tipo_raw := String(dict.get("$type", dict.get("clase", dict.get("class", "")))).strip_edges()
	match tipo_raw:
		"Vector2":
			return Vector2(_num(dict.get("x", 0.0)), _num(dict.get("y", 0.0)))
		"Vector2i":
			return Vector2i(int(_num(dict.get("x", 0))), int(_num(dict.get("y", 0))))
		"Vector3":
			return Vector3(_num(dict.get("x", 0.0)), _num(dict.get("y", 0.0)), _num(dict.get("z", 0.0)))
		"Vector3i":
			return Vector3i(int(_num(dict.get("x", 0))), int(_num(dict.get("y", 0))), int(_num(dict.get("z", 0))))
		"Vector4":
			return Vector4(_num(dict.get("x", 0.0)), _num(dict.get("y", 0.0)), _num(dict.get("z", 0.0)), _num(dict.get("w", 0.0)))
		"Quaternion":
			return Quaternion(_num(dict.get("x", 0.0)), _num(dict.get("y", 0.0)), _num(dict.get("z", 0.0)), _num(dict.get("w", 1.0)))
		"Rect2":
			return Rect2(_num(dict.get("x", 0.0)), _num(dict.get("y", 0.0)), _num(dict.get("w", 0.0)), _num(dict.get("h", 0.0)))
		"Color":
			return Color(_num(dict.get("r", 0.0)), _num(dict.get("g", 0.0)), _num(dict.get("b", 0.0)), _num(dict.get("a", 1.0)))
		"NodePath":
			return NodePath(String(dict.get("value", dict.get("ruta", ""))))
		"Resource":
			var ref_id := String(dict.get("id", dict.get("ruta", dict.get("nombre", ""))))
			var res_cached := _resolver_recurso_o_cache(ref_id)
			if res_cached != null:
				return res_cached
			return null
		_:
			var san := _sanitizar_clase_godot4(tipo_raw)
			var clase_res := String(san.get("clase", tipo_raw))
			if ClassDB.class_exists(clase_res) and ClassDB.can_instantiate(clase_res) and ClassDB.is_parent_class(clase_res, "Resource"):
				var inst := ClassDB.instantiate(clase_res) as Resource
				if inst != null:
					_aplicar_preset_sanitizado(inst, san)
					for k in dict.keys():
						var ks := String(k)
						if ks in ["$type", "clase", "class"]:
							continue
						if _propiedad_existe(inst, ks):
							var prop_meta := _obtener_info_propiedad(inst, ks)
							var val_c := _coercionar_para_propiedad(inst, prop_meta, dict[k])
							inst.set(ks, val_c)
					return inst
			return str(tipo_raw) + "?"


func _num(valor: Variant) -> float:
	if valor is float:
		return valor
	if valor is int:
		return float(valor)
	if valor is String:
		var s := String(valor).strip_edges()
		if s.is_valid_float():
			return s.to_float()
		if s.is_valid_int():
			return float(s.to_int())
	return 0.0


func _parsear_lista_numeros_texto(texto: String) -> Array:
	var limpio := texto.strip_edges()
	limpio = limpio.trim_prefix("(").trim_suffix(")").trim_prefix("[").trim_suffix("]")
	var partes := limpio.split(",")
	var nums: Array = []
	for p in partes:
		var ps := String(p).strip_edges()
		if ps.is_valid_float() or ps.is_valid_int():
			nums.append(ps.to_float())
	return nums


func _coercionar_color(raw: Variant) -> Variant:
	if raw is Color:
		return raw
	if raw is String:
		var s := String(raw).strip_edges()
		var sentinel := Color(-1.0, -1.0, -1.0, -1.0)
		var parsed := Color.from_string(s, sentinel)
		if parsed != sentinel:
			return parsed
		var nums := _parsear_lista_numeros_texto(s)
		if nums.size() >= 3:
			return Color(float(nums[0]), float(nums[1]), float(nums[2]), float(nums[3]) if nums.size() >= 4 else 1.0)
	if raw is Array and raw.size() >= 3:
		return Color(_num(raw[0]), _num(raw[1]), _num(raw[2]), _num(raw[3]) if raw.size() >= 4 else 1.0)
	if raw is Dictionary:
		var d := raw as Dictionary
		if d.has("r") or d.has("g") or d.has("b"):
			return Color(_num(d.get("r", 0.0)), _num(d.get("g", 0.0)), _num(d.get("b", 0.0)), _num(d.get("a", 1.0)))
	var v := _a_variant(raw)
	return v


func _coercionar_vec2(raw: Variant, integer := false) -> Variant:
	var x := 0.0
	var y := 0.0
	var ok := false
	if raw is Vector2:
		x = raw.x
		y = raw.y
		ok = true
	elif raw is Vector2i:
		x = float(raw.x)
		y = float(raw.y)
		ok = true
	elif raw is Array and raw.size() >= 2:
		x = _num(raw[0])
		y = _num(raw[1])
		ok = true
	elif raw is Dictionary:
		var d := raw as Dictionary
		if d.has("x") or d.has("y"):
			x = _num(d.get("x", 0.0))
			y = _num(d.get("y", 0.0))
			ok = true
	elif raw is String:
		var nums := _parsear_lista_numeros_texto(String(raw))
		if nums.size() >= 2:
			x = float(nums[0])
			y = float(nums[1])
			ok = true
	if not ok:
		var v := _a_variant(raw)
		return Vector2i(v as Vector2) if integer and v is Vector2 else v
	return Vector2i(int(round(x)), int(round(y))) if integer else Vector2(x, y)


func _coercionar_vec3(raw: Variant, integer := false) -> Variant:
	var x := 0.0
	var y := 0.0
	var z := 0.0
	var ok := false
	if raw is Vector3:
		x = raw.x
		y = raw.y
		z = raw.z
		ok = true
	elif raw is Vector3i:
		x = float(raw.x)
		y = float(raw.y)
		z = float(raw.z)
		ok = true
	elif raw is Array and raw.size() >= 3:
		x = _num(raw[0])
		y = _num(raw[1])
		z = _num(raw[2])
		ok = true
	elif raw is Dictionary:
		var d := raw as Dictionary
		if d.has("x") or d.has("y") or d.has("z"):
			x = _num(d.get("x", 0.0))
			y = _num(d.get("y", 0.0))
			z = _num(d.get("z", 0.0))
			ok = true
	elif raw is String:
		var nums := _parsear_lista_numeros_texto(String(raw))
		if nums.size() >= 3:
			x = float(nums[0])
			y = float(nums[1])
			z = float(nums[2])
			ok = true
	if not ok:
		var v := _a_variant(raw)
		return Vector3i(v as Vector3) if integer and v is Vector3 else v
	return Vector3i(int(round(x)), int(round(y)), int(round(z))) if integer else Vector3(x, y, z)


func _coercionar_para_propiedad(obj: Object, prop_info: Dictionary, raw: Variant) -> Variant:
	if raw == null:
		return null
	var expected_type := int(prop_info.get("type", TYPE_NIL))
	if expected_type == TYPE_NIL:
		return _a_variant(raw)
	match expected_type:
		TYPE_BOOL:
			if raw is bool:
				return raw
			if raw is int or raw is float:
				return float(raw) != 0.0
			if raw is String:
				var s := String(raw).strip_edges().to_lower()
				if s in ["true", "1", "yes", "si", "sí"]:
					return true
				if s in ["false", "0", "no", ""]:
					return false
			return _a_variant(raw)
		TYPE_INT:
			if raw is int:
				return raw
			if raw is float:
				return int(round(raw))
			if raw is bool:
				return 1 if raw else 0
			if raw is String:
				var s := String(raw).strip_edges()
				if s.is_valid_int():
					return s.to_int()
				if s.is_valid_float():
					return int(round(s.to_float()))
				var enum_val := _resolver_enum_propiedad(obj, prop_info, s)
				if enum_val != null:
					return int(enum_val)
				var const_name := s.get_slice(".", s.get_slice_count(".") - 1) if s.contains(".") else s
				if ClassDB.class_has_integer_constant(StringName(obj.get_class()), StringName(const_name)):
					return ClassDB.class_get_integer_constant(StringName(obj.get_class()), StringName(const_name))
			return _a_variant(raw)
		TYPE_FLOAT:
			if raw is float:
				return raw
			if raw is int:
				return float(raw)
			if raw is String:
				var s := String(raw).strip_edges()
				if s.is_valid_float():
					return s.to_float()
				if s.is_valid_int():
					return float(s.to_int())
			return _a_variant(raw)
		TYPE_STRING:
			return String(raw) if not (raw is Dictionary or raw is Array) else JSON.stringify(raw)
		TYPE_STRING_NAME:
			return StringName(String(raw))
		TYPE_NODE_PATH:
			if raw is Dictionary and (raw as Dictionary).has("value"):
				return NodePath(String((raw as Dictionary).get("value", "")))
			return NodePath(String(raw))
		TYPE_VECTOR2:
			return _coercionar_vec2(raw, false)
		TYPE_VECTOR2I:
			return _coercionar_vec2(raw, true)
		TYPE_VECTOR3:
			return _coercionar_vec3(raw, false)
		TYPE_VECTOR3I:
			return _coercionar_vec3(raw, true)
		TYPE_VECTOR4:
			if raw is Array and raw.size() >= 4:
				return Vector4(_num(raw[0]), _num(raw[1]), _num(raw[2]), _num(raw[3]))
			if raw is Dictionary:
				var d := raw as Dictionary
				return Vector4(_num(d.get("x", 0.0)), _num(d.get("y", 0.0)), _num(d.get("z", 0.0)), _num(d.get("w", 0.0)))
			return _a_variant(raw)
		TYPE_QUATERNION:
			if raw is Array and raw.size() >= 4:
				return Quaternion(_num(raw[0]), _num(raw[1]), _num(raw[2]), _num(raw[3]))
			if raw is Dictionary:
				var d := raw as Dictionary
				return Quaternion(_num(d.get("x", 0.0)), _num(d.get("y", 0.0)), _num(d.get("z", 0.0)), _num(d.get("w", 1.0)))
			return _a_variant(raw)
		TYPE_COLOR:
			return _coercionar_color(raw)
		TYPE_RECT2:
			if raw is Array and raw.size() >= 4:
				return Rect2(_num(raw[0]), _num(raw[1]), _num(raw[2]), _num(raw[3]))
			return _a_variant(raw)
		TYPE_OBJECT:
			if raw is String:
				var s := String(raw).strip_edges()
				var res := _resolver_recurso_o_cache(s)
				if res != null:
					return res
				var nodo_ref := _resolver_nodo(s)
				if nodo_ref != null:
					return nodo_ref
				return raw
			if raw is Dictionary:
				var d := raw as Dictionary
				if d.has("$type") or d.has("clase") or d.has("class"):
					return _construir_desde_type_dict(d)
				var class_hint := String(prop_info.get("hint_string", "")).strip_edges()
				if class_hint != "" and not class_hint.contains(","):
					var copy_d := d.duplicate()
					copy_d["$type"] = class_hint
					return _construir_desde_type_dict(copy_d)
			return _a_variant(raw)
		_:
			return _a_variant(raw)


func _a_json(valor: Variant) -> Variant:
	if valor == null:
		return null
	match typeof(valor):
		TYPE_BOOL, TYPE_STRING:
			return valor
		TYPE_FLOAT, TYPE_INT:
			return valor
		TYPE_ARRAY:
			var salida: Array = []
			for elemento in valor:
				salida.append(_a_json(elemento))
			return salida
		TYPE_VECTOR2:
			return { "$type": "Vector2", "x": valor.x, "y": valor.y }
		TYPE_VECTOR2I:
			return { "$type": "Vector2i", "x": valor.x, "y": valor.y }
		TYPE_VECTOR3:
			return { "$type": "Vector3", "x": valor.x, "y": valor.y, "z": valor.z }
		TYPE_VECTOR3I:
			return { "$type": "Vector3i", "x": valor.x, "y": valor.y, "z": valor.z }
		TYPE_VECTOR4:
			return { "$type": "Vector4", "x": valor.x, "y": valor.y, "z": valor.z, "w": valor.w }
		TYPE_QUATERNION:
			return { "$type": "Quaternion", "x": valor.x, "y": valor.y, "z": valor.z, "w": valor.w }
		TYPE_RECT2:
			return { "$type": "Rect2", "x": valor.position.x, "y": valor.position.y, "w": valor.size.x, "h": valor.size.y }
		TYPE_COLOR:
			return { "$type": "Color", "r": valor.r, "g": valor.g, "b": valor.b, "a": valor.a }
		TYPE_NODE_PATH, TYPE_STRING_NAME:
			return str(valor)
		TYPE_OBJECT:
			if valor is Node:
				return str((valor as Node).get_path())
			if valor is Resource:
				var r := valor as Resource
				if r.resource_path != "":
					return r.resource_path
				if r.resource_name != "":
					return "res_mem://%s" % r.resource_name
			return str(valor)
		TYPE_DICTIONARY:
			var salida := {}
			for clave in valor.keys():
				salida[str(clave)] = _a_json(valor[clave])
			return salida
		_:
			return str(valor)


func _variantes_iguales(a: Variant, b: Variant, propiedad: String = "") -> bool:
	if a == b:
		return true
	if (a is float or a is int) and (b is float or b is int):
		return is_equal_approx(float(a), float(b))
	if a is Vector2 and b is Vector2:
		return (a as Vector2).is_equal_approx(b as Vector2)
	if a is Vector3 and b is Vector3:
		var va := a as Vector3
		var vb := b as Vector3
		if va.is_equal_approx(vb):
			return true
		if propiedad == "rotation_degrees":
			var ba := Basis.from_euler(Vector3(deg_to_rad(va.x), deg_to_rad(va.y), deg_to_rad(va.z)))
			var bb := Basis.from_euler(Vector3(deg_to_rad(vb.x), deg_to_rad(vb.y), deg_to_rad(vb.z)))
			return ba.is_equal_approx(bb)
		if propiedad == "rotation":
			return Basis.from_euler(va).is_equal_approx(Basis.from_euler(vb))
		return false
	if a is Vector4 and b is Vector4:
		return (a as Vector4).is_equal_approx(b as Vector4)
	if a is Color and b is Color:
		return (a as Color).is_equal_approx(b as Color)
	if a is Quaternion and b is Quaternion:
		var qa := a as Quaternion
		var qb := b as Quaternion
		return qa.is_equal_approx(qb) or qa.is_equal_approx(-qb)
	if a is Rect2 and b is Rect2:
		return (a as Rect2).is_equal_approx(b as Rect2)
	if a is Basis and b is Basis:
		return (a as Basis).is_equal_approx(b as Basis)
	if a is Transform3D and b is Transform3D:
		return (a as Transform3D).is_equal_approx(b as Transform3D)
	if a is Resource and b is Resource:
		var ra := a as Resource
		var rb := b as Resource
		if ra.get_instance_id() == rb.get_instance_id():
			return true
		if ra.resource_path != "" and ra.resource_path == rb.resource_path:
			return true
		return false
	if (a is String or a is StringName or a is NodePath) and (b is String or b is StringName or b is NodePath):
		return str(a) == str(b)
	return str(a) == str(b)


## --------------------------------------------------------------- utilidades

func _resolver_nodo(ruta: String) -> Node:
	var texto := String(ruta).strip_edges()
	if texto == "":
		return null
	return get_tree().root.get_node_or_null(NodePath(texto))


func _resolver_objeto(ruta_o_id: String) -> Object:
	var nodo := _resolver_nodo(ruta_o_id)
	if nodo != null:
		return nodo
	var res := _resolver_recurso_o_cache(ruta_o_id)
	if res != null:
		return res
	return null


func _nombre_objeto(obj: Object) -> String:
	if obj is Node:
		return String((obj as Node).name)
	if obj is Resource:
		var rn := String((obj as Resource).resource_name)
		return rn if rn != "" else obj.get_class()
	return obj.get_class()


func _obtener_info_propiedad(obj: Object, propiedad: String) -> Dictionary:
	if obj == null:
		return {}
	for p in obj.get_property_list():
		if String(p.get("name", "")) == propiedad:
			return p
	return {}


func _propiedad_existe(obj: Object, propiedad: String) -> bool:
	return not _obtener_info_propiedad(obj, propiedad).is_empty()


const PROPERTY_ALIASES := {
	"energy": ["light_energy", "ambient_light_energy", "glow_intensity"],
	"color": ["light_color", "albedo_color", "bg_color"],
	"shadows_enabled": ["shadow_enabled"],
	"shadows": ["shadow_enabled"],
	"shadow_mode": ["directional_shadow_mode"],
	"shadow_max_distance": ["directional_shadow_max_distance"],
	"range": ["omni_range", "spot_range"],
	"angle": ["spot_angle"],
	"ambient_energy": ["ambient_light_energy"],
	"rotation_deg": ["rotation_degrees"],
	"translation": ["position"],
	"albedo": ["albedo_color"],
	"emission_color": ["emission"],
	"emission_energy": ["emission_energy_multiplier"],
}


func _resolver_nombre_propiedad(obj: Object, propiedad: String) -> String:
	var clean := String(propiedad).strip_edges()
	if clean == "":
		return clean
	if _propiedad_existe(obj, clean):
		return clean
	var lower := clean.to_lower()
	if PROPERTY_ALIASES.has(lower):
		for candidate in PROPERTY_ALIASES[lower]:
			if _propiedad_existe(obj, String(candidate)):
				return String(candidate)
	return clean


func _resolver_enum_propiedad(obj: Object, prop_info: Dictionary, raw_str: String) -> Variant:
	var norm := raw_str.strip_edges().to_lower().replace("-", "_").replace(" ", "_")
	var pname := String(prop_info.get("name", ""))
	if pname == "directional_shadow_mode":
		match norm:
			"orthogonal", "ortho", "directional_shadow_orthogonal":
				return DirectionalLight3D.SHADOW_ORTHOGONAL
			"parallel_2_splits", "2_splits", "pssm_2_splits", "directional_shadow_parallel_2_splits":
				return DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
			"parallel_4_splits", "4_splits", "pssm_4_splits", "directional_shadow_parallel_4_splits":
				return DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	if int(prop_info.get("hint", 0)) == PROPERTY_HINT_ENUM:
		var hint_str := String(prop_info.get("hint_string", ""))
		if hint_str != "":
			var items := hint_str.split(",")
			for i in range(items.size()):
				var entry := items[i].strip_edges()
				var label := entry
				var val := i
				if entry.contains(":"):
					var parts := entry.split(":")
					label = parts[0].strip_edges()
					if parts[1].strip_edges().is_valid_int():
						val = parts[1].strip_edges().to_int()
				var label_norm := label.to_lower().replace("-", "_").replace(" ", "_")
				if label_norm == norm or norm.ends_with("_" + label_norm):
					return val
	if obj is Light3D and pname == "directional_shadow_mode":
		return null
	return null


func _error_sintaxis(nota: String) -> String:
	# El texto de parseo completo (línea y carácter exactos) lo imprime el motor
	# al log; en Android lo captura la app vía logcat (Fase 0, spike). El puente
	# devuelve además el código de error simbólico.
	return nota


## ----------------------------------------------------------------- archivos

func _res_escribible_ahora() -> bool:
	if _res_escribible == -1:
		var sonda := PREFIJO_PROYECTO + ".unbound_sonda"
		var f := FileAccess.open(sonda, FileAccess.WRITE)
		if f == null:
			_res_escribible = 0
		else:
			f.store_string("1")
			f.close()
			_res_escribible = 1
			DirAccess.remove_absolute(ProjectSettings.globalize_path(sonda))
	return _res_escribible == 1


## ruta física donde escribir un recurso pedido en res:// (espejo en user:// si
## el proyecto es de solo lectura, caso APK en dispositivo).
func _ruta_escritura(ruta: String) -> String:
	if ruta.begins_with(PREFIJO_PROYECTO) and _res_escribible_ahora():
		return ruta
	if ruta.begins_with(PREFIJO_PROYECTO):
		return PREFIJO_MIRROR + ruta.substr(PREFIJO_PROYECTO.length() - 1)
	return ruta


## Lee un archivo probando primero su ruta literal y luego el espejo user://.
func _leer_archivo(ruta: String) -> String:
	var f := FileAccess.open(ruta, FileAccess.READ)
	if f == null and ruta.begins_with(PREFIJO_PROYECTO):
		f = FileAccess.open(PREFIJO_MIRROR + ruta.substr(PREFIJO_PROYECTO.length() - 1), FileAccess.READ)
	if f == null:
		return ""
	return f.get_as_text()


func _archivo_existe(ruta: String) -> bool:
	if FileAccess.file_exists(ruta):
		return true
	if ruta.begins_with(PREFIJO_PROYECTO):
		return FileAccess.file_exists(PREFIJO_MIRROR + ruta.substr(PREFIJO_PROYECTO.length() - 1))
	return false


func _validar_ruta_proyecto(ruta: String, extensiones: PackedStringArray) -> String:
	var texto := String(ruta).strip_edges()
	if not (texto.begins_with(PREFIJO_PROYECTO) or texto.begins_with(PREFIJO_MIRROR)):
		return "La ruta debe estar dentro del proyecto (res:// o user://unbound/): %s" % texto
	var ext := texto.get_extension()
	if not extensiones.has(ext):
		return "Extensión no permitida (%s); esperado: %s" % [ext, ", ".join(extensiones)]
	return ""


## =================================================== herramientas (Capa 0 + ping)

## Spike de Fase 0 (§19.4): mide la latencia Kotlin → JNI → GDScript.
## La medición real la hace el cliente Kotlin (nanotime alrededor de la llamada);
## ping devuelve un eco con el frame actual para descartar llamadas viejas.
func _t_ping(args: Dictionary) -> Dictionary:
	return _ok({
		"version_puente": BRIDGE_VERSION,
		"version_capa0": CAPA0_VERSION,
		"capas_activas": [
			"capa0", "capa1", "modules", "fase2_visual", "fase2_media", "fase3_world", "fase5_assets", "universal"
		],
		"submodulos_precargados": _BridgeFase2Visual != null and _BridgeFase3World != null and _BridgeAssets != null and _BridgeUniversal != null,
		"motor": "%d.%d.%d-%s" % [
			Engine.get_version_info().get("major", 0),
			Engine.get_version_info().get("minor", 0),
			Engine.get_version_info().get("patch", 0),
			Engine.get_version_info().get("status", "?"),
		],
		"frame": Engine.get_process_frames(),
		"eco": args.get("eco", ""),
	})


func _t_classdb_list(args: Dictionary) -> Dictionary:
	var filtro := String(args.get("filtro", ""))
	var todas := Array(ClassDB.get_class_list())
	if filtro != "":
		todas = todas.filter(func(c): return String(c).findn(filtro) != -1)
	todas.sort()
	# Verify: la lista devuelta solo es vacía si el filtro no matchea nada.
	if filtro != "" and todas.is_empty():
		return _ok({ "clases": [], "total": 0, "nota": "El filtro no matchea ninguna clase" })
	return _ok({ "clases": todas, "total": todas.size() })


func _t_classdb_describe(args: Dictionary) -> Dictionary:
	var clase := String(args.get("clase", ""))
	if not ClassDB.class_exists(clase):
		return _fail("La clase no existe en ClassDB: %s" % clase, null, "classdb_describe")
	var propiedades: Array = []
	for p in ClassDB.class_get_property_list(clase):
		propiedades.append({ "nombre": p.get("name"), "tipo": type_string(p.get("type", 0)) })
	var metodos: Array = []
	for m in ClassDB.class_get_method_list(clase):
		var argumentos: Array = []
		for a in m.get("args", []):
			argumentos.append(String(a.get("name", "")))
		metodos.append({ "nombre": m.get("name"), "args": argumentos })
	var senales: Array = []
	for s in ClassDB.class_get_signal_list(clase):
		var argumentos: Array = []
		for a in s.get("args", []):
			argumentos.append(String(a.get("name", "")))
		senales.append({ "nombre": s.get("name"), "args": argumentos })
	return _ok({
		"clase": clase,
		"instanciable": ClassDB.can_instantiate(clase),
		"propiedades": propiedades,
		"metodos": metodos,
		"senales": senales,
	})


func _t_scene_tree_walk(args: Dictionary) -> Dictionary:
	var ruta := String(args.get("ruta", "/root"))
	var inicio := _resolver_nodo(ruta)
	if inicio == null:
		return _fail("La ruta no existe en el árbol: %s" % ruta, null, "scene_tree_walk")
	return _ok(_subarbol(inicio, 0))


func _subarbol(nodo: Node, profundidad: int) -> Dictionary:
	var hijos: Array = []
	if profundidad < 24:
		for hijo in nodo.get_children():
			hijos.append(_subarbol(hijo, profundidad + 1))
	var ruta := "/root"
	if nodo.is_inside_tree():
		ruta = str(nodo.get_path())
	return { "nombre": String(nodo.name), "clase": nodo.get_class(), "ruta": ruta, "hijos": hijos }


func _notificar_mutacion(herramienta: String, args: Dictionary, evidencia: Variant = null) -> void:
	if _studio_viewport != null and is_instance_valid(_studio_viewport) and _studio_viewport.has_method("notificar_mutacion_puente"):
		_studio_viewport.notificar_mutacion_puente(herramienta, args, evidencia)


func _t_studio_camera_control(args: Dictionary) -> Dictionary:
	if _studio_viewport != null and is_instance_valid(_studio_viewport) and _studio_viewport.has_method("ejecutar_comando_camara"):
		var res: Dictionary = _studio_viewport.ejecutar_comando_camara(args)
		if bool(res.get("ok", false)):
			return _ok(res)
		return _fail(String(res.get("error", "Error en cámara de estudio")), res, "studio_camera_control")
	return _ok({ "accion": String(args.get("accion", "focus")), "headless": true })


func _t_resource_create(args: Dictionary) -> Dictionary:
	var clase_raw := String(args.get("clase", "")).strip_edges()
	if clase_raw == "":
		return _fail("Falta la clase del recurso a crear", null, "resource_create")
	var san := _sanitizar_clase_godot4(clase_raw)
	var clase := String(san.get("clase", clase_raw))
	if not ClassDB.class_exists(clase):
		return _fail("La clase no existe en ClassDB: %s" % clase_raw, null, "resource_create")
	if not ClassDB.can_instantiate(clase):
		return _fail("La clase no es instanciable: %s" % clase_raw, null, "resource_create")
	var inst: Object = ClassDB.instantiate(clase)
	if inst == null:
		return _fail("ClassDB.instantiate devolvió null para: %s" % clase, null, "resource_create")
	if inst is Node:
		(inst as Node).free()
		return _fail("La clase %s es un Node, no un Resource; usa node_create" % clase, null, "resource_create")
	if not (inst is Resource):
		var cls_name := inst.get_class()
		if not (inst is RefCounted):
			inst.free()
		return _fail("La clase %s no es un Resource (%s)" % [clase, cls_name], null, "resource_create")

	var res := inst as Resource
	var nombre := String(args.get("nombre", "")).strip_edges()
	var reg := _registrar_recurso_en_cache(res, nombre, san)

	var props_raw: Variant = args.get("propiedades", null)
	if props_raw is Dictionary:
		var pdict := props_raw as Dictionary
		for prop_k in pdict.keys():
			var prop_name := String(prop_k)
			if _propiedad_existe(res, prop_name):
				var pmeta := _obtener_info_propiedad(res, prop_name)
				res.set(prop_name, _coercionar_para_propiedad(res, pmeta, pdict[prop_k]))

	var ruta := String(args.get("ruta", "")).strip_edges()
	var ruta_fisica := ""
	if ruta != "":
		var err_ruta := _validar_ruta_proyecto(ruta, PackedStringArray(["tres", "gdshader"]))
		if err_ruta != "":
			return _fail(err_ruta, null, "resource_create")
		ruta_fisica = _ruta_escritura(ruta)
		DirAccess.make_dir_recursive_absolute(ruta_fisica.get_base_dir())
		if res is Shader and ruta.ends_with(".gdshader"):
			var f := FileAccess.open(ruta_fisica, FileAccess.WRITE)
			if f == null:
				return _fail("No se pudo escribir el shader en: %s" % ruta_fisica, null, "resource_create")
			f.store_string((res as Shader).code)
			f.close()
		else:
			var err_save := ResourceSaver.save(res, ruta_fisica)
			if err_save != OK:
				return _fail("ResourceSaver.save falló: %s" % error_string(err_save), null, "resource_create")
		res.resource_path = ruta_fisica

	_escrituras += 1
	var ev := {
		"id": reg["id"],
		"nombre": reg["nombre"],
		"clase": res.get_class(),
		"clase_solicitada": clase_raw,
		"kind": "resource",
		"en_cache": true,
	}
	if ruta_fisica != "":
		ev["ruta"] = ruta
		ev["ruta_fisica"] = ruta_fisica
	if bool(san.get("legacy", false)):
		ev["warning"] = "Clase de Godot 3 '%s' sanitizada automáticamente a '%s' (Godot 4.8)" % [clase_raw, res.get_class()]
	return _ok(ev)


func _t_node_create(args: Dictionary) -> Dictionary:
	var clase_raw := String(args.get("clase", "")).strip_edges()
	var san := _sanitizar_clase_godot4(clase_raw)
	var clase := String(san.get("clase", clase_raw))
	if not ClassDB.class_exists(clase):
		return _fail("La clase no existe en ClassDB: %s" % clase_raw, null, "node_create")
	if not ClassDB.can_instantiate(clase):
		return _fail("La clase no es instanciable: %s" % clase_raw, null, "node_create")

	var nombre := String(args.get("nombre", "")).strip_edges()
	var inst: Object = ClassDB.instantiate(clase)
	if inst == null:
		return _fail("ClassDB.instantiate devolvió null para: %s" % clase, null, "node_create")

	# Si la clase es un Resource (ej. StandardMaterial3D, ShaderMaterial, Shader, Mesh),
	# la guardamos en _resource_cache sin intentar añadirla al SceneTree.
	if inst is Resource:
		var res := inst as Resource
		var reg := _registrar_recurso_en_cache(res, nombre, san)
		var props_raw: Variant = args.get("propiedades", null)
		if props_raw is Dictionary:
			var pdict := props_raw as Dictionary
			for prop_k in pdict.keys():
				var prop_name := String(prop_k)
				if _propiedad_existe(res, prop_name):
					var pmeta := _obtener_info_propiedad(res, prop_name)
					res.set(prop_name, _coercionar_para_propiedad(res, pmeta, pdict[prop_k]))
		_escrituras += 1
		var ev_res := {
			"id": reg["id"],
			"ruta": reg["id"],
			"nombre": reg["nombre"],
			"clase": res.get_class(),
			"clase_solicitada": clase_raw,
			"kind": "resource",
			"en_cache": true,
			"nota": "Resource almacenado en _resource_cache (no se añade al SceneTree); asígnalo con node_set_property o material_assign_mesh.",
		}
		if bool(san.get("legacy", false)):
			ev_res["warning"] = "Clase de Godot 3 '%s' sanitizada a '%s'" % [clase_raw, res.get_class()]
		return _ok(ev_res)

	if not (inst is Node):
		if not (inst is RefCounted):
			inst.free()
		return _fail("ClassDB.instantiate no devolvió un Node ni un Resource para: %s" % clase, null, "node_create")

	var nodo := inst as Node
	if nombre == "":
		nodo.free()
		return _fail("Falta el nombre del nodo nuevo", null, "node_create")
	var padre := _resolver_nodo(String(args.get("padre", "")))
	if padre == null:
		nodo.free()
		return _fail("El padre no existe: %s" % String(args.get("padre", "")), null, "node_create")

	nodo.name = nombre
	padre.add_child(nodo)
	# Verify: get_node existe y get_class() coincide (PUENTE.md §2.4).
	var verificado := padre.get_node_or_null(NodePath(nombre))
	if verificado == null or verificado.get_class() != clase:
		return _fail("verify falló: el nodo no quedó en el padre con la clase pedida", null, "node_create")
	_escrituras += 1
	_notificar_mutacion("node_create", args)
	var ev := { "ruta": str(nodo.get_path()), "clase": clase, "kind": "node" }
	if bool(san.get("legacy", false)):
		ev["clase_solicitada"] = clase_raw
		ev["warning"] = "Clase de Godot 3 '%s' sanitizada a '%s'" % [clase_raw, clase]
	return _ok(ev)


func _t_node_delete(args: Dictionary) -> Dictionary:
	var ruta := String(args.get("ruta", ""))
	var nodo := _resolver_nodo(ruta)
	if nodo == null:
		return _fail("El nodo no existe: %s" % ruta, null, "node_delete")
	if nodo == get_tree().root:
		return _fail("No se puede eliminar la raíz del árbol", null, "node_delete")
	if nodo is Window:
		return _fail("No se puede eliminar una ventana", null, "node_delete")
	var padre := nodo.get_parent()
	var nombre := String(nodo.name)
	padre.remove_child(nodo)
	nodo.free()
	# Verify: get_node falla tras el borrado (PUENTE.md §2.5).
	if padre.get_node_or_null(NodePath(nombre)) != null:
		return _fail("verify falló: el nodo sigue visible tras el borrado", null, "node_delete")
	_escrituras += 1
	_notificar_mutacion("node_delete", args)
	return _ok({ "ruta": ruta, "eliminado": nombre })


func _t_node_reparent(args: Dictionary) -> Dictionary:
	var ruta := String(args.get("ruta", ""))
	var nodo := _resolver_nodo(ruta)
	if nodo == null:
		return _fail("El nodo no existe: %s" % ruta, null, "node_reparent")
	var nuevo_padre := _resolver_nodo(String(args.get("nuevo_padre", "")))
	if nuevo_padre == null:
		return _fail("El nuevo padre no existe: %s" % String(args.get("nuevo_padre", "")), null, "node_reparent")
	# Ciclo: colgar un nodo (o un ancestro suyo) bajo su propio descendiente.
	if nuevo_padre == nodo or nodo.is_ancestor_of(nuevo_padre):
		return _fail("Reparentado cíclico: el nuevo padre es el propio nodo o un descendiente", null, "node_reparent")
	var viejo_padre := nodo.get_parent()
	viejo_padre.remove_child(nodo)
	nuevo_padre.add_child(nodo)
	# Verify: el nuevo padre contiene el nodo (PUENTE.md §2.6).
	if nuevo_padre.get_node_or_null(NodePath(nodo.name)) != nodo:
		return _fail("verify falló: el nuevo padre no contiene el nodo", null, "node_reparent")
	_escrituras += 1
	return _ok({ "ruta": str(nodo.get_path()), "padre_anterior": str(viejo_padre.get_path()) })


func _t_node_set_property(args: Dictionary) -> Dictionary:
	var ruta := String(args.get("ruta", ""))
	var obj := _resolver_objeto(ruta)
	if obj == null:
		return _fail("El nodo o recurso no existe: %s" % ruta, null, "node_set_property")
	var propiedad_pedida := String(args.get("propiedad", ""))
	var propiedad := _resolver_nombre_propiedad(obj, propiedad_pedida)
	var prop_info := _obtener_info_propiedad(obj, propiedad)
	if prop_info.is_empty():
		return _fail("La propiedad no existe en %s (%s): %s" % [_nombre_objeto(obj), obj.get_class(), propiedad_pedida], null, "node_set_property")

	var usage := int(prop_info.get("usage", 0))
	if (usage & PROPERTY_USAGE_READ_ONLY) != 0:
		return _fail("La propiedad '%s' es de solo lectura en %s (%s)" % [propiedad, _nombre_objeto(obj), obj.get_class()], null, "node_set_property")

	var expected_type := int(prop_info.get("type", TYPE_NIL))
	var raw_val: Variant = args.get("valor")
	var nuevo_valor: Variant = _coercionar_para_propiedad(obj, prop_info, raw_val)

	# Si el destino espera un Object (Resource/Node) y el valor quedó en String no resuelto, avisar claramente.
	if expected_type == TYPE_OBJECT and nuevo_valor is String and String(nuevo_valor) != "":
		return _fail(
			"No se pudo resolver el recurso o nodo '%s' para la propiedad '%s' (%s). Crea el recurso con resource_create o material_create_pbr: ambos devuelven un id res_mem:// que esta herramienta resuelve%s" % [String(nuevo_valor), propiedad, String(prop_info.get("hint_string", "Object")), _listar_ids_cache(12)],
			{ "valor_recibido": raw_val, "tipo_esperado": String(prop_info.get("hint_string", "Object")) },
			"node_set_property"
		)

	var viejo_valor: Variant = obj.get(propiedad)
	obj.set(propiedad, nuevo_valor)
	var leido: Variant = obj.get(propiedad)

	if _variantes_iguales(leido, nuevo_valor, propiedad):
		if not _variantes_iguales(viejo_valor, leido, propiedad):
			_escrituras += 1
			_notificar_mutacion("node_set_property", args)
		return _ok({ "propiedad": propiedad, "valor": _a_json(leido) })

	# Si Godot aplicó clamping o normalización numérica/vectorial/color manteniendo el tipo esperado,
	# devolvemos éxito con warning explícito en lugar de bloquear la construcción con un falso error.
	var tipos_clampeables := [TYPE_INT, TYPE_FLOAT, TYPE_VECTOR2, TYPE_VECTOR2I, TYPE_VECTOR3, TYPE_VECTOR3I, TYPE_VECTOR4, TYPE_COLOR, TYPE_QUATERNION]
	if typeof(leido) == typeof(nuevo_valor) and tipos_clampeables.has(typeof(leido)):
		if not _variantes_iguales(viejo_valor, leido, propiedad):
			_escrituras += 1
			_notificar_mutacion("node_set_property", args)
		return _ok({
			"propiedad": propiedad,
			"valor": _a_json(leido),
			"solicitado": _a_json(nuevo_valor),
			"warning": "Godot ajustó/clampeó '%s' de %s a %s" % [propiedad, str(nuevo_valor), str(leido)],
		})

	return _fail("verify falló: la propiedad quedó con otro valor", {
		"esperado": _a_json(nuevo_valor),
		"leido": _a_json(leido),
		"tipo_esperado": type_string(expected_type),
	}, "node_set_property")


func _t_node_get_property(args: Dictionary) -> Dictionary:
	var ruta := String(args.get("ruta", ""))
	var obj := _resolver_objeto(ruta)
	if obj == null:
		return _fail("El nodo o recurso no existe: %s" % ruta, null, "node_get_property")
	var propiedad_pedida := String(args.get("propiedad", ""))
	var propiedad := _resolver_nombre_propiedad(obj, propiedad_pedida)
	if not _propiedad_existe(obj, propiedad):
		return _fail("La propiedad no existe en %s (%s): %s" % [_nombre_objeto(obj), obj.get_class(), propiedad_pedida], null, "node_get_property")
	return _ok({ "propiedad": propiedad, "valor": _a_json(obj.get(propiedad)) })


func _t_node_call_method(args: Dictionary) -> Dictionary:
	var ruta := String(args.get("ruta", ""))
	var obj := _resolver_objeto(ruta)
	if obj == null:
		return _fail("El nodo o recurso no existe: %s" % ruta, null, "node_call_method")
	var metodo := String(args.get("metodo", ""))
	if not obj.has_method(metodo):
		return _fail("El método no existe en %s (%s): %s" % [_nombre_objeto(obj), obj.get_class(), metodo], null, "node_call_method")
	var argumentos: Array = []
	for a in args.get("args", []):
		argumentos.append(_a_variant(a))
	var hash_antes := _hash_estado()
	var retorno: Variant = obj.callv(metodo, argumentos)
	var hash_despues := _hash_estado()
	var evidencia := { "retorno": _a_json(retorno), "cambio_estado": hash_antes != hash_despues }
	if args.has("esperado") and args.get("esperado") != null:
		var esperado := _a_variant(args.get("esperado"))
		if not _variantes_iguales(retorno, esperado):
			return _fail("El retorno no coincide con 'esperado'", {
				"retorno": _a_json(retorno),
				"esperado": _a_json(esperado),
			}, "node_call_method")
		evidencia["esperado_verificado"] = true
	return _ok(evidencia)


func _t_node_duplicate(args: Dictionary) -> Dictionary:
	var ruta := String(args.get("ruta", "")).strip_edges()
	var nodo := _resolver_nodo(ruta)
	if nodo == null:
		return _fail("El nodo a duplicar no existe: %s" % ruta, null, "node_duplicate")
	if nodo == get_tree().root or nodo is Window:
		return _fail("No se puede duplicar la raíz o una ventana", null, "node_duplicate")
	var nuevo_padre_ruta := String(args.get("nuevo_padre", "")).strip_edges()
	var padre_dest := _resolver_nodo(nuevo_padre_ruta) if nuevo_padre_ruta != "" else nodo.get_parent()
	if padre_dest == null:
		return _fail("El padre destino no existe: %s" % nuevo_padre_ruta, null, "node_duplicate")
	var default_flags := Node.DUPLICATE_SIGNALS | Node.DUPLICATE_GROUPS | Node.DUPLICATE_SCRIPTS
	var flags := int(args.get("flags", default_flags))
	var copia := nodo.duplicate(flags)
	if copia == null:
		return _fail("duplicate() devolvió null para: %s" % ruta, null, "node_duplicate")
	var nuevo_nombre := String(args.get("nuevo_nombre", "")).strip_edges()
	if nuevo_nombre != "":
		copia.name = nuevo_nombre
	padre_dest.add_child(copia, true)
	if not copia.is_inside_tree():
		return _fail("verify falló: la copia no quedó dentro del SceneTree", null, "node_duplicate")
	_escrituras += 1
	_notificar_mutacion("node_duplicate", args, { "ruta": str(copia.get_path()) })
	return _ok({
		"ruta": str(copia.get_path()),
		"nombre": String(copia.name),
		"origen": ruta,
		"clase": copia.get_class(),
	})


func _t_scene_instantiate(args: Dictionary) -> Dictionary:
	var ruta_escena := String(args.get("ruta_escena", args.get("ruta", ""))).strip_edges()
	var err_ruta := _validar_ruta_proyecto(ruta_escena, PackedStringArray(["tscn", "scn"]))
	if err_ruta != "":
		return _fail(err_ruta, null, "scene_instantiate")
	if not _archivo_existe(ruta_escena) and not ResourceLoader.exists(ruta_escena):
		return _fail("La escena no existe: %s" % ruta_escena, null, "scene_instantiate")
	var ruta_carga := ruta_escena if ResourceLoader.exists(ruta_escena) else _ruta_escritura(ruta_escena)
	var escena := load(ruta_carga) as PackedScene
	if escena == null:
		escena = load(_ruta_escritura(ruta_escena)) as PackedScene
	if escena == null:
		return _fail("No se pudo cargar PackedScene: %s" % ruta_escena, null, "scene_instantiate")
	var padre_ruta := String(args.get("padre", "")).strip_edges()
	var padre: Node = null
	if padre_ruta != "":
		padre = _resolver_nodo(padre_ruta)
		if padre == null:
			return _fail("El nodo padre no existe: %s" % padre_ruta, null, "scene_instantiate")
	else:
		padre = _resolver_nodo("/root/VertilSandbox")
		if padre == null:
			padre = get_tree().root
	var inst := escena.instantiate() as Node
	if inst == null:
		return _fail("La escena no instanció un Node: %s" % ruta_escena, null, "scene_instantiate")
	var nombre := String(args.get("nombre", "")).strip_edges()
	if nombre != "":
		inst.name = nombre
	padre.add_child(inst, true)
	if not inst.is_inside_tree():
		return _fail("verify falló: la escena instanciada no quedó en el árbol", null, "scene_instantiate")
	for tprop in ["position", "rotation_degrees", "scale"]:
		if args.has(tprop) and args.get(tprop) != null and _propiedad_existe(inst, tprop):
			var pmeta := _obtener_info_propiedad(inst, tprop)
			inst.set(tprop, _coercionar_para_propiedad(inst, pmeta, args.get(tprop)))
	_escrituras += 1
	_notificar_mutacion("scene_instantiate", args, { "ruta": str(inst.get_path()) })
	return _ok({
		"ruta": str(inst.get_path()),
		"nombre": String(inst.name),
		"escena": ruta_escena,
		"clase": inst.get_class(),
		"hijos": inst.get_child_count(),
	})


func _t_node_connect_signal(args: Dictionary) -> Dictionary:
	var emisor := _resolver_nodo(String(args.get("emisor", "")))
	if emisor == null:
		return _fail("El emisor no existe: %s" % String(args.get("emisor", "")), null, "node_connect_signal")
	var senal := String(args.get("senal", args.get("señal", ""))).strip_edges()
	if senal == "" or not emisor.has_signal(senal):
		return _fail("La señal no existe en %s (%s): %s" % [emisor.name, emisor.get_class(), senal], null, "node_connect_signal")
	var receptor := _resolver_nodo(String(args.get("receptor", "")))
	if receptor == null:
		return _fail("El receptor no existe: %s" % String(args.get("receptor", "")), null, "node_connect_signal")
	var metodo := String(args.get("metodo", "")).strip_edges()
	if not receptor.has_method(metodo):
		return _fail("El método del receptor no existe en %s: %s" % [receptor.name, metodo], null, "node_connect_signal")
	var cb := Callable(receptor, metodo)
	if not emisor.is_connected(senal, cb):
		var error_conexion := emisor.connect(senal, cb)
		if error_conexion != OK:
			return _fail("connect() devolvió error: %s" % error_string(error_conexion), null, "node_connect_signal")
	# Verify: la conexión aparece en get_signal_connection_list (PUENTE.md §2.10).
	var conectada := false
	for conexion in emisor.get_signal_connection_list(senal):
		var callable: Callable = conexion.get("callable")
		if callable.get_object() == receptor and callable.get_method() == metodo:
			conectada = true
			break
	if not conectada:
		return _fail("verify falló: la conexión no aparece en get_signal_connection_list", null, "node_connect_signal")
	_escrituras += 1
	return _ok({ "emisor": str(emisor.get_path()), "senal": senal, "receptor": str(receptor.get_path()), "metodo": metodo })


func _t_node_disconnect_signal(args: Dictionary) -> Dictionary:
	var emisor := _resolver_nodo(String(args.get("emisor", "")))
	if emisor == null:
		return _fail("El emisor no existe: %s" % String(args.get("emisor", "")), null, "node_disconnect_signal")
	var senal := String(args.get("senal", args.get("señal", ""))).strip_edges()
	if senal == "" or not emisor.has_signal(senal):
		return _fail("La señal no existe en %s (%s): %s" % [emisor.name, emisor.get_class(), senal], null, "node_disconnect_signal")
	if bool(args.get("listar", false)):
		var conexiones: Array = []
		for c in emisor.get_signal_connection_list(senal):
			var cb: Callable = c.get("callable")
			var target_obj := cb.get_object()
			conexiones.append({
				"receptor": str((target_obj as Node).get_path()) if target_obj is Node else str(target_obj),
				"metodo": String(cb.get_method()),
			})
		return _ok({ "emisor": str(emisor.get_path()), "senal": senal, "conexiones": conexiones })
	var receptor := _resolver_nodo(String(args.get("receptor", "")))
	if receptor == null:
		return _fail("El receptor no existe: %s" % String(args.get("receptor", "")), null, "node_disconnect_signal")
	var metodo := String(args.get("metodo", "")).strip_edges()
	var cb := Callable(receptor, metodo)
	if not emisor.is_connected(senal, cb):
		return _fail("La conexión no estaba activa entre %s.%s y %s.%s" % [emisor.name, senal, receptor.name, metodo], null, "node_disconnect_signal")
	emisor.disconnect(senal, cb)
	if emisor.is_connected(senal, cb):
		return _fail("verify falló: la señal sigue conectada tras disconnect()", null, "node_disconnect_signal")
	_escrituras += 1
	return _ok({ "emisor": str(emisor.get_path()), "senal": senal, "receptor": str(receptor.get_path()), "metodo": metodo, "desconectada": true })


func _t_node_group_manage(args: Dictionary) -> Dictionary:
	var accion := String(args.get("accion", "list")).strip_edges().to_lower()
	var grupo := String(args.get("grupo", "")).strip_edges()
	if accion == "find":
		if grupo == "":
			return _fail("Falta 'grupo' para accion='find'", null, "node_group_manage")
		var encontrados: Array = []
		for n in get_tree().get_nodes_in_group(StringName(grupo)):
			if n is Node:
				encontrados.append({ "ruta": str((n as Node).get_path()), "clase": n.get_class() })
		return _ok({ "grupo": grupo, "nodos": encontrados, "total": encontrados.size() })

	var ruta := String(args.get("ruta", "")).strip_edges()
	var nodo := _resolver_nodo(ruta)
	if nodo == null:
		return _fail("El nodo no existe: %s" % ruta, null, "node_group_manage")
	match accion:
		"list":
			var incluir_internos := bool(args.get("incluir_internos", false))
			var grupos: Array = []
			for g in nodo.get_groups():
				var gs := String(g)
				if incluir_internos or not gs.begins_with("_"):
					grupos.append(gs)
			return _ok({ "ruta": str(nodo.get_path()), "grupos": grupos })
		"add":
			if grupo == "":
				return _fail("Falta 'grupo' para accion='add'", null, "node_group_manage")
			nodo.add_to_group(StringName(grupo), bool(args.get("persistente", true)))
			if not nodo.is_in_group(StringName(grupo)):
				return _fail("verify falló: el nodo no quedó en el grupo %s" % grupo, null, "node_group_manage")
			_escrituras += 1
			return _ok({ "ruta": str(nodo.get_path()), "grupo": grupo, "en_grupo": true })
		"remove":
			if grupo == "":
				return _fail("Falta 'grupo' para accion='remove'", null, "node_group_manage")
			nodo.remove_from_group(StringName(grupo))
			if nodo.is_in_group(StringName(grupo)):
				return _fail("verify falló: el nodo sigue en el grupo %s" % grupo, null, "node_group_manage")
			_escrituras += 1
			return _ok({ "ruta": str(nodo.get_path()), "grupo": grupo, "en_grupo": false })
		_:
			return _fail("Acción no válida en node_group_manage: %s (usa add|remove|list|find)" % accion, null, "node_group_manage")


func _t_script_write(args: Dictionary) -> Dictionary:
	var ruta := String(args.get("ruta", ""))
	var fuente := String(args.get("fuente", ""))
	var error_ruta := _validar_ruta_proyecto(ruta, PackedStringArray(["gd"]))
	if error_ruta != "":
		return _fail(error_ruta, null, "script_write")
	if fuente.strip_edges() == "":
		return _fail("El fuente del script está vacío", null, "script_write")
	# Análisis estático con lista negra recursiva (§7.3) antes de escribir.
	var analisis := _BridgeAnalysis.analizar(
		ruta, fuente, func(r: String): return _leer_archivo(r))
	if not analisis.get("ok", false):
		return _fail("Análisis estático rechazó el script (§7.3)", {
			"errores": analisis.get("errores", []),
			"nota": "Cada error trae línea y columna reales; corrige con ese texto, no con suposiciones.",
		}, "script_write")
	var ruta_fisica := _ruta_escritura(ruta)
	DirAccess.make_dir_recursive_absolute(ruta_fisica.get_base_dir())
	var f := FileAccess.open(ruta_fisica, FileAccess.WRITE)
	if f == null:
		return _fail("No se pudo escribir el archivo: %s" % ruta_fisica, null, "script_write")
	f.store_string(fuente)
	f.close()
	# Verify: el archivo existe y re-lee idéntico (PUENTE.md §2.11).
	var releido := _leer_archivo(ruta)
	if releido != fuente:
		return _fail("verify falló: el archivo no re-lee igual que lo escrito", { "ruta_fisica": ruta_fisica }, "script_write")
	_escrituras += 1
	return _ok({ "ruta": ruta, "ruta_fisica": ruta_fisica, "lineas": fuente.split("\n").size(), "cargados_analizados": analisis.get("cargados", []) })


func _t_script_compile(args: Dictionary) -> Dictionary:
	var ruta := String(args.get("ruta", ""))
	var error_ruta := _validar_ruta_proyecto(ruta, PackedStringArray(["gd"]))
	if error_ruta != "":
		return _fail(error_ruta, null, "script_compile")
	var fuente := _leer_archivo(ruta)
	if fuente == "":
		return _fail("El script no existe o está vacío: %s" % ruta, null, "script_compile")
	var gd := GDScript.new()
	gd.source_code = fuente
	var error_compile := gd.reload()
	if error_compile != OK:
		return _fail("El script no compila (%s): %s (detalle línea/carácter en el log del motor)" % [error_string(error_compile), ruta], {
			"codigo_error": error_compile,
			"ruta": ruta,
		}, "script_compile")
	# Verify: compila y expone su clase base (PUENTE.md §2.12).
	return _ok({ "ruta": ruta, "clase_base": String(gd.get_instance_base_type()) })


func _t_script_attach(args: Dictionary) -> Dictionary:
	var ruta_nodo := String(args.get("nodo", "")).strip_edges()
	if _es_recurso_en_cache(ruta_nodo):
		return _fail("script_attach solo puede adjuntar scripts a un Node del SceneTree, no a un Resource en caché: %s" % ruta_nodo, null, "script_attach")
	var nodo := _resolver_nodo(ruta_nodo)
	if nodo == null:
		return _fail("El nodo no existe: %s" % ruta_nodo, null, "script_attach")
	var ruta_script := String(args.get("ruta_script", args.get("ruta", ""))).strip_edges()
	var error_ruta := _validar_ruta_proyecto(ruta_script, PackedStringArray(["gd"]))
	if error_ruta != "":
		return _fail(error_ruta, null, "script_attach")
	if not _archivo_existe(ruta_script):
		return _fail("El archivo de script no existe: %s" % ruta_script, null, "script_attach")
	var fuente := _leer_archivo(ruta_script)
	if fuente.strip_edges() == "":
		return _fail("El archivo de script está vacío: %s" % ruta_script, null, "script_attach")

	var ruta_carga := ruta_script if FileAccess.file_exists(ruta_script) else _ruta_escritura(ruta_script)
	var gd := ResourceLoader.load(ruta_carga, "GDScript", ResourceLoader.CACHE_MODE_REPLACE) as GDScript
	if gd == null:
		gd = load(ruta_carga) as GDScript
	if gd == null:
		gd = GDScript.new()
		gd.source_code = fuente
	elif gd.source_code != fuente:
		gd.source_code = fuente

	var err_reload := gd.reload()
	if err_reload != OK:
		return _fail(
			"No se puede adjuntar '%s' porque no compila (%s). Corrige la sintaxis con script_write y verifica con script_compile." % [ruta_script, error_string(err_reload)],
			{ "codigo_error": err_reload, "ruta_script": ruta_script },
			"script_attach"
		)

	var base_type := String(gd.get_instance_base_type())
	if base_type != "" and not nodo.is_class(base_type):
		return _fail(
			"Script incompatible: '%s' declara 'extends %s', pero '%s' es de clase '%s'. Cambia 'extends %s' o adjunta a un %s." % [ruta_script, base_type, str(nodo.get_path()), nodo.get_class(), nodo.get_class(), base_type],
			{ "clase_nodo": nodo.get_class(), "clase_base_script": base_type, "ruta_script": ruta_script },
			"script_attach"
		)

	nodo.set_script(gd)
	# Verify: get_script() devuelve la ruta adjunta (PUENTE.md §2.13).
	var script_puesto := nodo.get_script() as GDScript
	if script_puesto == null:
		var fresh_gd := GDScript.new()
		fresh_gd.source_code = fuente
		if fresh_gd.reload() == OK:
			nodo.set_script(fresh_gd)
			script_puesto = nodo.get_script() as GDScript
	if script_puesto == null:
		return _fail(
			"verify falló: get_script() devolvió null tras set_script() (nodo=%s [%s], base_script=%s, ruta=%s)" % [str(nodo.get_path()), nodo.get_class(), base_type, ruta_script],
			{ "clase_nodo": nodo.get_class(), "clase_base_script": base_type, "ruta_script": ruta_script },
			"script_attach"
		)
	var ruta_puesta := String(script_puesto.resource_path)
	if ruta_puesta != "" and ruta_puesta != ruta_script and ruta_puesta != _ruta_escritura(ruta_script):
		return _fail("verify falló: el script adjunto es otro (%s)" % ruta_puesta, null, "script_attach")
	_escrituras += 1
	return _ok({ "nodo": str(nodo.get_path()), "ruta_script": ruta_script, "clase_base": base_type })


func _t_script_read(args: Dictionary) -> Dictionary:
	var ruta := String(args.get("ruta", "")).strip_edges()
	var error_ruta := _validar_ruta_proyecto(ruta, PackedStringArray(["gd", "gdshader", "tres", "tscn", "json", "cfg", "txt"]))
	if error_ruta != "":
		return _fail(error_ruta, null, "script_read")
	if not _archivo_existe(ruta):
		return _fail("El archivo no existe: %s" % ruta, null, "script_read")
	var fuente := _leer_archivo(ruta)
	return _ok({
		"ruta": ruta,
		"fuente": fuente,
		"lineas": fuente.split("\n").size(),
	})


func _t_script_detach(args: Dictionary) -> Dictionary:
	var ruta_nodo := String(args.get("nodo", "")).strip_edges()
	if _es_recurso_en_cache(ruta_nodo):
		return _fail("script_detach solo aplica a un Node del SceneTree, no a un Resource en caché: %s" % ruta_nodo, null, "script_detach")
	var nodo := _resolver_nodo(ruta_nodo)
	if nodo == null:
		return _fail("El nodo no existe: %s" % ruta_nodo, null, "script_detach")
	nodo.set_script(null)
	if nodo.get_script() != null:
		return _fail("verify falló: get_script() sigue devolviendo un script tras set_script(null)", null, "script_detach")
	_escrituras += 1
	return _ok({ "nodo": str(nodo.get_path()), "script_adjunto": null })


func _listar_archivos_dir(dir_fisico: String, prefijo_virtual: String, ext_filtro: String, recursivo: bool, max_items: int, vistos: Dictionary, salida: Array) -> void:
	if salida.size() >= max_items:
		return
	var da := DirAccess.open(dir_fisico)
	if da == null:
		return
	da.list_dir_begin()
	var nombre := da.get_next()
	while nombre != "":
		if salida.size() >= max_items:
			break
		if nombre != "." and nombre != ".." and nombre != ".godot" and nombre != ".git" and nombre != ".import" and nombre != "android":
			var sub_fisico := dir_fisico.path_join(nombre)
			var sub_virtual := prefijo_virtual.path_join(nombre)
			if da.current_is_dir():
				if recursivo:
					_listar_archivos_dir(sub_fisico, sub_virtual, ext_filtro, recursivo, max_items, vistos, salida)
			else:
				if ext_filtro == "" or nombre.get_extension().to_lower() == ext_filtro.to_lower():
					if not vistos.has(sub_virtual):
						vistos[sub_virtual] = true
						salida.append(sub_virtual)
		nombre = da.get_next()
	da.list_dir_end()


func _t_project_file_list(args: Dictionary) -> Dictionary:
	var ruta := String(args.get("ruta", "res://")).strip_edges()
	if ruta == "":
		ruta = "res://"
	if not (ruta.begins_with(PREFIJO_PROYECTO) or ruta.begins_with(PREFIJO_MIRROR)):
		return _fail("La ruta debe estar dentro de res:// o user://unbound/: %s" % ruta, null, "project_file_list")
	var ext_filtro := String(args.get("extension", "")).strip_edges().trim_prefix(".")
	var recursivo := bool(args.get("recursivo", true))
	var max_items := clampi(int(args.get("max_items", 200)), 1, 1000)
	var vistos := {}
	var archivos: Array = []
	_listar_archivos_dir(ruta, ruta, ext_filtro, recursivo, max_items, vistos, archivos)
	if ruta.begins_with(PREFIJO_PROYECTO):
		var espejo := PREFIJO_MIRROR + ruta.substr(PREFIJO_PROYECTO.length() - 1)
		_listar_archivos_dir(espejo, ruta, ext_filtro, recursivo, max_items, vistos, archivos)
	archivos.sort()
	return _ok({
		"ruta_base": ruta,
		"archivos": archivos,
		"total": archivos.size(),
		"truncado": archivos.size() >= max_items,
	})


func _t_resource_manage(args: Dictionary) -> Dictionary:
	var accion := String(args.get("accion", "list")).strip_edges().to_lower()
	match accion:
		"list":
			var items: Array = []
			var keys := _resource_cache.keys()
			keys.sort()
			for k in keys:
				var r = _resource_cache[k]
				if r is Resource:
					var res := r as Resource
					items.append({
						"id": String(k),
						"nombre": res.resource_name,
						"clase": res.get_class(),
						"resource_path": res.resource_path,
					})
			return _ok({ "recursos": items, "total": items.size() })
		"inspect":
			var id_ref := String(args.get("id", args.get("ruta", ""))).strip_edges()
			var res := _resolver_recurso_o_cache(id_ref)
			if res == null:
				return _fail("Recurso no encontrado en caché o disco: %s" % id_ref, null, "resource_manage")
			var props: Array = []
			for p in res.get_property_list():
				var usage := int(p.get("usage", 0))
				if (usage & PROPERTY_USAGE_EDITOR) == 0:
					continue
				var pname := String(p.get("name", ""))
				if pname == "" or pname.begins_with("resource_") or pname == "script":
					continue
				props.append({
					"nombre": pname,
					"tipo": type_string(int(p.get("type", 0))),
					"valor": _a_json(res.get(pname)),
				})
				if props.size() >= 50:
					break
			return _ok({
				"id": id_ref,
				"clase": res.get_class(),
				"resource_name": res.resource_name,
				"resource_path": res.resource_path,
				"propiedades": props,
			})
		"delete":
			var id_del := String(args.get("id", args.get("ruta", ""))).strip_edges()
			var res_del := _resolver_recurso_o_cache(id_del)
			if res_del == null:
				return _fail("Recurso no encontrado para borrar: %s" % id_del, null, "resource_manage")
			var keys_to_erase: Array = []
			for k in _resource_cache.keys():
				if _resource_cache[k] == res_del or String(k) == id_del:
					keys_to_erase.append(k)
			for k in keys_to_erase:
				_resource_cache.erase(k)
			var aliases_to_erase: Array = []
			for ak in _resource_aliases.keys():
				if keys_to_erase.has(_resource_aliases[ak]) or String(ak) == id_del:
					aliases_to_erase.append(ak)
			for ak in aliases_to_erase:
				_resource_aliases.erase(ak)
			_escrituras += 1
			return _ok({ "eliminado": id_del, "total_cache": _resource_cache.size() })
		"clear":
			var previos := _resource_cache.size()
			_resource_cache.clear()
			_resource_aliases.clear()
			_escrituras += 1
			return _ok({ "limpiados": previos, "total_cache": 0 })
		_:
			return _fail("Acción no válida en resource_manage: %s (usa list|inspect|delete|clear)" % accion, null, "resource_manage")


func _t_list_allowed_apis(args: Dictionary) -> Dictionary:
	return _ok({
		"version": _BridgeAnalysis.VERSION_LISTA_NEGRA,
		"esquema": "lista blanca amplia + lista negra explícita y recursiva (v0.3.1 §21)",
		"lista_negra": _BridgeAnalysis.LISTA_NEGRA_CLASES,
		"notas": _BridgeAnalysis.NOTAS,
	})


func _t_resource_load(args: Dictionary) -> Dictionary:
	var ruta := String(args.get("ruta", ""))
	if not (_archivo_existe(ruta)):
		return _fail("El recurso no existe: %s" % ruta, null, "resource_load")
	var ruta_carga := ruta
	if not ResourceLoader.exists(ruta):
		var espejo := _ruta_escritura(ruta)
		if ResourceLoader.exists(espejo):
			ruta_carga = espejo
	var recurso := load(ruta_carga)
	if recurso == null:
		return _fail("No se pudo cargar el recurso: %s" % ruta, null, "resource_load")
	# Verify: recurso != null y tipo esperado (PUENTE.md §2.15).
	if args.has("tipo") and String(args.get("tipo")) != "":
		var tipo := String(args.get("tipo"))
		if recurso.get_class() != tipo and not ClassDB.is_parent_class(recurso.get_class(), tipo):
			return _fail("El recurso cargado es %s, no %s" % [recurso.get_class(), tipo], null, "resource_load")
	return _ok({ "ruta": ruta, "tipo": recurso.get_class() })


func _t_resource_save(args: Dictionary) -> Dictionary:
	var ruta := String(args.get("ruta", ""))
	var error_ruta := _validar_ruta_proyecto(ruta, PackedStringArray(["tscn", "tres"]))
	if error_ruta != "":
		return _fail(error_ruta, null, "resource_save")
	var nodo := _resolver_nodo(String(args.get("nodo", "")))
	if nodo == null and String(args.get("nodo", "")) == "":
		nodo = get_tree().current_scene
	if nodo == null:
		return _fail("No hay nodo que guardar: pasa 'nodo' o deja que sea la escena actual", null, "resource_save")
	_asignar_owner_recursivo(nodo, nodo)
	var escena := PackedScene.new()
	var error_pack := escena.pack(nodo)
	if error_pack != OK:
		return _fail("pack() devolvió error: %s" % error_string(error_pack), null, "resource_save")
	var ruta_fisica := _ruta_escritura(ruta)
	DirAccess.make_dir_recursive_absolute(ruta_fisica.get_base_dir())
	var error_guardado := ResourceSaver.save(escena, ruta_fisica)
	if error_guardado != OK:
		return _fail("ResourceSaver.save devolvió error: %s" % error_string(error_guardado), null, "resource_save")
	# Verify: el archivo existe y re-carga sin errores (PUENTE.md §2.16).
	if not _archivo_existe(ruta) and not FileAccess.file_exists(ruta_fisica):
		return _fail("verify falló: el archivo no existe tras guardar", { "ruta_fisica": ruta_fisica }, "resource_save")
	var recargado := load(ruta_fisica)
	if recargado == null:
		return _fail("verify falló: el archivo guardado no re-carga", { "ruta_fisica": ruta_fisica }, "resource_save")
	_escrituras += 1
	return _ok({ "ruta": ruta, "ruta_fisica": ruta_fisica, "tipo": recargado.get_class() })


func _asignar_owner_recursivo(nodo: Node, propietario: Node) -> void:
	for hijo in nodo.get_children():
		if hijo.owner == null:
			hijo.owner = propietario
		_asignar_owner_recursivo(hijo, propietario)


func _t_sandbox_restore(args: Dictionary) -> Dictionary:
	var ruta := String(args.get("ruta", "")).strip_edges()
	if ruta == "":
		return _fail("Falta la ruta de la escena a restaurar", null, "sandbox_restore")
	var ruta_carga := ruta
	if not ResourceLoader.exists(ruta):
		var espejo := _ruta_escritura(ruta)
		if ResourceLoader.exists(espejo) or FileAccess.file_exists(espejo):
			ruta_carga = espejo
	var escena := load(ruta_carga) as PackedScene
	if escena == null:
		return _fail("No se pudo cargar el punto de control: %s" % ruta, null, "sandbox_restore")
	var instancia := escena.instantiate() as Node
	if instancia == null:
		return _fail("El punto de control no instancia un Node: %s" % ruta, null, "sandbox_restore")
	var root := get_tree().root
	var previo := root.get_node_or_null(NodePath("VertilSandbox"))
	if previo != null:
		root.remove_child(previo)
		previo.free()
	instancia.name = "VertilSandbox"
	root.add_child(instancia)
	if not instancia.is_inside_tree():
		return _fail("verify falló: VertilSandbox no quedó en el árbol", null, "sandbox_restore")
	_escrituras += 1
	_notificar_mutacion("sandbox_restore", args)
	return _ok({ "ruta": ruta, "nodo": str(instancia.get_path()), "hijos": instancia.get_child_count() })


func _t_project_settings_get(args: Dictionary) -> Dictionary:
	var clave := String(args.get("clave", ""))
	if not ProjectSettings.has_setting(clave):
		return _fail("La clave no existe en ProjectSettings: %s" % clave, null, "project_settings_get")
	return _ok({ "clave": clave, "valor": _a_json(ProjectSettings.get_setting(clave)) })


func _t_project_settings_set(args: Dictionary) -> Dictionary:
	var clave := String(args.get("clave", ""))
	if clave == "":
		return _fail("Falta la clave de ProjectSettings", null, "project_settings_set")
	var valor := _a_variant(args.get("valor"))
	var tenia := ProjectSettings.has_setting(clave)
	var viejo: Variant = ProjectSettings.get_setting(clave) if tenia else null
	ProjectSettings.set_setting(clave, valor)
	# Verify: lectura posterior == valor (PUENTE.md §2.18).
	var leido: Variant = ProjectSettings.get_setting(clave)
	if not _variantes_iguales(leido, valor):
		return _fail("verify falló: la clave quedó con otro valor", {
			"esperado": _a_json(valor), "leido": _a_json(leido),
		}, "project_settings_set")
	var error_save := ProjectSettings.save()
	var nota_persistencia := "persistido en project.godot"
	if error_save != OK:
		nota_persistencia = "guardado en memoria; res:// es de solo lectura en el dispositivo y la persistencia real va por el punto de control (§9.3)"
	if not tenia or not _variantes_iguales(viejo, leido):
		_ajustes_cambiados += 1
	return _ok({ "clave": clave, "valor": _a_json(leido), "persistencia": nota_persistencia })


func _t_game_run(args: Dictionary) -> Dictionary:
	if _contenedor_partida != null:
		return _fail("Ya hay una partida en ejecución; llama game_stop primero", { "escena_actual": _ruta_partida }, "game_run")
	var ruta_escena := String(args.get("escena", ""))
	if ruta_escena == "":
		ruta_escena = String(ProjectSettings.get_setting("run/main_scene", "res://main/main.tscn"))
	if not _archivo_existe(ruta_escena) and not ResourceLoader.exists(ruta_escena):
		return _fail("La escena no existe: %s" % ruta_escena, null, "game_run")
	var escena := load(ruta_escena) as PackedScene
	if escena == null:
		escena = load(_ruta_escritura(ruta_escena)) as PackedScene
	if escena == null:
		return _fail("No se pudo cargar la escena como PackedScene: %s" % ruta_escena, null, "game_run")
	var instancia := escena.instantiate() as Node
	if instancia == null:
		return _fail("La escena no instancia a un Node: %s" % ruta_escena, null, "game_run")
	_contenedor_partida = Node.new()
	_contenedor_partida.name = "GameRoot"
	get_tree().root.add_child(_contenedor_partida)
	_contenedor_partida.add_child(instancia)
	_ruta_partida = ruta_escena
	# Verify: proceso arriba — la instancia está viva en el árbol (PUENTE.md §2.19).
	if not instancia.is_inside_tree():
		return _fail("verify falló: la instancia no quedó en el árbol", null, "game_run")
	_escrituras += 1
	# Parada automática opcional.
	var segundos := float(args.get("segundos_max", 0.0))
	if segundos > 0.0:
		_run_id += 1
		var id_actual := _run_id
		get_tree().create_timer(segundos).timeout.connect(func():
			if id_actual == _run_id and _contenedor_partida != null:
				_t_game_stop({}))
	return _ok({ "escena": ruta_escena, "ruta_instancia": str(instancia.get_path()), "parada_automatica_s": segundos })


func _t_game_stop(args: Dictionary) -> Dictionary:
	if _contenedor_partida == null:
		return _fail("No hay partida en ejecución", null, "game_stop")
	_run_id += 1
	_contenedor_partida.free()
	_contenedor_partida = null
	var parada := _ruta_partida
	_ruta_partida = ""
	# Verify: proceso detenido y limpio (PUENTE.md §2.20).
	if get_tree().root.get_node_or_null(NodePath("GameRoot")) != null:
		return _fail("verify falló: GameRoot sigue en el árbol", null, "game_stop")
	_escrituras += 1
	return _ok({ "escena_detenida": parada })


func _t_game_errors(args: Dictionary) -> Dictionary:
	# Responde siempre, aunque sea vacío (PUENTE.md §2.21).
	var desde := int(args.get("desde", 0))
	if desde < 0 or desde > _errores.size():
		desde = 0
	return _ok({
		"desde": desde,
		"total": _errores.size(),
		"errores": _a_json(_errores.slice(desde)),
		"nota": "el puente registra errores de herramientas y de ejecución de partidas; los errores de parseo y runtime completos van al log del motor (logcat en Android)",
	})


func _t_game_capture(args: Dictionary) -> Dictionary:
	if DisplayServer.get_name() == "headless":
		return _fail("captura no disponible sin render (headless); el verify en CI se hace con run_headless_test y en el teléfono con este método", null, "game_capture")
	var imagen := get_viewport().get_texture().get_image()
	if imagen == null or imagen.is_empty():
		return _fail("La captura llegó vacía", null, "game_capture")
	# Verify: imagen no vacía y no negra (heurística de histograma, PUENTE.md §2.22).
	var ancho := imagen.get_width()
	var alto := imagen.get_height()
	var paso_x := maxi(1, int(ancho / 48.0))
	var paso_y := maxi(1, int(alto / 48.0))
	var suma := 0.0
	var muestras := 0
	var minimo := 1.0
	var maximo := 0.0
	for y in range(0, alto, paso_y):
		for x in range(0, ancho, paso_x):
			var brillo := imagen.get_pixel(x, y).get_luminance()
			suma += brillo
			muestras += 1
			minimo = minf(minimo, brillo)
			maximo = maxf(maximo, brillo)
	var brillo_medio := suma / maxi(muestras, 1)
	if brillo_medio < 0.02 and maximo - minimo < 0.05:
		return _fail("La captura parece negra (brillo medio %.3f, variación %.3f)" % [brillo_medio, maximo - minimo], null, "game_capture")
	var ruta := String(args.get("ruta", "%s/capturas/captura_%d.png" % [PREFIJO_MIRROR, Time.get_ticks_msec()]))
	var ruta_fisica := _ruta_escritura(ruta)
	DirAccess.make_dir_recursive_absolute(ruta_fisica.get_base_dir())
	var error_save := imagen.save_png(ruta_fisica)
	return _ok({
		"ancho": ancho,
		"alto": alto,
		"brillo_medio": brillo_medio,
		"variacion": maximo - minimo,
		"ruta": ruta_fisica,
		"guardado": error_save == OK,
	})


func _t_game_input(args: Dictionary) -> Dictionary:
	if _contenedor_partida == null:
		return _fail("No hay partida en ejecución; game_input requiere game_run", null, "game_input")
	var accion := String(args.get("accion", ""))
	if accion == "":
		return _fail("Falta la acción de input", null, "game_input")
	var params: Dictionary = args.get("params", {}) if args.get("params", {}) is Dictionary else {}
	var evento := InputEventAction.new()
	evento.action = accion
	evento.pressed = bool(params.get("presionado", true))
	evento.strength = float(_num(params.get("fuerza", 1.0)))
	Input.parse_input_event(evento)
	# Espera a que el evento y la física procesen el cambio.
	for i in 4:
		await get_tree().process_frame
	var estado_input: Variant = null
	if InputMap.has_action(accion):
		estado_input = Input.is_action_pressed(accion)
	var evidencia := { "accion": accion, "presionado": evento.pressed, "estado_input": estado_input }
	if args.has("cambio_esperado") and args.get("cambio_esperado") is Dictionary and args.get("cambio_esperado").size() > 0:
		var esperado: Dictionary = args.get("cambio_esperado")
		var nodo := _resolver_nodo(String(esperado.get("ruta", "")))
		if nodo == null:
			return _fail("La ruta del cambio esperado no existe: %s" % String(esperado.get("ruta", "")), evidencia, "game_input")
		var propiedad := String(esperado.get("propiedad", ""))
		var valor_leido = nodo.get(propiedad)
		var valor_esperado := _a_variant(esperado.get("valor"))
		if not _variantes_iguales(valor_leido, valor_esperado):
			return _fail("El estado no cambió como se esperaba tras la acción", {
				"propiedad": propiedad,
				"leido": _a_json(valor_leido),
				"esperado": _a_json(valor_esperado),
			}, "game_input")
		evidencia["cambio_verificado"] = { "propiedad": propiedad, "valor": _a_json(valor_leido) }
	return _ok(evidencia)


func _t_run_headless_test(args: Dictionary) -> Dictionary:
	if _contenedor_partida != null:
		return _fail("Hay una partida en ejecución; llama game_stop antes del test headless", null, "run_headless_test")
	var ruta_escena := String(args.get("escena", ""))
	if ruta_escena == "":
		return _fail("Falta la escena del test headless", null, "run_headless_test")
	if not _archivo_existe(ruta_escena) and not ResourceLoader.exists(ruta_escena):
		return _fail("La escena no existe: %s" % ruta_escena, null, "run_headless_test")
	var escena := load(ruta_escena) as PackedScene
	if escena == null:
		escena = load(_ruta_escritura(ruta_escena)) as PackedScene
	if escena == null:
		return _fail("No se pudo cargar la escena: %s" % ruta_escena, null, "run_headless_test")
	var segundos := maxf(0.2, float(args.get("segundos", 2.0)))
	var objetivo_fps := float(args.get("objetivo_fps", 0.0))
	var errores_antes := _errores.size()
	var frames_antes := Engine.get_process_frames()
	var instancia := escena.instantiate() as Node
	_contenedor_partida = Node.new()
	_contenedor_partida.name = "GameRoot"
	get_tree().root.add_child(_contenedor_partida)
	_contenedor_partida.add_child(instancia)
	await get_tree().create_timer(segundos).timeout
	var frames := Engine.get_process_frames() - frames_antes
	var fps_medio := frames / segundos
	var errores_durante := _errores.slice(errores_antes)
	_contenedor_partida.free()
	_contenedor_partida = null
	var evidencia := {
		"escena": ruta_escena,
		"segundos": segundos,
		"frames": frames,
		"fps_medio": fps_medio,
		"objetivo_fps": objetivo_fps,
		"errores": _a_json(errores_durante),
		"nota_fps": "en headless los frames corren sin vsync; el gate de FPS real se mide en el teléfono (Fase 0)",
	}
	# Verify: sin errores; FPS >= objetivo si se mide (PUENTE.md §2.24).
	if not errores_durante.is_empty():
		return _fail("El test headless recolectó errores", evidencia, "run_headless_test")
	if objetivo_fps > 0.0 and fps_medio < objetivo_fps:
		return _fail("FPS por debajo del objetivo (%.1f < %.1f)" % [fps_medio, objetivo_fps], evidencia, "run_headless_test")
	return _ok(evidencia)
