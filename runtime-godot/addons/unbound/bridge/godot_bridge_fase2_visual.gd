class_name GodotBridgeFase2Visual
extends RefCounted
## Fase 2 (Opt-In) — Herramientas de shaders, materiales PBR, entorno y luces.
## PUENTE.md §4: shader_create, shader_set_param, material_create_pbr,
## material_set_param, material_assign_mesh, environment_setup, light_setup_shadows.

const VISUAL_TOOLS := [
    "shader_create",
    "shader_set_param",
    "material_create_pbr",
    "material_set_param",
    "material_assign_mesh",
    "environment_setup",
    "light_setup_shadows",
]


static func handles(herramienta: String) -> bool:
    return VISUAL_TOOLS.has(herramienta)


static func dispatch(bridge: Node, herramienta: String, args: Dictionary) -> Dictionary:
    match herramienta:
        "shader_create":
            return _t_shader_create(bridge, args)
        "shader_set_param":
            return _t_shader_set_param(bridge, args)
        "material_create_pbr":
            return _t_material_create_pbr(bridge, args)
        "material_set_param":
            return _t_material_set_param(bridge, args)
        "material_assign_mesh":
            return _t_material_assign_mesh(bridge, args)
        "environment_setup":
            return _t_environment_setup(bridge, args)
        "light_setup_shadows":
            return _t_light_setup_shadows(bridge, args)
        _:
            return { "handled": false }


static func _ok(evidencia: Variant, mutated := true) -> Dictionary:
    return {
        "handled": true,
        "ok": true,
        "error": null,
        "evidencia": evidencia,
        "mutated": mutated,
        "settings_mutated": false,
    }


static func _err(msg: String, evidencia: Variant = null) -> Dictionary:
    return {
        "handled": true,
        "ok": false,
        "error": msg,
        "evidencia": evidencia,
        "mutated": false,
        "settings_mutated": false,
    }


static func _to_variant(bridge: Node, val: Variant) -> Variant:
    return bridge.call("_a_variant", val)


static func _to_json(bridge: Node, val: Variant) -> Variant:
    return bridge.call("_a_json", val)


static func _parse_color(bridge: Node, val: Variant) -> Variant:
    if val == null:
        return null
    var v: Variant = _to_variant(bridge, val)
    if v is Color:
        return v
    if val is String:
        return Color.from_string(String(val), Color.WHITE)
    if val is Dictionary:
        var d := val as Dictionary
        if d.has("r") and d.has("g") and d.has("b"):
            return Color(float(d["r"]), float(d["g"]), float(d["b"]), float(d.get("a", 1.0)))
    return null


static func _parse_vec3(bridge: Node, val: Variant) -> Variant:
    if val == null:
        return null
    var v: Variant = _to_variant(bridge, val)
    if v is Vector3:
        return v
    if val is Dictionary:
        var d := val as Dictionary
        if d.has("x") and d.has("y") and d.has("z"):
            return Vector3(float(d["x"]), float(d["y"]), float(d["z"]))
    return null


static func _t_shader_create(bridge: Node, args: Dictionary) -> Dictionary:
    var codigo := String(args.get("codigo", ""))
    var built := UnboundVisualFx.create_shader(codigo)
    if not bool(built.get("ok", false)):
        return _err(String(built.get("error", "Error creando shader")), built)
    var shader := built["shader"] as Shader

    var ruta_shader := String(args.get("ruta", "")).strip_edges()
    var saved_shader_phys := ""
    if ruta_shader != "":
        if not (ruta_shader.begins_with("res://") or ruta_shader.begins_with("user://unbound/")) or not ruta_shader.ends_with(".gdshader"):
            return _err("ruta de shader debe terminar en .gdshader dentro de res:// o user://unbound/: %s" % ruta_shader)
        saved_shader_phys = String(bridge.call("_ruta_escritura", ruta_shader))
        DirAccess.make_dir_recursive_absolute(saved_shader_phys.get_base_dir())
        var f := FileAccess.open(saved_shader_phys, FileAccess.WRITE)
        if f == null:
            return _err("No se pudo escribir el shader en: %s" % saved_shader_phys)
        f.store_string(codigo)
        f.close()
        var reloaded := load(saved_shader_phys) as Shader
        if reloaded == null or reloaded.get_code().strip_edges() == "":
            return _err("verify falló: el .gdshader no re-cargó correctamente")
        shader = reloaded

    var ruta_mat := String(args.get("ruta_material", "")).strip_edges()
    var saved_mat_phys := ""
    if ruta_mat != "":
        if not (ruta_mat.begins_with("res://") or ruta_mat.begins_with("user://unbound/")) or not ruta_mat.ends_with(".tres"):
            return _err("ruta_material debe terminar en .tres dentro de res:// o user://unbound/: %s" % ruta_mat)
        var smat := ShaderMaterial.new()
        smat.shader = shader
        saved_mat_phys = String(bridge.call("_ruta_escritura", ruta_mat))
        DirAccess.make_dir_recursive_absolute(saved_mat_phys.get_base_dir())
        var err_s := ResourceSaver.save(smat, saved_mat_phys)
        if err_s != OK:
            return _err("ResourceSaver.save falló para ShaderMaterial: %s" % error_string(err_s))
        var reloaded_mat := load(saved_mat_phys) as ShaderMaterial
        if reloaded_mat == null or reloaded_mat.shader == null:
            return _err("verify falló: ShaderMaterial no re-cargó correctamente")

    return _ok({
        "ruta": ruta_shader,
        "ruta_fisica": saved_shader_phys,
        "ruta_material": ruta_mat,
        "lines": codigo.split("\n").size(),
    })


