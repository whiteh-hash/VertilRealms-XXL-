class_name UnboundWorldOptimization
extends RefCounted
## WorldOptimization (Fase 3 Opt-In) — Helpers para MultiMeshInstance3D,
## OccluderInstance3D e impostores billboard por rango de visibilidad.


static func _build_tree_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var trunk_col := Color(0.36, 0.24, 0.14, 1.0)
	var leaf_dark := Color(0.12, 0.34, 0.14, 1.0)
	var leaf_light := Color(0.20, 0.48, 0.20, 1.0)
	var segs := 6
	var r_bot := 0.18
	var r_top := 0.13
	var trunk_h := 1.15
	for i in range(segs):
		var a0 := float(i) / segs * TAU
		var a1 := float(i + 1) / segs * TAU
		var b0 := Vector3(cos(a0) * r_bot, 0.0, sin(a0) * r_bot)
		var b1 := Vector3(cos(a1) * r_bot, 0.0, sin(a1) * r_bot)
		var t0 := Vector3(cos(a0) * r_top, trunk_h, sin(a0) * r_top)
		var t1 := Vector3(cos(a1) * r_top, trunk_h, sin(a1) * r_top)
		st.set_color(trunk_col); st.add_vertex(b0)
		st.set_color(trunk_col); st.add_vertex(b1)
		st.set_color(trunk_col); st.add_vertex(t1)
		st.set_color(trunk_col); st.add_vertex(b0)
		st.set_color(trunk_col); st.add_vertex(t1)
		st.set_color(trunk_col); st.add_vertex(t0)

	# Dos niveles de copa cónica orgánica
	var tiers := [
		{ "base_y": 0.95, "tip_y": 2.65, "radius": 0.95, "col": leaf_dark },
		{ "base_y": 1.85, "tip_y": 3.55, "radius": 0.72, "col": leaf_light },
	]
	for tier in tiers:
		var by := float(tier["base_y"])
		var ty := float(tier["tip_y"])
		var rad := float(tier["radius"])
		var col: Color = tier["col"] as Color
		var tip := Vector3(0.0, ty, 0.0)
		var center := Vector3(0.0, by, 0.0)
		for i in range(segs):
			var a0 := float(i) / segs * TAU
			var a1 := float(i + 1) / segs * TAU
			var p0 := Vector3(cos(a0) * rad, by, sin(a0) * rad)
			var p1 := Vector3(cos(a1) * rad, by, sin(a1) * rad)
			st.set_color(col); st.add_vertex(p0)
			st.set_color(col); st.add_vertex(p1)
			st.set_color(col.lightened(0.12)); st.add_vertex(tip)
			st.set_color(col.darkened(0.18)); st.add_vertex(center)
			st.set_color(col.darkened(0.18)); st.add_vertex(p1)
			st.set_color(col.darkened(0.18)); st.add_vertex(p0)

	st.generate_normals()
	return st.commit()


static func _build_grass_tuft_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var base_c := Color(0.16, 0.36, 0.14, 1.0)
	var tip_c := Color(0.32, 0.56, 0.22, 1.0)
	for angle_deg in [0.0, 60.0, 120.0]:
		var rad := deg_to_rad(angle_deg)
		var dx := cos(rad) * 0.24
		var dz := sin(rad) * 0.24
		var p0 := Vector3(-dx, 0.0, -dz)
		var p1 := Vector3(dx, 0.0, dz)
		var tip := Vector3(dx * 0.18, 0.52, dz * 0.18)
		st.set_color(base_c); st.add_vertex(p0)
		st.set_color(base_c); st.add_vertex(p1)
		st.set_color(tip_c); st.add_vertex(tip)
	st.generate_normals()
	return st.commit()


