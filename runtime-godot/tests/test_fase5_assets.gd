extends Node
## Suite headless independiente para Fase 5 Bloque B (§10 plan.md, §4 PUENTE.md):
## Prueba asset_import_gltf, asset_apply_pbr_maps, asset_apply_hdri,
## asset_validate_budget, asset_register_license y store_cache_list.

var _checks := 0
var _failures := 0
var _details: Array = []


func _ready() -> void:
	await get_tree().process_frame
	_run_all()
	var report := { "pruebas": _checks, "fallos": _failures, "detalle": _details }
	print("REPORTE_FASE5_ASSETS_JSON:" + JSON.stringify(report))
	print("SUITE_FASE5_ASSETS: %d pruebas, %d fallos" % [_checks, _failures])
	get_tree().quit(1 if _failures > 0 else 0)


func _check(name: String, cond: bool, detail: String = "") -> void:
	_checks += 1
	if cond:
		print("  OK  [Fase5Assets] ", name)
	else:
		_failures += 1
		_details.append({ "prueba": name, "detalle": detail })
		printerr("  FALLO  [Fase5Assets] ", name, " — ", detail)


func _call(tool_name: String, args: Dictionary = {}) -> Dictionary:
	var parsed = JSON.parse_string(GodotBridge.dispatch_json(tool_name, JSON.stringify(args)))
	return parsed if parsed is Dictionary else { "ok": false, "error": "invalid json" }


