class_name GodotBridgeUniversal
extends RefCounted
## Sistema Universal de Clasificación, Inspección, Importación, Previsualización
## y Exportación para Godot 4.8 (Categorías A–G).

const _SpatialAudioFx = preload("res://addons/unbound/modules/spatial_audio_fx.gd")

const UNIVERSAL_TOOLS := [
    "asset_classify_and_inspect",
    "asset_import_universal",
    "asset_import_heightmap",
    "asset_preview_material_or_shader",
    "asset_import_audio",
    "asset_import_font",
    "asset_export_resource",
]

const DEFAULT_TRIANGLE_BUDGET := 25000


static func handles(herramienta: String) -> bool:
    return UNIVERSAL_TOOLS.has(herramienta)


static func dispatch(bridge: Node, herramienta: String, args: Dictionary) -> Dictionary:
    match herramienta:
        "asset_classify_and_inspect":
            return _t_classify_and_inspect(bridge, args)
        "asset_import_universal":
            return _t_import_universal(bridge, args)
        "asset_import_heightmap":
            return _t_import_heightmap(bridge, args)
        "asset_preview_material_or_shader":
            return _t_preview_material_or_shader(bridge, args)
        "asset_import_audio":
            return _t_import_audio(bridge, args)
        "asset_import_font":
            return _t_import_font(bridge, args)
        "asset_export_resource":
            return _t_export_resource(bridge, args)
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


static func _resolver_lectura(bridge: Node, ruta: String) -> String:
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


static func _ensure_sandbox(bridge: Node, padre_path: String) -> Node:
    var padre: Node = bridge.call("_resolver_nodo", padre_path)
    if padre == null and padre_path == "/root/VertilSandbox":
        var root_win := bridge.get_tree().root
        var sb := Node3D.new()
        sb.name = "VertilSandbox"
        root_win.add_child(sb)
        padre = sb
    return padre


static func _visual_fallback_aabb(vi: VisualInstance3D) -> AABB:
    var aabb := vi.get_aabb()
    if aabb.size != Vector3.ZERO:
        return aabb
    if vi is MeshInstance3D and (vi as MeshInstance3D).mesh != null:
        return (vi as MeshInstance3D).mesh.get_aabb()
    if vi is CSGBox3D:
        var s := (vi as CSGBox3D).size
        return AABB(-s * 0.5, s)
    if vi is CSGSphere3D:
        var r := (vi as CSGSphere3D).radius
        return AABB(Vector3(-r, -r, -r), Vector3(r * 2.0, r * 2.0, r * 2.0))
    if vi is CSGCylinder3D:
        var cyl := vi as CSGCylinder3D
        return AABB(Vector3(-cyl.radius, -cyl.height * 0.5, -cyl.radius), Vector3(cyl.radius * 2.0, cyl.height, cyl.radius * 2.0))
    return AABB()


static func compute_node_aabb(root_node: Node, use_global: bool = false) -> Dictionary:
    var has_bounds := false
    var min_v := Vector3.ZERO
    var max_v := Vector3.ZERO
    var initial_xf := Transform3D.IDENTITY
    if not use_global and root_node is Node3D:
        initial_xf = Transform3D((root_node as Node3D).transform.basis, Vector3.ZERO)
    var stack: Array = [[root_node, initial_xf]]
    while not stack.is_empty():
        var item: Array = stack.pop_back()
        var cur := item[0] as Node
        var cur_xf := item[1] as Transform3D
        var local_xf := cur_xf
        if use_global and cur is Node3D and cur.is_inside_tree():
            local_xf = (cur as Node3D).global_transform
        elif cur != root_node and cur is Node3D:
            local_xf = cur_xf * (cur as Node3D).transform
        if cur is VisualInstance3D:
            var vi := cur as VisualInstance3D
            var aabb := _visual_fallback_aabb(vi)
            if aabb.size != Vector3.ZERO:
                var p := aabb.position
                var e := aabb.position + aabb.size
                var corners := [
                    Vector3(p.x, p.y, p.z),
                    Vector3(e.x, p.y, p.z),
                    Vector3(p.x, e.y, p.z),
                    Vector3(e.x, e.y, p.z),
                    Vector3(p.x, p.y, e.z),
                    Vector3(e.x, p.y, e.z),
                    Vector3(p.x, e.y, e.z),
                    Vector3(e.x, e.y, e.z),
                ]
                for c in corners:
                    var wp: Vector3 = local_xf * c
                    if not has_bounds:
                        min_v = wp
                        max_v = wp
                        has_bounds = true
                    else:
                        min_v = Vector3(minf(min_v.x, wp.x), minf(min_v.y, wp.y), minf(min_v.z, wp.z))
                        max_v = Vector3(maxf(max_v.x, wp.x), maxf(max_v.y, wp.y), maxf(max_v.z, wp.z))
        for ch in cur.get_children():
            stack.append([ch, local_xf])
    if not has_bounds:
        return {
            "has_bounds": false,
            "width_m": 0.0,
            "height_m": 0.0,
            "depth_m": 0.0,
            "min_y": 0.0,
            "max_y": 0.0,
        }
    var sz := max_v - min_v
    var center := (min_v + max_v) * 0.5
    return {
        "has_bounds": true,
        "width_m": sz.x,
        "height_m": sz.y,
        "depth_m": sz.z,
        "min_y": min_v.y,
        "max_y": max_v.y,
        "min": { "$type": "Vector3", "x": min_v.x, "y": min_v.y, "z": min_v.z },
        "max": { "$type": "Vector3", "x": max_v.x, "y": max_v.y, "z": max_v.z },
        "center": { "$type": "Vector3", "x": center.x, "y": center.y, "z": center.z },
        "size": { "$type": "Vector3", "x": sz.x, "y": sz.y, "z": sz.z },
        "radius": sz.length() * 0.5,
    }


static func compute_global_aabb(root_node: Node) -> Dictionary:
    return compute_node_aabb(root_node, root_node != null and root_node.is_inside_tree())


