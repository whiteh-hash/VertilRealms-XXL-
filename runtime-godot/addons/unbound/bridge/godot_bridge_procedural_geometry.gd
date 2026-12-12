class_name GodotBridgeProceduralGeometry
extends RefCounted
## Núcleo procedural de geometría. No usa plantillas ni assets externos.
## Construye mallas editables como ArrayMesh a partir de datos geométricos.

const TOOL_NAMES := [
	"mesh_surface_build",
	"mesh_lathe_build",
	"mesh_heightfield_build",
	"mesh_validate",
]

static func handles(tool_name: String) -> bool:
	return TOOL_NAMES.has(tool_name)


static func dispatch(bridge: Node, tool_name: String, args: Dictionary) -> Dictionary:
	match tool_name:
		"mesh_surface_build":
			return _surface_build(bridge, args)
		"mesh_lathe_build":
			return _lathe_build(bridge, args)
		"mesh_heightfield_build":
			return _heightfield_build(bridge, args)
		"mesh_validate":
			return _validate(bridge, args)
	return {"handled": false}


static func _ok(data: Dictionary, mutated := true) -> Dictionary:
	return {"handled": true, "ok": true, "error": null, "evidencia": data,
		"mutated": mutated, "settings_mutated": false}


static func _err(message: String, evidence: Variant = null) -> Dictionary:
	return {"handled": true, "ok": false, "error": message, "evidencia": evidence,
		"mutated": false, "settings_mutated": false}


static func _vec3(value: Variant) -> Vector3:
	if value is Vector3:
		return value
	if value is Dictionary:
		return Vector3(float(value.get("x", 0.0)), float(value.get("y", 0.0)), float(value.get("z", 0.0)))
	if value is Array and value.size() >= 3:
		return Vector3(float(value[0]), float(value[1]), float(value[2]))
	return Vector3(INF, INF, INF)


static func _uv(value: Variant) -> Vector2:
	if value is Vector2:
		return value
	if value is Array and value.size() >= 2:
		return Vector2(float(value[0]), float(value[1]))
	if value is Dictionary:
		return Vector2(float(value.get("x", 0.0)), float(value.get("y", 0.0)))
	return Vector2.ZERO


static func _finite_vec3(v: Vector3) -> bool:
	return is_finite(v.x) and is_finite(v.y) and is_finite(v.z)


static func _build_mesh(vertices: PackedVector3Array, indices: PackedInt32Array,
		uvs: PackedVector2Array = PackedVector2Array()) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for index in indices:
		if not uvs.is_empty():
			st.set_uv(uvs[index])
		st.add_vertex(vertices[index])
	st.index()
	st.generate_normals()
	return st.commit()


static func _attach_mesh(bridge: Node, mesh: ArrayMesh, args: Dictionary, label: String) -> Dictionary:
	var parent_path := String(args.get("padre", "/root/VertilSandbox"))
	var parent: Node = bridge.call("_resolver_nodo", parent_path)
	if parent == null and parent_path == "/root/VertilSandbox":
		var sandbox := Node3D.new()
		sandbox.name = "VertilSandbox"
		bridge.get_tree().root.add_child(sandbox)
		parent = sandbox
	if parent == null:
		return _err("No existe el nodo padre: " + parent_path)
	var instance := MeshInstance3D.new()
	var requested_name := String(args.get("nombre", label)).strip_edges()
	instance.name = requested_name if requested_name != "" else label
	instance.mesh = mesh
	parent.add_child(instance)
	if args.has("posicion"):
		instance.position = _vec3(args["posicion"])
	var stats := _mesh_stats(mesh)
	stats["node_path"] = str(instance.get_path())
	stats["mesh_class"] = mesh.get_class()
	return _ok(stats)


