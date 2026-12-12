class_name UnboundMeshPipelineFx
extends RefCounted
## MeshPipelineFx (Fase 2 Opt-In) — Configuración de LOD/visibilidad por distancia
## y validación de presupuesto móvil (vértices, triángulos, superficies, normales).


static func configure_lod(mesh_instance: GeometryInstance3D, cfg: Dictionary) -> Dictionary:
    if mesh_instance == null:
        return { "ok": false, "error": "El nodo debe heredar de GeometryInstance3D / MeshInstance3D" }

    var begin := maxf(0.0, float(cfg.get("begin", 0.0)))
    var end_dist := maxf(begin, float(cfg.get("end", 80.0)))
    var margin := maxf(0.0, float(cfg.get("fade_margin", 2.0)))

    mesh_instance.visibility_range_begin = begin
    mesh_instance.visibility_range_end = end_dist
    mesh_instance.visibility_range_begin_margin = margin if begin > 0.0 else 0.0
    mesh_instance.visibility_range_end_margin = margin
    var fade := String(cfg.get("fade_mode", "self")).to_lower()
    match fade:
        "disabled":
            mesh_instance.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
        "dependencies":
            mesh_instance.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DEPENDENCIES
        _:
            mesh_instance.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF

    var lod_bias := clampf(float(cfg.get("lod_bias", 1.0)), 0.1, 10.0)
    mesh_instance.lod_bias = lod_bias

    var stats := {}
    if mesh_instance is MeshInstance3D and (mesh_instance as MeshInstance3D).mesh != null:
        stats = inspect_mesh((mesh_instance as MeshInstance3D).mesh)

    return {
        "ok": true,
        "ruta": str(mesh_instance.get_path()) if mesh_instance.is_inside_tree() else mesh_instance.name,
        "begin": mesh_instance.visibility_range_begin,
        "end": mesh_instance.visibility_range_end,
        "lod_bias": mesh_instance.lod_bias,
        "mesh_stats": stats,
    }


static func inspect_mesh(mesh: Mesh) -> Dictionary:
    if mesh == null:
        return { "surfaces": 0, "vertices": 0, "triangles": 0, "has_normals": false }
    var surf_count := mesh.get_surface_count()
    var total_verts := 0
    var total_tris := 0
    var has_normals := false
    for s in range(surf_count):
        var arrays := mesh.surface_get_arrays(s)
        if arrays.size() > Mesh.ARRAY_VERTEX and arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array:
            var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
            total_verts += verts.size()
            if arrays.size() > Mesh.ARRAY_INDEX and arrays[Mesh.ARRAY_INDEX] is PackedInt32Array and (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() > 0:
                total_tris += int((arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3.0)
            else:
                total_tris += int(verts.size() / 3.0)
        if arrays.size() > Mesh.ARRAY_NORMAL and arrays[Mesh.ARRAY_NORMAL] is PackedVector3Array and (arrays[Mesh.ARRAY_NORMAL] as PackedVector3Array).size() > 0:
            has_normals = true
    return {
        "surfaces": surf_count,
        "vertices": total_verts,
        "triangles": total_tris,
        "has_normals": has_normals,
    }


static func validate_subtree_budget(root: Node, budget_triangles: int = 15000, require_normals: bool = false) -> Dictionary:
    if root == null:
        return { "ok": false, "error": "Nodo raíz nulo" }
    var mesh_nodes: Array = []
    _collect_meshes(root, mesh_nodes)
    if mesh_nodes.is_empty():
        return { "ok": false, "error": "No se encontraron MeshInstance3D en el subárbol" }

    var total_verts := 0
    var total_tris := 0
    var items: Array = []
    var missing_normals: Array = []

    for mnode in mesh_nodes:
        var mi := mnode as MeshInstance3D
        if mi.mesh == null:
            continue
        var st := inspect_mesh(mi.mesh)
        total_verts += int(st["vertices"])
        total_tris += int(st["triangles"])
        if require_normals and not bool(st["has_normals"]):
            missing_normals.append(str(mi.name))
        items.append({
            "node": str(mi.name),
            "surfaces": st["surfaces"],
            "vertices": st["vertices"],
            "triangles": st["triangles"],
            "has_normals": st["has_normals"],
        })

    var within_budget := total_tris <= budget_triangles and (not require_normals or missing_normals.is_empty())
    return {
        "ok": within_budget,
        "within_budget": within_budget,
        "budget_triangles": budget_triangles,
        "total_triangles": total_tris,
        "total_vertices": total_verts,
        "mesh_count": items.size(),
        "missing_normals": missing_normals,
        "meshes": items,
    }


static func _collect_meshes(node: Node, out: Array) -> void:
    if node is MeshInstance3D:
        out.append(node)
    for c in node.get_children():
        _collect_meshes(c, out)