static func populate_multimesh(
	parent: Node,
	name_str: String,
	cfg: Dictionary,
	area_size: Vector2,
	mesh_res: Mesh = null,
	streamer: Node = null,
	albedo_override: Variant = null
) -> Dictionary:
	if parent == null:
		return { "ok": false, "error": "Nodo padre nulo" }

	var count := clampi(int(cfg.get("count", 24)), 1, 5000)
	var seed_val := int(cfg.get("seed", 42))
	var min_scale := clampf(float(cfg.get("min_scale", 0.8)), 0.05, 20.0)
	var max_scale := clampf(float(cfg.get("max_scale", 1.2)), min_scale, 25.0)
	var ground_y := float(cfg.get("ground_y", 0.0))
	var shape_kind := String(cfg.get("shape", "box")).strip_edges().to_lower()
	var natural_vertex_colored := false

	var mesh := mesh_res
	if mesh == null:
		match shape_kind:
			"tree", "pine", "arbol", "árbol":
				mesh = _build_tree_mesh()
				natural_vertex_colored = true
			"grass", "tuft", "pasto", "cesped", "césped":
				mesh = _build_grass_tuft_mesh()
				natural_vertex_colored = true
			"rock", "bush", "stone", "roca", "arbusto":
				var sph_r := SphereMesh.new()
				sph_r.radius = 0.55
				sph_r.height = 0.85
				sph_r.radial_segments = 8
				sph_r.rings = 5
				mesh = sph_r
			"cylinder":
				var cyl := CylinderMesh.new()
				cyl.top_radius = 0.25
				cyl.bottom_radius = 0.35
				cyl.height = 1.8
				mesh = cyl
			"sphere":
				var sph := SphereMesh.new()
				sph.radius = 0.5
				sph.height = 1.0
				mesh = sph
			_:
				var box := BoxMesh.new()
				box.size = Vector3(0.8, 1.4, 0.8)
				mesh = box

	var existing := parent.get_node_or_null(NodePath(name_str)) as MultiMeshInstance3D
	var mmi := existing if existing != null else MultiMeshInstance3D.new()
	if existing == null:
		mmi.name = name_str
		parent.add_child(mmi)

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = bool(cfg.get("use_colors", false)) and not natural_vertex_colored
	mm.mesh = mesh
	mm.instance_count = count

	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var half_x := maxf(1.0, area_size.x) * 0.5
	var half_z := maxf(1.0, area_size.y) * 0.5

	for i in range(count):
		var px := rng.randf_range(-half_x, half_x)
		var pz := rng.randf_range(-half_z, half_z)
		var surface_y := ground_y
		if streamer != null and streamer.has_method("sample_height"):
			surface_y += float(streamer.call("sample_height", px, pz))
		var yaw := rng.randf_range(0.0, TAU)
		var sc := rng.randf_range(min_scale, max_scale)
		var xform := Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(sc, sc, sc)), Vector3(px, surface_y, pz))
		mm.set_instance_transform(i, xform)
		if mm.use_colors:
			var tint := rng.randf_range(0.75, 1.0)
			mm.set_instance_color(i, Color(tint * 0.4, tint * 0.75, tint * 0.45, 1.0))

	mmi.multimesh = mm
	if mmi.material_override == null and (natural_vertex_colored or mm.use_colors or albedo_override is Color):
		var mat := StandardMaterial3D.new()
		mat.roughness = 0.85
		if natural_vertex_colored or mm.use_colors:
			mat.vertex_color_use_as_albedo = true
		if albedo_override is Color:
			mat.albedo_color = albedo_override as Color
		if shape_kind in ["grass", "tuft", "pasto", "cesped", "césped"]:
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mmi.material_override = mat

	if cfg.has("lod_end"):
		mmi.visibility_range_end = maxf(5.0, float(cfg["lod_end"]))
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF

	return {
		"ok": mmi.is_inside_tree() and mmi.multimesh.instance_count == count,
		"ruta": str(mmi.get_path()),
		"instance_count": mmi.multimesh.instance_count,
		"mesh_class": mesh.get_class(),
		"seed": seed_val,
	}