static func inspect_subtree_universal(root_node: Node) -> Dictionary:
    var mesh_stats := _collect_mesh_stats(root_node)
    var aabb := compute_node_aabb(root_node)
    var skeletons := 0
    var total_bones := 0
    var bone_names: Array = []
    var skins := 0
    var anim_players := 0
    var anim_trees := 0
    var anim_clips: Array = []
    var audio_players := 0
    var materials: Array = []
    var shaders: Array = []

    var stack: Array[Node] = [root_node]
    while not stack.is_empty():
        var cur: Node = stack.pop_back()
        if cur is Skeleton3D:
            skeletons += 1
            var sk := cur as Skeleton3D
            var bc := sk.get_bone_count()
            total_bones += bc
            for b_i in range(mini(bc, 24)):
                bone_names.append(sk.get_bone_name(b_i))
        if cur is MeshInstance3D:
            var mi := cur as MeshInstance3D
            if mi.skin != null:
                skins += 1
            if mi.material_override != null:
                _record_material(mi.material_override, materials, shaders)
            if mi.mesh != null:
                for si in range(mi.mesh.get_surface_count()):
                    var smat := mi.get_surface_override_material(si)
                    if smat == null:
                        smat = mi.mesh.surface_get_material(si)
                    if smat != null:
                        _record_material(smat, materials, shaders)
        if cur is AnimationPlayer:
            anim_players += 1
            var ap := cur as AnimationPlayer
            for lib_name in ap.get_animation_library_list():
                var lib := ap.get_animation_library(lib_name)
                if lib == null:
                    continue
                for anim_name in lib.get_animation_list():
                    var anim := lib.get_animation(anim_name)
                    anim_clips.append({
                        "library": String(lib_name),
                        "name": String(anim_name),
                        "length": anim.length if anim != null else 0.0,
                        "loop": anim != null and anim.loop_mode != Animation.LOOP_NONE,
                    })
        if cur is AnimationTree:
            anim_trees += 1
        if cur is AudioStreamPlayer or cur is AudioStreamPlayer2D or cur is AudioStreamPlayer3D:
            audio_players += 1

        for ch in cur.get_children():
            stack.append(ch)

    var out := mesh_stats.duplicate()
    out["dimensions"] = aabb
    out["skeletons"] = skeletons
    out["bone_count"] = total_bones
    out["bones_sample"] = bone_names
    out["skins"] = skins
    out["animation_players"] = anim_players
    out["animation_trees"] = anim_trees
    out["animation_clips"] = anim_clips
    out["audio_players"] = audio_players
    out["associated_materials"] = materials
    out["shaders"] = shaders
    out["fbx_runtime_supported"] = ClassDB.class_exists("FBXDocument")
    return out


static func _record_material(mat: Material, materials_out: Array, shaders_out: Array) -> void:
    var label := "%s:%s" % [mat.get_class(), mat.resource_name if mat.resource_name != "" else "inline"]
    if not materials_out.has(label):
        materials_out.append(label)
    if mat is ShaderMaterial:
        var sm := mat as ShaderMaterial
        if sm.shader != null:
            var s_info := _inspect_shader(sm.shader)
            shaders_out.append(s_info)


static func _inspect_shader(shader: Shader) -> Dictionary:
    var code := shader.code
    var st := "spatial"
    for line in code.split("\n"):
        var trimmed := line.strip_edges()
        if trimmed.begins_with("shader_type"):
            st = trimmed.replace("shader_type", "").replace(";", "").strip_edges()
            break
    var uniforms: Array = []
    for u in shader.get_shader_uniform_list():
        if u is Dictionary:
            uniforms.append({
                "name": String(u.get("name", "")),
                "type": int(u.get("type", 0)),
                "hint": int(u.get("hint", 0)),
            })
    return {
        "shader_type": st,
        "uniforms": uniforms,
        "lines": code.split("\n").size(),
    }


## ------------------------------------------------------ Carga Wavefront OBJ + MTL

static func _load_obj_scene(resuelta: String, asset_name: String) -> Dictionary:
    var f := FileAccess.open(resuelta, FileAccess.READ)
    if f == null:
        return { "ok": false, "error": "No se pudo abrir archivo OBJ: %s" % resuelta }
    var text := f.get_as_text()
    f.close()

    var base_dir := resuelta.get_base_dir()
    var mtl_mats: Dictionary = {}
    var positions: Array[Vector3] = []
    var uvs: Array[Vector2] = []
    var normals: Array[Vector3] = []

    var groups: Dictionary = {} # mat_name -> Array of [p_idx, uv_idx, n_idx] triples per triangle
    var current_mat := "default"
    groups[current_mat] = []

    for raw_line in text.split("\n"):
        var line := raw_line.strip_edges()
        if line == "" or line.begins_with("#"):
            continue
        var parts := line.split(" ", false)
        if parts.is_empty():
            continue
        match parts[0]:
            "mtllib":
                if parts.size() >= 2:
                    var mtl_file := base_dir.path_join(parts[1])
                    _parse_mtl_file(mtl_file, base_dir, mtl_mats)
            "usemtl":
                if parts.size() >= 2:
                    current_mat = parts[1]
                    if not groups.has(current_mat):
                        groups[current_mat] = []
            "v":
                if parts.size() >= 4:
                    positions.append(Vector3(float(parts[1]), float(parts[2]), float(parts[3])))
            "vt":
                if parts.size() >= 3:
                    uvs.append(Vector2(float(parts[1]), 1.0 - float(parts[2])))
            "vn":
                if parts.size() >= 4:
                    normals.append(Vector3(float(parts[1]), float(parts[2]), float(parts[3])).normalized())
            "f":
                if parts.size() >= 4:
                    var face_verts: Array = []
                    for i in range(1, parts.size()):
                        face_verts.append(_parse_obj_face_vertex(parts[i], positions.size(), uvs.size(), normals.size()))
                    for tri_i in range(1, face_verts.size() - 1):
                        (groups[current_mat] as Array).append([face_verts[0], face_verts[tri_i], face_verts[tri_i + 1]])

    if positions.is_empty():
        return { "ok": false, "error": "OBJ sin vértices ('v'): %s" % resuelta }

    var arr_mesh := ArrayMesh.new()
    var deps: Array = []
    for mat_key in groups.keys():
        var tris: Array = groups[mat_key]
        if tris.is_empty():
            continue
        var st := SurfaceTool.new()
        st.begin(Mesh.PRIMITIVE_TRIANGLES)
        for tri in tris:
            var v0 := positions[tri[0][0]]
            var v1 := positions[tri[1][0]]
            var v2 := positions[tri[2][0]]
            var flat_n := (v2 - v0).cross(v1 - v0).normalized()
            if flat_n.length_squared() < 0.0001:
                flat_n = Vector3.UP
            for corner in tri:
                var p_idx: int = corner[0]
                var uv_idx: int = corner[1]
                var n_idx: int = corner[2]
                if n_idx >= 0 and n_idx < normals.size():
                    st.set_normal(normals[n_idx])
                else:
                    st.set_normal(flat_n)
                if uv_idx >= 0 and uv_idx < uvs.size():
                    st.set_uv(uvs[uv_idx])
                st.add_vertex(positions[p_idx])
        var mat: StandardMaterial3D = mtl_mats.get(mat_key, StandardMaterial3D.new())
        st.set_material(mat)
        st.commit(arr_mesh)

    if arr_mesh.get_surface_count() == 0:
        return { "ok": false, "error": "OBJ sin caras ('f') válidas: %s" % resuelta }

    var root := Node3D.new()
    root.name = asset_name if asset_name != "" else resuelta.get_file().get_basename()
    var mi := MeshInstance3D.new()
    mi.name = "Mesh"
    mi.mesh = arr_mesh
    root.add_child(mi)
    return { "ok": true, "node": root, "dependencies": deps, "materials_parsed": mtl_mats.keys() }


