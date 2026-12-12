extends Node
## Suite headless independiente para Fase 3 (§4 PUENTE.md):
## Prueba las 8 herramientas Opt-In de streaming y mundos extensos:
## chunk_stream_configure, biome_define, procedural_seed_set, multimesh_populate,
## occluder_generate, impostor_assign, pool_configure y entity_density_define,
## además de una escena streaming showcase validada con run_headless_test.

var _checks := 0
var _failures := 0
var _details: Array = []


func _ready() -> void:
	await get_tree().process_frame
	await _run_all()
	var report := { "pruebas": _checks, "fallos": _failures, "detalle": _details }
	print("REPORTE_FASE3_JSON:" + JSON.stringify(report))
	print("SUITE_FASE3: %d pruebas, %d fallos" % [_checks, _failures])
	get_tree().quit(1 if _failures > 0 else 0)


func _check(name: String, cond: bool, detail: String = "") -> void:
	_checks += 1
	if cond:
		print("  OK  [Fase3] ", name)
	else:
		_failures += 1
		_details.append({ "prueba": name, "detalle": detail })
		printerr("  FALLO  [Fase3] ", name, " — ", detail)


func _call(tool_name: String, args: Dictionary = {}) -> Dictionary:
	var parsed = JSON.parse_string(GodotBridge.dispatch_json(tool_name, JSON.stringify(args)))
	return parsed if parsed is Dictionary else { "ok": false, "error": "invalid json" }


func _call_async(tool_name: String, args: Dictionary = {}) -> Dictionary:
	var raw: String = await GodotBridge.dispatch_json_async(tool_name, JSON.stringify(args))
	var parsed = JSON.parse_string(raw)
	return parsed if parsed is Dictionary else { "ok": false, "error": "invalid json" }


func _run_all() -> void:
	print("== Suite Fase 3 — Streaming, Biomas, MultiMesh, Occluders, Impostores y Pools ==")
	_test_streaming_y_biomas()
	_test_multimesh_occluder_impostor()
	_test_node_pool()
	await _test_showcase_mundo_streaming()
	_test_estatico_modulos_fase3()


func _test_streaming_y_biomas() -> void:
	print("-- Streaming de chunks, semilla procedural, biomas y densidad")
	var host := Node3D.new()
	host.name = "Fase3StreamHost"
	get_tree().root.add_child(host)

	var h0 := String(_call("ping").get("hash_estado", ""))
	var r_seed := _call("procedural_seed_set", {
		"padre": "/root/Fase3StreamHost",
		"nombre": "Streamer",
		"seed": 20261211,
		"frequency": 0.03,
		"height_amplitude": 6.0,
	})
	_check("procedural_seed_set configura semilla determinista y muta hash_estado",
		bool(r_seed.get("ok", false)) and String(r_seed.get("hash_estado", "")) != h0)

	var r_seed_bad := _call("procedural_seed_set", { "padre": "/root/Fase3StreamHost" })
	_check("procedural_seed_set rechaza llamada sin seed", not bool(r_seed_bad.get("ok", true)))

	var r_b1 := _call("biome_define", {
		"streamer": "/root/Fase3StreamHost/Streamer",
		"id": "valley_meadow",
		"min_height": -20.0,
		"max_height": 1.0,
		"ground_color": { "r": 0.2, "g": 0.58, "b": 0.25, "a": 1.0 },
		"roughness": 0.9,
	})
	var r_b2 := _call("biome_define", {
		"streamer": "/root/Fase3StreamHost/Streamer",
		"id": "highland_rock",
		"min_height": 1.01,
		"max_height": 30.0,
		"ground_color": { "r": 0.45, "g": 0.43, "b": 0.4, "a": 1.0 },
	})
	_check("biome_define registra biomas por altura sin supuestos de género",
		bool(r_b1.get("ok", false)) and bool(r_b2.get("ok", false))
		and int(r_b2.get("evidencia", {}).get("total_biomes", 0)) == 2)

	var r_den := _call("entity_density_define", {
		"streamer": "/root/Fase3StreamHost/Streamer",
		"category": "trees",
		"per_chunk_max": 18,
		"total_cap": 180,
		"min_spacing": 3.0,
		"lod_end": 55.0,
	})
	_check("entity_density_define define límites móviles de densidad",
		bool(r_den.get("ok", false))
		and int(r_den.get("evidencia", {}).get("rule", {}).get("per_chunk_max", 0)) == 18)

	var r_cfg := _call("chunk_stream_configure", {
		"streamer": "/root/Fase3StreamHost/Streamer",
		"chunk_size": 24.0,
		"active_radius": 1,
		"max_chunks_per_step": 4,
		"step_now": true,
		"focus_position": { "$type": "Vector3", "x": 0.0, "y": 0.0, "z": 0.0 },
	})
	var ws := host.get_node("Streamer") as UnboundWorldStreaming
	var center_chunk := ws.get_node_or_null("Chunk_0_0") as Node3D
	var ground_node := center_chunk.get_node_or_null("Ground") as MeshInstance3D if center_chunk != null else null
	var has_3d_relief := ground_node != null and ground_node.mesh != null and ground_node.mesh.get_aabb().size.y > 0.05
	var n_origin: Vector3 = ws.sample_normal(0.0, 0.0)
	_check("chunk_stream_configure crea grilla 3x3 con relieve 3D, normales continuas y ShaderMaterial",
		bool(r_cfg.get("ok", false)) and ws.get_loaded_coord_strings().size() == 9 and has_3d_relief
		and ground_node.material_override is ShaderMaterial and n_origin.y > 0.1 and n_origin.is_normalized())

	# Desplazar foco lejos para confirmar carga de nuevos chunks y descarga de los lejanos
	var step_move := ws.update_focus(Vector3(72.0, 0.0, 0.0), true)
	_check("UnboundWorldStreaming descarga chunks lejanos y carga nuevos al moverse",
		step_move.get("unloaded_now", []).size() == 9 and ws.get_loaded_coord_strings().has("3,0"))

	ws.clear_chunks()
	host.free()


