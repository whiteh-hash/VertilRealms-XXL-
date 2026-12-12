extends Node
## Suite headless independiente para Fase 2 (§4 PUENTE.md):
## Prueba las 14 herramientas Opt-In de presentación y feedback, sus rechazos,
## semántica de hash_estado, limpieza de módulos y una escena showcase 3D real
## validada con test_run_design_checks + run_headless_test.

var _checks := 0
var _failures := 0
var _details: Array = []


func _ready() -> void:
    await get_tree().process_frame
    await _run_all()
    var report := { "pruebas": _checks, "fallos": _failures, "detalle": _details }
    print("REPORTE_FASE2_JSON:" + JSON.stringify(report))
    print("SUITE_FASE2: %d pruebas, %d fallos" % [_checks, _failures])
    get_tree().quit(1 if _failures > 0 else 0)


func _check(name: String, cond: bool, detail: String = "") -> void:
    _checks += 1
    if cond:
        print("  OK  [Fase2] ", name)
    else:
        _failures += 1
        _details.append({ "prueba": name, "detalle": detail })
        printerr("  FALLO  [Fase2] ", name, " — ", detail)


func _call(tool_name: String, args: Dictionary = {}) -> Dictionary:
    var parsed = JSON.parse_string(GodotBridge.dispatch_json(tool_name, JSON.stringify(args)))
    return parsed if parsed is Dictionary else { "ok": false, "error": "invalid json" }


func _call_async(tool_name: String, args: Dictionary = {}) -> Dictionary:
    var raw: String = await GodotBridge.dispatch_json_async(tool_name, JSON.stringify(args))
    var parsed = JSON.parse_string(raw)
    return parsed if parsed is Dictionary else { "ok": false, "error": "invalid json" }


func _run_all() -> void:
    print("== Suite Fase 2 — Presentación, Audio Espacial, Animación y Mallas (14 tools Opt-In) ==")
    _test_shaders_y_materiales()
    _test_entorno_y_luces()
    _test_animacion_y_particulas()
    _test_audio_espacial_y_sfx()
    _test_mallas_lod_y_presupuesto()
    await _test_showcase_escena_completa()
    _test_estatico_modulos_fase2()


