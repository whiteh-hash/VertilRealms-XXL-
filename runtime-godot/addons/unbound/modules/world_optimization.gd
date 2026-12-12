class_name UnboundWorldOptimization
extends RefCounted
## WorldOptimization (Fase 3 Opt-In) — Generación procedural de vegetación 3D,
## rocas, pasto con shader de viento, MultiMeshInstance3D, OccluderInstance3D
## e impostores billboard por rango de visibilidad.


static func _add_cylinder_segment(
	st: SurfaceTool,
	p0: Vector3,
	p1: Vector3,
	r0: float,
	r1: float,
	segs: int,
	col0: Color,
	col1: Color,
	uv_u: float = 0.0
) -> void:
	var axis := (p1 - p0)
	var len_seg := axis.length()
	if len_seg < 0.0001:
		return
	var up := axis / len_seg
	var ref := Vector3.RIGHT if absf(up.dot(Vector3.RIGHT)) < 0.9 else Vector3.FORWARD
	var tangent := up.cross(ref).normalized()
	var bitangent := up.cross(tangent).normalized()

	for i in range(segs):
		var a0 := float(i) / float(segs) * TAU
		var a1 := float(i + 1) / float(segs) * TAU
		var dir0 := tangent * cos(a0) + bitangent * sin(a0)
		var dir1 := tangent * cos(a1) + bitangent * sin(a1)

		var b0 := p0 + dir0 * r0
		var b1 := p0 + dir1 * r0
		var t0 := p1 + dir0 * r1
		var t1 := p1 + dir1 * r1

		st.set_color(col0); st.set_uv(Vector2(uv_u, 0.0)); st.add_vertex(b0)
		st.set_color(col0); st.set_uv(Vector2(uv_u, 0.0)); st.add_vertex(b1)
		st.set_color(col1); st.set_uv(Vector2(uv_u, 1.0)); st.add_vertex(t1)

		st.set_color(col0); st.set_uv(Vector2(uv_u, 0.0)); st.add_vertex(b0)
		st.set_color(col1); st.set_uv(Vector2(uv_u, 1.0)); st.add_vertex(t1)
		st.set_color(col1); st.set_uv(Vector2(uv_u, 1.0)); st.add_vertex(t0)


static func _icosphere_dirs() -> Array:
	var phi := (1.0 + sqrt(5.0)) * 0.5
	var raw := [
		Vector3(-1.0, phi, 0.0), Vector3(1.0, phi, 0.0), Vector3(-1.0, -phi, 0.0), Vector3(1.0, -phi, 0.0),
		Vector3(0.0, -1.0, phi), Vector3(0.0, 1.0, phi), Vector3(0.0, -1.0, -phi), Vector3(0.0, 1.0, -phi),
		Vector3(phi, 0.0, -1.0), Vector3(phi, 0.0, 1.0), Vector3(-phi, 0.0, -1.0), Vector3(-phi, 0.0, 1.0),
	]
	var out: Array = []
	for v in raw:
		out.append((v as Vector3).normalized())
	return out


static func _icosphere_faces() -> Array:
	return [
		[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11],
		[1, 5, 9], [5, 11, 4], [11, 10, 2], [10, 7, 6], [7, 1, 8],
		[3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9],
		[4, 9, 5], [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1],
	]


static func _add_sculpted_cluster(
	st: SurfaceTool,
	center: Vector3,
	radii: Vector3,
	col_bottom: Color,
	col_mid: Color,
	col_top: Color,
	seed_phase: float,
	uv_u: float = 1.0,
	flatten_bottom: bool = false
) -> void:
	var dirs := _icosphere_dirs()
	var faces := _icosphere_faces()
	var verts: Array[Vector3] = []
	var cols: Array[Color] = []

	for idx in range(dirs.size()):
		var d: Vector3 = dirs[idx] as Vector3
		var jitter := 1.0 + 0.14 * sin(d.x * 5.3 + seed_phase) * cos(d.z * 4.7 - seed_phase * 0.7)
		var local := Vector3(d.x * radii.x, d.y * radii.y, d.z * radii.z) * jitter
		if flatten_bottom and local.y < -radii.y * 0.35:
			local.y = lerpf(local.y, -radii.y * 0.35, 0.65)
		verts.append(center + local)
		var h_t := clampf((d.y + 1.0) * 0.5, 0.0, 1.0)
		var c := col_bottom.lerp(col_mid, clampf(h_t * 1.6, 0.0, 1.0))
		if h_t > 0.52:
			c = c.lerp(col_top, clampf((h_t - 0.52) / 0.48, 0.0, 1.0))
		cols.append(c)

	for tri in faces:
		var i0: int = int(tri[0])
		var i1: int = int(tri[1])
		var i2: int = int(tri[2])
		st.set_color(cols[i0]); st.set_uv(Vector2(uv_u, clampf((dirs[i0] as Vector3).y * 0.5 + 0.5, 0.0, 1.0))); st.add_vertex(verts[i0])
		st.set_color(cols[i2]); st.set_uv(Vector2(uv_u, clampf((dirs[i2] as Vector3).y * 0.5 + 0.5, 0.0, 1.0))); st.add_vertex(verts[i2])
		st.set_color(cols[i1]); st.set_uv(Vector2(uv_u, clampf((dirs[i1] as Vector3).y * 0.5 + 0.5, 0.0, 1.0))); st.add_vertex(verts[i1])


