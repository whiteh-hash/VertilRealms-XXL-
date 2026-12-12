class_name GodotBridgeFase2Media
extends RefCounted
## Fase 2 (Opt-In) — Herramientas de animación, partículas, audio espacial 2D/3D y mallas/LOD.
## PUENTE.md §4: animation_add_clip, animation_play_control, particles_emit_setup,
## audio_play_2d3d, audio_attach_sfx, mesh_lod_generate, mesh_import_validate.

const _AnimationFx = preload("res://addons/unbound/modules/animation_fx.gd")
const _VisualFx = preload("res://addons/unbound/modules/visual_fx.gd")
const _SpatialAudioFx = preload("res://addons/unbound/modules/spatial_audio_fx.gd")
const _MeshPipelineFx = preload("res://addons/unbound/modules/mesh_pipeline_fx.gd")

const MEDIA_TOOLS := [
    "animation_add_clip",
    "animation_play_control",
    "particles_emit_setup",
    "audio_play_2d3d",
    "audio_attach_sfx",
    "mesh_lod_generate",
    "mesh_import_validate",
]


static func handles(herramienta: String) -> bool:
    return MEDIA_TOOLS.has(herramienta)


static func dispatch(bridge: Node, herramienta: String, args: Dictionary) -> Dictionary:
    match herramienta:
        "animation_add_clip":
            return _t_animation_add_clip(bridge, args)
        "animation_play_control":
            return _t_animation_play_control(bridge, args)
        "particles_emit_setup":
            return _t_particles_emit_setup(bridge, args)
        "audio_play_2d3d":
            return _t_audio_play_2d3d(bridge, args)
        "audio_attach_sfx":
            return _t_audio_attach_sfx(bridge, args)
        "mesh_lod_generate":
            return _t_mesh_lod_generate(bridge, args)
        "mesh_import_validate":
            return _t_mesh_import_validate(bridge, args)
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


static func _convert_tracks(bridge: Node, tracks_raw: Array) -> Array:
    var converted: Array = []
    for raw_t in tracks_raw:
        if not (raw_t is Dictionary):
            continue
        var td := (raw_t as Dictionary).duplicate(true)
        var keys_out: Array = []
        var keys_in: Variant = td.get("keys", [])
        if keys_in is Array:
            for raw_k in (keys_in as Array):
                if raw_k is Dictionary:
                    var kd := (raw_k as Dictionary).duplicate(true)
                    kd["value"] = bridge.call("_a_variant", kd.get("value"))
                    keys_out.append(kd)
        td["keys"] = keys_out
        converted.append(td)
    return converted


static func _t_animation_add_clip(bridge: Node, args: Dictionary) -> Dictionary:
    var nodo_path := String(args.get("nodo", "")).strip_edges()
    var target := bridge.get_tree().root.get_node_or_null(NodePath(nodo_path))
    if target == null:
        return _err("El nodo destino no existe: %s" % nodo_path)

    var clip_name := String(args.get("nombre_clip", "")).strip_edges()
    var duration := float(args.get("duracion", 1.0))
    var loop := bool(args.get("loop", false))
    var tracks_in: Array = args.get("tracks", []) if args.get("tracks", []) is Array else []
    var tracks := _convert_tracks(bridge, tracks_in)
    var player_name := String(args.get("player_name", "AnimationPlayer"))

    var res := _AnimationFx.add_clip(target, clip_name, duration, loop, tracks, player_name)
    if not bool(res.get("ok", false)):
        return _err(String(res.get("error", "Error añadiendo clip")), res)

    var player := bridge.get_tree().root.get_node_or_null(NodePath(String(res["player_path"]))) as AnimationPlayer
    if player == null or not player.has_animation(StringName(clip_name)):
        return _err("verify falló: clip no visible en AnimationPlayer", res)
    return _ok(res)


static func _t_animation_play_control(bridge: Node, args: Dictionary) -> Dictionary:
    var nodo_path := String(args.get("nodo", "")).strip_edges()
    var player := bridge.get_tree().root.get_node_or_null(NodePath(nodo_path)) as AnimationPlayer
    if player == null:
        return _err("El nodo AnimationPlayer no existe: %s" % nodo_path)
    var res := _AnimationFx.control_playback(
        player,
        String(args.get("accion", "play")),
        String(args.get("clip", "")),
        float(args.get("speed", 1.0)),
        float(args.get("time", 0.0))
    )
    if not bool(res.get("ok", false)):
        return _err(String(res.get("error", "Error controlando animación")), res)
    return _ok(res)


static func _t_particles_emit_setup(bridge: Node, args: Dictionary) -> Dictionary:
    var parent_path := String(args.get("padre", "/root")).strip_edges()
    var parent := bridge.get_tree().root.get_node_or_null(NodePath(parent_path))
    if parent == null:
        return _err("El nodo padre no existe: %s" % parent_path)
    var name_str := String(args.get("nombre", "ParticlesFX")).strip_edges()
    if name_str == "":
        name_str = "ParticlesFX"
    var mode := String(args.get("mode", "3d_cpu")).strip_edges()
    var pos: Variant = bridge.call("_a_variant", args.get("position", null))
    var color: Variant = bridge.call("_a_variant", args.get("color", null))

    var pnode := _VisualFx.setup_particles(parent, name_str, mode, args, pos, color)
    if not pnode.is_inside_tree():
        return _err("verify falló: el nodo de partículas no quedó en el árbol")
    return _ok({
        "ruta": str(pnode.get_path()),
        "clase": pnode.get_class(),
        "amount": pnode.get("amount"),
        "emitting": pnode.get("emitting"),
    })