static func _parse_obj_face_vertex(token: String, v_count: int, vt_count: int, vn_count: int) -> Array:
    var segs := token.split("/")
    var vi := _resolve_obj_idx(segs[0], v_count)
    var vti := _resolve_obj_idx(segs[1], vt_count) if segs.size() >= 2 and segs[1] != "" else -1
    var vni := _resolve_obj_idx(segs[2], vn_count) if segs.size() >= 3 and segs[2] != "" else -1
    return [vi, vti, vni]


static func _resolve_obj_idx(raw: String, total: int) -> int:
    var idx := int(raw)
    if idx < 0:
        return clampi(total + idx, 0, maxi(0, total - 1))
    return clampi(idx - 1, 0, maxi(0, total - 1))


static func _parse_mtl_file(mtl_path: String, base_dir: String, out_mats: Dictionary) -> void:
    if not FileAccess.file_exists(mtl_path):
        return
    var f := FileAccess.open(mtl_path, FileAccess.READ)
    if f == null:
        return
    var text := f.get_as_text()
    f.close()
    var cur_name := ""
    var cur_mat: StandardMaterial3D = null
    for raw_line in text.split("\n"):
        var line := raw_line.strip_edges()
        if line == "" or line.begins_with("#"):
            continue
        var parts := line.split(" ", false)
        if parts.is_empty():
            continue
        match parts[0]:
            "newmtl":
                if parts.size() >= 2:
                    cur_name = parts[1]
                    cur_mat = StandardMaterial3D.new()
                    cur_mat.resource_name = cur_name
                    out_mats[cur_name] = cur_mat
            "Kd":
                if cur_mat != null and parts.size() >= 4:
                    cur_mat.albedo_color = Color(float(parts[1]), float(parts[2]), float(parts[3]), cur_mat.albedo_color.a)
            "d":
                if cur_mat != null and parts.size() >= 2:
                    var alpha := clampf(float(parts[1]), 0.0, 1.0)
                    if alpha < 0.99:
                        cur_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
                    cur_mat.albedo_color.a = alpha
            "Ns":
                if cur_mat != null and parts.size() >= 2:
                    var shininess := clampf(float(parts[1]), 0.0, 1000.0)
                    cur_mat.roughness = clampf(1.0 - sqrt(shininess / 1000.0), 0.05, 1.0)
            "map_Kd":
                if cur_mat != null and parts.size() >= 2:
                    var tex_path := base_dir.path_join(parts[1])
                    var img_res := _load_image_from_path(tex_path, 1024)
                    if bool(img_res.get("ok", false)):
                        cur_mat.albedo_texture = img_res["texture"]


## ------------------------------------------------------ Herramientas Universales