static func _build_tree_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var bark_root := Color(0.20, 0.13, 0.08, 1.0)
	var bark_mid := Color(0.32, 0.21, 0.13, 1.0)
	var bark_top := Color(0.38, 0.26, 0.16, 1.0)

	# Tronco orgánico con cuello de raíz ensanchado y ligera curvatura natural
	_add_cylinder_segment(st, Vector3(0.0, -0.10, 0.0), Vector3(0.02, 0.45, -0.01), 0.30, 0.20, 8, bark_root, bark_mid, 0.0)
	_add_cylinder_segment(st, Vector3(0.02, 0.45, -0.01), Vector3(0.06, 1.25, -0.03), 0.20, 0.15, 8, bark_mid, bark_mid, 0.0)
	_add_cylinder_segment(st, Vector3(0.06, 1.25, -0.03), Vector3(0.03, 1.95, 0.02), 0.15, 0.11, 7, bark_mid, bark_top, 0.0)

	# Tres ramas primarias asimétricas
	var fork := Vector3(0.04, 1.65, 0.0)
	_add_cylinder_segment(st, fork, Vector3(-0.62, 2.40, 0.26), 0.095, 0.045, 6, bark_mid, bark_top, 0.0)
	_add_cylinder_segment(st, fork, Vector3(0.58, 2.48, -0.32), 0.095, 0.045, 6, bark_mid, bark_top, 0.0)
	_add_cylinder_segment(st, fork, Vector3(0.06, 2.60, 0.56), 0.090, 0.045, 6, bark_mid, bark_top, 0.0)

	# Copa frondosa multi-lóbulo con gradiente de sombra interior a corona soleada
	var leaf_shadow := Color(0.09, 0.21, 0.09, 1.0)
	var leaf_mid := Color(0.17, 0.39, 0.16, 1.0)
	var leaf_sun := Color(0.30, 0.55, 0.22, 1.0)

	_add_sculpted_cluster(st, Vector3(-0.66, 2.52, 0.28), Vector3(0.84, 0.68, 0.80), leaf_shadow, leaf_mid, leaf_sun, 1.1, 1.0)
	_add_sculpted_cluster(st, Vector3(0.64, 2.60, -0.34), Vector3(0.86, 0.70, 0.82), leaf_shadow, leaf_mid, leaf_sun, 2.4, 1.0)
	_add_sculpted_cluster(st, Vector3(0.08, 2.68, 0.60), Vector3(0.80, 0.66, 0.78), leaf_shadow, leaf_mid, leaf_sun, 3.7, 1.0)
	_add_sculpted_cluster(st, Vector3(-0.18, 2.86, -0.44), Vector3(0.76, 0.64, 0.74), leaf_shadow, leaf_mid, leaf_sun, 4.9, 1.0)
	_add_sculpted_cluster(st, Vector3(0.12, 3.30, 0.06), Vector3(0.92, 0.78, 0.88), leaf_shadow, leaf_mid.lightened(0.06), leaf_sun.lightened(0.08), 6.2, 1.0)

	st.generate_normals()
	return st.commit()