static func _t_audio_play_2d3d(bridge: Node, args: Dictionary) -> Dictionary:
    var parent_path := String(args.get("padre", "/root")).strip_edges()
    var parent := bridge.get_tree().root.get_node_or_null(NodePath(parent_path))
    if parent == null:
        return _err("El nodo padre no existe: %s" % parent_path)
    var core := bridge.get_tree().root.get_node_or_null(NodePath("UnboundCore"))
    if core != null:
        var audio: Variant = core.get("audio")
        if audio != null and audio.has_method("ensure_default_buses"):
            audio.call("ensure_default_buses")

    var name_str := String(args.get("nombre", "SpatialAudio")).strip_edges()
    if name_str == "":
        name_str = "SpatialAudio"
    var dim := String(args.get("dimension", "3d"))
    var pos: Variant = bridge.call("_a_variant", args.get("position", null))
    var res := _SpatialAudioFx.create_or_update_spatial(parent, name_str, dim, args, pos)
    if not bool(res.get("ok", false)):
        return _err(String(res.get("error", "Error en audio_play_2d3d")), res)
    return _ok(res)


static func _t_audio_attach_sfx(bridge: Node, args: Dictionary) -> Dictionary:
    var emisor_path := String(args.get("emisor", "")).strip_edges()
    var emisor := bridge.get_tree().root.get_node_or_null(NodePath(emisor_path))
    if emisor == null:
        return _err("El nodo emisor no existe: %s" % emisor_path)
    var core := bridge.get_tree().root.get_node_or_null(NodePath("UnboundCore"))
    if core != null:
        var audio: Variant = core.get("audio")
        if audio != null and audio.has_method("ensure_default_buses"):
            audio.call("ensure_default_buses")

    var senal := String(args.get("senal", args.get("señal", ""))).strip_edges()
    var res := _SpatialAudioFx.attach_sfx_on_signal(emisor, senal, args)
    if not bool(res.get("ok", false)):
        return _err(String(res.get("error", "Error adjuntando SFX a señal")), res)
    return _ok(res)


static func _t_mesh_lod_generate(bridge: Node, args: Dictionary) -> Dictionary:
    var node_path := String(args.get("nodo", "")).strip_edges()
    var geom := bridge.get_tree().root.get_node_or_null(NodePath(node_path)) as GeometryInstance3D
    if geom == null:
        return _err("El nodo GeometryInstance3D no existe: %s" % node_path)
    var res := _MeshPipelineFx.configure_lod(geom, args)
    if not bool(res.get("ok", false)):
        return _err(String(res.get("error", "Error configurando LOD")), res)
    return _ok(res)


static func _t_mesh_import_validate(bridge: Node, args: Dictionary) -> Dictionary:
    var budget := int(args.get("budget_triangles", 15000))
    var req_normals := bool(args.get("require_normals", false))
    var ruta := String(args.get("ruta", "")).strip_edges()
    var nodo_path := String(args.get("nodo", "")).strip_edges()

    if ruta != "":
        var phys := String(bridge.call("_ruta_escritura", ruta))
        var lpath := ruta if ResourceLoader.exists(ruta) else phys
        var loaded: Resource = load(lpath)
        if loaded == null:
            return _err("No se pudo cargar recurso de malla/escena: %s" % ruta)
        if loaded is Mesh:
            var st := _MeshPipelineFx.inspect_mesh(loaded as Mesh)
            var ok_b: bool = int(st["triangles"]) <= budget and (not req_normals or bool(st["has_normals"]))
            st["within_budget"] = ok_b
            st["budget_triangles"] = budget
            if not ok_b:
                return _err("La malla excede presupuesto móvil o carece de normales", st)
            return _ok(st, false)
        elif loaded is PackedScene:
            var inst := (loaded as PackedScene).instantiate()
            var report := _MeshPipelineFx.validate_subtree_budget(inst, budget, req_normals)
            inst.free()
            if not bool(report.get("ok", false)):
                return _err(String(report.get("error", "Escena fuera de presupuesto de malla")), report)
            return _ok(report, false)
        return _err("El recurso no es Mesh ni PackedScene: %s" % loaded.get_class())

    if nodo_path != "":
        var target := bridge.get_tree().root.get_node_or_null(NodePath(nodo_path))
        if target == null:
            return _err("El nodo no existe: %s" % nodo_path)
        var report := _MeshPipelineFx.validate_subtree_budget(target, budget, req_normals)
        if not bool(report.get("ok", false)):
            return _err(String(report.get("error", "Subárbol fuera de presupuesto de malla")), report)
        return _ok(report, false)

    return _err("Pasa 'ruta' (Mesh/.tscn) o 'nodo' para validar presupuesto de mallas")
