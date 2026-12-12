class_name GodotBridgeFase3World
extends RefCounted
## Fase 3 (Opt-In) — Herramientas de streaming y mundos extensos (PUENTE.md §4):
## chunk_stream_configure, biome_define, procedural_seed_set, multimesh_populate,
## occluder_generate, impostor_assign, pool_configure, entity_density_define.

const _WorldStreaming = preload("res://addons/unbound/modules/world_streaming.gd")
const _WorldOptimization = preload("res://addons/unbound/modules/world_optimization.gd")
const _NodePool = preload("res://addons/unbound/modules/node_pool.gd")

const WORLD_TOOLS := [
	"chunk_stream_configure",
	"biome_define",
	"procedural_seed_set",
	"multimesh_populate",
	"occluder_generate",
	"impostor_assign",
	"pool_configure",
	"entity_density_define",
]


static func handles(herramienta: String) -> bool:
	return WORLD_TOOLS.has(herramienta)


static func dispatch(bridge: Node, herramienta: String, args: Dictionary) -> Dictionary:
	match herramienta:
		"chunk_stream_configure":
			return _t_chunk_stream_configure(bridge, args)
		"biome_define":
			return _t_biome_define(bridge, args)
		"procedural_seed_set":
			return _t_procedural_seed_set(bridge, args)
		"multimesh_populate":
			return _t_multimesh_populate(bridge, args)
		"occluder_generate":
			return _t_occluder_generate(bridge, args)
		"impostor_assign":
			return _t_impostor_assign(bridge, args)
		"pool_configure":
			return _t_pool_configure(bridge, args)
		"entity_density_define":
			return _t_entity_density_define(bridge, args)
		_:
			return { "handled": false }


static func _ok(evidencia: Variant, mutated := true) -> Dictionary:
	return {
		"handled": true,
		"ok": true,
		"error": null,
		"evidencia": evidencia,
		"mutated": mutated,
		"settings_mutated": false,
	}


static func _err(msg: String, evidencia: Variant = null) -> Dictionary:
	return {
		"handled": true,
		"ok": false,
		"error": msg,
		"evidencia": evidencia,
		"mutated": false,
		"settings_mutated": false,
	}


static func _parse_color(bridge: Node, val: Variant, fallback: Color = Color.WHITE) -> Color:
	if val == null:
		return fallback
	var v: Variant = bridge.call("_a_variant", val)
	if v is Color:
		return v as Color
	if val is String:
		return Color.from_string(String(val), fallback)
	if val is Dictionary:
		var d := val as Dictionary
		if d.has("r") and d.has("g") and d.has("b"):
			return Color(float(d["r"]), float(d["g"]), float(d["b"]), float(d.get("a", 1.0)))
	return fallback


static func _parse_vec3(bridge: Node, val: Variant, fallback: Vector3 = Vector3.ZERO) -> Vector3:
	if val == null:
		return fallback
	var v: Variant = bridge.call("_a_variant", val)
	if v is Vector3:
		return v as Vector3
	if val is Dictionary:
		var d := val as Dictionary
		if d.has("x") and d.has("y") and d.has("z"):
			return Vector3(float(d["x"]), float(d["y"]), float(d["z"]))
	return fallback


static func _parse_vec2(bridge: Node, val: Variant, fallback: Vector2 = Vector2(32.0, 32.0)) -> Vector2:
	if val == null:
		return fallback
	var v: Variant = bridge.call("_a_variant", val)
	if v is Vector2:
		return v as Vector2
	if val is Dictionary:
		var d := val as Dictionary
		if d.has("x") and d.has("y"):
			return Vector2(float(d["x"]), float(d["y"]))
	return fallback


static func _resolve_or_create_streamer(bridge: Node, args: Dictionary, create_if_missing: bool) -> Dictionary:
	var streamer_path := String(args.get("streamer", "")).strip_edges()
	if streamer_path != "":
		var exact := bridge.get_tree().root.get_node_or_null(NodePath(streamer_path))
		if exact == null or not exact.has_method("configure_streaming"):
			return { "ok": false, "error": "El nodo UnboundWorldStreaming no existe: %s" % streamer_path }
		return { "ok": true, "node": exact }

	var parent_path := String(args.get("padre", "/root")).strip_edges()
	var parent := bridge.get_tree().root.get_node_or_null(NodePath(parent_path))
	if parent == null:
		return { "ok": false, "error": "El nodo padre no existe: %s" % parent_path }

	var has_explicit_name := String(args.get("nombre", "")).strip_edges() != ""
	var name_str := String(args.get("nombre", "WorldStreaming")).strip_edges()
	if name_str == "":
		name_str = "WorldStreaming"

	var existing := parent.get_node_or_null(NodePath(name_str))
	if existing != null and existing.has_method("configure_streaming"):
		return { "ok": true, "node": existing }
	if not has_explicit_name:
		var any_existing := _find_streamer_under(parent)
		if any_existing != null and any_existing.has_method("configure_streaming"):
			return { "ok": true, "node": any_existing }
	if not create_if_missing:
		return { "ok": false, "error": "No se encontró UnboundWorldStreaming '%s' en %s" % [name_str, parent_path] }

	var ws: Node = _WorldStreaming.new()
	ws.name = name_str
	parent.add_child(ws)
	return { "ok": true, "node": ws }