static func _t_classify_and_inspect(bridge: Node, args: Dictionary) -> Dictionary:
    var nodo_path := String(args.get("nodo", "")).strip_edges()
    if nodo_path != "":
        var nodo: Node = bridge.call("_resolver_nodo", nodo_path)
        if nodo == null:
            return _err("Nodo inexistente: %s" % nodo_path)
        var info := inspect_subtree_universal(nodo)
        info["nodo"] = nodo_path
        info["clase"] = nodo.get_class()
        return _ok(info, false)

    var ruta := String(args.get("ruta", "")).strip_edges()
    if ruta == "":
        return _err("Pasa 'ruta' o 'nodo' para inspeccionar")
    var resuelta := _resolver_lectura(bridge, ruta)
    if resuelta == "":
        return _err("El archivo no existe: %s" % ruta)

    var ext := resuelta.get_extension().to_lower()
    match ext:
        "glb", "gltf":
            var doc := GLTFDocument.new()
            var st := GLTFState.new()
            var err := doc.append_from_file(ProjectSettings.globalize_path(resuelta), st)
            if err != OK:
                return _err("Error leyendo glTF/GLB: %s" % error_string(err))
            var scene := doc.generate_scene(st)
            if scene == null:
                return _err("No se pudo generar escena glTF: %s" % ruta)
            var info := inspect_subtree_universal(scene)
            scene.free()
            info["format"] = ext
            info["category"] = "animation" if int(info.get("skeletons", 0)) > 0 or not (info.get("animation_clips", []) as Array).is_empty() else "geometry_model"
            info["import_supported"] = true
            return _ok(info, false)
        "obj":
            var loaded := _load_obj_scene(resuelta, "")
            if not bool(loaded.get("ok", false)):
                return _err(String(loaded.get("error", "Error OBJ")))
            var node := loaded["node"] as Node
            var info := inspect_subtree_universal(node)
            node.free()
            info["format"] = "obj"
            info["category"] = "geometry_model"
            info["import_supported"] = true
            return _ok(info, false)
        "fbx":
            var fbx_ok := ClassDB.class_exists("FBXDocument")
            return _ok({
                "format": "fbx",
                "category": "geometry_model",
                "import_supported": fbx_ok,
                "fbx_runtime_supported": fbx_ok,
                "note": "FBXDocument disponible" if fbx_ok else "FBXDocument/ufbx no compilado en este runtime; convierte a GLB o glTF",
            }, false)
        "tscn":
            var packed := load(resuelta) as PackedScene
            if packed == null:
                return _err("No se pudo cargar .tscn: %s" % ruta)
            var inst := packed.instantiate()
            var info := inspect_subtree_universal(inst)
            inst.free()
            info["format"] = "tscn"
            info["import_supported"] = true
            return _ok(info, false)
        "gdshader":
            var f := FileAccess.open(resuelta, FileAccess.READ)
            var code := f.get_as_text() if f != null else ""
            if f != null:
                f.close()
            var sh := Shader.new()
            sh.code = code
            var sinfo := _inspect_shader(sh)
            sinfo["format"] = "gdshader"
            sinfo["category"] = "shader"
            sinfo["import_supported"] = true
            return _ok(sinfo, false)
        "png", "jpg", "jpeg", "webp", "hdr", "exr":
            var img_res := _load_image_from_path(resuelta, 0)
            if not bool(img_res.get("ok", false)):
                return _err(String(img_res.get("error", "Imagen inválida")))
            return _ok({
                "format": ext,
                "category": "environment" if (ext == "hdr" or ext == "exr") else "material_texture",
                "import_supported": true,
                "dimensions": {
                    "pixel_width": img_res.get("original_width", 0),
                    "pixel_height": img_res.get("original_height", 0),
                },
            }, false)
        "wav", "ogg", "mp3":
            var a_res := _SpatialAudioFx.load_audio_stream_runtime(resuelta)
            if not bool(a_res.get("ok", false)):
                return _err(String(a_res.get("error", "Audio inválido")))
            return _ok({
                "format": ext,
                "category": "audio_other",
                "subtype": "audio_stream",
                "import_supported": true,
                "length_sec": a_res.get("length_sec", 0.0),
                "mix_rate": a_res.get("mix_rate", 44100),
            }, false)
        "ttf", "otf":
            var font := FontFile.new()
            var err := font.load_dynamic_font(resuelta)
            return _ok({
                "format": ext,
                "category": "audio_other",
                "subtype": "font_dynamic",
                "import_supported": err == OK,
                "font_name": font.get_font_name(),
            }, false)
        _:
            return _ok({
                "format": ext,
                "import_supported": false,
                "note": "Extensión no clasificada en runtime: %s" % ext,
            }, false)


static func _t_import_universal(bridge: Node, args: Dictionary) -> Dictionary:
    var ruta := String(args.get("ruta", "")).strip_edges()
    if ruta == "":
        return _err("Falta 'ruta' del recurso 3D")
    var resuelta := _resolver_lectura(bridge, ruta)
    if resuelta == "":
        return _err("El archivo no existe: %s" % ruta)

    var ext := resuelta.get_extension().to_lower()
    var role := String(args.get("role", "prop")).strip_edges().to_lower()
    var nombre := String(args.get("nombre", "")).strip_edges()
    var padre_path := String(args.get("padre", "/root/VertilSandbox")).strip_edges()
    var padre := _ensure_sandbox(bridge, padre_path)
    if padre == null:
        return _err("El padre no existe: %s" % padre_path)

    var instancia: Node = null
    match ext:
        "glb", "gltf":
            var doc := GLTFDocument.new()
            var st := GLTFState.new()
            var err := doc.append_from_file(ProjectSettings.globalize_path(resuelta), st)
            if err != OK:
                return _err("GLTFDocument falló (%s): %s" % [error_string(err), ruta])
            instancia = doc.generate_scene(st)
        "obj":
            var loaded := _load_obj_scene(resuelta, nombre)
            if not bool(loaded.get("ok", false)):
                return _err(String(loaded.get("error", "Error parseando OBJ")))
            instancia = loaded["node"] as Node
        "fbx":
            if not ClassDB.class_exists("FBXDocument"):
                return _err("Formato .fbx no disponible en este runtime (FBXDocument no compilado); convierte el modelo a .glb/.gltf")
            var fbx_doc: Variant = ClassDB.instantiate("FBXDocument")
            var fbx_st: Variant = ClassDB.instantiate("FBXState")
            var err_fbx: int = fbx_doc.call("append_from_file", ProjectSettings.globalize_path(resuelta), fbx_st)
            if err_fbx != OK:
                return _err("FBXDocument falló (%s): %s" % [error_string(err_fbx), ruta])
            instancia = fbx_doc.call("generate_scene", fbx_st) as Node
        "tscn":
            var packed := load(resuelta) as PackedScene
            if packed == null:
                return _err("No se pudo cargar .tscn: %s" % ruta)
            instancia = packed.instantiate()
        _:
            return _err("Usa herramientas específicas para '%s' (ej. asset_import_heightmap, asset_apply_hdri, asset_import_audio)" % ext)

    if instancia == null:
        return _err("No se pudo instanciar %s" % ruta)
    if nombre != "":
        instancia.name = nombre

    var inspection := inspect_subtree_universal(instancia)
    var budget := int(args.get("budget_triangles", DEFAULT_TRIANGLE_BUDGET))
    if budget > 0 and int(inspection.get("triangles", 0)) > budget:
        instancia.free()
        return _err("Excede presupuesto móvil (%d > %d triángulos)" % [int(inspection.get("triangles", 0)), budget], inspection)

    var explicit_pos := args.has("position") and args.get("position") is Dictionary
    if instancia is Node3D and args.has("scale") and args.get("scale") is Dictionary:
        var sv = bridge.call("_a_variant", args.get("scale"))
        if sv is Vector3:
            (instancia as Node3D).scale = sv

    if instancia is Node3D:
        var n3 := instancia as Node3D
        if explicit_pos:
            var pv = bridge.call("_a_variant", args.get("position"))
            if pv is Vector3:
                n3.position = pv
        elif role != "terrain":
            var dims := compute_node_aabb(n3)
            if bool(dims.get("has_bounds", false)):
                # Apoya la base del modelo sobre el plano Y=0 cuando es prop/personaje en origen
                n3.position.y -= float(dims.get("min_y", 0.0))

    padre.add_child(instancia)
    if not instancia.is_inside_tree():
        return _err("verify falló: el recurso no quedó en el árbol")

    var auto_play := bool(args.get("autoplay_animations", true))
    if auto_play:
        _start_first_animation(instancia)

    var global_aabb := compute_global_aabb(instancia)
    if bool(global_aabb.get("has_bounds", false)):
        inspection["dimensions"] = global_aabb
    inspection["global_aabb"] = global_aabb
    inspection["nodo"] = str(instancia.get_path())
    inspection["ruta"] = ruta
    inspection["format"] = ext
    inspection["role"] = role
    inspection["within_budget"] = true
    return _ok(inspection, true)


