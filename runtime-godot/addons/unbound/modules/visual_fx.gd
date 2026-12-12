class_name UnboundVisualFx
extends RefCounted
## VisualFx (Fase 2 Opt-In) — Helpers agnósticos para shaders, materiales PBR,
## WorldEnvironment, luces con sombras y partículas.

const VALID_SHADER_TYPES := ["spatial", "canvas_item", "particles", "sky", "fog"]


static func create_shader(codigo: String) -> Dictionary:
    var src := codigo.strip_edges()
    if src == "":
        return { "ok": false, "error": "El código del shader está vacío" }
    var has_valid_type := false
    for st in VALID_SHADER_TYPES:
        if src.contains("shader_type " + st):
            has_valid_type = true
            break
    if not has_valid_type:
        return { "ok": false, "error": "El shader debe declarar un shader_type válido (spatial, canvas_item, particles, sky, fog)" }

    var shader := Shader.new()
    shader.code = codigo
    if shader.get_code().strip_edges() == "":
        return { "ok": false, "error": "Shader vacío tras asignar código" }
    return { "ok": true, "shader": shader }


static func create_pbr_material(cfg: Dictionary, albedo_color: Variant = null, emission_color: Variant = null) -> StandardMaterial3D:
    var mat := StandardMaterial3D.new()
    if albedo_color is Color:
        mat.albedo_color = albedo_color
    mat.metallic = clampf(float(cfg.get("metallic", 0.0)), 0.0, 1.0)
    mat.roughness = clampf(float(cfg.get("roughness", 0.7)), 0.0, 1.0)

    if bool(cfg.get("emission_enabled", false)):
        mat.emission_enabled = true
        if emission_color is Color:
            mat.emission = emission_color
        mat.emission_energy_multiplier = maxf(0.0, float(cfg.get("emission_energy", 1.0)))

    var cull := String(cfg.get("cull_mode", "back")).to_lower()
    match cull:
        "disabled":
            mat.cull_mode = BaseMaterial3D.CULL_DISABLED
        "front":
            mat.cull_mode = BaseMaterial3D.CULL_FRONT
        _:
            mat.cull_mode = BaseMaterial3D.CULL_BACK

    var transparency := String(cfg.get("transparency", "disabled")).to_lower()
    if transparency == "alpha":
        mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    elif transparency == "alpha_scissor":
        mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
    return mat


static func setup_environment(parent: Node, name_str: String, cfg: Dictionary, top_col: Variant, horizon_col: Variant) -> WorldEnvironment:
    var existing := parent.get_node_or_null(NodePath(name_str)) as WorldEnvironment
    var we := existing if existing != null else WorldEnvironment.new()
    if existing == null:
        we.name = name_str
        parent.add_child(we)

    var env := we.environment if we.environment != null else Environment.new()
    var bg_mode := String(cfg.get("background_mode", "sky")).to_lower()
    var resolved_horizon := Color(0.604, 0.773, 0.894, 1.0)
    match bg_mode:
        "color":
            env.background_mode = Environment.BG_COLOR
            if cfg.get("bg_color") is Color:
                env.background_color = cfg["bg_color"]
        "clear_color":
            env.background_mode = Environment.BG_CLEAR_COLOR
        _:
            env.background_mode = Environment.BG_SKY
            var sky := Sky.new()
            var sky_mat := ProceduralSkyMaterial.new()
            sky_mat.sky_top_color = top_col if top_col is Color else Color(0.145, 0.388, 0.659, 1.0)
            resolved_horizon = horizon_col if horizon_col is Color else Color(0.604, 0.773, 0.894, 1.0)
            sky_mat.sky_horizon_color = resolved_horizon
            sky_mat.sky_curve = clampf(float(cfg.get("sky_curve", 0.18)), 0.01, 2.0)
            sky_mat.sky_energy_multiplier = clampf(float(cfg.get("sky_energy", 1.05)), 0.1, 4.0)
            sky_mat.ground_bottom_color = Color(0.114, 0.161, 0.110, 1.0)
            sky_mat.ground_horizon_color = resolved_horizon.darkened(0.28) if horizon_col is Color else Color(0.373, 0.471, 0.384, 1.0)
            sky_mat.ground_curve = 0.06
            sky_mat.sun_angle_max = 28.0
            sky_mat.sun_curve = 0.12
            sky.sky_material = sky_mat
            env.sky = sky

    env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY if env.background_mode == Environment.BG_SKY else Environment.AMBIENT_SOURCE_BG
    env.ambient_light_sky_contribution = clampf(float(cfg.get("ambient_sky_contribution", 0.75)), 0.0, 1.0)
    env.ambient_light_energy = clampf(float(cfg.get("ambient_energy", 0.58)), 0.0, 4.0)
    env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY if env.background_mode == Environment.BG_SKY else Environment.REFLECTION_SOURCE_BG
    env.fog_enabled = bool(cfg.get("fog_enabled", false))
    env.fog_density = clampf(float(cfg.get("fog_density", 0.0045)), 0.0, 1.0)
    env.fog_light_color = resolved_horizon.lerp(Color(0.76, 0.86, 0.94, 1.0), 0.35)
    env.fog_light_energy = 0.92
    env.fog_sun_scatter = 0.25
    env.fog_sky_affect = 0.32
    env.glow_enabled = bool(cfg.get("glow_enabled", false))
    env.glow_intensity = clampf(float(cfg.get("glow_intensity", 0.28)), 0.0, 4.0)
    env.glow_bloom = 0.08
    env.glow_hdr_threshold = 1.05
    var tm := String(cfg.get("tonemap_mode", "aces")).to_lower()
    match tm:
        "linear":
            env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
        "reinhardt":
            env.tonemap_mode = Environment.TONE_MAPPER_REINHARDT
        "filmic":
            env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
        _:
            env.tonemap_mode = Environment.TONE_MAPPER_ACES
    env.tonemap_exposure = clampf(float(cfg.get("exposure", 1.05)), 0.2, 4.0)
    we.environment = env
    return we