static func _t_chunk_stream_configure(bridge: Node, args: Dictionary) -> Dictionary:
	var resolved := _resolve_or_create_streamer(bridge, args, true)
	if not bool(resolved.get("ok", false)):
		return _err(String(resolved.get("error", "Error resolviendo streamer")))
	var ws: Node = resolved["node"]
	var cfg := args.duplicate(true)
	if cfg.has("focus_position"):
		cfg["focus_position"] = _parse_vec3(bridge, cfg["focus_position"])

	var ev: Variant = ws.configure_streaming(cfg)
	ev["ruta"] = str(ws.get_path())
	if not ws.is_inside_tree():
		return _err("verify falló: UnboundWorldStreaming no quedó en el árbol", ev)
	return _ok(ev)


static func _t_biome_define(bridge: Node, args: Dictionary) -> Dictionary:
	var resolved := _resolve_or_create_streamer(bridge, args, true)
	if not bool(resolved.get("ok", false)):
		return _err(String(resolved.get("error", "Error resolviendo streamer")))
	var ws: Node = resolved["node"]
	var cfg := args.duplicate(true)
	if cfg.has("ground_color"):
		cfg["ground_color"] = _parse_color(bridge, cfg["ground_color"], Color(0.24, 0.48, 0.28, 1.0))

	var biome_id := String(args.get("id", args.get("biome_id", "")))
	var res: Variant = ws.define_biome(biome_id, cfg)
	if not bool(res.get("ok", false)):
		return _err(String(res.get("error", "Error definiendo bioma")), res)
	res["streamer_path"] = str(ws.get_path())
	return _ok(res)


static func _t_procedural_seed_set(bridge: Node, args: Dictionary) -> Dictionary:
	var resolved := _resolve_or_create_streamer(bridge, args, true)
	if not bool(resolved.get("ok", false)):
		return _err(String(resolved.get("error", "Error resolviendo streamer")))
	var ws: Node = resolved["node"]
	if not args.has("seed"):
		return _err("Falta parámetro 'seed'")
	var ev: Variant = ws.set_seed(
		args.get("seed"),
		float(args.get("frequency", 0.025)),
		float(args.get("height_amplitude", 4.0))
	)
	ev["streamer_path"] = str(ws.get_path())
	ev["sample_origin"] = ws.sample_height(0.0, 0.0)
	return _ok(ev)


static func _t_entity_density_define(bridge: Node, args: Dictionary) -> Dictionary:
	var resolved := _resolve_or_create_streamer(bridge, args, true)
	if not bool(resolved.get("ok", false)):
		return _err(String(resolved.get("error", "Error resolviendo streamer")))
	var ws: Node = resolved["node"]
	var category := String(args.get("category", ""))
	var res: Variant = ws.define_entity_density(category, args)
	if not bool(res.get("ok", false)):
		return _err(String(res.get("error", "Error definiendo densidad")), res)
	# Malla opcional para la decoración procedural: id res_mem:// o archivo en disco.
	var mesh_ref := String(args.get("mesh_res", args.get("mesh_path", ""))).strip_edges()
	if mesh_ref != "":
		var mesh_obj := bridge.call("_resolver_recurso_o_cache", mesh_ref) as Mesh
		if mesh_obj == null and ResourceLoader.exists(mesh_ref):
			mesh_obj = load(mesh_ref) as Mesh
		if mesh_obj == null:
			var phys := String(bridge.call("_ruta_escritura", mesh_ref))
			if phys != mesh_ref and ResourceLoader.exists(phys):
				mesh_obj = load(phys) as Mesh
		if mesh_obj != null:
			ws.set_density_mesh(category, mesh_obj)
			res["mesh_resuelta"] = mesh_obj.get_class()
		else:
			res["warning"] = "No se pudo resolver la malla '%s'; se usará primitiva por defecto según categoría" % mesh_ref
	res["streamer_path"] = str(ws.get_path())
	return _ok(res)


static func _find_streamer_under(node: Node) -> Node:
	if node.has_method("sample_height"):
		return node
	var fallback: Node = null
	for c in node.get_children():
		if c.has_method("sample_height"):
			if c.has_method("get_loaded_coord_strings") and not (c.call("get_loaded_coord_strings") as Array).is_empty():
				return c
			if fallback == null:
				fallback = c
	return fallback