static func _mesh_stats(mesh: ArrayMesh) -> Dictionary:
	var vertices := 0
	var triangles := 0
	for surface in range(mesh.get_surface_count()):
		var arrays := mesh.surface_get_arrays(surface)
		if arrays.size() > Mesh.ARRAY_VERTEX:
			vertices += (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		if arrays.size() > Mesh.ARRAY_INDEX and arrays[Mesh.ARRAY_INDEX] is PackedInt32Array and not (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).is_empty():
			triangles += int((arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3)
		else:
			triangles += int(vertices / 3)
	return {"surfaces": mesh.get_surface_count(), "vertices": vertices, "triangles": triangles}


static func _surface_build(bridge: Node, args: Dictionary) -> Dictionary:
	var raw_vertices: Array = args.get("vertices", [])
	var raw_indices: Array = args.get("indices", [])
	var raw_uvs: Array = args.get("uvs", [])
	if raw_vertices.size() < 3 or raw_vertices.size() > 100000:
		return _err("vertices debe contener entre 3 y 100000 puntos.")
	if raw_indices.is_empty() or raw_indices.size() % 3 != 0 or raw_indices.size() > 300000:
		return _err("indices debe contener triángulos: múltiplo de 3, máximo 300000 índices.")
	if not raw_uvs.is_empty() and raw_uvs.size() != raw_vertices.size():
		return _err("uvs debe estar vacío o tener exactamente un UV por vértice.")
	var vertices := PackedVector3Array()
	for item in raw_vertices:
		var v := _vec3(item)
		if not _finite_vec3(v):
			return _err("Se encontró un vértice no finito o mal formado.")
		vertices.append(v)
	var indices := PackedInt32Array()
	for item in raw_indices:
		var idx := int(item)
		if idx < 0 or idx >= vertices.size():
			return _err("Índice fuera de rango: %d" % idx)
		indices.append(idx)
	var uvs := PackedVector2Array()
	for item in raw_uvs:
		uvs.append(_uv(item))
	var mesh := _build_mesh(vertices, indices, uvs)
	if mesh == null or mesh.get_surface_count() == 0:
		return _err("Godot no pudo construir la superficie.")
	return _attach_mesh(bridge, mesh, args, "ProceduralSurface")


static func _lathe_build(bridge: Node, args: Dictionary) -> Dictionary:
	var profile: Array = args.get("profile", [])
	var segments := clampi(int(args.get("segments", 32)), 3, 256)
	if profile.size() < 2 or profile.size() > 512:
		return _err("profile requiere entre 2 y 512 puntos [radio, altura].")
	var vertices := PackedVector3Array()
	var uvs := PackedVector2Array()
	for profile_index in range(profile.size()):
		var p: Variant = profile[profile_index]
		if not (p is Array) or p.size() < 2:
			return _err("Cada punto de profile debe ser [radio, altura].")
		var radius := float(p[0])
		var height := float(p[1])
		if not is_finite(radius) or not is_finite(height) or radius < 0.0:
			return _err("El perfil contiene valores inválidos; el radio no puede ser negativo.")
		for segment in range(segments + 1):
			var angle := TAU * float(segment) / float(segments)
			vertices.append(Vector3(cos(angle) * radius, height, sin(angle) * radius))
			uvs.append(Vector2(float(segment) / float(segments), float(profile_index) / float(profile.size() - 1)))
	var indices := PackedInt32Array()
	var ring := segments + 1
	for row in range(profile.size() - 1):
		for col in range(segments):
			var a := row * ring + col
			var b := (row + 1) * ring + col
			var c := a + 1
			var d := b + 1
			indices.append_array(PackedInt32Array([a, b, c, c, b, d]))
	var mesh := _build_mesh(vertices, indices, uvs)
	return _attach_mesh(bridge, mesh, args, "ProceduralLathe")


static func _heightfield_build(bridge: Node, args: Dictionary) -> Dictionary:
	var rows: Array = args.get("heights", [])
	if rows.size() < 2 or rows.size() > 256:
		return _err("heights requiere entre 2 y 256 filas.")
	var first_row: Array = rows[0] if rows[0] is Array else []
	var columns := first_row.size()
	if columns < 2 or columns > 256:
		return _err("Cada fila de heights debe contener entre 2 y 256 alturas.")
	for row in rows:
		if not (row is Array) or row.size() != columns:
			return _err("La cuadrícula heights debe ser rectangular.")
	var size_x := maxf(0.001, float(args.get("size_x", columns - 1)))
	var size_z := maxf(0.001, float(args.get("size_z", rows.size() - 1)))
	var vertices := PackedVector3Array()
	var uvs := PackedVector2Array()
	for z in range(rows.size()):
		for x in range(columns):
			var h := float(rows[z][x])
			if not is_finite(h):
				return _err("La cuadrícula contiene alturas no finitas.")
			vertices.append(Vector3(float(x) / float(columns - 1) * size_x - size_x * 0.5,
				h, float(z) / float(rows.size() - 1) * size_z - size_z * 0.5))
			uvs.append(Vector2(float(x) / float(columns - 1), float(z) / float(rows.size() - 1)))
	var indices := PackedInt32Array()
	for z in range(rows.size() - 1):
		for x in range(columns - 1):
			var a := z * columns + x
			var b := a + 1
			var c := a + columns
			var d := c + 1
			indices.append_array(PackedInt32Array([a, c, b, b, c, d]))
	var mesh := _build_mesh(vertices, indices, uvs)
	return _attach_mesh(bridge, mesh, args, "ProceduralHeightfield")


static func _validate(bridge: Node, args: Dictionary) -> Dictionary:
	var path := String(args.get("nodo", ""))
	var node: Node = bridge.call("_resolver_nodo", path)
	if node == null:
		return _err("No existe el nodo: " + path)
	if not (node is MeshInstance3D) or (node as MeshInstance3D).mesh == null:
		return _err("El nodo debe ser MeshInstance3D con una malla.")
	var mesh := (node as MeshInstance3D).mesh
	var errors: Array[String] = []
	var total_vertices := 0
	var total_triangles := 0
	for surface in range(mesh.get_surface_count()):
		var arrays := mesh.surface_get_arrays(surface)
		if arrays.size() <= Mesh.ARRAY_VERTEX or not (arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array):
			errors.append("Superficie %d sin vértices válidos." % surface)
			continue
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		total_vertices += verts.size()
		for v in verts:
			if not _finite_vec3(v):
				errors.append("Superficie %d contiene vértices no finitos." % surface)
				break
		if arrays.size() > Mesh.ARRAY_INDEX and arrays[Mesh.ARRAY_INDEX] is PackedInt32Array and not (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).is_empty():
			var ids: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			total_triangles += int(ids.size() / 3)
			if ids.size() % 3 != 0:
				errors.append("Superficie %d tiene índices que no forman triángulos." % surface)
			for idx in ids:
				if idx < 0 or idx >= verts.size():
					errors.append("Superficie %d tiene índices fuera de rango." % surface)
					break
		else:
			total_triangles += int(verts.size() / 3)
	var budget := int(args.get("budget_triangles", 25000))
	if total_triangles > budget:
		errors.append("Presupuesto excedido: %d > %d triángulos." % [total_triangles, budget])
	return _ok({"valid": errors.is_empty(), "surfaces": mesh.get_surface_count(),
		"vertices": total_vertices, "triangles": total_triangles, "errors": errors}, false) if errors.is_empty() else _err(
		"Validación de malla fallida.", {"valid": false, "surfaces": mesh.get_surface_count(),
		"vertices": total_vertices, "triangles": total_triangles, "errors": errors})