func _test_shaders_y_materiales() -> void:
    print("-- Shaders y Materiales PBR")
    var host := Node3D.new()
    host.name = "Fase2VisualHost"
    get_tree().root.add_child(host)

    var mi := MeshInstance3D.new()
    mi.name = "MeshBox"
    mi.mesh = BoxMesh.new()
    host.add_child(mi)

    var shader_code := """shader_type spatial;
uniform vec4 tint : source_color = vec4(0.2, 0.7, 1.0, 1.0);
uniform float glow_power = 1.5;
void fragment() {
    ALBEDO = tint.rgb;
    EMISSION = tint.rgb * glow_power;
}
"""
    var h0 := String(_call("ping").get("hash_estado", ""))
    var r_sh := _call("shader_create", {
        "codigo": shader_code,
        "ruta": "res://generado/fase2_pulse.gdshader",
        "ruta_material": "res://generado/fase2_pulse_mat.tres",
    })
    _check("shader_create guarda .gdshader y .tres ShaderMaterial y muta hash_estado",
        r_sh.get("ok", false) and String(r_sh.get("hash_estado", "")) != h0)

    var r_sh_bad := _call("shader_create", { "codigo": "void fragment() { ALBEDO = vec3(1.0); }" })
    _check("shader_create rechaza shader sin shader_type válido", not r_sh_bad.get("ok", true))

    var r_sp := _call("shader_set_param", {
        "ruta_material": "res://generado/fase2_pulse_mat.tres",
        "parametro": "glow_power",
        "valor": 2.75,
    })
    _check("shader_set_param actualiza uniforme en ShaderMaterial y confirma lectura",
        r_sp.get("ok", false) and is_equal_approx(float(r_sp.get("evidencia", {}).get("valor", 0.0)), 2.75))

    var r_pbr := _call("material_create_pbr", {
        "ruta": "res://generado/fase2_pbr.tres",
        "albedo_color": { "$type": "Color", "r": 0.9, "g": 0.3, "b": 0.1, "a": 1.0 },
        "metallic": 0.85,
        "roughness": 0.25,
        "emission_enabled": true,
        "emission_color": { "r": 1.0, "g": 0.4, "b": 0.0, "a": 1.0 },
        "emission_energy": 1.8,
    })
    _check("material_create_pbr crea StandardMaterial3D con propiedades PBR verificadas",
        r_pbr.get("ok", false)
        and is_equal_approx(float(r_pbr.get("evidencia", {}).get("metallic", 0.0)), 0.85)
        and bool(r_pbr.get("evidencia", {}).get("emission_enabled", false)))

    var r_mset := _call("material_set_param", {
        "ruta_material": "res://generado/fase2_pbr.tres",
        "propiedad": "roughness",
        "valor": 0.12,
    })
    _check("material_set_param ajusta roughness y persiste",
        r_mset.get("ok", false) and is_equal_approx(float(r_mset.get("evidencia", {}).get("valor", 1.0)), 0.12))

    var r_assign := _call("material_assign_mesh", {
        "nodo": "/root/Fase2VisualHost/MeshBox",
        "material": "res://generado/fase2_pbr.tres",
        "surface_idx": 0,
    })
    _check("material_assign_mesh asigna material a MeshInstance3D y verifica",
        r_assign.get("ok", false) and mi.get_surface_override_material(0) != null)

    var r_assign_shader := _call("material_assign_mesh", {
        "nodo": "/root/Fase2VisualHost/MeshBox",
        "material": "res://generado/fase2_pulse_mat.tres",
    })
    _check("material_assign_mesh asigna material_override con ShaderMaterial",
        r_assign_shader.get("ok", false) and mi.material_override is ShaderMaterial)

    var r_sp_node := _call("shader_set_param", {
        "nodo": "/root/Fase2VisualHost/MeshBox",
        "parametro": "tint",
        "valor": { "r": 0.1, "g": 0.9, "b": 0.5, "a": 1.0 },
    })
    _check("shader_set_param sobre nodo en vivo actualiza color",
        r_sp_node.get("ok", false))

    var r_mem_pbr := _call("material_create_pbr", {
        "nombre": "ForestGroundMat",
        "albedo": { "$type": "Color", "r": 0.22, "g": 0.44, "b": 0.18, "a": 1.0 },
        "roughness": 0.88,
    })
    var r_mem_mesh := _call("resource_create", {
        "clase": "BoxMesh",
        "nombre": "GroundMesh",
        "propiedades": { "size": { "$type": "Vector3", "x": 4.0, "y": 0.5, "z": 4.0 } },
    })
    var r_assign_cached_mesh := _call("material_assign_mesh", {
        "nodo": "res_mem://GroundMesh",
        "material_id": "res_mem://ForestGroundMat",
    })
    var group_parent := Node3D.new()
    group_parent.name = "TreeGroup"
    var trunk := MeshInstance3D.new()
    trunk.name = "Trunk"
    trunk.mesh = CylinderMesh.new()
    group_parent.add_child(trunk)
    host.add_child(group_parent)
    var r_assign_group := _call("material_assign_mesh", {
        "nodo": "/root/Fase2VisualHost/TreeGroup",
        "material": "res_mem://StandardMaterial3D",
    })
    var r_set_alias := _call("node_set_property", {
        "ruta": "/root/Fase2VisualHost/MeshBox",
        "propiedad": "material_override",
        "valor": "res_mem://StandardMaterial3D",
    })
    _check("material_create_pbr en caché y material_assign_mesh soportan Mesh y grupos Node3D",
        bool(r_mem_pbr.get("ok", false))
        and String(r_mem_pbr.get("evidencia", {}).get("id", "")) == "res_mem://ForestGroundMat"
        and bool(r_mem_mesh.get("ok", false))
        and bool(r_assign_cached_mesh.get("ok", false))
        and bool(r_assign_group.get("ok", false))
        and int(r_assign_group.get("evidencia", {}).get("applied_count", 0)) >= 1
        and bool(r_set_alias.get("ok", false)))

    host.free()