static func _start_first_animation(node: Node) -> void:
    var stack: Array[Node] = [node]
    while not stack.is_empty():
        var cur: Node = stack.pop_back()
        if cur is AnimationPlayer:
            var ap := cur as AnimationPlayer
            var list := ap.get_animation_list()
            if not list.is_empty() and not ap.is_playing():
                ap.play(list[0])
        for c in cur.get_children():
            stack.append(c)


static func _t_import_heightmap(bridge: Node, args: Dictionary) -> Dictionary:
    var ruta := String(args.get("ruta", "")).strip_edges()
    if ruta == "":
        return _err("Falta 'ruta' del heightmap (.png/.jpg/.hdr/.exr)")
    var resuelta := _resolver_lectura(bridge, ruta)
    if resuelta == "":
        return _err("Heightmap no encontrado: %s" % ruta)

    var img := Image.new()
    var err := img.load(resuelta)
    if err != OK or img.is_empty():
        return _err("No se pudo leer imagen de heightmap: %s" % ruta)

    var padre_path := String(args.get("padre", "/root/VertilSandbox")).strip_edges()
    var padre := _ensure_sandbox(bridge, padre_path)
    if padre == null:
        return _err("Padre inexistente: %s" % padre_path)

    var subdiv := clampi(int(args.get("subdivisions", 48)), 8, 96)
    var size_xz := maxf(4.0, float(args.get("size_xz", 40.0)))
    var height_scale := maxf(1.0, float(args.get("height_scale", 12.0)))
    var sea_level := clampf(float(args.get("sea_level", 0.35)), 0.0, 1.0)

    var iw := img.get_width()
    var ih := img.get_height()
    var grid_n := subdiv + 1
    var heights := PackedFloat32Array()
    heights.resize(grid_n * grid_n)

    for z in range(grid_n):
        var py := clampi(int(round(float(z) / float(subdiv) * float(ih - 1))), 0, ih - 1)
        for x in range(grid_n):
            var px := clampi(int(round(float(x) / float(subdiv) * float(iw - 1))), 0, iw - 1)
            var lum := img.get_pixel(px, py).get_luminance()
            # Permite que el terreno atraviese Y=0 de manera natural (valles < 0, cumbres > 0)
            heights[z * grid_n + x] = (lum - sea_level) * height_scale

    var st := SurfaceTool.new()
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    var half := size_xz * 0.5
    var step_xz := size_xz / float(subdiv)

    var verts := PackedVector3Array()
    verts.resize(grid_n * grid_n)
    var cols := PackedColorArray()
    cols.resize(grid_n * grid_n)
    for z in range(grid_n):
        for x in range(grid_n):
            var h := heights[z * grid_n + x]
            verts[z * grid_n + x] = Vector3(-half + x * step_xz, h, -half + z * step_xz)
            var t := clampf((h + height_scale * sea_level) / maxf(0.01, height_scale), 0.0, 1.0)
            if h < 0.0:
                cols[z * grid_n + x] = Color(0.24, 0.36, 0.42).lerp(Color(0.32, 0.46, 0.34), clampf(1.0 + h / 4.0, 0.0, 1.0))
            elif t < 0.68:
                cols[z * grid_n + x] = Color(0.22, 0.45, 0.24).lerp(Color(0.48, 0.44, 0.34), t / 0.68)
            else:
                cols[z * grid_n + x] = Color(0.52, 0.48, 0.42).lerp(Color(0.90, 0.92, 0.96), (t - 0.68) / 0.32)

    for z in range(subdiv):
        for x in range(subdiv):
            var i00 := z * grid_n + x
            var i10 := i00 + 1
            var i01 := (z + 1) * grid_n + x
            var i11 := i01 + 1
            var uv00 := Vector2(float(x) / float(subdiv), float(z) / float(subdiv))
            var uv10 := Vector2(float(x + 1) / float(subdiv), float(z) / float(subdiv))
            var uv01 := Vector2(float(x) / float(subdiv), float(z + 1) / float(subdiv))
            var uv11 := Vector2(float(x + 1) / float(subdiv), float(z + 1) / float(subdiv))

            st.set_color(cols[i00]); st.set_uv(uv00); st.add_vertex(verts[i00])
            st.set_color(cols[i10]); st.set_uv(uv10); st.add_vertex(verts[i10])
            st.set_color(cols[i01]); st.set_uv(uv01); st.add_vertex(verts[i01])

            st.set_color(cols[i10]); st.set_uv(uv10); st.add_vertex(verts[i10])
            st.set_color(cols[i11]); st.set_uv(uv11); st.add_vertex(verts[i11])
            st.set_color(cols[i01]); st.set_uv(uv01); st.add_vertex(verts[i01])

    st.generate_normals()
    var mesh := st.commit()
    var mat := StandardMaterial3D.new()
    mat.vertex_color_use_as_albedo = true
    mat.roughness = 0.88
    mesh.surface_set_material(0, mat)

    var nombre := String(args.get("nombre", "TerrainHeightmap")).strip_edges()
    if nombre == "":
        nombre = "TerrainHeightmap"
    var existing := padre.get_node_or_null(NodePath(nombre))
    if existing != null:
        padre.remove_child(existing)
        existing.free()

    var terrain_root := StaticBody3D.new()
    terrain_root.name = nombre
    var mi := MeshInstance3D.new()
    mi.name = "TerrainMesh"
    mi.mesh = mesh
    terrain_root.add_child(mi)

    var col_shape := CollisionShape3D.new()
    col_shape.name = "TerrainCollision"
    col_shape.shape = mesh.create_trimesh_shape()
    terrain_root.add_child(col_shape)

    padre.add_child(terrain_root)
    var aabb := compute_node_aabb(terrain_root)
    return _ok({
        "nodo": str(terrain_root.get_path()),
        "ruta": ruta,
        "role": "terrain",
        "subdivisions": subdiv,
        "triangles": subdiv * subdiv * 2,
        "dimensions": aabb,
        "crosses_grid_y0": float(aabb.get("min_y", 0.0)) < 0.0 and float(aabb.get("max_y", 0.0)) > 0.0,
    }, true)