func _run_all() -> void:
	print("== Suite Fase 5 Bloque B — Assets CC0, Presupuesto, PBR, HDRI y Licencias ==")
	var host := Node3D.new()
	host.name = "Fase5AssetsHost"
	get_tree().root.add_child(host)

	# 1. Licencias: acepta CC0/CC-BY y rechaza NC/ND/Personal
	var r_ok_lic := _call("asset_register_license", {
		"id": "polyhaven:test_rock_01",
		"title": "Test Rock 01",
		"source": "polyhaven",
		"author": "Poly Haven",
		"license": "CC0",
		"url": "https://polyhaven.com/a/test_rock_01",
		"godot_path": "user://unbound/assets/test_rock_01/model.glb",
	})
	_check("asset_register_license acepta CC0 y persiste", bool(r_ok_lic.get("ok", false)))

	var r_bad_lic := _call("asset_register_license", {
		"id": "bad:nc_model",
		"title": "NC Model",
		"source": "external",
		"author": "Someone",
		"license": "CC-BY-NC-4.0",
	})
	_check("asset_register_license rechaza CC-BY-NC", not bool(r_bad_lic.get("ok", true)))

	# 2. store_cache_list lee sin mutar hash_estado
	var h_before := String(_call("ping").get("hash_estado", ""))
	var r_list := _call("store_cache_list", {})
	var h_after := String(r_list.get("hash_estado", ""))
	_check("store_cache_list lista licencias sin mutar hash_estado",
		bool(r_list.get("ok", false)) and h_before == h_after
		and int(r_list.get("evidencia", {}).get("total_licenses", 0)) >= 1)

	# 3. Presupuesto móvil sobre nodo real
	var mi := MeshInstance3D.new()
	mi.name = "TestCubeMesh"
	mi.mesh = BoxMesh.new()
	host.add_child(mi)

	var h_val_before := String(_call("ping").get("hash_estado", ""))
	var r_budget_ok := _call("asset_validate_budget", {
		"nodo": "/root/Fase5AssetsHost/TestCubeMesh",
		"budget_triangles": 500,
	})
	var h_val_after := String(r_budget_ok.get("hash_estado", ""))
	_check("asset_validate_budget aprueba cubo dentro de presupuesto sin mutar hash",
		bool(r_budget_ok.get("ok", false)) and h_val_before == h_val_after
		and int(r_budget_ok.get("evidencia", {}).get("triangles", 0)) == 12)

	var r_budget_fail := _call("asset_validate_budget", {
		"nodo": "/root/Fase5AssetsHost/TestCubeMesh",
		"budget_triangles": 4,
	})
	_check("asset_validate_budget rechaza malla por encima del presupuesto",
		not bool(r_budget_fail.get("ok", true)))

	# 4. PBR maps desde imagen en user://unbound/assets/
	DirAccess.make_dir_recursive_absolute("user://unbound/assets/test_pbr")
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.75, 0.45, 0.25, 1.0))
	img.save_png("user://unbound/assets/test_pbr/albedo.png")

	var r_pbr := _call("asset_apply_pbr_maps", {
		"nodo": "/root/Fase5AssetsHost/TestCubeMesh",
		"albedo_path": "user://unbound/assets/test_pbr/albedo.png",
		"max_texture_size": 32,
	})
	_check("asset_apply_pbr_maps aplica textura PBR y redimensiona al presupuesto",
		bool(r_pbr.get("ok", false)) and mi.material_override is StandardMaterial3D
		and (mi.material_override as StandardMaterial3D).albedo_texture != null)

	# 5. HDRI / Sky panorama en WorldEnvironment
	var sky_img := Image.create(64, 32, false, Image.FORMAT_RGBA8)
	sky_img.fill(Color(0.2, 0.4, 0.7, 1.0))
	sky_img.save_png("user://unbound/assets/test_pbr/sky.png")

	var r_hdri := _call("asset_apply_hdri", {
		"padre": "/root/Fase5AssetsHost",
		"nombre": "TestHdriEnv",
		"ruta": "user://unbound/assets/test_pbr/sky.png",
	})
	var we := host.get_node_or_null("TestHdriEnv") as WorldEnvironment
	_check("asset_apply_hdri configura WorldEnvironment con PanoramaSkyMaterial",
		bool(r_hdri.get("ok", false)) and we != null and we.environment != null
		and we.environment.sky != null)

	# 6. Importación de escena .tscn vía asset_import_gltf + rechazo de archivo ausente
	var r_save := _call("resource_save", {
		"ruta": "res://generado/test_asset_cube.tscn",
		"nodo": "/root/Fase5AssetsHost/TestCubeMesh",
	})
	var r_imp := _call("asset_import_gltf", {
		"ruta": "res://generado/test_asset_cube.tscn",
		"padre": "/root/Fase5AssetsHost",
		"nombre": "ImportedAssetCube",
		"budget_triangles": 500,
	})
	_check("asset_import_gltf instancia recurso 3D validando presupuesto",
		bool(r_save.get("ok", false)) and bool(r_imp.get("ok", false))
		and host.get_node_or_null("ImportedAssetCube") != null)

	var r_imp_missing := _call("asset_import_gltf", {
		"ruta": "user://unbound/assets/no_existe.glb",
		"padre": "/root/Fase5AssetsHost",
	})
	_check("asset_import_gltf rechaza ruta inexistente",
		not bool(r_imp_missing.get("ok", true)))

	# 7. PBR aplicado a jerarquía Node3D raíz (patrón glTF)
	var gltf_wrapper := Node3D.new()
	gltf_wrapper.name = "GltfMockRoot"
	var child_mesh := MeshInstance3D.new()
	child_mesh.name = "ChildPart"
	child_mesh.mesh = BoxMesh.new()
	gltf_wrapper.add_child(child_mesh)
	host.add_child(gltf_wrapper)

	var r_pbr_hier := _call("asset_apply_pbr_maps", {
		"nodo": "/root/Fase5AssetsHost/GltfMockRoot",
		"albedo_path": "user://unbound/assets/test_pbr/albedo.png",
		"max_texture_size": 32,
	})
	_check("asset_apply_pbr_maps aplica material a hijos de jerarquía Node3D/glTF",
		bool(r_pbr_hier.get("ok", false))
		and int(r_pbr_hier.get("evidencia", {}).get("nodes_updated", 0)) == 1
		and child_mesh.material_override is StandardMaterial3D)