func _test_multimesh_occluder_impostor() -> void:
	print("-- MultiMesh, Occluders 3D e Impostores")
	var host := Node3D.new()
	host.name = "Fase3OptHost"
	get_tree().root.add_child(host)

	var r_mm := _call("multimesh_populate", {
		"padre": "/root/Fase3OptHost",
		"nombre": "ForestBatch",
		"shape": "tree",
		"count": 40,
		"seed": 9001,
		"use_colors": true,
		"area_size": { "$type": "Vector2", "x": 40.0, "y": 40.0 },
		"lod_end": 70.0,
	})
	var mmi := host.get_node_or_null("ForestBatch") as MultiMeshInstance3D
	var r_grass := _call("multimesh_populate", {
		"padre": "/root/Fase3OptHost",
		"nombre": "GrassBatch",
		"shape": "grass",
		"count": 24,
		"seed": 9002,
		"use_colors": true,
		"area_size": { "$type": "Vector2", "x": 20.0, "y": 20.0 },
	})
	var gmmi := host.get_node_or_null("GrassBatch") as MultiMeshInstance3D
	var r_pine := _call("multimesh_populate", {
		"padre": "/root/Fase3OptHost",
		"nombre": "PineBatch",
		"shape": "pine",
		"count": 12,
		"seed": 9003,
	})
	var r_bush := _call("multimesh_populate", {
		"padre": "/root/Fase3OptHost",
		"nombre": "BushBatch",
		"shape": "bush",
		"count": 14,
		"seed": 9004,
	})
	var r_rock := _call("multimesh_populate", {
		"padre": "/root/Fase3OptHost",
		"nombre": "RockBatch",
		"shape": "rock",
		"count": 10,
		"seed": 9005,
	})
	var pmmi := host.get_node_or_null("PineBatch") as MultiMeshInstance3D
	var bmmi := host.get_node_or_null("BushBatch") as MultiMeshInstance3D
	var rmmi := host.get_node_or_null("RockBatch") as MultiMeshInstance3D
	_check("multimesh_populate puebla árboles, pinos, arbustos, rocas y pasto con ShaderMaterials",
		bool(r_mm.get("ok", false)) and mmi != null and mmi.multimesh != null
		and mmi.multimesh.instance_count == 40 and mmi.material_override is ShaderMaterial
		and bool(r_grass.get("ok", false)) and gmmi != null and gmmi.multimesh != null
		and gmmi.multimesh.instance_count == 24 and gmmi.material_override is ShaderMaterial
		and bool(r_pine.get("ok", false)) and pmmi != null and pmmi.material_override is ShaderMaterial
		and bool(r_bush.get("ok", false)) and bmmi != null and bmmi.material_override is ShaderMaterial
		and bool(r_rock.get("ok", false)) and rmmi != null and rmmi.material_override is ShaderMaterial)

	var wall := MeshInstance3D.new()
	wall.name = "CastleWall"
	wall.mesh = BoxMesh.new()
	host.add_child(wall)

	var r_occ_box := _call("occluder_generate", {
		"padre": "/root/Fase3OptHost",
		"nombre": "WallOccluder",
		"kind": "box",
		"size": { "x": 12.0, "y": 5.0, "z": 1.5 },
	})
	var r_occ_mesh := _call("occluder_generate", {
		"padre": "/root/Fase3OptHost",
		"nombre": "MeshOccluder",
		"kind": "from_mesh",
		"source_mesh": "/root/Fase3OptHost/CastleWall",
	})
	_check("occluder_generate crea BoxOccluder3D y ArrayOccluder3D desde malla",
		bool(r_occ_box.get("ok", false))
		and String(r_occ_box.get("evidencia", {}).get("occluder_class", "")) == "BoxOccluder3D"
		and bool(r_occ_mesh.get("ok", false))
		and String(r_occ_mesh.get("evidencia", {}).get("occluder_class", "")) == "ArrayOccluder3D")

	var tree_root := Node3D.new()
	tree_root.name = "OakNode"
	var trunk := MeshInstance3D.new()
	trunk.name = "Trunk"
	trunk.mesh = CylinderMesh.new()
	tree_root.add_child(trunk)
	host.add_child(tree_root)

	var r_imp := _call("impostor_assign", {
		"nodo": "/root/Fase3OptHost/OakNode",
		"switch_distance": 30.0,
		"max_distance": 150.0,
		"width": 2.4,
		"height": 4.0,
		"color": { "r": 0.2, "g": 0.6, "b": 0.3, "a": 1.0 },
	})
	var proxy := tree_root.get_node_or_null("ImpostorProxy") as MeshInstance3D
	_check("impostor_assign configura rango cercano en detalle y billboard lejano",
		bool(r_imp.get("ok", false)) and proxy != null
		and is_equal_approx(trunk.visibility_range_end, 30.0)
		and is_equal_approx(proxy.visibility_range_begin, 30.0)
		and is_equal_approx(proxy.visibility_range_end, 150.0))

	host.free()