static func _build_pine_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var bark_bot := Color(0.18, 0.11, 0.07, 1.0)
	var bark_top := Color(0.30, 0.19, 0.12, 1.0)
	_add_cylinder_segment(st, Vector3(0.0, -0.10, 0.0), Vector3(0.0, 1.25, 0.0), 0.22, 0.14, 7, bark_bot, bark_top, 0.0)
	_add_cylinder_segment(st, Vector3(0.0, 1.25, 0.0), Vector3(0.0, 3.15, 0.0), 0.14, 0.04, 7, bark_top, bark_top, 0.0)

	var bough_dark := Color(0.06, 0.17, 0.10, 1.0)
	var bough_mid := Color(0.11, 0.29, 0.16, 1.0)
	var bough_tip := Color(0.19, 0.42, 0.21, 1.0)

	var tiers := [
		{ "by": 0.90, "ty": 2.05, "r": 1.18, "segs": 10, "phase": 0.0 },
		{ "by": 1.55, "ty": 2.72, "r": 0.96, "segs": 10, "phase": 0.45 },
		{ "by": 2.18, "ty": 3.30, "r": 0.74, "segs": 8, "phase": 0.9 },
		{ "by": 2.75, "ty": 3.85, "r": 0.50, "segs": 8, "phase": 1.3 },
		{ "by": 3.32, "ty": 4.25, "r": 0.28, "segs": 6, "phase": 1.8 },
	]
	for tier in tiers:
		var by := float(tier["by"])
		var ty := float(tier["ty"])
		var rad := float(tier["r"])
		var segs := int(tier["segs"])
		var ph := float(tier["phase"])
		var tip := Vector3(0.0, ty, 0.0)
		var center := Vector3(0.0, by + 0.12, 0.0)
		for i in range(segs):
			var a0 := float(i) / float(segs) * TAU + ph
			var a1 := float(i + 1) / float(segs) * TAU + ph
			var r0 := rad * (1.08 if i % 2 == 0 else 0.80)
			var r1 := rad * (1.08 if (i + 1) % 2 == 0 else 0.80)
			var drop0 := 0.12 if i % 2 == 0 else 0.0
			var drop1 := 0.12 if (i + 1) % 2 == 0 else 0.0
			var p0 := Vector3(cos(a0) * r0, by - drop0, sin(a0) * r0)
			var p1 := Vector3(cos(a1) * r1, by - drop1, sin(a1) * r1)

			st.set_color(bough_mid); st.set_uv(Vector2(1.0, 0.35)); st.add_vertex(p0)
			st.set_color(bough_mid); st.set_uv(Vector2(1.0, 0.35)); st.add_vertex(p1)
			st.set_color(bough_tip); st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(tip)

			st.set_color(bough_dark); st.set_uv(Vector2(1.0, 0.15)); st.add_vertex(center)
			st.set_color(bough_dark); st.set_uv(Vector2(1.0, 0.15)); st.add_vertex(p1)
			st.set_color(bough_dark); st.set_uv(Vector2(1.0, 0.15)); st.add_vertex(p0)

	st.generate_normals()
	return st.commit()


static func _build_bush_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var col_b := Color(0.10, 0.22, 0.09, 1.0)
	var col_m := Color(0.18, 0.38, 0.15, 1.0)
	var col_t := Color(0.28, 0.52, 0.20, 1.0)
	_add_sculpted_cluster(st, Vector3(0.0, 0.38, 0.0), Vector3(0.56, 0.44, 0.56), col_b, col_m, col_t, 0.8, 1.0, true)
	_add_sculpted_cluster(st, Vector3(-0.34, 0.30, 0.22), Vector3(0.42, 0.35, 0.40), col_b, col_m, col_t, 2.1, 1.0, true)
	_add_sculpted_cluster(st, Vector3(0.32, 0.32, -0.20), Vector3(0.44, 0.36, 0.42), col_b, col_m, col_t, 3.6, 1.0, true)
	_add_sculpted_cluster(st, Vector3(0.12, 0.54, 0.14), Vector3(0.36, 0.34, 0.36), col_b, col_m.lightened(0.06), col_t.lightened(0.06), 5.2, 1.0, false)
	st.generate_normals()
	return st.commit()


static func _build_rock_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var col_b := Color(0.24, 0.23, 0.22, 1.0)
	var col_m := Color(0.42, 0.40, 0.37, 1.0)
	var col_t := Color(0.52, 0.51, 0.46, 1.0)
	_add_sculpted_cluster(st, Vector3(0.0, 0.26, 0.0), Vector3(0.68, 0.46, 0.56), col_b, col_m, col_t, 4.2, 0.0, true)
	_add_sculpted_cluster(st, Vector3(0.36, 0.18, 0.22), Vector3(0.36, 0.26, 0.32), col_b, col_m, col_t, 7.9, 0.0, true)
	st.generate_normals()
	return st.commit()