func _test_entorno_y_luces() -> void:
    print("-- WorldEnvironment y Luces con sombras")
    var host := Node3D.new()
    host.name = "Fase2EnvHost"
    get_tree().root.add_child(host)

    var r_env := _call("environment_setup", {
        "padre": "/root/Fase2EnvHost",
        "nombre": "MainEnv",
        "background_mode": "sky",
        "sky_top_color": { "$type": "Color", "r": 0.1, "g": 0.2, "b": 0.45, "a": 1.0 },
        "sky_horizon_color": { "r": 0.6, "g": 0.75, "b": 0.9, "a": 1.0 },
        "fog_enabled": true,
        "fog_density": 0.02,
        "glow_enabled": true,
        "tonemap_mode": "aces",
    })
    var we := host.get_node_or_null("MainEnv") as WorldEnvironment
    _check("environment_setup crea WorldEnvironment con Sky, fog, glow y ACES",
        r_env.get("ok", false) and we != null and we.environment != null
        and we.environment.fog_enabled and we.environment.glow_enabled)

    var r_dir := _call("light_setup_shadows", {
        "padre": "/root/Fase2EnvHost",
        "nombre": "SunLight",
        "tipo": "directional",
        "energy": 1.5,
        "shadows": true,
        "rotation_deg": { "$type": "Vector3", "x": -45.0, "y": 30.0, "z": 0.0 },
    })
    var sun := host.get_node_or_null("SunLight") as DirectionalLight3D
    _check("light_setup_shadows crea DirectionalLight3D con sombras activas",
        r_dir.get("ok", false) and sun != null and sun.shadow_enabled)

    var r_omni := _call("light_setup_shadows", {
        "padre": "/root/Fase2EnvHost",
        "nombre": "TorchLight",
        "tipo": "omni",
        "energy": 2.2,
        "range": 12.0,
        "shadows": true,
        "position": { "x": 1.0, "y": 2.5, "z": -1.0 },
    })
    var omni := host.get_node_or_null("TorchLight") as OmniLight3D
    _check("light_setup_shadows crea OmniLight3D con rango y posición",
        r_omni.get("ok", false) and omni != null and is_equal_approx(omni.omni_range, 12.0))

    var r_ping := _call("ping", { "mensaje": "audit" })
    var capas: Array = r_ping.get("evidencia", {}).get("capas_activas", [])
    _check("ping confirma submódulos precargados y capas activas Fase 2/3",
        bool(r_ping.get("ok", false))
        and bool(r_ping.get("evidencia", {}).get("submodulos_precargados", false))
        and capas.has("fase2_visual") and capas.has("fase3_world"))

    var sun_path := "/root/Fase2EnvHost/SunLight"
    var r_alias_e := _call("node_set_property", { "ruta": sun_path, "propiedad": "energy", "valor": 1.85 })
    var r_alias_s := _call("node_set_property", { "ruta": sun_path, "propiedad": "shadows_enabled", "valor": true })
    var r_alias_m := _call("node_set_property", { "ruta": sun_path, "propiedad": "shadow_mode", "valor": "parallel_4_splits" })
    var r_alias_d := _call("node_set_property", { "ruta": sun_path, "propiedad": "shadow_max_distance", "valor": 140.0 })
    _check("node_set_property resuelve alias energy, shadows_enabled, shadow_mode y shadow_max_distance en DirectionalLight3D",
        bool(r_alias_e.get("ok", false)) and is_equal_approx(sun.light_energy, 1.85)
        and bool(r_alias_s.get("ok", false)) and sun.shadow_enabled
        and bool(r_alias_m.get("ok", false)) and sun.directional_shadow_mode == DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
        and bool(r_alias_d.get("ok", false)) and is_equal_approx(sun.directional_shadow_max_distance, 140.0))

    host.free()