func _test_node_pool() -> void:
	print("-- Object Pooling reutilizable (pool_configure)")
	var host := Node3D.new()
	host.name = "Fase3PoolHost"
	get_tree().root.add_child(host)

	var r_pool := _call("pool_configure", {
		"padre": "/root/Fase3PoolHost",
		"nombre": "MarkerPool",
		"node_class": "MeshInstance3D",
		"prewarm": 4,
		"max_capacity": 6,
	})
	var pool := host.get_node("MarkerPool") as UnboundNodePool
	var a := pool.acquire()
	var b := pool.acquire()
	var stats_mid := pool.get_stats()
	var released_ok := pool.release(a)
	var reused := pool.acquire()
	_check("pool_configure pre-calienta, reutiliza instancias sin crear basura y respeta release()",
		bool(r_pool.get("ok", false))
		and int(stats_mid.get("active_count", 0)) == 2
		and int(stats_mid.get("free_count", 0)) == 2
		and released_ok and reused == a)

	var r_bad_pool := _call("pool_configure", {
		"padre": "/root/Fase3PoolHost",
		"nombre": "BadPool",
		"node_class": "NonExistentGodotNode999",
	})
	_check("pool_configure rechaza clases inexistentes", not bool(r_bad_pool.get("ok", true)))

	pool.clear_pool()
	host.free()


