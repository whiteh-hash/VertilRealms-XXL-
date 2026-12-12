class_name UnboundWorldStreaming
extends Node
## WorldStreaming (Fase 3 Opt-In) — Streaming de chunks 3D, biomas, semilla
## procedural determinista (FastNoiseLite) y presupuestos de densidad móvil.
## Cero supuestos de género y sin dependencias obligatorias.

signal chunk_loaded(coord: Vector2i, chunk_node: Node3D)
signal chunk_unloaded(coord: Vector2i)

var chunk_size: float = 32.0
var active_radius: int = 1
var max_chunks_per_step: int = 4
var target_node_path: NodePath = NodePath("")
var auto_step: bool = false
var create_ground_mesh: bool = true

var world_seed: int = 1337
var noise_frequency: float = 0.025
var height_amplitude: float = 4.0

var _noise: FastNoiseLite = FastNoiseLite.new()
var _biomes: Dictionary = {}
var _biome_order: Array[String] = []
var _density_rules: Dictionary = {}
var _loaded_chunks: Dictionary = {}  # Vector2i -> Node3D
var _last_center: Vector2i = Vector2i(999999, 999999)
var _pending_coords: Array[Vector2i] = []


func _ready() -> void:
	_sync_noise()


func _process(_delta: float) -> void:
	if not auto_step or target_node_path.is_empty():
		return
	var target := get_node_or_null(target_node_path) as Node3D
	if target != null:
		update_focus(target.global_position)


func _sync_noise() -> void:
	_noise.seed = world_seed
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_noise.frequency = noise_frequency


func set_seed(seed_value: Variant, frequency: float = 0.025, amplitude: float = 4.0) -> Dictionary:
	if seed_value is int or seed_value is float:
		world_seed = int(seed_value)
	else:
		world_seed = int(String(seed_value).hash())
	noise_frequency = clampf(frequency, 0.0005, 1.0)
	height_amplitude = clampf(amplitude, 0.0, 512.0)
	_sync_noise()
	_rebuild_loaded_chunks()
	return {
		"seed": world_seed,
		"frequency": noise_frequency,
		"height_amplitude": height_amplitude,
	}


func sample_height(world_x: float, world_z: float) -> float:
	return _noise.get_noise_2d(world_x, world_z) * height_amplitude


func configure_streaming(cfg: Dictionary) -> Dictionary:
	chunk_size = clampf(float(cfg.get("chunk_size", chunk_size)), 4.0, 256.0)
	active_radius = clampi(int(cfg.get("active_radius", active_radius)), 0, 10)
	max_chunks_per_step = clampi(int(cfg.get("max_chunks_per_step", max_chunks_per_step)), 1, 32)
	create_ground_mesh = bool(cfg.get("create_ground_mesh", create_ground_mesh))
	auto_step = bool(cfg.get("auto_step", auto_step))
	if cfg.has("target"):
		target_node_path = NodePath(String(cfg.get("target", "")))

	var initial_pos := Vector3.ZERO
	if cfg.get("focus_position") is Vector3:
		initial_pos = cfg["focus_position"] as Vector3
	elif not target_node_path.is_empty():
		var target := get_node_or_null(target_node_path) as Node3D
		if target != null:
			initial_pos = target.global_position

	if bool(cfg.get("step_now", true)):
		update_focus(initial_pos, true)

	return {
		"chunk_size": chunk_size,
		"active_radius": active_radius,
		"max_chunks_per_step": max_chunks_per_step,
		"loaded_count": _loaded_chunks.size(),
		"loaded_coords": get_loaded_coord_strings(),
	}


func define_biome(biome_id: String, cfg: Dictionary) -> Dictionary:
	var bid := biome_id.strip_edges()
	if bid == "":
		return { "ok": false, "error": "id de bioma vacío" }
	var ground_col := Color(0.20, 0.38, 0.18, 1.0)
	if cfg.get("ground_color") is Color:
		ground_col = cfg["ground_color"] as Color
	var entry := {
		"id": bid,
		"min_height": float(cfg.get("min_height", -100.0)),
		"max_height": float(cfg.get("max_height", 100.0)),
		"ground_color": ground_col,
		"roughness": clampf(float(cfg.get("roughness", 0.88)), 0.0, 1.0),
		"metallic": clampf(float(cfg.get("metallic", 0.0)), 0.0, 1.0),
		"density_multiplier": clampf(float(cfg.get("density_multiplier", 1.0)), 0.0, 4.0),
		"tags": cfg.get("tags", []) if cfg.get("tags", []) is Array else [],
	}
	_biomes[bid] = entry
	if not _biome_order.has(bid):
		_biome_order.append(bid)
	_rebuild_loaded_chunks()
	return {
		"ok": true,
		"biome_id": bid,
		"total_biomes": _biomes.size(),
		"min_height": entry["min_height"],
		"max_height": entry["max_height"],
	}