static func generate_occluder(parent: Node, name_str: String, kind: String, size_vec: Vector3, pos_vec: Vector3, source_mesh: MeshInstance3D = null) -> Dictionary:
	if parent == null:
		return { "ok": false, "error": "Nodo padre nulo" }

	var existing := parent.get_node_or_null(NodePath(name_str)) as OccluderInstance3D
	var occ := existing if existing != null else OccluderInstance3D.new()
	if existing == null:
		occ.name = name_str
		parent.add_child(occ)

	var occ_res: Occluder3D = null
	var k := kind.strip_edges().to_lower()
	if k == "from_mesh" and source_mesh != null and source_mesh.mesh != null:
		var arrays := source_mesh.mesh.surface_get_arrays(0)
		if arrays.size() > Mesh.ARRAY_VERTEX and arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array:
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var idx: PackedInt32Array = PackedInt32Array()
			if arrays.size() > Mesh.ARRAY_INDEX and arrays[Mesh.ARRAY_INDEX] is PackedInt32Array:
				idx = arrays[Mesh.ARRAY_INDEX] as PackedInt32Array
			var arr_occ := ArrayOccluder3D.new()
			arr_occ.set_arrays(verts, idx)
			occ_res = arr_occ
	elif k == "quad":
		var q := QuadOccluder3D.new()
		q.size = Vector2(maxf(0.5, size_vec.x), maxf(0.5, size_vec.y))
		occ_res = q

	if occ_res == null:
		var box := BoxOccluder3D.new()
		box.size = Vector3(maxf(0.5, size_vec.x), maxf(0.5, size_vec.y), maxf(0.5, size_vec.z))
		occ_res = box

	occ.occluder = occ_res
	occ.position = source_mesh.position if source_mesh != null else pos_vec
	occ.bake_mask = 0xFFFFFFFF

	return {
		"ok": occ.is_inside_tree() and occ.occluder != null,
		"ruta": str(occ.get_path()),
		"occluder_class": occ.occluder.get_class(),
	}


static func assign_impostor(target: Node3D, cfg: Dictionary, impostor_color: Color) -> Dictionary:
	if target == null:
		return { "ok": false, "error": "Nodo destino nulo o no es Node3D" }

	var switch_dist := clampf(float(cfg.get("switch_distance", 28.0)), 2.0, 400.0)
	var max_dist := maxf(switch_dist + 5.0, float(cfg.get("max_distance", 160.0)))
	var fade := clampf(float(cfg.get("fade_margin", 2.0)), 0.0, 20.0)
	var imp_size := Vector2(
		maxf(0.5, float(cfg.get("width", 2.0))),
		maxf(0.5, float(cfg.get("height", 3.0)))
	)

	var detail_nodes := 0
	if target is GeometryInstance3D:
		var gi := target as GeometryInstance3D
		gi.visibility_range_begin = 0.0
		gi.visibility_range_end = switch_dist
		gi.visibility_range_end_margin = fade
		gi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		detail_nodes += 1
	else:
		for child in target.get_children():
			if child is GeometryInstance3D and String(child.name) != "ImpostorProxy":
				var cgi := child as GeometryInstance3D
				cgi.visibility_range_begin = 0.0
				cgi.visibility_range_end = switch_dist
				cgi.visibility_range_end_margin = fade
				cgi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
				detail_nodes += 1

	var proxy_name := String(cfg.get("proxy_name", "ImpostorProxy"))
	var proxy := target.get_node_or_null(NodePath(proxy_name)) as MeshInstance3D
	if proxy == null:
		proxy = MeshInstance3D.new()
		proxy.name = proxy_name
		target.add_child(proxy)

	var quad := QuadMesh.new()
	quad.size = imp_size
	proxy.mesh = quad
	proxy.position = Vector3(0.0, imp_size.y * 0.5, 0.0)

	var mat := StandardMaterial3D.new()
	mat.albedo_color = impostor_color
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	proxy.material_override = mat

	proxy.visibility_range_begin = switch_dist
	proxy.visibility_range_begin_margin = fade
	proxy.visibility_range_end = max_dist
	proxy.visibility_range_end_margin = fade
	proxy.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF

	return {
		"ok": proxy.is_inside_tree() and proxy.visibility_range_begin == switch_dist,
		"target": str(target.get_path()),
		"proxy_path": str(proxy.get_path()),
		"switch_distance": switch_dist,
		"max_distance": max_dist,
		"detail_nodes_updated": detail_nodes,
	}
