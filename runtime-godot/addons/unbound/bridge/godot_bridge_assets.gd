class_name GodotBridgeAssets
extends RefCounted
## Fase 5 Bloque B — Herramientas de importación glTF/PBR/HDRI, presupuesto móvil
## y registro de licencias CC0/CC-BY (plan.md §10, PUENTE.md §4).

const _Universal = preload("res://addons/unbound/bridge/godot_bridge_universal.gd")

const ASSET_TOOLS := [
    "asset_import_gltf",
    "asset_apply_pbr_maps",
    "asset_apply_hdri",
    "asset_validate_budget",
    "asset_register_license",
    "store_cache_list",
]

const LICENSES_MANIFEST_PATH := "user://unbound/assets/licenses.json"
const CACHE_ASSETS_DIR := "user://unbound/assets"
const DEFAULT_TRIANGLE_BUDGET := 25000


static func handles(herramienta: String) -> bool:
    return ASSET_TOOLS.has(herramienta)


static func dispatch(bridge: Node, herramienta: String, args: Dictionary) -> Dictionary:
    match herramienta:
        "asset_import_gltf":
            return _t_asset_import_gltf(bridge, args)
        "asset_apply_pbr_maps":
            return _t_asset_apply_pbr_maps(bridge, args)
        "asset_apply_hdri":
            return _t_asset_apply_hdri(bridge, args)
        "asset_validate_budget":
            return _t_asset_validate_budget(bridge, args)
        "asset_register_license":
            return _t_asset_register_license(args)
        "store_cache_list":
            return _t_store_cache_list(args)
        _:
            return { "handled": false }


static func _ok(evidencia: Variant, mutated := false) -> Dictionary:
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


static func _resolver_ruta_lectura(bridge: Node, ruta: String) -> String:
    var clean := String(ruta).strip_edges()
    if clean == "":
        return ""
    if FileAccess.file_exists(clean) or ResourceLoader.exists(clean):
        return clean
    if clean.begins_with("res://"):
        var mirror := "user://unbound" + clean.substr(5)
        if FileAccess.file_exists(mirror) or ResourceLoader.exists(mirror):
            return mirror
        var phys := String(bridge.call("_ruta_escritura", clean))
        if FileAccess.file_exists(phys) or ResourceLoader.exists(phys):
            return phys
    return ""


static func _license_allowed(license_str: String) -> bool:
    var norm := license_str.strip_edges().to_upper()
    if norm == "":
        return false
    if norm.contains("NC") or norm.contains("ND") or norm.contains("PERSONAL") or norm.contains("PROPRIETARY"):
        return false
    return norm.contains("CC0") or norm.contains("CC-BY") or norm.contains("CC BY")


static func _load_image_from_path(ruta_resuelta: String, max_size: int = 1024) -> Dictionary:
    if ruta_resuelta == "":
        return { "ok": false, "error": "Ruta de imagen vacía o inexistente" }
    var img := Image.new()
    var err := img.load(ruta_resuelta)
    if err != OK:
        var tex_res := load(ruta_resuelta) as Texture2D
        if tex_res == null:
            return { "ok": false, "error": "No se pudo cargar imagen: %s (%s)" % [ruta_resuelta, error_string(err)] }
        img = tex_res.get_image()
    if img == null or img.is_empty():
        return { "ok": false, "error": "Imagen vacía: %s" % ruta_resuelta }
    var orig_w := img.get_width()
    var orig_h := img.get_height()
    var resized := false
    if max_size > 0 and (orig_w > max_size or orig_h > max_size):
        var scale := float(max_size) / float(maxi(orig_w, orig_h))
        var nw := maxi(1, int(round(orig_w * scale)))
        var nh := maxi(1, int(round(orig_h * scale)))
        img.resize(nw, nh, Image.INTERPOLATE_BILINEAR)
        resized = true
    var tex := ImageTexture.create_from_image(img)
    return {
        "ok": true,
        "texture": tex,
        "width": img.get_width(),
        "height": img.get_height(),
        "original_width": orig_w,
        "original_height": orig_h,
        "resized": resized,
    }