func _test_animacion_y_particulas() -> void:
    print("-- Animación procedural y Partículas")
    var host := Node3D.new()
    host.name = "Fase2AnimHost"
    get_tree().root.add_child(host)

    var prop_target := Node3D.new()
    prop_target.name = "Coin"
    host.add_child(prop_target)

    var r_clip := _call("animation_add_clip", {
        "nodo": "/root/Fase2AnimHost/Coin",
        "nombre_clip": "spin",
        "duracion": 1.0,
        "loop": true,
        "tracks": [
            {
                "node_path": ".",
                "property": "rotation_degrees",
                "keys": [
                    { "time": 0.0, "value": { "$type": "Vector3", "x": 0.0, "y": 0.0, "z": 0.0 } },
                    { "time": 1.0, "value": { "$type": "Vector3", "x": 0.0, "y": 360.0, "z": 0.0 } },
                ],
            },
        ],
    })
    var ap := prop_target.get_node_or_null("AnimationPlayer") as AnimationPlayer
    _check("animation_add_clip crea AnimationPlayer y clip con keyframes",
        r_clip.get("ok", false) and ap != null and ap.has_animation(&"spin"))

    var r_play := _call("animation_play_control", {
        "nodo": "/root/Fase2AnimHost/Coin/AnimationPlayer",
        "accion": "play",
        "clip": "spin",
        "speed": 1.5,
    })
    var r_seek := _call("animation_play_control", {
        "nodo": "/root/Fase2AnimHost/Coin/AnimationPlayer",
        "accion": "seek",
        "clip": "spin",
        "time": 0.5,
    })
    var r_stop := _call("animation_play_control", {
        "nodo": "/root/Fase2AnimHost/Coin/AnimationPlayer",
        "accion": "stop",
    })
    var r_bad_act := _call("animation_play_control", {
        "nodo": "/root/Fase2AnimHost/Coin/AnimationPlayer",
        "accion": "invalid_cmd",
    })
    _check("animation_play_control ejecuta play/seek/stop y rechaza acción desconocida",
        r_play.get("ok", false) and bool(r_play.get("evidencia", {}).get("playing", false))
        and r_seek.get("ok", false) and is_equal_approx(float(r_seek.get("evidencia", {}).get("position", 0.0)), 0.5)
        and r_stop.get("ok", false) and not bool(r_stop.get("evidencia", {}).get("playing", true))
        and not r_bad_act.get("ok", true))

    var r_pcpu := _call("particles_emit_setup", {
        "padre": "/root/Fase2AnimHost",
        "nombre": "TrailCPU",
        "mode": "3d_cpu",
        "amount": 24,
        "lifetime": 0.6,
        "emitting": true,
        "color": { "$type": "Color", "r": 0.2, "g": 0.8, "b": 1.0, "a": 1.0 },
    })
    var r_pgpu := _call("particles_emit_setup", {
        "padre": "/root/Fase2AnimHost",
        "nombre": "SparksGPU",
        "mode": "3d_gpu",
        "amount": 16,
        "emitting": false,
    })
    var r_p2d := _call("particles_emit_setup", {
        "padre": "/root/Fase2AnimHost",
        "nombre": "Burst2D",
        "mode": "2d_cpu",
        "amount": 12,
        "one_shot": true,
    })
    _check("particles_emit_setup crea CPUParticles3D, GPUParticles3D y CPUParticles2D",
        r_pcpu.get("ok", false) and String(r_pcpu.get("evidencia", {}).get("clase", "")) == "CPUParticles3D"
        and r_pgpu.get("ok", false) and String(r_pgpu.get("evidencia", {}).get("clase", "")) == "GPUParticles3D"
        and r_p2d.get("ok", false) and String(r_p2d.get("evidencia", {}).get("clase", "")) == "CPUParticles2D")

    host.free()


func _test_audio_espacial_y_sfx() -> void:
    print("-- Audio 2D/3D y SFX acoplado a señales")
    var host := Node3D.new()
    host.name = "Fase2AudioHost"
    get_tree().root.add_child(host)

    var r_a3d := _call("audio_play_2d3d", {
        "padre": "/root/Fase2AudioHost",
        "nombre": "EngineHum",
        "dimension": "3d",
        "bus": "SFX",
        "synthetic_tone": true,
        "max_distance": 25.0,
        "position": { "$type": "Vector3", "x": 2.0, "y": 1.0, "z": 0.0 },
        "autoplay_now": true,
    })
    var r_a2d := _call("audio_play_2d3d", {
        "padre": "/root/Fase2AudioHost",
        "nombre": "HudWhoosh",
        "dimension": "2d",
        "bus": "UI",
        "synthetic_tone": true,
    })
    var r_abad := _call("audio_play_2d3d", {
        "padre": "/root/Fase2AudioHost",
        "nombre": "Bad",
        "dimension": "3d",
        "bus": "NoSuchBus",
    })
    _check("audio_play_2d3d crea AudioStreamPlayer3D/2D y rechaza bus inexistente",
        r_a3d.get("ok", false) and bool(r_a3d.get("evidencia", {}).get("has_stream", false))
        and r_a2d.get("ok", false) and String(r_a2d.get("evidencia", {}).get("bus", "")) == "UI"
        and not r_abad.get("ok", true))

    var btn := Button.new()
    btn.name = "TriggerBtn"
    host.add_child(btn)

    var r_sfx := _call("audio_attach_sfx", {
        "emisor": "/root/Fase2AudioHost/TriggerBtn",
        "senal": "pressed",
        "nombre": "ClickSfx",
        "bus": "UI",
        "synthetic_tone": true,
    })
    var found_conn := false
    for c in btn.get_signal_connection_list("pressed"):
        var cb: Callable = c.get("callable")
        if cb.get_object() != null and cb.get_object().name == "ClickSfx":
            found_conn = true
            break
    btn.pressed.emit()
    _check("audio_attach_sfx conecta señal pressed -> player.play() y emite sin errores",
        r_sfx.get("ok", false) and found_conn)

    var bag := UnboundStatBag.new()
    bag.name = "SignalBag"
    bag.define_stat("coins", 0)
    host.add_child(bag)
    var r_sfx_multi := _call("audio_attach_sfx", {
        "emisor": "/root/Fase2AudioHost/SignalBag",
        "senal": "stat_changed",
        "nombre": "CoinChime",
        "bus": "SFX",
        "dimension": "3d",
        "synthetic_tone": true,
    })
    bag.set_stat("coins", 1)
    _check("audio_attach_sfx soporta señales con múltiples argumentos (stat_changed + unbind)",
        bool(r_sfx_multi.get("ok", false)) and bag.get_signal_connection_list("stat_changed").size() >= 1)

    host.free()