func sample_biome_for_height(h: float) -> Dictionary:
	for bid in _biome_order:
		var b: Dictionary = _biomes[bid]
		if h >= float(b["min_height"]) and h <= float(b["max_height"]):
			return b
	if not _biome_order.is_empty():
		return _biomes[_biome_order[0]] as Dictionary
	return {}


func define_entity_density(category: String, cfg: Dictionary) -> Dictionary:
	var cat := category.strip_edges()
	if cat == "":
		return { "ok": false, "error": "categoría de densidad vacía" }
	var per_chunk := clampi(int(cfg.get("per_chunk_max", 24)), 0, 512)
	var total_cap := clampi(int(cfg.get("total_cap", 256)), 0, 4096)
	var min_spacing := maxf(0.25, float(cfg.get("min_spacing", 2.0)))
	var lod_end := maxf(8.0, float(cfg.get("lod_end", 60.0)))
	var rule := {
		"category": cat,
		"per_chunk_max": per_chunk,
		"total_cap": total_cap,
		"min_spacing": min_spacing,
		"lod_end": lod_end,
	}
	_density_rules[cat] = rule
	return {
		"ok": true,
		"rule": rule,
		"categories": _density_rules.keys(),
	}


func get_density_rule(category: String) -> Dictionary:
	return (_density_rules.get(category, {}) as Dictionary)


func world_to_chunk(world_pos: Vector3) -> Vector2i:
	return Vector2i(int(floor(world_pos.x / chunk_size)), int(floor(world_pos.z / chunk_size)))


func update_focus(world_pos: Vector3, flush_all: bool = false) -> Dictionary:
	var center := world_to_chunk(world_pos)
	var desired: Dictionary = {}
	for dx in range(-active_radius, active_radius + 1):
		for dz in range(-active_radius, active_radius + 1):
			var c := Vector2i(center.x + dx, center.y + dz)
			desired[c] = true

	var unloaded_now: Array = []
	var current_keys: Array = _loaded_chunks.keys()
	for raw_k in current_keys:
		var kc := raw_k as Vector2i
		if not desired.has(kc):
			var cnode := _loaded_chunks[kc] as Node3D
			_loaded_chunks.erase(kc)
			if cnode != null and is_instance_valid(cnode):
				if cnode.get_parent() == self:
					remove_child(cnode)
				cnode.free()
			chunk_unloaded.emit(kc)
			unloaded_now.append("%d,%d" % [kc.x, kc.y])

	if center != _last_center or _pending_coords.is_empty():
		_pending_coords.clear()
		for raw_d in desired.keys():
			var dc := raw_d as Vector2i
			if not _loaded_chunks.has(dc):
				_pending_coords.append(dc)
		_last_center = center

	var budget := _pending_coords.size() if flush_all else mini(max_chunks_per_step, _pending_coords.size())
	var loaded_now: Array = []
	for _i in range(budget):
		if _pending_coords.is_empty():
			break
		var coord: Vector2i = _pending_coords.pop_front()
		if _loaded_chunks.has(coord):
			continue
		var created := _create_chunk_node(coord)
		_loaded_chunks[coord] = created
		chunk_loaded.emit(coord, created)
		loaded_now.append("%d,%d" % [coord.x, coord.y])

	return {
		"center_chunk": "%d,%d" % [center.x, center.y],
		"loaded_now": loaded_now,
		"unloaded_now": unloaded_now,
		"total_loaded": _loaded_chunks.size(),
	}


func _rebuild_loaded_chunks() -> void:
	if _loaded_chunks.is_empty():
		return
	var coords: Array = _loaded_chunks.keys()
	for raw_k in coords:
		var coord := raw_k as Vector2i
		var old_node := _loaded_chunks[coord] as Node3D
		if old_node != null and is_instance_valid(old_node):
			if old_node.get_parent() == self:
				remove_child(old_node)
			old_node.free()
		_loaded_chunks[coord] = _create_chunk_node(coord)