func _test_showcase_mundo_streaming() -> void:
	print("-- Showcase Fase 3 (Mundo streaming + optimización móvil)")
	var root := Node3D.new()
	root.name = "Fase3WorldShowcase"
	get_tree().root.add_child(root)

	_call("environment_setup", {
		"padre": "/root/Fase3WorldShowcase",
		"nombre": "SkyEnv",
		"background_mode": "sky",
		"fog_enabled": true,
		"tonemap_mode": "aces",
	})
	_call("light_setup_shadows", {
		"padre": "/root/Fase3WorldShowcase",
		"nombre": "Sun",
		"tipo": "directional",
		"shadows": true,
	})
	_call("procedural_seed_set", {
		"padre": "/root/Fase3WorldShowcase",
		"nombre": "WorldStream",
		"seed": 7744,
	})
	_call("biome_define", {
		"streamer": "/root/Fase3WorldShowcase/WorldStream",
		"id": "obsidian_plains",
		"min_height": -50.0,
		"max_height": 50.0,
		"ground_color": { "r": 0.14, "g": 0.18, "b": 0.24, "a": 1.0 },
	})
	var r_stream := _call("chunk_stream_configure", {
		"streamer": "/root/Fase3WorldShowcase/WorldStream",
		"chunk_size": 20.0,
		"active_radius": 1,
		"step_now": true,
	})
	var r_mm := _call("multimesh_populate", {
		"padre": "/root/Fase3WorldShowcase",
		"nombre": "PillarsBatch",
		"shape": "box",
		"count": 32,
		"area_size": { "$type": "Vector2", "x": 50.0, "y": 50.0 },
	})
	var r_occ := _call("occluder_generate", {
		"padre": "/root/Fase3WorldShowcase",
		"nombre": "HorizonOccluder",
		"kind": "box",
		"size": { "x": 16.0, "y": 6.0, "z": 2.0 },
	})
	var r_pool := _call("pool_configure", {
		"padre": "/root/Fase3WorldShowcase",
		"nombre": "FxPool",
		"node_class": "Node3D",
		"prewarm": 6,
		"max_capacity": 12,
	})
	var r_cam := _call("camera_rig_attach", {
		"padre": "/root/Fase3WorldShowcase",
		"nombre": "WorldCam",
		"config": {
			"mode": "3d_fixed",
			"offset3d": { "x": 0.0, "y": 14.0, "z": 22.0 },
		},
	})
	var r_budget := _call("mesh_import_validate", {
		"nodo": "/root/Fase3WorldShowcase",
		"budget_triangles": 5000,
	})

	var ok_all: bool = bool(r_stream.get("ok", false)) and bool(r_mm.get("ok", false)) \
		and bool(r_occ.get("ok", false)) and bool(r_pool.get("ok", false)) \
		and bool(r_cam.get("ok", false)) and bool(r_budget.get("ok", false))
	_check("Showcase Fase 3 construye mundo streaming completo dentro de presupuesto móvil", ok_all)

	_set_owners_recursive(root, root)
	var r_save := _call("resource_save", {
		"ruta": "res://generado/fase3_world_showcase.tscn",
		"nodo": "/root/Fase3WorldShowcase",
	})
	_check("resource_save guarda res://generado/fase3_world_showcase.tscn", bool(r_save.get("ok", false)))
	root.free()

	var r_checks := _call("test_run_design_checks", {
		"scene": "res://generado/fase3_world_showcase.tscn",
		"checks": [
			{ "type": "node_exists", "node": "WorldStream" },
			{ "type": "node_exists", "node": "PillarsBatch" },
			{ "type": "node_exists", "node": "HorizonOccluder" },
			{ "type": "node_exists", "node": "FxPool" },
			{ "type": "node_exists", "node": "WorldCam" },
		],
	})
	_check("test_run_design_checks valida todos los nodos de fase3_world_showcase.tscn",
		bool(r_checks.get("ok", false)) and int(r_checks.get("evidencia", {}).get("passed", 0)) == 5)

	var r_hl := await _call_async("run_headless_test", {
		"escena": "res://generado/fase3_world_showcase.tscn",
		"segundos": 0.4,
	})
	_check("run_headless_test ejecuta fase3_world_showcase.tscn sin errores", bool(r_hl.get("ok", false)))


func _set_owners_recursive(node: Node, owner_root: Node) -> void:
	for c in node.get_children():
		c.owner = owner_root
		_set_owners_recursive(c, owner_root)


func _test_estatico_modulos_fase3() -> void:
	print("-- Verificación estática de módulos Fase 3")
	var mod_dir := "res://addons/unbound/modules"
	var files := ["world_streaming.gd", "world_optimization.gd", "node_pool.gd"]
	var forbidden := ["OS.execute", "HTTPRequest", "Expression", "Marshalls", "WebSocketPeer"]
	for fname in files:
		var exists := FileAccess.file_exists(mod_dir + "/" + fname)
		var src := FileAccess.get_file_as_string(mod_dir + "/" + fname) if exists else ""
		var bad: Array = []
		for f in forbidden:
			if src.contains(f):
				bad.append(f)
		_check("%s existe y está libre de APIs prohibidas" % fname, exists and bad.is_empty(), str(bad))
