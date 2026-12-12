class_name GodotBridgeFase2Visual
extends RefCounted
## Fase 2 (Opt-In) — Herramientas de shaders, materiales PBR, entorno y luces.
## PUENTE.md §4: shader_create, shader_set_param, material_create_pbr,
## material_set_param, material_assign_mesh, environment_setup, light_setup_shadows.

const _VisualFx = preload("res://addons/unbound/modules/visual_fx.gd")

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
    var built := _VisualFx.create_shader(codigo)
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

    var nombre_shader := String(args.get("nombre", "")).strip_edges()
    if nombre_shader == "" and ruta_shader != "":
        nombre_shader = ruta_shader.get_file().get_basename()
    var reg_shader: Dictionary = bridge.call("_registrar_recurso_en_cache", shader, nombre_shader)

    var ruta_mat := String(args.get("ruta_material", "")).strip_edges()
    var saved_mat_phys := ""
    var reg_mat: Dictionary = {}
    if ruta_mat != "" or bool(args.get("create_material", false)):
        var smat := ShaderMaterial.new()
        smat.shader = shader
        if ruta_mat != "":
            if not (ruta_mat.begins_with("res://") or ruta_mat.begins_with("user://unbound/")) or not ruta_mat.ends_with(".tres"):
                return _err("ruta_material debe terminar en .tres dentro de res:// o user://unbound/: %s" % ruta_mat)
            saved_mat_phys = String(bridge.call("_ruta_escritura", ruta_mat))
            DirAccess.make_dir_recursive_absolute(saved_mat_phys.get_base_dir())
            var err_s := ResourceSaver.save(smat, saved_mat_phys)
            if err_s != OK:
                return _err("ResourceSaver.save falló para ShaderMaterial: %s" % error_string(err_s))
            var reloaded_mat := load(saved_mat_phys) as ShaderMaterial
            if reloaded_mat == null or reloaded_mat.shader == null:
                return _err("verify falló: ShaderMaterial no re-cargó correctamente")
            smat = reloaded_mat
        var mat_name := ruta_mat.get_file().get_basename() if ruta_mat != "" else (nombre_shader + "_Mat" if nombre_shader != "" else "")
        reg_mat = bridge.call("_registrar_recurso_en_cache", smat, mat_name)

    var shader_id := String(reg_shader.get("id", ""))
    var mat_id := String(reg_mat.get("id", ""))
    return _ok({
        "id": shader_id,
        "ruta": ruta_shader if ruta_shader != "" else shader_id,
        "ruta_fisica": saved_shader_phys,
        "id_material": mat_id,
        "ruta_material": ruta_mat if ruta_mat != "" else mat_id,
        "en_cache": true,
        "lines": codigo.split("\n").size(),
    })


static func _find_material_in_subtree(node: Node) -> Material:
    if node is GeometryInstance3D:
        var geom := node as GeometryInstance3D
        if geom.material_override != null:
            return geom.material_override
        if geom is MeshInstance3D:
            var active := (geom as MeshInstance3D).get_active_material(0)
            if active != null:
                return active
    for c in node.get_children():
        var found := _find_material_in_subtree(c)
        if found != null:
            return found
    return null