func _build_terrain_chunk_mesh(center_x: float, center_z: float, subdivs: int = 8) -> Dictionary:
	var half := chunk_size * 0.5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var grid_verts: Array = []
	var grid_cols: Array = []
	var dominant_roughness := 0.88
	var dominant_metallic := 0.0

	for iz in range(subdivs + 1):
		var row_v: Array = []
		var row_c: Array = []
		var tz := float(iz) / float(subdivs)
		var lz := -half + tz * chunk_size
		var wz := center_z + lz
		for ix in range(subdivs + 1):
			var tx := float(ix) / float(subdivs)
			var lx := -half + tx * chunk_size
			var wx := center_x + lx
			var vy := sample_height(wx, wz)
			var b := sample_biome_for_height(vy)
			var base_col := Color(0.20, 0.36, 0.22, 1.0)
			if not b.is_empty():
				base_col = b["ground_color"] as Color
				dominant_roughness = float(b.get("roughness", dominant_roughness))
				dominant_metallic = float(b.get("metallic", dominant_metallic))
			# Variación orgánica suave por altura para lectura visual de relieve
			var shade := clampf(0.86 + (vy / maxf(height_amplitude, 1.0)) * 0.16, 0.72, 1.12)
			var vcol := Color(
				clampf(base_col.r * shade, 0.0, 1.0),
				clampf(base_col.g * shade, 0.0, 1.0),
				clampf(base_col.b * shade, 0.0, 1.0),
				1.0
			)
			row_v.append(Vector3(lx, vy, lz))
			row_c.append(vcol)
		grid_verts.append(row_v)
		grid_cols.append(row_c)

	for iz in range(subdivs):
		for ix in range(subdivs):
			var v00: Vector3 = grid_verts[iz][ix]
			var v10: Vector3 = grid_verts[iz][ix + 1]
			var v01: Vector3 = grid_verts[iz + 1][ix]
			var v11: Vector3 = grid_verts[iz + 1][ix + 1]

			var c00: Color = grid_cols[iz][ix]
			var c10: Color = grid_cols[iz][ix + 1]
			var c01: Color = grid_cols[iz + 1][ix]
			var c11: Color = grid_cols[iz + 1][ix + 1]

			st.set_color(c00)
			st.set_uv(Vector2(float(ix) / subdivs, float(iz) / subdivs))
			st.add_vertex(v00)
			st.set_color(c10)
			st.set_uv(Vector2(float(ix + 1) / subdivs, float(iz) / subdivs))
			st.add_vertex(v10)
			st.set_color(c11)
			st.set_uv(Vector2(float(ix + 1) / subdivs, float(iz + 1) / subdivs))
			st.add_vertex(v11)

			st.set_color(c00)
			st.set_uv(Vector2(float(ix) / subdivs, float(iz) / subdivs))
			st.add_vertex(v00)
			st.set_color(c11)
			st.set_uv(Vector2(float(ix + 1) / subdivs, float(iz + 1) / subdivs))
			st.add_vertex(v11)
			st.set_color(c01)
			st.set_uv(Vector2(float(ix) / subdivs, float(iz + 1) / subdivs))
			st.add_vertex(v01)

	st.generate_normals()
	return {
		"mesh": st.commit(),
		"roughness": dominant_roughness,
		"metallic": dominant_metallic,
	}


func _create_chunk_node(coord: Vector2i) -> Node3D:
	var chunk := Node3D.new()
	chunk.name = "Chunk_%d_%d" % [coord.x, coord.y]
	var center_x := (float(coord.x) + 0.5) * chunk_size
	var center_z := (float(coord.y) + 0.5) * chunk_size
	var h := sample_height(center_x, center_z)
	chunk.position = Vector3(center_x, 0.0, center_z)
	chunk.set_meta("chunk_coord", coord)
	chunk.set_meta("chunk_seed", hash("%d:%d:%d" % [world_seed, coord.x, coord.y]))

	var biome := sample_biome_for_height(h)
	if not biome.is_empty():
		chunk.set_meta("biome_id", String(biome["id"]))

	if create_ground_mesh:
		var mi := MeshInstance3D.new()
		mi.name = "Ground"
		var built := _build_terrain_chunk_mesh(center_x, center_z, 8)
		mi.mesh = built["mesh"] as ArrayMesh
		var mat := StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo = true
		mat.roughness = float(built.get("roughness", 0.88))
		mat.metallic = float(built.get("metallic", 0.0))
		mi.material_override = mat
		chunk.add_child(mi)

	add_child(chunk)
	return chunk


func get_loaded_coord_strings() -> Array[String]:
	var out: Array[String] = []
	for raw_k in _loaded_chunks.keys():
		var c := raw_k as Vector2i
		out.append("%d,%d" % [c.x, c.y])
	out.sort()
	return out


func get_chunk_node(coord: Vector2i) -> Node3D:
	return _loaded_chunks.get(coord, null) as Node3D


func clear_chunks() -> void:
	for raw_k in _loaded_chunks.keys():
		var cnode := _loaded_chunks[raw_k] as Node3D
		if cnode != null and is_instance_valid(cnode):
			if cnode.get_parent() == self:
				remove_child(cnode)
			cnode.free()
	_loaded_chunks.clear()
	_pending_coords.clear()