static func _collect_mesh_stats(root_node: Node) -> Dictionary:
    var total_verts := 0
    var total_tris := 0
    var mesh_count := 0
    var missing_materials := 0
    var stack: Array[Node] = [root_node]
    while not stack.is_empty():
        var cur: Node = stack.pop_back()
        if cur is MeshInstance3D:
            var mi := cur as MeshInstance3D
            var mesh := mi.mesh
            if mesh != null:
                mesh_count += 1
                var has_override := mi.material_override != null
                for s_idx in range(mesh.get_surface_count()):
                    var arrays := mesh.surface_get_arrays(s_idx)
                    if arrays.size() > Mesh.ARRAY_VERTEX:
                        var verts = arrays[Mesh.ARRAY_VERTEX]
                        if verts is PackedVector3Array:
                            total_verts += verts.size()
                    if arrays.size() > Mesh.ARRAY_INDEX:
                        var idxs = arrays[Mesh.ARRAY_INDEX]
                        if idxs is PackedInt32Array and idxs.size() > 0:
                            total_tris += int(idxs.size() / 3)
                        elif arrays.size() > Mesh.ARRAY_VERTEX and arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array:
                            total_tris += int((arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3)
                    var mat := mi.get_surface_override_material(s_idx)
                    if mat == null:
                        mat = mesh.surface_get_material(s_idx)
                    if not has_override and mat == null:
                        missing_materials += 1
        for child in cur.get_children():
            stack.append(child)
    return {
        "meshes": mesh_count,
        "vertices": total_verts,
        "triangles": total_tris,
        "missing_materials": missing_materials,
    }


static func _t_asset_import_gltf(bridge: Node, args: Dictionary) -> Dictionary:
    var ruta := String(args.get("ruta", "")).strip_edges()
    if ruta == "":
        return _err("Falta 'ruta' del modelo .glb/.gltf/.obj/.tscn")
    var ext := ruta.get_extension().to_lower()
    if ext == "obj" or ext == "fbx":
        return _Universal._t_import_universal(bridge, args)
    var resuelta := _resolver_ruta_lectura(bridge, ruta)
    if resuelta == "":
        return _err("El archivo de asset no existe: %s" % ruta)

    ext = resuelta.get_extension().to_lower()
    if not ["glb", "gltf", "tscn"].has(ext):
        return _err("Formato no soportado para asset_import_gltf (usa .glb, .gltf, .obj o .tscn): %s" % ruta)

    var padre_path := String(args.get("padre", "/root/VertilSandbox")).strip_edges()
    var padre: Node = bridge.call("_resolver_nodo", padre_path)
    if padre == null and padre_path == "/root/VertilSandbox":
        var root_win := bridge.get_tree().root
        var sb := Node3D.new()
        sb.name = "VertilSandbox"
        root_win.add_child(sb)
        padre = sb
    if padre == null:
        return _err("El padre no existe: %s" % padre_path)

    var instancia: Node = null
    if ext == "tscn":
        var packed := load(resuelta) as PackedScene
        if packed == null:
            return _err("No se pudo cargar escena .tscn: %s" % resuelta)
        instancia = packed.instantiate()
    else:
        var gltf_doc := GLTFDocument.new()
        var gltf_state := GLTFState.new()
        var err_parse := gltf_doc.append_from_file(ProjectSettings.globalize_path(resuelta), gltf_state)
        if err_parse != OK:
            return _err("GLTFDocument.append_from_file falló (%s): %s" % [error_string(err_parse), resuelta])
        instancia = gltf_doc.generate_scene(gltf_state)

    if instancia == null:
        return _err("No se pudo instanciar el asset 3D: %s" % ruta)

    var nombre := String(args.get("nombre", "")).strip_edges()
    if nombre != "":
        instancia.name = nombre

    var stats := _Universal.inspect_subtree_universal(instancia)
    var budget := int(args.get("budget_triangles", DEFAULT_TRIANGLE_BUDGET))
    if budget > 0 and int(stats.get("triangles", 0)) > budget:
        instancia.free()
        return _err(
            "El modelo excede el presupuesto móvil (%d > %d triángulos)" % [int(stats.get("triangles", 0)), budget],
            stats,
        )

    if instancia is Node3D and args.has("scale") and args.get("scale") is Dictionary:
        var scale_v = bridge.call("_a_variant", args.get("scale"))
        if scale_v is Vector3:
            (instancia as Node3D).scale = scale_v

    var role := String(args.get("role", "prop")).strip_edges().to_lower()
    if instancia is Node3D:
        var n3 := instancia as Node3D
        if args.has("position") and args.get("position") is Dictionary:
            var pos_v = bridge.call("_a_variant", args.get("position"))
            if pos_v is Vector3:
                n3.position = pos_v
        elif role != "terrain":
            var dims := _Universal.compute_node_aabb(n3)
            if bool(dims.get("has_bounds", false)):
                n3.position.y -= float(dims.get("min_y", 0.0))

    padre.add_child(instancia)
    if not instancia.is_inside_tree():
        return _err("verify falló: el asset no quedó en el árbol")

    var global_aabb := _Universal.compute_global_aabb(instancia)
    return _ok({
        "nodo": str(instancia.get_path()),
        "ruta": ruta,
        "ruta_resuelta": resuelta,
        "meshes": stats.get("meshes", 0),
        "vertices": stats.get("vertices", 0),
        "triangles": stats.get("triangles", 0),
        "dimensions": global_aabb if bool(global_aabb.get("has_bounds", false)) else stats.get("dimensions", {}),
        "global_aabb": global_aabb,
        "skeletons": stats.get("skeletons", 0),
        "animation_clips": stats.get("animation_clips", []),
        "within_budget": true,
        "budget_triangles": budget,
    }, true)


static func _t_asset_apply_pbr_maps(bridge: Node, args: Dictionary) -> Dictionary:
    var nodo_path := String(args.get("nodo", "")).strip_edges()
    var nodo: Node = bridge.call("_resolver_nodo", nodo_path)
    if nodo == null:
        return _err("El nodo destino no existe: %s" % nodo_path)

    var max_size := int(args.get("max_texture_size", 1024))
    var mat := StandardMaterial3D.new()
    var applied := []

    var albedo_path := String(args.get("albedo_path", "")).strip_edges()
    if albedo_path != "":
        var res_a := _load_image_from_path(_resolver_ruta_lectura(bridge, albedo_path), max_size)
        if not bool(res_a.get("ok", false)):
            return _err("Albedo inválido: %s" % String(res_a.get("error", "")))
        mat.albedo_texture = res_a["texture"]
        applied.append("albedo")

    var normal_path := String(args.get("normal_path", "")).strip_edges()
    if normal_path != "":
        var res_n := _load_image_from_path(_resolver_ruta_lectura(bridge, normal_path), max_size)
        if not bool(res_n.get("ok", false)):
            return _err("Normal map inválido: %s" % String(res_n.get("error", "")))
        mat.normal_enabled = true
        mat.normal_texture = res_n["texture"]
        applied.append("normal")

    var rough_path := String(args.get("roughness_path", "")).strip_edges()
    if rough_path != "":
        var res_r := _load_image_from_path(_resolver_ruta_lectura(bridge, rough_path), max_size)
        if not bool(res_r.get("ok", false)):
            return _err("Roughness map inválido: %s" % String(res_r.get("error", "")))
        mat.roughness_texture = res_r["texture"]
        applied.append("roughness")

    var metallic_path := String(args.get("metallic_path", "")).strip_edges()
    if metallic_path != "":
        var res_m := _load_image_from_path(_resolver_ruta_lectura(bridge, metallic_path), max_size)
        if not bool(res_m.get("ok", false)):
            return _err("Metallic map inválido: %s" % String(res_m.get("error", "")))
        mat.metallic = 1.0
        mat.metallic_texture = res_m["texture"]
        applied.append("metallic")

    var ao_path := String(args.get("ao_path", "")).strip_edges()
    if ao_path != "":
        var res_ao := _load_image_from_path(_resolver_ruta_lectura(bridge, ao_path), max_size)
        if not bool(res_ao.get("ok", false)):
            return _err("AO map inválido: %s" % String(res_ao.get("error", "")))
        mat.ao_enabled = true
        mat.ao_texture = res_ao["texture"]
        applied.append("ao")

    if applied.is_empty():
        return _err("Debes indicar al menos un mapa PBR (albedo, normal, roughness, metallic o ao)")

    if args.has("uv_scale"):
        var uv := float(args.get("uv_scale", 1.0))
        mat.uv1_scale = Vector3(uv, uv, uv)

    var updated_count := 0
    if nodo is GeometryInstance3D:
        (nodo as GeometryInstance3D).material_override = mat
        updated_count += 1
    elif nodo is CSGShape3D:
        (nodo as CSGShape3D).set("material", mat)
        updated_count += 1
    else:
        var stack: Array[Node] = []
        for c in nodo.get_children():
            stack.append(c)
        while not stack.is_empty():
            var cur: Node = stack.pop_back()
            if cur is GeometryInstance3D:
                (cur as GeometryInstance3D).material_override = mat
                updated_count += 1
            elif cur is CSGShape3D:
                (cur as CSGShape3D).set("material", mat)
                updated_count += 1
            for ch in cur.get_children():
                stack.append(ch)
        if updated_count == 0:
            return _err("El nodo %s (%s) ni sus hijos aceptan material PBR directo" % [nodo.name, nodo.get_class()])

    return _ok({
        "nodo": str(nodo.get_path()),
        "maps_applied": applied,
        "max_texture_size": max_size,
        "nodes_updated": updated_count,
    }, true)


static func _t_asset_apply_hdri(bridge: Node, args: Dictionary) -> Dictionary:
    var ruta := String(args.get("ruta", "")).strip_edges()
    var resuelta := _resolver_ruta_lectura(bridge, ruta)
    if resuelta == "":
        return _err("Archivo HDRI no encontrado: %s" % ruta)

    var max_size := int(args.get("max_texture_size", 1024))
    var img_res := _load_image_from_path(resuelta, max_size)
    if not bool(img_res.get("ok", false)):
        return _err(String(img_res.get("error", "Error cargando HDRI")))

    var padre_path := String(args.get("padre", "/root/VertilSandbox")).strip_edges()
    var padre: Node = bridge.call("_resolver_nodo", padre_path)
    if padre == null and padre_path == "/root/VertilSandbox":
        var root_win := bridge.get_tree().root
        var sb := Node3D.new()
        sb.name = "VertilSandbox"
        root_win.add_child(sb)
        padre = sb
    if padre == null:
        return _err("El padre no existe: %s" % padre_path)

    var nombre := String(args.get("nombre", "StudioWorldEnv")).strip_edges()
    var world_env := padre.get_node_or_null(NodePath(nombre)) as WorldEnvironment
    if world_env == null:
        world_env = WorldEnvironment.new()
        world_env.name = nombre
        padre.add_child(world_env)

    var sky_mat := PanoramaSkyMaterial.new()
    sky_mat.panorama = img_res["texture"]
    var sky := Sky.new()
    sky.sky_material = sky_mat

    var env := Environment.new()
    env.background_mode = Environment.BG_SKY
    env.sky = sky
    env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
    env.tonemap_mode = Environment.TONE_MAPPER_ACES
    world_env.environment = env

    if world_env.environment == null or world_env.environment.sky == null:
        return _err("verify falló: WorldEnvironment quedó sin Sky HDRI")

    return _ok({
        "nodo": str(world_env.get_path()),
        "ruta": ruta,
        "width": img_res.get("width", 0),
        "height": img_res.get("height", 0),
    }, true)


static func _t_asset_validate_budget(bridge: Node, args: Dictionary) -> Dictionary:
    var budget := int(args.get("budget_triangles", DEFAULT_TRIANGLE_BUDGET))
    var ruta := String(args.get("ruta", "")).strip_edges()
    var nodo_path := String(args.get("nodo", "")).strip_edges()

    var stats: Dictionary
    if nodo_path != "":
        var nodo: Node = bridge.call("_resolver_nodo", nodo_path)
        if nodo == null:
            return _err("El nodo no existe: %s" % nodo_path)
        stats = _collect_mesh_stats(nodo)
    elif ruta != "":
        var resuelta := _resolver_ruta_lectura(bridge, ruta)
        if resuelta == "":
            return _err("El asset no existe: %s" % ruta)
        var ext := resuelta.get_extension().to_lower()
        var temp_root: Node = null
        if ext == "tscn":
            var packed := load(resuelta) as PackedScene
            if packed == null:
                return _err("No se pudo cargar .tscn: %s" % ruta)
            temp_root = packed.instantiate()
        elif ext == "glb" or ext == "gltf":
            var doc := GLTFDocument.new()
            var st := GLTFState.new()
            var err := doc.append_from_file(ProjectSettings.globalize_path(resuelta), st)
            if err != OK:
                return _err("Error leyendo glTF: %s" % error_string(err))
            temp_root = doc.generate_scene(st)
        else:
            return _err("Extensión no validable como geometría 3D: %s" % ext)
        if temp_root == null:
            return _err("No se pudo inspeccionar el asset: %s" % ruta)
        stats = _collect_mesh_stats(temp_root)
        temp_root.free()
    else:
        return _err("Indica 'ruta' o 'nodo' para validar presupuesto")

    var tris := int(stats.get("triangles", 0))
    var within := budget <= 0 or tris <= budget
    stats["budget_triangles"] = budget
    stats["within_budget"] = within
    if not within:
        return _err("Asset excede presupuesto (%d > %d triángulos)" % [tris, budget], stats)
    return _ok(stats, false)


static func _t_asset_register_license(args: Dictionary) -> Dictionary:
    var asset_id := String(args.get("id", "")).strip_edges()
    var title := String(args.get("title", asset_id)).strip_edges()
    var source := String(args.get("source", "polyhaven")).strip_edges()
    var author := String(args.get("author", "Unknown")).strip_edges()
    var license := String(args.get("license", "")).strip_edges()
    if asset_id == "":
        return _err("Falta 'id' del asset")
    if not _license_allowed(license):
        return _err("Licencia rechazada por política §10.2 (solo CC0/CC-BY): %s" % license)

    var manifest := _read_manifest()
    var entry := {
        "id": asset_id,
        "title": title,
        "source": source,
        "author": author,
        "license": license,
        "url": String(args.get("url", "")),
        "godot_path": String(args.get("godot_path", "")),
        "updated_at": Time.get_unix_time_from_system(),
    }
    manifest[asset_id] = entry

    DirAccess.make_dir_recursive_absolute(LICENSES_MANIFEST_PATH.get_base_dir())
    var f := FileAccess.open(LICENSES_MANIFEST_PATH, FileAccess.WRITE)
    if f == null:
        return _err("No se pudo guardar licenses.json")
    f.store_string(JSON.stringify(manifest, "\t"))
    f.close()

    var verify_manifest := _read_manifest()
    if not verify_manifest.has(asset_id):
        return _err("verify falló: licencia no persistida en licenses.json")

    return _ok({ "registered": entry, "total_licenses": verify_manifest.size() }, true)


static func _t_store_cache_list(_args: Dictionary) -> Dictionary:
    var manifest := _read_manifest()
    var files := []
    if DirAccess.dir_exists_absolute(CACHE_ASSETS_DIR):
        var dir := DirAccess.open(CACHE_ASSETS_DIR)
        if dir != null:
            dir.list_dir_begin()
            var fname := dir.get_next()
            while fname != "":
                if not fname.begins_with(".") and fname != "licenses.json":
                    files.append(fname)
                fname = dir.get_next()
            dir.list_dir_end()
    return _ok({
        "cache_dir": CACHE_ASSETS_DIR,
        "entries": files,
        "licenses": manifest.values(),
        "total_cached": files.size(),
        "total_licenses": manifest.size(),
    }, false)


static func _read_manifest() -> Dictionary:
    if not FileAccess.file_exists(LICENSES_MANIFEST_PATH):
        return {}
    var f := FileAccess.open(LICENSES_MANIFEST_PATH, FileAccess.READ)
    if f == null:
        return {}
    var txt := f.get_as_text()
    f.close()
    var parsed = JSON.parse_string(txt)
    if parsed is Dictionary:
        return parsed
    return {}
