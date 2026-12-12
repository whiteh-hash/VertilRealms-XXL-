extends Node
## Suite headless independiente para el Sistema Universal de Assets (Categorías A–G):
## Cubre OBJ+MTL, FBX runtime check, PBR 5 mapas, .gdshader (spatial/sky/particles),
## heightmaps cruzando Y=0, Skeleton3D+AnimationPlayer, Audio WAV sin geometría falsa,
## y exportación real GLB/TSCN/OBJ+MTL.

var _checks := 0
var _failures := 0
var _details: Array = []


func _ready() -> void:
	await get_tree().process_frame
	_run_all()
	var report := { "pruebas": _checks, "fallos": _failures, "detalle": _details }
	print("REPORTE_UNIVERSAL_ASSETS_JSON:" + JSON.stringify(report))
	print("SUITE_UNIVERSAL_ASSETS: %d pruebas, %d fallos" % [_checks, _failures])
	get_tree().quit(1 if _failures > 0 else 0)


func _check(name: String, cond: bool, detail: String = "") -> void:
	_checks += 1
	if cond:
		print("  OK  [UniversalAssets] ", name)
	else:
		_failures += 1
		_details.append({ "prueba": name, "detalle": detail })
		printerr("  FALLO  [UniversalAssets] ", name, " — ", detail)


func _call(tool_name: String, args: Dictionary = {}) -> Dictionary:
	var parsed = JSON.parse_string(GodotBridge.dispatch_json(tool_name, JSON.stringify(args)))
	return parsed if parsed is Dictionary else { "ok": false, "error": "invalid json" }