static func _resolve_material(bridge: Node, args: Dictionary) -> Dictionary:
    var ruta_mat := String(args.get("ruta_material", args.get("material", args.get("material_id", "")))).strip_edges()
    if ruta_mat != "":
        var cached := bridge.call("_resolver_recurso_o_cache", ruta_mat) as Material
        if cached != null:
            var is_disk_path := (ruta_mat.begins_with("res://") or ruta_mat.begins_with("user://unbound/")) and ruta_mat.ends_with(".tres")
            var phys := String(bridge.call("_ruta_escritura", ruta_mat)) if is_disk_path else ""
            return { "ok": true, "material": cached, "save_path": phys }
        return { "ok": false, "error": "No se pudo cargar Material desde: %s" % ruta_mat }

    var nodo_path := String(args.get("nodo", "")).strip_edges()
    # Un id res_mem:// en 'nodo' es un recurso de caché, no un nodo del árbol.
    if ruta_mat == "" and nodo_path != "" and bool(bridge.call("_es_recurso_en_cache", nodo_path)):
        var cached_id := bridge.call("_resolver_recurso_o_cache", nodo_path) as Material
        if cached_id != null:
            return { "ok": true, "material": cached_id, "save_path": "" }

    if nodo_path != "":
        var node: Node = bridge.call("_resolver_nodo", nodo_path) as Node
        if node == null:
            var res_target := bridge.call("_resolver_recurso_o_cache", nodo_path) as Resource
            if res_target is Material:
                return { "ok": true, "material": res_target, "save_path": "" }
            if res_target is PrimitiveMesh and (res_target as PrimitiveMesh).material != null:
                return { "ok": true, "material": (res_target as PrimitiveMesh).material, "save_path": "" }
            if res_target is Mesh and (res_target as Mesh).get_surface_count() > 0:
                var smat := (res_target as Mesh).surface_get_material(0)
                if smat != null:
                    return { "ok": true, "material": smat, "save_path": "" }
            return { "ok": false, "error": "Nodo GeometryInstance3D no existe: %s" % nodo_path }
        var mat: Material = _find_material_in_subtree(node)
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
    var cfg := args.duplicate(true)
    var raw_albedo: Variant = args.get("albedo_color", args.get("albedo", args.get("color", null)))
    var raw_emission: Variant = args.get("emission_color", args.get("emission", null))
    if raw_emission != null and not cfg.has("emission_enabled"):
        cfg["emission_enabled"] = true
    var albedo: Variant = _parse_color(bridge, raw_albedo)
    var emission: Variant = _parse_color(bridge, raw_emission)
    var mat := _VisualFx.create_pbr_material(cfg, albedo, emission)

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

    var nombre_pedido := String(args.get("nombre", args.get("id", ""))).strip_edges()
    if nombre_pedido == "" and ruta != "":
        nombre_pedido = ruta.get_file().get_basename()
    var reg: Dictionary = bridge.call("_registrar_recurso_en_cache", mat, nombre_pedido, {})
    var cache_id := String(reg.get("id", ""))

    return _ok({
        "id": cache_id,
        "nombre": String(reg.get("nombre", "")),
        "ruta": ruta if ruta != "" else cache_id,
        "en_cache": true,
        "tipo": mat.get_class(),
        "albedo_color": _to_json(bridge, mat.albedo_color),
        "metallic": mat.metallic,
        "roughness": mat.roughness,
        "emission_enabled": mat.emission_enabled,
        "nota": "Material registrado en caché; usa su id res_mem:// en material_assign_mesh o node_set_property",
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


static func _apply_material_to_tree(node: Node, mat: Material, has_sidx: bool, sidx: int) -> int:
    var applied := 0
    if node is GeometryInstance3D:
        var geom := node as GeometryInstance3D
        if has_sidx and geom is MeshInstance3D:
            (geom as MeshInstance3D).set_surface_override_material(sidx, mat)
        else:
            geom.material_override = mat
        applied += 1
    for c in node.get_children():
        applied += _apply_material_to_tree(c, mat, has_sidx, sidx)
    return applied


static func _t_material_assign_mesh(bridge: Node, args: Dictionary) -> Dictionary:
    var node_path := String(args.get("nodo", args.get("mesh", ""))).strip_edges()
    var geom := bridge.get_tree().root.get_node_or_null(NodePath(node_path)) as GeometryInstance3D
    var mesh_obj: Mesh = null
    if geom == null and node_path != "":
        # El objetivo puede ser una Mesh en caché (res_mem://) en lugar de un nodo del árbol.
        var res_obj: Resource = bridge.call("_resolver_recurso_o_cache", node_path)
        if res_obj is Mesh:
            mesh_obj = res_obj as Mesh
        elif res_obj != null:
            return _err("'%s' es un recurso %s, no un nodo GeometryInstance3D ni una Mesh; pasa la ruta del nodo o el id res_mem:// de una malla" % [node_path, res_obj.get_class()])


    var mat: Material = null
    var mat_arg: Variant = args.get("material", null)
    if mat_arg == null:
        for alt_key in ["ruta_material", "material_id", "material_override", "id"]:
            var candidate := String(args.get(alt_key, "")).strip_edges()
            if candidate != "":
                mat_arg = candidate
                break

    if mat_arg is String:
        var mpath := String(mat_arg).strip_edges()
        var resolved_res := bridge.call("_resolver_recurso_o_cache", mpath) as Resource
        if resolved_res is Material:
            mat = resolved_res as Material
        elif resolved_res is Shader:
            var sm := ShaderMaterial.new()
            sm.shader = resolved_res as Shader
            mat = sm
    elif mat_arg is Dictionary:
        var md := mat_arg as Dictionary
        mat = _VisualFx.create_pbr_material(
            md,
            _parse_color(bridge, md.get("albedo_color", md.get("albedo", md.get("color", null)))),
            _parse_color(bridge, md.get("emission_color", md.get("emission", null)))
        )

    if mat == null and (
        args.has("albedo_color")
        or args.has("albedo")
        or args.has("color")
        or args.has("emission_color")
        or args.has("emission")
        or args.has("metallic")
        or args.has("roughness")
    ):
        var inline_cfg := args.duplicate(true)
        if (args.has("emission_color") or args.has("emission")) and not inline_cfg.has("emission_enabled"):
            inline_cfg["emission_enabled"] = true
        mat = _VisualFx.create_pbr_material(
            inline_cfg,
            _parse_color(bridge, args.get("albedo_color", args.get("albedo", args.get("color", null)))),
            _parse_color(bridge, args.get("emission_color", args.get("emission", null)))
        )

    if mat == null:
        return _err("No se pudo resolver ni crear el Material a asignar. Crea primero el material con material_create_pbr (devuelve id res_mem://) o resource_create%s" % bridge.call("_listar_ids_cache", 12))

    if mesh_obj != null:
        # Material a nivel de malla: afecta a todas las instancias que usen esta Mesh.
        mesh_obj.surface_set_material(0, mat)
        if mesh_obj.surface_get_material(0) != mat:
            return _err("verify falló: surface_set_material no coincidió en %s" % node_path)
        var instancias := _asignar_a_instancias_de_malla(bridge.get_tree().root, mesh_obj, mat)
        return _ok({
            "objetivo": node_path,
            "modo": "recurso_malla",
            "mesh_class": mesh_obj.get_class(),
            "material_class": mat.get_class(),
            "instancias_actualizadas": instancias,
        })

    if geom == null:
        return _err("El nodo GeometryInstance3D no existe: %s. Usa la ruta real del nodo (ej. /root/VertilSandbox/GroundMesh) o el id res_mem:// de una Mesh creada con resource_create%s" % [node_path, bridge.call("_listar_ids_cache", 12)])

    var has_sidx := args.has("surface_idx")
    var sidx := int(args.get("surface_idx", 0))
    var target_node: Node = bridge.call("_resolver_nodo", node_path) as Node
    if target_node != null:
        if target_node is GeometryInstance3D:
            var geom := target_node as GeometryInstance3D
            if has_sidx and geom is MeshInstance3D:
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
        var applied_count := _apply_material_to_tree(target_node, mat, has_sidx, sidx)
        if applied_count > 0:
            return _ok({
                "nodo": str(target_node.get_path()),
                "material_class": mat.get_class(),
                "applied_count": applied_count,
            })
        return _err("El nodo %s (%s) no es GeometryInstance3D ni contiene mallas hijas" % [node_path, target_node.get_class()])

    var target_res := bridge.call("_resolver_recurso_o_cache", node_path) as Resource
    if target_res is PrimitiveMesh:
        var pm := target_res as PrimitiveMesh
        pm.material = mat
        if pm.material != mat:
            return _err("verify falló: PrimitiveMesh.material no coincide")
        return _ok({
            "recurso": node_path,
            "material_class": mat.get_class(),
        })
    if target_res is Mesh:
        var m := target_res as Mesh
        if m.get_surface_count() > sidx and sidx >= 0:
            m.surface_set_material(sidx, mat)
            if m.surface_get_material(sidx) != mat:
                return _err("verify falló: Mesh surface material no coincide")
            return _ok({
                "recurso": node_path,
                "surface_idx": sidx,
                "material_class": mat.get_class(),
            })

    return _err("El nodo GeometryInstance3D no existe: %s" % node_path)


static func _asignar_a_instancias_de_malla(nodo: Node, mesh_obj: Mesh, mat: Material) -> int:
    var total := 0
    if nodo is MeshInstance3D and (nodo as MeshInstance3D).mesh == mesh_obj:
        (nodo as MeshInstance3D).material_override = mat
        total += 1
    for hijo in nodo.get_children():
        total += _asignar_a_instancias_de_malla(hijo, mesh_obj, mat)
    return total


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

    var we := _VisualFx.setup_environment(parent, name_str, cfg, top_col, hor_col)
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

    var light := _VisualFx.setup_light(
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