static func _resolve_material(bridge: Node, args: Dictionary) -> Dictionary:
    var ruta_mat := String(args.get("ruta_material", "")).strip_edges()
    if ruta_mat != "":
        var cached := bridge.call("_resolver_recurso_o_cache", ruta_mat) as Material
        if cached != null:
            var is_disk_path := (ruta_mat.begins_with("res://") or ruta_mat.begins_with("user://unbound/")) and ruta_mat.ends_with(".tres")
            var phys := String(bridge.call("_ruta_escritura", ruta_mat)) if is_disk_path else ""
            return { "ok": true, "material": cached, "save_path": phys }
        return { "ok": false, "error": "No se pudo cargar Material desde: %s" % ruta_mat }

    var nodo_path := String(args.get("nodo", "")).strip_edges()
    if nodo_path != "":
        var node := bridge.get_tree().root.get_node_or_null(NodePath(nodo_path)) as GeometryInstance3D
        if node == null:
            return { "ok": false, "error": "Nodo GeometryInstance3D no existe: %s" % nodo_path }
        var mat: Material = node.material_override
        if mat == null and node is MeshInstance3D:
            mat = (node as MeshInstance3D).get_active_material(0)
        if mat == null:
            return { "ok": false, "error": "El nodo no tiene Material asignado: %s" % nodo_path }
        return { "ok": true, "material": mat, "save_path": "" }

    return { "ok": false, "error": "Pasa 'ruta_material' o 'nodo'" }


static func _t_shader_set_param(bridge: Node, args: Dictionary) -> Dictionary:
    var res := _resolve_material(bridge, args)
    if not bool(res.get("ok", false)):
        return _err(String(res.get("error", "Material no encontrado")))
    var smat := res["material"] as ShaderMaterial
    if smat == null:
        return _err("El material resuelto no es ShaderMaterial")
    var param := String(args.get("parametro", "")).strip_edges()
    if param == "":
        return _err("Falta 'parametro'")
    var val: Variant = _to_variant(bridge, args.get("valor"))
    if val is Dictionary and (val as Dictionary).has("r"):
        val = _parse_color(bridge, val)
    smat.set_shader_parameter(StringName(param), val)
    var read_back: Variant = smat.get_shader_parameter(StringName(param))
    var save_path := String(res.get("save_path", ""))
    if save_path != "":
        ResourceSaver.save(smat, save_path)
    return _ok({
        "parametro": param,
        "valor": _to_json(bridge, read_back),
    })


static func _t_material_create_pbr(bridge: Node, args: Dictionary) -> Dictionary:
    var albedo: Variant = _parse_color(bridge, args.get("albedo_color", null))
    var emission: Variant = _parse_color(bridge, args.get("emission_color", null))
    var mat := UnboundVisualFx.create_pbr_material(args, albedo, emission)

    var ruta := String(args.get("ruta", "")).strip_edges()
    if ruta != "":
        if not (ruta.begins_with("res://") or ruta.begins_with("user://unbound/")) or not ruta.ends_with(".tres"):
            return _err("ruta de material PBR debe terminar en .tres dentro de res:// o user://unbound/: %s" % ruta)
        var phys := String(bridge.call("_ruta_escritura", ruta))
        DirAccess.make_dir_recursive_absolute(phys.get_base_dir())
        var err_s := ResourceSaver.save(mat, phys)
        if err_s != OK:
            return _err("ResourceSaver.save falló: %s" % error_string(err_s))
        var reloaded := load(phys) as StandardMaterial3D
        if reloaded == null:
            return _err("verify falló: StandardMaterial3D no re-cargó")
        mat = reloaded

    return _ok({
        "ruta": ruta,
        "tipo": mat.get_class(),
        "albedo_color": _to_json(bridge, mat.albedo_color),
        "metallic": mat.metallic,
        "roughness": mat.roughness,
        "emission_enabled": mat.emission_enabled,
    })