func _test_mallas_lod_y_presupuesto() -> void:
    print("-- LOD de mallas y validación de presupuesto móvil")
    var host := Node3D.new()
    host.name = "Fase2MeshHost"
    get_tree().root.add_child(host)

    var low_box := MeshInstance3D.new()
    low_box.name = "CrateMesh"
    low_box.mesh = BoxMesh.new()
    host.add_child(low_box)

    var r_lod := _call("mesh_lod_generate", {
        "nodo": "/root/Fase2MeshHost/CrateMesh",
        "begin": 2.0,
        "end": 45.0,
        "fade_margin": 3.0,
        "fade_mode": "self",
        "lod_bias": 1.25,
    })
    _check("mesh_lod_generate configura visibility_range y lod_bias en MeshInstance3D",
        r_lod.get("ok", false)
        and is_equal_approx(low_box.visibility_range_begin, 2.0)
        and is_equal_approx(low_box.visibility_range_end, 45.0)
        and is_equal_approx(low_box.lod_bias, 1.25))

    var h_before := String(_call("ping").get("hash_estado", ""))
    var r_val_ok := _call("mesh_import_validate", {
        "nodo": "/root/Fase2MeshHost",
        "budget_triangles": 500,
        "require_normals": true,
    })
    var h_after := String(_call("ping").get("hash_estado", ""))
    _check("mesh_import_validate verifica triángulos/normales en presupuesto sin mutar hash_estado",
        r_val_ok.get("ok", false)
        and int(r_val_ok.get("evidencia", {}).get("total_triangles", 0)) > 0
        and h_before == h_after)

    var heavy := MeshInstance3D.new()
    heavy.name = "HeavySphere"
    var sph := SphereMesh.new()
    sph.radial_segments = 64
    sph.rings = 32
    heavy.mesh = sph
    host.add_child(heavy)

    var r_val_over := _call("mesh_import_validate", {
        "nodo": "/root/Fase2MeshHost",
        "budget_triangles": 100,
    })
    _check("mesh_import_validate rechaza cuando el conteo de triángulos supera el presupuesto",
        not r_val_over.get("ok", true)
        and int(r_val_over.get("evidencia", {}).get("total_triangles", 0)) > 100)

    host.free()