static func _t_preview_material_or_shader(bridge: Node, args: Dictionary) -> Dictionary:
    var padre_path := String(args.get("padre", "/root/VertilSandbox")).strip_edges()
    var padre := _ensure_sandbox(bridge, padre_path)
    if padre == null:
        return _err("Padre inexistente: %s" % padre_path)

    var shader_code := String(args.get("shader_code", "")).strip_edges()
    var shader_path := String(args.get("shader_path", "")).strip_edges()
    if shader_code == "" and shader_path != "":
        var res_sh := _resolver_lectura(bridge, shader_path)
        if res_sh == "":
            return _err("Archivo .gdshader no encontrado: %s" % shader_path)
        var f := FileAccess.open(res_sh, FileAccess.READ)
        if f != null:
            shader_code = f.get_as_text()
            f.close()

    if shader_code != "":
        var sh := Shader.new()
        sh.code = shader_code
        var sinfo := _inspect_shader(sh)
        var st_type := String(sinfo.get("shader_type", "spatial"))
        if st_type == "sky":
            var env_name := String(args.get("nombre", "ShaderSkyPreview")).strip_edges()
            var we := padre.get_node_or_null(NodePath(env_name)) as WorldEnvironment
            if we == null:
                we = WorldEnvironment.new()
                we.name = env_name
                padre.add_child(we)
            var sm := ShaderMaterial.new()
            sm.shader = sh
            var sky := Sky.new()
            sky.sky_material = sm
            var env := Environment.new()
            env.background_mode = Environment.BG_SKY
            env.sky = sky
            env.tonemap_mode = Environment.TONE_MAPPER_ACES
            we.environment = env
            return _ok({
                "nodo": str(we.get_path()),
                "preview_mode": "world_environment_sky",
                "shader_info": sinfo,
            }, true)

        if st_type == "particles":
            return _err("El shader es 'shader_type particles' y requiere GPUParticles3D (process_material), no una malla estática", sinfo)

        var target_path := String(args.get("target_node", "")).strip_edges()
        var target: Node = null
        if target_path != "":
            target = bridge.call("_resolver_nodo", target_path)
            if target == null:
                return _err("Nodo destino inexistente: %s" % target_path)
        else:
            target = _ensure_demo_sphere(padre, String(args.get("nombre", "VertilMaterialStage")))

        var smat := ShaderMaterial.new()
        smat.shader = sh
        if args.has("uniforms") and args.get("uniforms") is Dictionary:
            var udict: Dictionary = args.get("uniforms")
            for k in udict.keys():
                smat.set_shader_parameter(StringName(String(k)), bridge.call("_a_variant", udict[k]))

        var updated := _assign_material_recursive(target, smat)
        if updated == 0:
            return _err("El nodo destino %s (%s) no acepta ShaderMaterial espacial" % [target.name, target.get_class()])
        return _ok({
            "nodo": str(target.get_path()),
            "preview_mode": "mesh_target" if target_path != "" else "demo_sphere_stage",
            "nodes_updated": updated,
            "shader_info": sinfo,
        }, true)

    # Modo Material PBR sobre esfera demo o nodo seleccionado
    var target_path2 := String(args.get("target_node", "")).strip_edges()
    var target2: Node = bridge.call("_resolver_nodo", target_path2) if target_path2 != "" else _ensure_demo_sphere(padre, String(args.get("nombre", "VertilMaterialStage")))
    if target2 == null:
        return _err("Nodo destino inexistente: %s" % target_path2)
    var pbr_args := args.duplicate()
    pbr_args["nodo"] = str(target2.get_path())
    var assets_cls := load("res://addons/unbound/bridge/godot_bridge_assets.gd")
    if assets_cls == null:
        return _err("No se pudo cargar godot_bridge_assets.gd")
    return assets_cls._t_asset_apply_pbr_maps(bridge, pbr_args)


static func _ensure_demo_sphere(padre: Node, name_str: String) -> MeshInstance3D:
    var clean := name_str if name_str != "" else "VertilMaterialStage"
    var existing := padre.get_node_or_null(NodePath(clean)) as MeshInstance3D
    if existing != null:
        return existing
    var sphere := SphereMesh.new()
    sphere.radius = 1.0
    sphere.height = 2.0
    sphere.radial_segments = 48
    sphere.rings = 24
    var mi := MeshInstance3D.new()
    mi.name = clean
    mi.mesh = sphere
    mi.position = Vector3(0.0, 1.0, 0.0)
    padre.add_child(mi)
    return mi


static func _assign_material_recursive(nodo: Node, mat: Material) -> int:
    var count := 0
    if nodo is GeometryInstance3D:
        (nodo as GeometryInstance3D).material_override = mat
        count += 1
    elif nodo is CSGShape3D:
        (nodo as CSGShape3D).set("material", mat)
        count += 1
    else:
        for c in nodo.get_children():
            count += _assign_material_recursive(c, mat)
    return count


