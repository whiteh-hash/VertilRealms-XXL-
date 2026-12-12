extends Node

var _checks := 0
var _failures := 0
var _details: Array = []

func _ready() -> void:
	await get_tree().process_frame
	_run_all()
	var report := {"pruebas": _checks, "fallos": _failures, "detalle": _details}
	print("REPORTE_PROCEDURAL_GEOMETRY_JSON:" + JSON.stringify(report))
	print("SUITE_PROCEDURAL_GEOMETRY: %d pruebas, %d fallos" % [_checks, _failures])
	get_tree().quit(1 if _failures > 0 else 0)

func _check(name: String, condition: bool, detail: String = "") -> void:
	_checks += 1
	if condition:
		print("  OK  [ProceduralGeometry] ", name)
	else:
		_failures += 1
		_details.append({"prueba": name, "detalle": detail})
		printerr("  FALLO  [ProceduralGeometry] ", name, " — ", detail)

func _call_tool(tool_name: String, args: Dictionary = {}) -> Dictionary:
	var parsed = JSON.parse_string(GodotBridge.dispatch_json(tool_name, JSON.stringify(args)))
	return parsed if parsed is Dictionary else {"ok": false, "error": "JSON inválido"}

func _run_all() -> void:
	var host := Node3D.new()
	host.name = "ProceduralGeometryHost"
	get_tree().root.add_child(host)
	var parent := "/root/ProceduralGeometryHost"

	var surface := _call_tool("mesh_surface_build", {
		"padre": parent, "nombre": "TriangleSurface",
		"vertices": [[0, 0, 0], [1, 0, 0], [0, 0, 1]],
		"indices": [0, 2, 1], "uvs": [[0, 0], [1, 0], [0, 1]]
	})
	var surface_node := host.get_node_or_null("TriangleSurface") as MeshInstance3D
	_check("construye ArrayMesh desde vértices, índices y UV", bool(surface.get("ok", false))
		and surface_node != null and surface_node.mesh != null, str(surface))

	var lathe := _call_tool("mesh_lathe_build", {
		"padre": parent, "nombre": "LathedVase", "segments": 24,
		"profile": [[0.2, 0.0], [0.4, 0.3], [0.25, 0.8], [0.1, 1.0]]
	})
	var lathe_node := host.get_node_or_null("LathedVase") as MeshInstance3D
	_check("genera superficie de revolución con topología", bool(lathe.get("ok", false))
		and lathe_node != null and lathe_node.mesh.get_surface_count() == 1
		and int(lathe.get("evidencia", {}).get("triangles", 0)) == 144, str(lathe))

	var terrain := _call_tool("mesh_heightfield_build", {
		"padre": parent, "nombre": "HeightTerrain", "size_x": 4.0, "size_z": 2.0,
		"heights": [[0, 0, 0], [0, 1, 0], [0, 0, 0]]
	})
	var terrain_node := host.get_node_or_null("HeightTerrain") as MeshInstance3D
	_check("genera terreno desde cuadrícula de alturas", bool(terrain.get("ok", false))
		and terrain_node != null and int(terrain.get("evidencia", {}).get("triangles", 0)) == 8, str(terrain))

	var valid := _call_tool("mesh_validate", {"nodo": parent + "/LathedVase", "budget_triangles": 200})
	_check("valida malla dentro del presupuesto", bool(valid.get("ok", false))
		and bool(valid.get("evidencia", {}).get("valid", false)), str(valid))

	var over_budget := _call_tool("mesh_validate", {"nodo": parent + "/LathedVase", "budget_triangles": 10})
	_check("rechaza malla que supera el presupuesto", not bool(over_budget.get("ok", true)), str(over_budget))

	var bad_indices := _call_tool("mesh_surface_build", {
		"padre": parent, "nombre": "InvalidMesh",
		"vertices": [[0, 0, 0], [1, 0, 0], [0, 0, 1]], "indices": [0, 1, 9]
	})
	_check("rechaza índices fuera de rango sin crear nodo", not bool(bad_indices.get("ok", true))
		and host.get_node_or_null("InvalidMesh") == null, str(bad_indices))