static func _build_grass_tuft_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var root_c := Color(0.11, 0.24, 0.09, 1.0)
	var mid_c := Color(0.21, 0.43, 0.15, 1.0)
	var tip_c := Color(0.36, 0.59, 0.21, 1.0)

	# 7 hojas curvadas en dos tramos para dar volumen natural en cualquier ángulo
	var blades := [
		{ "ang": 0.0, "ox": 0.0, "oz": 0.0, "w": 0.065, "h": 0.58, "bend": 0.16 },
		{ "ang": 0.9, "ox": 0.08, "oz": 0.05, "w": 0.058, "h": 0.48, "bend": 0.14 },
		{ "ang": 1.9, "ox": -0.07, "oz": 0.08, "w": 0.060, "h": 0.54, "bend": 0.17 },
		{ "ang": 2.8, "ox": -0.09, "oz": -0.04, "w": 0.055, "h": 0.44, "bend": 0.13 },
		{ "ang": 3.7, "ox": 0.05, "oz": -0.09, "w": 0.062, "h": 0.56, "bend": 0.18 },
		{ "ang": 4.7, "ox": 0.11, "oz": -0.02, "w": 0.052, "h": 0.42, "bend": 0.12 },
		{ "ang": 5.5, "ox": -0.02, "oz": 0.11, "w": 0.058, "h": 0.50, "bend": 0.15 },
	]
	for b in blades:
		var ang := float(b["ang"])
		var side := Vector3(cos(ang), 0.0, sin(ang))
		var bend_dir := Vector3(-sin(ang), 0.0, cos(ang))
		var base_c := Vector3(float(b["ox"]), -0.02, float(b["oz"]))
		var w0 := float(b["w"])
		var w1 := w0 * 0.56
		var h := float(b["h"])
		var bend := float(b["bend"])

		var b_l := base_c - side * w0
		var b_r := base_c + side * w0
		var m_center := base_c + Vector3(0.0, h * 0.52, 0.0) + bend_dir * (bend * 0.36)
		var m_l := m_center - side * w1
		var m_r := m_center + side * w1
		var tip := base_c + Vector3(0.0, h, 0.0) + bend_dir * bend

		var n_base := (Vector3.UP * 0.85 + bend_dir * 0.4).normalized()
		var n_mid := (Vector3.UP * 0.78 + bend_dir * 0.55).normalized()
		var n_tip := (Vector3.UP * 0.70 + bend_dir * 0.68).normalized()

		st.set_normal(n_base); st.set_color(root_c); st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(b_l)
		st.set_normal(n_base); st.set_color(root_c); st.set_uv(Vector2(1.0, 0.0)); st.add_vertex(b_r)
		st.set_normal(n_mid); st.set_color(mid_c); st.set_uv(Vector2(1.0, 0.5)); st.add_vertex(m_r)

		st.set_normal(n_base); st.set_color(root_c); st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(b_l)
		st.set_normal(n_mid); st.set_color(mid_c); st.set_uv(Vector2(1.0, 0.5)); st.add_vertex(m_r)
		st.set_normal(n_mid); st.set_color(mid_c); st.set_uv(Vector2(0.0, 0.5)); st.add_vertex(m_l)

		st.set_normal(n_mid); st.set_color(mid_c); st.set_uv(Vector2(0.0, 0.5)); st.add_vertex(m_l)
		st.set_normal(n_mid); st.set_color(mid_c); st.set_uv(Vector2(1.0, 0.5)); st.add_vertex(m_r)
		st.set_normal(n_tip); st.set_color(tip_c); st.set_uv(Vector2(0.5, 1.0)); st.add_vertex(tip)

	return st.commit()