static func setup_light(parent: Node, name_str: String, tipo: String, cfg: Dictionary, light_color: Variant, rot_deg: Variant, pos: Variant) -> Light3D:
    var existing := parent.get_node_or_null(NodePath(name_str)) as Light3D
    var light: Light3D = existing
    if light == null:
        match tipo.to_lower():
            "omni":
                light = OmniLight3D.new()
            "spot":
                light = SpotLight3D.new()
            _:
                light = DirectionalLight3D.new()
        light.name = name_str
        parent.add_child(light)

    if light_color is Color:
        light.light_color = light_color
    elif light is DirectionalLight3D:
        light.light_color = Color(1.0, 0.95, 0.86, 1.0)
    light.light_energy = maxf(0.0, float(cfg.get("energy", 1.25)))
    light.shadow_enabled = bool(cfg.get("shadows", true))
    light.shadow_bias = clampf(float(cfg.get("shadow_bias", 0.035)), 0.0, 2.0)
    light.shadow_normal_bias = clampf(float(cfg.get("shadow_normal_bias", 1.4)), 0.0, 10.0)
    light.shadow_blur = clampf(float(cfg.get("shadow_blur", 1.35)), 0.0, 8.0)
    if light is DirectionalLight3D:
        var dir := light as DirectionalLight3D
        dir.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
        dir.directional_shadow_blend_splits = true
        dir.directional_shadow_max_distance = clampf(float(cfg.get("shadow_max_distance", 160.0)), 20.0, 1000.0)
    if rot_deg is Vector3:
        light.rotation_degrees = rot_deg
    if pos is Vector3:
        light.position = pos
    if light is OmniLight3D and cfg.has("range"):
        (light as OmniLight3D).omni_range = maxf(0.1, float(cfg["range"]))
    elif light is SpotLight3D:
        var spot := light as SpotLight3D
        if cfg.has("range"):
            spot.spot_range = maxf(0.1, float(cfg["range"]))
        if cfg.has("angle"):
            spot.spot_angle = clampf(float(cfg["angle"]), 1.0, 89.0)
    return light


static func setup_particles(parent: Node, name_str: String, mode: String, cfg: Dictionary, pos: Variant, color: Variant) -> Node:
    var existing := parent.get_node_or_null(NodePath(name_str))
    if existing != null:
        parent.remove_child(existing)
        existing.free()

    var amount := maxi(1, int(cfg.get("amount", 16)))
    var lifetime := maxf(0.05, float(cfg.get("lifetime", 1.0)))
    var one_shot := bool(cfg.get("one_shot", false))
    var emitting := bool(cfg.get("emitting", true))
    var explosiveness := clampf(float(cfg.get("explosiveness", 0.0)), 0.0, 1.0)

    match mode.to_lower():
        "2d_cpu":
            var p2 := CPUParticles2D.new()
            p2.name = name_str
            p2.amount = amount
            p2.lifetime = lifetime
            p2.one_shot = one_shot
            p2.explosiveness = explosiveness
            p2.emitting = emitting
            if color is Color:
                p2.color = color
            if pos is Vector2:
                p2.position = pos
            parent.add_child(p2)
            return p2
        "3d_gpu":
            var g3 := GPUParticles3D.new()
            g3.name = name_str
            g3.amount = amount
            g3.lifetime = lifetime
            g3.one_shot = one_shot
            g3.explosiveness = explosiveness
            g3.emitting = emitting
            var pm := ParticleProcessMaterial.new()
            if color is Color:
                pm.color = color
            g3.process_material = pm
            var mesh := BoxMesh.new()
            mesh.size = Vector3(0.15, 0.15, 0.15)
            g3.draw_pass_1 = mesh
            if pos is Vector3:
                g3.position = pos
            parent.add_child(g3)
            return g3
        _:
            var c3 := CPUParticles3D.new()
            c3.name = name_str
            c3.amount = amount
            c3.lifetime = lifetime
            c3.one_shot = one_shot
            c3.explosiveness = explosiveness
            c3.emitting = emitting
            var mesh := BoxMesh.new()
            mesh.size = Vector3(0.15, 0.15, 0.15)
            c3.mesh = mesh
            if color is Color:
                c3.color = color
            if pos is Vector3:
                c3.position = pos
            parent.add_child(c3)
            return c3