func _test_showcase_escena_completa() -> void:
    print("-- Showcase Fase 2 (Capa 0 + UnboundCore + Opt-In Fase 1/2)")
    UnboundCore.flow.reset()
    UnboundCore.events.clear()
    UnboundCore.quality.set_adaptive_enabled(false)

    var root := Node3D.new()
    root.name = "Fase2Showcase"
    get_tree().root.add_child(root)

    # 1. Servicios Base Universales (Capa 1)
    _call("flow_state_register", { "state_id": "showcase_running" })
    _call("flow_go", { "state_id": "showcase_running" })
    _call("audio_buses_setup", { "ensure_defaults": true, "volumes": { "SFX": 0.9 } })
    _call("quality_profile_configure", { "profile": "medium" })

    # 2. Geometría de pista, jugador y moneda
    var track := MeshInstance3D.new()
    track.name = "TrackFloor"
    var track_mesh := BoxMesh.new()
    track_mesh.size = Vector3(8.0, 0.4, 40.0)
    track.mesh = track_mesh
    track.position = Vector3(0.0, -0.2, 0.0)
    root.add_child(track)

    var player := MeshInstance3D.new()
    player.name = "RunnerCube"
    player.mesh = BoxMesh.new()
    player.position = Vector3(0.0, 0.6, 0.0)
    root.add_child(player)

    var coin := MeshInstance3D.new()
    coin.name = "EnergyOrb"
    coin.mesh = SphereMesh.new()
    coin.position = Vector3(0.0, 1.0, -5.0)
    root.add_child(coin)

    # 3. Presentación Fase 2 (Entorno, Luz con sombras, Materiales PBR, Shader, Animación, Partículas, Audio 3D, LOD)
    var r_env := _call("environment_setup", {
        "padre": "/root/Fase2Showcase",
        "nombre": "WorldEnv",
        "background_mode": "sky",
        "glow_enabled": true,
        "fog_enabled": true,
        "tonemap_mode": "aces",
    })
    var r_light := _call("light_setup_shadows", {
        "padre": "/root/Fase2Showcase",
        "nombre": "KeyLight",
        "tipo": "directional",
        "shadows": true,
        "energy": 1.3,
        "rotation_deg": { "$type": "Vector3", "x": -50.0, "y": 25.0, "z": 0.0 },
    })
    var r_mat_p := _call("material_assign_mesh", {
        "nodo": "/root/Fase2Showcase/RunnerCube",
        "material": {
            "albedo_color": { "r": 0.15, "g": 0.85, "b": 0.95, "a": 1.0 },
            "metallic": 0.7,
            "roughness": 0.2,
            "emission_enabled": true,
            "emission_color": { "r": 0.1, "g": 0.7, "b": 0.9, "a": 1.0 },
            "emission_energy": 1.2,
        },
    })
    var r_sh_c := _call("shader_create", {
        "codigo": "shader_type spatial;\nuniform float pulse = 2.0;\nvoid fragment() { ALBEDO = vec3(1.0, 0.8, 0.1); EMISSION = ALBEDO * pulse; }\n",
        "ruta": "res://generado/showcase_coin.gdshader",
        "ruta_material": "res://generado/showcase_coin.tres",
    })
    var r_mat_c := _call("material_assign_mesh", {
        "nodo": "/root/Fase2Showcase/EnergyOrb",
        "material": "res://generado/showcase_coin.tres",
    })
    var r_anim := _call("animation_add_clip", {
        "nodo": "/root/Fase2Showcase/EnergyOrb",
        "nombre_clip": "float_spin",
        "duracion": 1.2,
        "loop": true,
        "tracks": [
            {
                "node_path": ".",
                "property": "rotation_degrees",
                "keys": [
                    { "time": 0.0, "value": { "$type": "Vector3", "x": 0.0, "y": 0.0, "z": 0.0 } },
                    { "time": 1.2, "value": { "$type": "Vector3", "x": 0.0, "y": 360.0, "z": 0.0 } },
                ],
            },
        ],
    })
    var r_play := _call("animation_play_control", {
        "nodo": "/root/Fase2Showcase/EnergyOrb/AnimationPlayer",
        "accion": "play",
        "clip": "float_spin",
    })
    var r_part := _call("particles_emit_setup", {
        "padre": "/root/Fase2Showcase/RunnerCube",
        "nombre": "BoostTrail",
        "mode": "3d_cpu",
        "amount": 20,
        "emitting": true,
    })
    var r_aud := _call("audio_play_2d3d", {
        "padre": "/root/Fase2Showcase/RunnerCube",
        "nombre": "EngineLoop3D",
        "dimension": "3d",
        "bus": "SFX",
        "synthetic_tone": true,
    })
    var r_lod := _call("mesh_lod_generate", {
        "nodo": "/root/Fase2Showcase/EnergyOrb",
        "begin": 0.0,
        "end": 60.0,
        "lod_bias": 1.0,
    })

    # 4. Bloques Opt-In Fase 1 integrados en la escena
    var r_cam := _call("camera_rig_attach", {
        "padre": "/root/Fase2Showcase",
        "nombre": "FollowCam",
        "config": {
            "mode": "3d_follow",
            "target": "/root/Fase2Showcase/RunnerCube",
            "offset3d": { "x": 0.0, "y": 3.5, "z": 5.5 },
        },
    })
    var r_bag := _call("stat_bag_attach", {
        "padre": "/root/Fase2Showcase",
        "nombre": "RunnerStats",
        "stats": { "distance": 0, "coins": 0 },
    })
    var r_hud := _call("ui_template_build", {
        "template": "hud",
        "padre": "/root/Fase2Showcase",
        "config": { "items": [{ "id": "coins", "label": "Orbs", "initial": "0" }] },
    })

    var r_budget := _call("mesh_import_validate", {
        "nodo": "/root/Fase2Showcase",
        "budget_triangles": 15000,
        "require_normals": true,
    })

    var showcase_built: bool = bool(r_env.get("ok", false)) and bool(r_light.get("ok", false)) \
        and bool(r_mat_p.get("ok", false)) and bool(r_sh_c.get("ok", false)) and bool(r_mat_c.get("ok", false)) \
        and bool(r_anim.get("ok", false)) and bool(r_play.get("ok", false)) and bool(r_part.get("ok", false)) \
        and bool(r_aud.get("ok", false)) and bool(r_lod.get("ok", false)) \
        and bool(r_cam.get("ok", false)) and bool(r_bag.get("ok", false)) and bool(r_hud.get("ok", false)) \
        and bool(r_budget.get("ok", false))
    _check("Showcase Fase 2 ensambla todos los módulos Opt-In dentro del presupuesto móvil", showcase_built)

    # Marcar owners recursivamente para que PackedScene.pack() guarde la jerarquía completa
    _set_owners_recursive(root, root)
    var r_save := _call("resource_save", {
        "ruta": "res://generado/fase2_showcase.tscn",
        "nodo": "/root/Fase2Showcase",
    })
    _check("resource_save guarda res://generado/fase2_showcase.tscn", r_save.get("ok", false))

    root.free()

    var r_checks := _call("test_run_design_checks", {
        "scene": "res://generado/fase2_showcase.tscn",
        "checks": [
            { "type": "node_exists", "node": "WorldEnv" },
            { "type": "node_exists", "node": "KeyLight" },
            { "type": "property_equals", "node": "KeyLight", "property": "shadow_enabled", "equals": true },
            { "type": "node_exists", "node": "RunnerCube/BoostTrail" },
            { "type": "node_exists", "node": "RunnerCube/EngineLoop3D" },
            { "type": "node_exists", "node": "EnergyOrb/AnimationPlayer" },
            { "type": "node_exists", "node": "FollowCam" },
            { "type": "node_exists", "node": "RunnerStats" },
        ],
    })
    _check("test_run_design_checks valida 8 nodos/propiedades de la escena showcase Fase 2",
        r_checks.get("ok", false) and int(r_checks.get("evidencia", {}).get("passed", 0)) == 8)

    var r_hl := await _call_async("run_headless_test", {
        "escena": "res://generado/fase2_showcase.tscn",
        "segundos": 0.4,
    })
    _check("run_headless_test ejecuta fase2_showcase.tscn sin errores", r_hl.get("ok", false))

    UnboundCore.flow.reset()
    UnboundCore.events.clear()
    Engine.max_fps = 0


func _set_owners_recursive(node: Node, owner_root: Node) -> void:
    for c in node.get_children():
        c.owner = owner_root
        _set_owners_recursive(c, owner_root)


func _test_estatico_modulos_fase2() -> void:
    print("-- Verificación estática de módulos Fase 2")
    var mod_dir := "res://addons/unbound/modules"
    var files := ["visual_fx.gd", "animation_fx.gd", "spatial_audio_fx.gd", "mesh_pipeline_fx.gd"]
    var forbidden := ["OS.execute", "HTTPRequest", "Expression", "Marshalls", "WebSocketPeer"]
    for fname in files:
        var exists := FileAccess.file_exists(mod_dir + "/" + fname)
        var src := FileAccess.get_file_as_string(mod_dir + "/" + fname) if exists else ""
        var bad: Array = []
        for f in forbidden:
            if src.contains(f):
                bad.append(f)
        _check("%s existe y está libre de APIs prohibidas" % fname, exists and bad.is_empty(), str(bad))