static func _create_grass_wind_shader_material(albedo_override: Variant = null) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """shader_type spatial;
render_mode cull_disabled;

uniform vec4 tint_override = vec4(1.0, 1.0, 1.0, 0.0);
uniform float wind_strength = 0.14;
uniform float wind_speed = 1.9;

varying vec4 v_custom;

void vertex() {
	v_custom = INSTANCE_CUSTOM;
	vec3 inst_world = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float phase = TIME * wind_speed + INSTANCE_CUSTOM.z * 6.28318 + inst_world.x * 0.34 + inst_world.z * 0.27;
	float gust = sin(TIME * 0.7 + inst_world.x * 0.11 - inst_world.z * 0.09);
	float sway = UV.y * UV.y;
	VERTEX.x += (sin(phase) + gust * 0.45) * wind_strength * sway;
	VERTEX.z += cos(phase * 0.81) * (wind_strength * 0.65) * sway;
	NORMAL = normalize(mix(NORMAL, vec3(0.0, 1.0, 0.0), 0.58));
}

void fragment() {
	vec3 fresh = COLOR.rgb;
	vec3 warm = fresh * vec3(1.22, 1.08, 0.72);
	vec3 col = mix(fresh, warm, v_custom.x * 0.48) * (0.86 + v_custom.y * 0.32);
	if (tint_override.a > 0.5) {
		col = mix(col, tint_override.rgb * (0.7 + UV.y * 0.5), 0.75);
	}
	ALBEDO = col;
	ROUGHNESS = mix(0.88, 0.66, UV.y);
	METALLIC = 0.0;
	SPECULAR = 0.24;
}
"""
	var sm := ShaderMaterial.new()
	sm.shader = sh
	if albedo_override is Color:
		var c: Color = albedo_override as Color
		sm.set_shader_parameter("tint_override", Color(c.r, c.g, c.b, 1.0))
	return sm


static func _create_foliage_wind_shader_material(albedo_override: Variant = null) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """shader_type spatial;
render_mode cull_back;

uniform vec4 tint_override = vec4(1.0, 1.0, 1.0, 0.0);
uniform float wind_strength = 0.055;
uniform float wind_speed = 1.45;

varying vec4 v_custom;
varying vec3 v_world_pos;

float hash31(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

void vertex() {
	v_custom = INSTANCE_CUSTOM;
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float leaf_mask = smoothstep(0.4, 0.6, UV.x);
	float phase = TIME * wind_speed + INSTANCE_CUSTOM.z * 6.28318 + v_world_pos.x * 0.45 + v_world_pos.z * 0.38;
	VERTEX.x += sin(phase) * wind_strength * leaf_mask;
	VERTEX.y += cos(phase * 1.17) * (wind_strength * 0.35) * leaf_mask;
	VERTEX.z += sin(phase * 0.79) * (wind_strength * 0.75) * leaf_mask;
}

void fragment() {
	float leaf_mask = smoothstep(0.4, 0.6, UV.x);
	float grain = hash31(floor(v_world_pos * 5.5));
	vec3 base_col = COLOR.rgb * (0.90 + grain * 0.18);
	// Variación sutil por árbol solo en el follaje, respetando corteza del tronco
	vec3 foliage_shift = mix(base_col, base_col * vec3(1.16, 1.05, 0.84), v_custom.x * 0.38);
	vec3 col = mix(base_col, foliage_shift * (0.88 + v_custom.y * 0.26), leaf_mask);
	if (tint_override.a > 0.5 && leaf_mask > 0.5) {
		col = mix(col, tint_override.rgb * (0.75 + UV.y * 0.35), 0.72);
	}
	ALBEDO = col;
	ROUGHNESS = mix(0.92, 0.78, leaf_mask);
	METALLIC = 0.0;
	SPECULAR = mix(0.18, 0.26, leaf_mask);
}
"""
	var sm := ShaderMaterial.new()
	sm.shader = sh
	if albedo_override is Color:
		var c: Color = albedo_override as Color
		sm.set_shader_parameter("tint_override", Color(c.r, c.g, c.b, 1.0))
	return sm