static func _t_material_set_param(bridge: Node, args: Dictionary) -> Dictionary:
    var res := _resolve_material(bridge, args)
    if not bool(res.get("ok", false)):
        return _err(String(res.get("error", "Material no encontrado")))
    var mat := res["material"] as StandardMaterial3D
    if mat == null:
        return _err("El material resuelto no es StandardMaterial3D")
    var prop := String(args.get("propiedad", "")).strip_edges()
    if prop == "":
        return _err("Falta 'propiedad'")
    var raw_val: Variant = args.get("valor")
    var val: Variant = _parse_color(bridge, raw_val) if prop.contains("color") or prop == "emission" else _to_variant(bridge, raw_val)
    if val == null:
        val = _to_variant(bridge, raw_val)
    mat.set(prop, val)
    var read_back: Variant = mat.get(prop)
    var save_path := String(res.get("save_path", ""))
    if save_path != "":
        ResourceSaver.save(mat, save_path)
    return _ok({
        "propiedad": prop,
        "valor": _to_json(bridge, read_back),
    })


static func _t_material_assign_mesh(bridge: Node, args: Dictionary) -> Dictionary:
    var node_path := String(args.get("nodo", "")).strip_edges()
    var geom := bridge.get_tree().root.get_node_or_null(NodePath(node_path)) as GeometryInstance3D
    if geom == null:
        return _err("El nodo GeometryInstance3D no existe: %s" % node_path)

    var mat: Material = null
    var mat_arg: Variant = args.get("material", null)
    if mat_arg == null and args.has("ruta_material") and String(args.get("ruta_material", "")).strip_edges() != "":
        mat_arg = String(args.get("ruta_material", "")).strip_edges()
    if mat_arg is String:
        var mpath := String(mat_arg).strip_edges()
        mat = bridge.call("_resolver_recurso_o_cache", mpath) as Material
    elif mat_arg is Dictionary:
        var md := mat_arg as Dictionary
        mat = UnboundVisualFx.create_pbr_material(
            md,
            _parse_color(bridge, md.get("albedo_color", null)),
            _parse_color(bridge, md.get("emission_color", null))
        )
    elif args.has("albedo_color") or args.has("emission_color") or args.has("metallic") or args.has("roughness"):
        mat = UnboundVisualFx.create_pbr_material(
            args,
            _parse_color(bridge, args.get("albedo_color", null)),
            _parse_color(bridge, args.get("emission_color", null))
        )

    if mat == null:
        return _err("No se pudo resolver o crear el Material a asignar")

    if args.has("surface_idx") and geom is MeshInstance3D:
        var sidx := int(args["surface_idx"])
        var mi := geom as MeshInstance3D
        mi.set_surface_override_material(sidx, mat)
        if mi.get_surface_override_material(sidx) != mat:
            return _err("verify falló: surface_override_material no coincide")
    else:
        geom.material_override = mat
        if geom.material_override != mat:
            return _err("verify falló: material_override no coincide")

    return _ok({
        "nodo": str(geom.get_path()),
        "material_class": mat.get_class(),
    })


static func _t_environment_setup(bridge: Node, args: Dictionary) -> Dictionary:
    var parent_path := String(args.get("padre", "/root")).strip_edges()
    var parent := bridge.get_tree().root.get_node_or_null(NodePath(parent_path))
    if parent == null:
        return _err("El nodo padre no existe: %s" % parent_path)
    var name_str := String(args.get("nombre", "WorldEnvironment")).strip_edges()
    if name_str == "":
        name_str = "WorldEnvironment"

    var top_col: Variant = _parse_color(bridge, args.get("sky_top_color", null))
    var hor_col: Variant = _parse_color(bridge, args.get("sky_horizon_color", null))
    var cfg := args.duplicate(true)
    if cfg.has("bg_color"):
        cfg["bg_color"] = _parse_color(bridge, cfg["bg_color"])

    var we := UnboundVisualFx.setup_environment(parent, name_str, cfg, top_col, hor_col)
    if not we.is_inside_tree() or we.environment == null:
        return _err("verify falló: WorldEnvironment sin Environment activo")

    return _ok({
        "ruta": str(we.get_path()),
        "background_mode": we.environment.background_mode,
        "fog_enabled": we.environment.fog_enabled,
        "glow_enabled": we.environment.glow_enabled,
    })


static func _t_light_setup_shadows(bridge: Node, args: Dictionary) -> Dictionary:
    var parent_path := String(args.get("padre", "/root")).strip_edges()
    var parent := bridge.get_tree().root.get_node_or_null(NodePath(parent_path))
    if parent == null:
        return _err("El nodo padre no existe: %s" % parent_path)
    var name_str := String(args.get("nombre", "MainLight")).strip_edges()
    if name_str == "":
        name_str = "MainLight"
    var tipo := String(args.get("tipo", "directional")).strip_edges()

    var light := UnboundVisualFx.setup_light(
        parent,
        name_str,
        tipo,
        args,
        _parse_color(bridge, args.get("color", null)),
        _parse_vec3(bridge, args.get("rotation_deg", null)),
        _parse_vec3(bridge, args.get("position", null))
    )
    if not light.is_inside_tree():
        return _err("verify falló: Light3D no quedó en el árbol")

    return _ok({
        "ruta": str(light.get_path()),
        "clase": light.get_class(),
        "shadow_enabled": light.shadow_enabled,
        "energy": light.light_energy,
    })