static func _t_multimesh_populate(bridge: Node, args: Dictionary) -> Dictionary:
	var parent_path := String(args.get("padre", "/root")).strip_edges()
	var parent := bridge.get_tree().root.get_node_or_null(NodePath(parent_path))
	if parent == null:
		return _err("El nodo padre no existe: %s" % parent_path)
	var name_str := String(args.get("nombre", "MultiMeshProps")).strip_edges()
	if name_str == "":
		name_str = "MultiMeshProps"

	var mesh_res: Mesh = null
	var mesh_path := String(args.get("mesh_path", "")).strip_edges()
	if mesh_path != "":
		# Primero resolver como recurso en caché (res_mem://), luego como archivo en disco.
		var cached := bridge.call("_resolver_recurso_o_cache", mesh_path) as Mesh
		if cached != null:
			mesh_res = cached
		else:
			var phys := String(bridge.call("_ruta_escritura", mesh_path))
			var lpath := mesh_path if ResourceLoader.exists(mesh_path) else phys
			mesh_res = load(lpath) as Mesh
			if mesh_res == null:
				return _err("No se pudo cargar Mesh desde: %s (no existe como id res_mem:// ni como archivo)" % mesh_path)

	var streamer_node: Node = null
	var streamer_path := String(args.get("streamer", "")).strip_edges()
	if streamer_path != "":
		streamer_node = bridge.get_tree().root.get_node_or_null(NodePath(streamer_path))
	if streamer_node == null:
		streamer_node = _find_streamer_under(parent)

	var albedo_override: Variant = null
	if args.has("albedo_color") or args.has("color"):
		albedo_override = _parse_color(bridge, args.get("albedo_color", args.get("color", null)))

	var area := _parse_vec2(bridge, args.get("area_size", null), Vector2(32.0, 32.0))
	var res := _WorldOptimization.populate_multimesh(parent, name_str, args, area, mesh_res, streamer_node, albedo_override)
	if not bool(res.get("ok", false)):
		return _err(String(res.get("error", "Error poblando MultiMesh")), res)
	return _ok(res)


static func _t_occluder_generate(bridge: Node, args: Dictionary) -> Dictionary:
	var parent_path := String(args.get("padre", "/root")).strip_edges()
	var parent := bridge.get_tree().root.get_node_or_null(NodePath(parent_path))
	if parent == null:
		return _err("El nodo padre no existe: %s" % parent_path)
	var name_str := String(args.get("nombre", "Occluder")).strip_edges()
	if name_str == "":
		name_str = "Occluder"

	var source_mesh: MeshInstance3D = null
	var src_path := String(args.get("source_mesh", "")).strip_edges()
	if src_path != "":
		source_mesh = bridge.get_tree().root.get_node_or_null(NodePath(src_path)) as MeshInstance3D
		if source_mesh == null:
			return _err("source_mesh no es un MeshInstance3D válido: %s" % src_path)

	var size_vec := _parse_vec3(bridge, args.get("size", null), Vector3(6.0, 4.0, 2.0))
	var pos_vec := _parse_vec3(bridge, args.get("position", null), Vector3.ZERO)
	var kind := String(args.get("kind", "box"))
	var res := _WorldOptimization.generate_occluder(parent, name_str, kind, size_vec, pos_vec, source_mesh)
	if not bool(res.get("ok", false)):
		return _err(String(res.get("error", "Error generando OccluderInstance3D")), res)
	return _ok(res)


static func _t_impostor_assign(bridge: Node, args: Dictionary) -> Dictionary:
	var target_path := String(args.get("nodo", "")).strip_edges()
	var target := bridge.get_tree().root.get_node_or_null(NodePath(target_path)) as Node3D
	if target == null:
		return _err("El nodo destino Node3D no existe: %s" % target_path)
	var col := _parse_color(bridge, args.get("color", null), Color(0.25, 0.55, 0.35, 1.0))
	var res := _WorldOptimization.assign_impostor(target, args, col)
	if not bool(res.get("ok", false)):
		return _err(String(res.get("error", "Error asignando impostor")), res)
	return _ok(res)


static func _t_pool_configure(bridge: Node, args: Dictionary) -> Dictionary:
	var parent_path := String(args.get("padre", "/root")).strip_edges()
	var parent := bridge.get_tree().root.get_node_or_null(NodePath(parent_path))
	if parent == null:
		return _err("El nodo padre no existe: %s" % parent_path)
	var name_str := String(args.get("nombre", "NodePool")).strip_edges()
	if name_str == "":
		name_str = "NodePool"

	var pool := parent.get_node_or_null(NodePath(name_str))
	if pool == null or not pool.has_method("configure"):
		pool = _NodePool.new()
		pool.name = name_str
		parent.add_child(pool)

	var res: Dictionary = pool.configure(args)
	if not bool(res.get("ok", false)):
		return _err(String(res.get("error", "Error configurando pool")), res)
	return _ok(res)