static func _create_rock_shader_material(albedo_override: Variant = null) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """shader_type spatial;
render_mode cull_back;

uniform vec4 tint_override = vec4(1.0, 1.0, 1.0, 0.0);

varying vec4 v_custom;
varying vec3 v_world_pos;
varying vec3 v_world_normal;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.5);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
	           mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	v_custom = INSTANCE_CUSTOM;
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float n = vnoise(v_world_pos.xz * 2.2 + v_world_pos.y * 1.4);
	vec3 stone = COLOR.rgb * (0.82 + n * 0.34) * (0.88 + v_custom.y * 0.24);
	float moss = smoothstep(0.56, 0.86, v_world_normal.y) * smoothstep(0.35, 0.72, n);
	vec3 col = mix(stone, vec3(0.20, 0.36, 0.16), moss * 0.55);
	if (tint_override.a > 0.5) {
		col = mix(col, tint_override.rgb, 0.7);
	}
	ALBEDO = col;
	ROUGHNESS = clamp(0.88 - moss * 0.08 + (n - 0.5) * 0.12, 0.70, 0.96);
	METALLIC = 0.0;
	SPECULAR = 0.30;
}
"""
	var sm := ShaderMaterial.new()
	sm.shader = sh
	if albedo_override is Color:
		var c: Color = albedo_override as Color
		sm.set_shader_parameter("tint_override", Color(c.r, c.g, c.b, 1.0))
	return sm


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
	var shader_kind := "none"

	var mesh := mesh_res
	if mesh == null:
		match shape_kind:
			"tree", "oak", "arbol", "árbol":
				mesh = _build_tree_mesh()
				natural_vertex_colored = true
				shader_kind = "foliage"
			"pine", "conifer", "pino":
				mesh = _build_pine_mesh()
				natural_vertex_colored = true
				shader_kind = "foliage"
			"bush", "shrub", "arbusto":
				mesh = _build_bush_mesh()
				natural_vertex_colored = true
				shader_kind = "foliage"
			"grass", "tuft", "pasto", "cesped", "césped":
				mesh = _build_grass_tuft_mesh()
				natural_vertex_colored = true
				shader_kind = "grass"
			"rock", "stone", "roca", "piedra":
				mesh = _build_rock_mesh()
				natural_vertex_colored = true
				shader_kind = "rock"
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
	mm.use_custom_data = (shader_kind != "none")
	mm.mesh = mesh
	mm.instance_count = count

	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var half_x := maxf(1.0, area_size.x) * 0.5
	var half_z := maxf(1.0, area_size.y) * 0.5
	var has_normal_sampler := streamer != null and streamer.has_method("sample_normal")

	for i in range(count):
		var px := rng.randf_range(-half_x, half_x)
		var pz := rng.randf_range(-half_z, half_z)
		var surface_y := ground_y
		if streamer != null and streamer.has_method("sample_height"):
			surface_y += float(streamer.call("sample_height", px, pz))

		var sc := rng.randf_range(min_scale, max_scale)
		var yaw := rng.randf_range(0.0, TAU)
		var basis_inst := Basis(Vector3.UP, yaw)

		if has_normal_sampler:
			var n: Vector3 = streamer.call("sample_normal", px, pz) as Vector3
			var align_weight := 0.0
			match shader_kind:
				"grass":
					align_weight = 0.45
					surface_y -= 0.03
				"rock":
					align_weight = 0.55
					surface_y -= 0.10 * sc
				"foliage":
					if shape_kind in ["bush", "shrub", "arbusto"]:
						align_weight = 0.32
						surface_y -= 0.04 * sc
					else:
						align_weight = 0.08
						surface_y -= 0.08 * sc
			if align_weight > 0.001:
				var target_up := Vector3.UP.lerp(n, align_weight).normalized()
				var q := Quaternion(Vector3.UP, target_up)
				basis_inst = (Basis(q) * basis_inst).orthonormalized()
		elif shader_kind == "foliage":
			surface_y -= 0.06 * sc

		var xform := Transform3D(basis_inst.scaled(Vector3(sc, sc, sc)), Vector3(px, surface_y, pz))
		mm.set_instance_transform(i, xform)
		if mm.use_custom_data:
			mm.set_instance_custom_data(i, Color(rng.randf(), rng.randf(), rng.randf(), sc))
		if mm.use_colors:
			var tint := rng.randf_range(0.75, 1.0)
			mm.set_instance_color(i, Color(tint * 0.4, tint * 0.75, tint * 0.45, 1.0))

	mmi.multimesh = mm
	if mmi.material_override == null:
		match shader_kind:
			"grass":
				mmi.material_override = _create_grass_wind_shader_material(albedo_override)
				mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			"foliage":
				mmi.material_override = _create_foliage_wind_shader_material(albedo_override)
				mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			"rock":
				mmi.material_override = _create_rock_shader_material(albedo_override)
				mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			_:
				if natural_vertex_colored or mm.use_colors or albedo_override is Color:
					var mat := StandardMaterial3D.new()
					mat.roughness = 0.85
					if natural_vertex_colored or mm.use_colors:
						mat.vertex_color_use_as_albedo = true
					if albedo_override is Color:
						mat.albedo_color = albedo_override as Color
					mmi.material_override = mat

	if cfg.has("lod_end"):
		mmi.visibility_range_end = maxf(5.0, float(cfg["lod_end"]))
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF

	return {
		"ok": mmi.is_inside_tree() and mmi.multimesh.instance_count == count,
		"ruta": str(mmi.get_path()),
		"instance_count": mmi.multimesh.instance_count,
		"mesh_class": mesh.get_class(),
		"material_class": mmi.material_override.get_class() if mmi.material_override != null else "Default",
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