func _write_text(path: String, content: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(content)
		f.close()


func _write_test_wav(path: String) -> void:
	var sr := 22050
	var num_samples := 2205
	var data_size := num_samples * 2
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return
	f.store_buffer("RIFF".to_ascii_buffer())
	f.store_32(36 + data_size)
	f.store_buffer("WAVE".to_ascii_buffer())
	f.store_buffer("fmt ".to_ascii_buffer())
	f.store_32(16)
	f.store_16(1) # PCM
	f.store_16(1) # Mono
	f.store_32(sr)
	f.store_32(sr * 2)
	f.store_16(2)
	f.store_16(16)
	f.store_buffer("data".to_ascii_buffer())
	f.store_32(data_size)
	for i in range(num_samples):
		var v := int(clampf(sin(TAU * 440.0 * float(i) / float(sr)) * 12000.0, -32767.0, 32767.0))
		f.store_16(v & 0xFFFF)
	f.close()


func _run_all() -> void:
	print("== Suite Sistema Universal de Assets (Categorías A-G) ==")
	DirAccess.make_dir_recursive_absolute("user://unbound/assets/test_universal")
	DirAccess.make_dir_recursive_absolute("user://unbound/exports")

	var host := Node3D.new()
	host.name = "UniversalHost"
	get_tree().root.add_child(host)

	# A1. Wavefront OBJ + MTL con min_y negativo -> se alinea a Y=0 para prop
	_write_text("user://unbound/assets/test_universal/crate.mtl",
		"newmtl CrateWood\nKd 0.72 0.48 0.24\nNs 250\n")
	_write_text("user://unbound/assets/test_universal/crate.obj",
		"mtllib crate.mtl\nusemtl CrateWood\n" +
		"v -0.5 -0.5 -0.5\nv 0.5 -0.5 -0.5\nv 0.5 0.5 -0.5\nv -0.5 0.5 -0.5\n" +
		"f 1 2 3\nf 1 3 4\n")
	var r_obj := _call("asset_import_universal", {
		"ruta": "user://unbound/assets/test_universal/crate.obj",
		"padre": "/root/UniversalHost",
		"nombre": "ObjCrate",
		"role": "prop",
	})
	var obj_node := host.get_node_or_null("ObjCrate") as Node3D
	_check("A1: Importa OBJ+MTL y apoya base en Y=0",
		bool(r_obj.get("ok", false)) and obj_node != null and absf(obj_node.position.y - 0.5) < 0.01)

	# A2. FBX inspecciona soporte real en runtime sin mentir
	_write_text("user://unbound/assets/test_universal/fake.fbx", "Kaydara FBX Binary  ")
	var r_fbx_inspect := _call("asset_classify_and_inspect", {
		"ruta": "user://unbound/assets/test_universal/fake.fbx",
	})
	var expected_fbx := ClassDB.class_exists("FBXDocument")
	_check("A2: asset_classify_and_inspect reporta estado real de FBXDocument",
		bool(r_fbx_inspect.get("ok", false))
		and bool(r_fbx_inspect.get("evidencia", {}).get("fbx_runtime_supported", !expected_fbx)) == expected_fbx)

	# B. 5 mapas PBR + previsualización en esfera VertilMaterialStage
	var pbr_img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	pbr_img.fill(Color(0.5, 0.5, 0.5, 1.0))
	for map_name in ["albedo.png", "normal.png", "rough.png", "metal.png", "ao.png"]:
		pbr_img.save_png("user://unbound/assets/test_universal/" + map_name)
	var r_pbr_stage := _call("asset_preview_material_or_shader", {
		"padre": "/root/UniversalHost",
		"nombre": "VertilMaterialStage",
		"albedo_path": "user://unbound/assets/test_universal/albedo.png",
		"normal_path": "user://unbound/assets/test_universal/normal.png",
		"roughness_path": "user://unbound/assets/test_universal/rough.png",
		"metallic_path": "user://unbound/assets/test_universal/metal.png",
		"ao_path": "user://unbound/assets/test_universal/ao.png",
	})
	var stage_mi := host.get_node_or_null("VertilMaterialStage") as MeshInstance3D
	var stage_mat := stage_mi.material_override as StandardMaterial3D if stage_mi != null else null
	_check("B: Stage PBR aplica los 5 mapas sobre SphereMesh",
		bool(r_pbr_stage.get("ok", false)) and stage_mat != null
		and stage_mat.albedo_texture != null
		and stage_mat.normal_texture != null
		and stage_mat.roughness_texture != null
		and stage_mat.metallic_texture != null
		and stage_mat.ao_texture != null)

	# C1. Shader spatial con uniforms sobre esfera
	var r_sh_spatial := _call("asset_preview_material_or_shader", {
		"padre": "/root/UniversalHost",
		"nombre": "ShaderBall",
		"shader_code": "shader_type spatial;\nuniform float glow_power = 1.0;\nvoid fragment() { ALBEDO = vec3(0.2, 0.6, 1.0); EMISSION = ALBEDO * glow_power; }\n",
		"uniforms": { "glow_power": 2.5 },
	})
	var sh_mi := host.get_node_or_null("ShaderBall") as MeshInstance3D
	_check("C1: Shader spatial aplica ShaderMaterial y uniforms",
		bool(r_sh_spatial.get("ok", false)) and sh_mi != null and sh_mi.material_override is ShaderMaterial)

	# C2. Shader sky crea WorldEnvironment en lugar de malla
	var r_sh_sky := _call("asset_preview_material_or_shader", {
		"padre": "/root/UniversalHost",
		"nombre": "ShaderSky",
		"shader_code": "shader_type sky;\nvoid sky() { COLOR = vec3(0.05, 0.1, 0.25); }\n",
	})
	_check("C2: shader_type sky aplica WorldEnvironment sin geometría falsa",
		bool(r_sh_sky.get("ok", false)) and host.get_node_or_null("ShaderSky") is WorldEnvironment)

	# C3. Shader particles rechazado limpiamente sobre malla estática
	var r_sh_part := _call("asset_preview_material_or_shader", {
		"padre": "/root/UniversalHost",
		"shader_code": "shader_type particles;\nvoid start() {}\n",
	})
	_check("C3: shader_type particles detecta incompatibilidad con malla estática",
		not bool(r_sh_part.get("ok", true)))

	# D. Heightmap cruza Y=0 naturalmente (valles < 0, cumbres > 0)
	var hm := Image.create(32, 32, false, Image.FORMAT_L8)
	for y in range(32):
		for x in range(32):
			var lum := float(x) / 31.0
			hm.set_pixel(x, y, Color(lum, lum, lum, 1.0))
	hm.save_png("user://unbound/assets/test_universal/heightmap.png")
	var r_hm := _call("asset_import_heightmap", {
		"ruta": "user://unbound/assets/test_universal/heightmap.png",
		"padre": "/root/UniversalHost",
		"nombre": "AlpineTerrain",
		"subdivisions": 16,
		"size_xz": 20.0,
		"height_scale": 10.0,
		"sea_level": 0.5,
	})
	_check("D: Heightmap genera StaticBody3D cruzando Y=0",
		bool(r_hm.get("ok", false))
		and bool(r_hm.get("evidencia", {}).get("crosses_grid_y0", false))
		and host.get_node_or_null("AlpineTerrain") is StaticBody3D)

	# E. Rig Skeleton3D + AnimationPlayer extrae huesos y clips
	var rig_root := Node3D.new()
	rig_root.name = "RigUnit"
	var sk := Skeleton3D.new()
	sk.name = "Armature"
	sk.add_bone("Root")
	sk.add_bone("Spine")
	rig_root.add_child(sk)
	var ap := AnimationPlayer.new()
	ap.name = "AnimPlayer"
	var lib := AnimationLibrary.new()
	var clip := Animation.new()
	clip.length = 1.2
	lib.add_animation("idle", clip)
	ap.add_animation_library("", lib)
	rig_root.add_child(ap)
	host.add_child(rig_root)
	var r_rig_inspect := _call("asset_classify_and_inspect", {
		"nodo": "/root/UniversalHost/RigUnit",
	})
	_check("E: Inspección extrae Skeleton3D y AnimationPlayer clips",
		bool(r_rig_inspect.get("ok", false))
		and int(r_rig_inspect.get("evidencia", {}).get("bone_count", 0)) == 2
		and (r_rig_inspect.get("evidencia", {}).get("animation_clips", []) as Array).size() == 1)

	# G. Audio WAV real en AudioStreamPlayer sin crear geometría 3D falsa
	_write_test_wav("user://unbound/assets/test_universal/chime.wav")
	var r_aud := _call("asset_import_audio", {
		"ruta": "user://unbound/assets/test_universal/chime.wav",
		"padre": "/root/UniversalHost",
		"nombre": "ChimePlayer",
		"dimension": "global",
		"bus": "SFX",
		"autoplay_now": false,
	})
	var aud_node := host.get_node_or_null("ChimePlayer")
	_check("G: asset_import_audio carga AudioStreamWAV sin crear MeshInstance3D",
		bool(r_aud.get("ok", false)) and aud_node is AudioStreamPlayer and not (aud_node is GeometryInstance3D))

	# Exportación real: GLB, TSCN, OBJ+MTL y rechazo honesto de FBX
	var r_exp_glb := _call("asset_export_resource", {
		"formato": "glb",
		"nodo": "/root/UniversalHost/ObjCrate",
		"ruta_salida": "user://unbound/exports/crate_out.glb",
	})
	_check("X1: Exporta GLB real con GLTFDocument",
		bool(r_exp_glb.get("ok", false)) and FileAccess.file_exists("user://unbound/exports/crate_out.glb"))

	var r_exp_obj := _call("asset_export_resource", {
		"formato": "obj",
		"nodo": "/root/UniversalHost/ObjCrate",
		"ruta_salida": "user://unbound/exports/crate_out.obj",
	})
	_check("X2: Exporta OBJ + MTL auxiliar",
		bool(r_exp_obj.get("ok", false))
		and FileAccess.file_exists("user://unbound/exports/crate_out.obj")
		and FileAccess.file_exists("user://unbound/exports/crate_out.mtl"))

	var r_exp_tscn := _call("asset_export_resource", {
		"formato": "tscn",
		"nodo": "/root/UniversalHost/RigUnit",
		"ruta_salida": "user://unbound/exports/rig_out.tscn",
	})
	_check("X3: Exporta TSCN con ResourceSaver",
		bool(r_exp_tscn.get("ok", false)) and FileAccess.file_exists("user://unbound/exports/rig_out.tscn"))

	var r_exp_fbx := _call("asset_export_resource", {
		"formato": "fbx",
		"nodo": "/root/UniversalHost/ObjCrate",
	})
	_check("X4: Rechaza exportación FBX con mensaje honesto",
		not bool(r_exp_fbx.get("ok", true)))