static func _t_import_audio(bridge: Node, args: Dictionary) -> Dictionary:
    var ruta := String(args.get("ruta", "")).strip_edges()
    if ruta == "":
        return _err("Falta 'ruta' del archivo de audio")
    var resuelta := _resolver_lectura(bridge, ruta)
    if resuelta == "":
        return _err("Archivo de audio no encontrado: %s" % ruta)

    var padre_path := String(args.get("padre", "/root/VertilSandbox")).strip_edges()
    var padre := _ensure_sandbox(bridge, padre_path)
    if padre == null:
        return _err("Padre inexistente: %s" % padre_path)

    var core := bridge.get_tree().root.get_node_or_null(NodePath("UnboundCore"))
    if core != null:
        var audio: Variant = core.get("audio")
        if audio != null and audio.has_method("ensure_default_buses"):
            audio.call("ensure_default_buses")

    var nombre := String(args.get("nombre", "AudioAsset")).strip_edges()
    var dim := String(args.get("dimension", "global")).strip_edges().to_lower()
    var cfg := {
        "stream_path": resuelta,
        "bus": String(args.get("bus", "SFX")),
        "autoplay_now": bool(args.get("autoplay_now", false)),
        "volume_db": float(args.get("volume_db", 0.0)),
    }
    var res := _SpatialAudioFx.create_or_update_spatial(padre, nombre, dim, cfg, null)
    if not bool(res.get("ok", false)):
        return _err(String(res.get("error", "Error importando audio")))
    return _ok(res, true)


static func _t_import_font(bridge: Node, args: Dictionary) -> Dictionary:
    var ruta := String(args.get("ruta", "")).strip_edges()
    if ruta == "":
        return _err("Falta 'ruta' de fuente (.ttf/.otf)")
    var resuelta := _resolver_lectura(bridge, ruta)
    if resuelta == "":
        return _err("Fuente no encontrada: %s" % ruta)
    var font := FontFile.new()
    var err := font.load_dynamic_font(resuelta)
    if err != OK:
        return _err("FontFile.load_dynamic_font falló (%s): %s" % [error_string(err), ruta])

    var target_path := String(args.get("target_node", "")).strip_edges()
    var attached_to := ""
    if target_path != "":
        var target: Node = bridge.call("_resolver_nodo", target_path)
        if target == null:
            return _err("Nodo destino no existe: %s" % target_path)
        if target is Label3D:
            (target as Label3D).font = font
            attached_to = str(target.get_path())
        elif target is Control:
            (target as Control).add_theme_font_override("font", font)
            attached_to = str(target.get_path())
        else:
            return _err("El nodo %s (%s) no admite FontFile (usa Label, Button o Label3D)" % [target.name, target.get_class()])

    return _ok({
        "ruta": ruta,
        "font_name": font.get_font_name(),
        "style_name": font.get_style_name(),
        "attached_to": attached_to,
    }, attached_to != "")


static func _t_export_resource(bridge: Node, args: Dictionary) -> Dictionary:
    var formato := String(args.get("formato", "glb")).strip_edges().to_lower()
    var ruta_salida := String(args.get("ruta_salida", "")).strip_edges()
    if ruta_salida == "":
        ruta_salida = "user://unbound/exports/export_%d.%s" % [Time.get_ticks_msec(), formato]
    if not (ruta_salida.begins_with("res://") or ruta_salida.begins_with("user://")):
        return _err("ruta_salida debe empezar por user:// o res://: %s" % ruta_salida)

    var phys := String(bridge.call("_ruta_escritura", ruta_salida))
    DirAccess.make_dir_recursive_absolute(phys.get_base_dir())

    var nodo_path := String(args.get("nodo", "/root/VertilSandbox")).strip_edges()
    var target: Node = bridge.call("_resolver_nodo", nodo_path)
    if target == null:
        return _err("El nodo a exportar no existe: %s" % nodo_path)

    var warnings: Array = []
    match formato:
        "glb", "gltf":
            var doc := GLTFDocument.new()
            var st := GLTFState.new()
            var err_app := doc.append_from_scene(target, st)
            if err_app != OK:
                return _err("GLTFDocument.append_from_scene falló: %s" % error_string(err_app))
            var err_w := doc.write_to_filesystem(st, phys)
            if err_w != OK:
                return _err("GLTFDocument.write_to_filesystem falló: %s" % error_string(err_w))
            if not FileAccess.file_exists(phys):
                return _err("verify falló: archivo GLB/glTF no existe tras escribir")
            var inspect := inspect_subtree_universal(target)
            if not (inspect.get("shaders", []) as Array).is_empty():
                warnings.append("ShaderMaterial personalizado no se conserva en glTF/GLB; usa .tscn/.tres para conservar shaders.")
            if int(inspect.get("animation_trees", 0)) > 0:
                warnings.append("AnimationTree no se exporta a GLB; solo Skeleton3D y AnimationPlayer.")
            return _ok({
                "formato": formato,
                "ruta_salida": ruta_salida,
                "ruta_fisica": phys,
                "preserves_geometry": true,
                "preserves_materials": true,
                "preserves_textures": true,
                "preserves_skeleton": int(inspect.get("skeletons", 0)) > 0,
                "preserves_animations": not (inspect.get("animation_clips", []) as Array).is_empty(),
                "requires_sidecar_files": formato == "gltf",
                "warnings": warnings,
            }, true)
        "tscn":
            bridge.call("_asignar_owner_recursivo", target, target)
            var packed := PackedScene.new()
            var err_p := packed.pack(target)
            if err_p != OK:
                return _err("PackedScene.pack falló: %s" % error_string(err_p))
            var err_s := ResourceSaver.save(packed, phys)
            if err_s != OK or not FileAccess.file_exists(phys):
                return _err("ResourceSaver.save falló para .tscn: %s" % error_string(err_s))
            return _ok({
                "formato": "tscn",
                "ruta_salida": ruta_salida,
                "ruta_fisica": phys,
                "preserves_geometry": true,
                "preserves_materials": true,
                "preserves_textures": true,
                "preserves_skeleton": true,
                "preserves_animations": true,
                "requires_sidecar_files": true,
                "warnings": [],
            }, true)
        "obj":
            var res_obj := _export_subtree_to_obj(target, phys)
            if not bool(res_obj.get("ok", false)):
                return _err(String(res_obj.get("error", "Error exportando OBJ")))
            return _ok(res_obj, true)
        "fbx":
            return _err("Godot 4.8 no incluye exportador FBX en runtime; exporta como .glb (estándar universal) o .tscn.")
        _:
            return _err("Formato de exportación no soportado: %s (usa glb, gltf, tscn u obj)" % formato)


static func _export_subtree_to_obj(root_node: Node, phys_obj_path: String) -> Dictionary:
    var mtl_name := phys_obj_path.get_file().get_basename() + ".mtl"
    var phys_mtl_path := phys_obj_path.get_base_dir().path_join(mtl_name)
    var obj_lines: Array[String] = ["# Exportado por VertilRealms", "mtllib %s" % mtl_name]
    var mtl_lines: Array[String] = ["# Materiales OBJ VertilRealms"]
    var v_offset := 1
    var vt_offset := 1
    var vn_offset := 1
    var exported_meshes := 0
    var root_xf_inv := Transform3D.IDENTITY
    if root_node is Node3D:
        root_xf_inv = (root_node as Node3D).global_transform.affine_inverse()

    var stack: Array[Node] = [root_node]
    while not stack.is_empty():
        var cur: Node = stack.pop_back()
        if cur is MeshInstance3D:
            var mi := cur as MeshInstance3D
            if mi.mesh != null:
                exported_meshes += 1
                var xf := root_xf_inv * mi.global_transform
                var basis_n := xf.basis.inverse().transposed()
                obj_lines.append("o %s" % mi.name)
                for si in range(mi.mesh.get_surface_count()):
                    var mat_id := "mat_%d_%d" % [exported_meshes, si]
                    var mat := mi.material_override if mi.material_override != null else mi.get_surface_override_material(si)
                    if mat == null:
                        mat = mi.mesh.surface_get_material(si)
                    var col := Color(0.8, 0.8, 0.8, 1.0)
                    if mat is StandardMaterial3D:
                        col = (mat as StandardMaterial3D).albedo_color
                    mtl_lines.append("newmtl %s" % mat_id)
                    mtl_lines.append("Kd %.4f %.4f %.4f" % [col.r, col.g, col.b])
                    obj_lines.append("usemtl %s" % mat_id)

                    var arrs := mi.mesh.surface_get_arrays(si)
                    var verts: PackedVector3Array = arrs[Mesh.ARRAY_VERTEX] if arrs.size() > Mesh.ARRAY_VERTEX and arrs[Mesh.ARRAY_VERTEX] is PackedVector3Array else PackedVector3Array()
                    var uvs: PackedVector2Array = arrs[Mesh.ARRAY_TEX_UV] if arrs.size() > Mesh.ARRAY_TEX_UV and arrs[Mesh.ARRAY_TEX_UV] is PackedVector2Array else PackedVector2Array()
                    var norms: PackedVector3Array = arrs[Mesh.ARRAY_NORMAL] if arrs.size() > Mesh.ARRAY_NORMAL and arrs[Mesh.ARRAY_NORMAL] is PackedVector3Array else PackedVector3Array()
                    var idxs: PackedInt32Array = arrs[Mesh.ARRAY_INDEX] if arrs.size() > Mesh.ARRAY_INDEX and arrs[Mesh.ARRAY_INDEX] is PackedInt32Array else PackedInt32Array()

                    for v in verts:
                        var wv := xf * v
                        obj_lines.append("v %.5f %.5f %.5f" % [wv.x, wv.y, wv.z])
                    for uv in uvs:
                        obj_lines.append("vt %.5f %.5f" % [uv.x, 1.0 - uv.y])
                    for n in norms:
                        var wn := (basis_n * n).normalized()
                        obj_lines.append("vn %.5f %.5f %.5f" % [wn.x, wn.y, wn.z])

                    var has_uv := uvs.size() == verts.size()
                    var has_n := norms.size() == verts.size()
                    if not idxs.is_empty():
                        for ti in range(0, idxs.size() - 2, 3):
                            obj_lines.append(_fmt_obj_tri(idxs[ti], idxs[ti + 1], idxs[ti + 2], v_offset, vt_offset, vn_offset, has_uv, has_n))
                    else:
                        for ti in range(0, verts.size() - 2, 3):
                            obj_lines.append(_fmt_obj_tri(ti, ti + 1, ti + 2, v_offset, vt_offset, vn_offset, has_uv, has_n))

                    v_offset += verts.size()
                    if has_uv:
                        vt_offset += uvs.size()
                    if has_n:
                        vn_offset += norms.size()
        for c in cur.get_children():
            stack.append(c)

    if exported_meshes == 0:
        return { "ok": false, "error": "No hay MeshInstance3D en '%s' para exportar a OBJ" % root_node.name }

    var f_obj := FileAccess.open(phys_obj_path, FileAccess.WRITE)
    if f_obj == null:
        return { "ok": false, "error": "No se pudo escribir OBJ en: %s" % phys_obj_path }
    f_obj.store_string("\n".join(obj_lines) + "\n")
    f_obj.close()

    var f_mtl := FileAccess.open(phys_mtl_path, FileAccess.WRITE)
    if f_mtl != null:
        f_mtl.store_string("\n".join(mtl_lines) + "\n")
        f_mtl.close()

    return {
        "ok": true,
        "formato": "obj",
        "ruta_fisica": phys_obj_path,
        "mtl_fisico": phys_mtl_path,
        "exported_meshes": exported_meshes,
        "preserves_geometry": true,
        "preserves_materials": true,
        "preserves_textures": false,
        "preserves_skeleton": false,
        "preserves_animations": false,
        "requires_sidecar_files": true,
        "warnings": [
            "OBJ solo exporta geometría estática y colores Kd (.mtl); no conserva Skeleton3D, animaciones ni shaders."
        ],
    }


static func _fmt_obj_tri(i0: int, i1: int, i2: int, vo: int, vto: int, vno: int, has_uv: bool, has_n: bool) -> String:
    return "f %s %s %s" % [
        _fmt_obj_vert(i0, vo, vto, vno, has_uv, has_n),
        _fmt_obj_vert(i1, vo, vto, vno, has_uv, has_n),
        _fmt_obj_vert(i2, vo, vto, vno, has_uv, has_n),
    ]


static func _fmt_obj_vert(i: int, vo: int, vto: int, vno: int, has_uv: bool, has_n: bool) -> String:
    if has_uv and has_n:
        return "%d/%d/%d" % [i + vo, i + vto, i + vno]
    elif has_n:
        return "%d//%d" % [i + vo, i + vno]
    elif has_uv:
        return "%d/%d" % [i + vo, i + vto]
    return "%d" % (i + vo)
