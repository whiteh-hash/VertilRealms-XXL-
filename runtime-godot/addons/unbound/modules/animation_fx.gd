class_name UnboundAnimationFx
extends RefCounted
## AnimationFx (Fase 2 Opt-In) — Helpers procedurales sobre AnimationPlayer.


static func add_clip(target_node: Node, clip_name: String, duration: float, loop: bool, tracks: Array, player_name: String = "AnimationPlayer") -> Dictionary:
    var cname := clip_name.strip_edges()
    if cname == "":
        return { "ok": false, "error": "nombre_clip vacío" }

    var player: AnimationPlayer = target_node as AnimationPlayer
    if player == null:
        player = target_node.get_node_or_null(NodePath(player_name)) as AnimationPlayer
    if player == null:
        player = AnimationPlayer.new()
        player.name = player_name
        target_node.add_child(player)

    var lib_name := &""
    var lib: AnimationLibrary = player.get_animation_library(lib_name) if player.has_animation_library(lib_name) else null
    if lib == null:
        lib = AnimationLibrary.new()
        player.add_animation_library(lib_name, lib)

    var anim := Animation.new()
    anim.length = maxf(0.05, duration)
    anim.loop_mode = Animation.LOOP_LINEAR if loop else Animation.LOOP_NONE

    var tracks_added := 0
    for raw_t in tracks:
        if not (raw_t is Dictionary):
            continue
        var td := raw_t as Dictionary
        var npath := String(td.get("node_path", "."))
        var prop := String(td.get("property", ""))
        if prop == "":
            continue
        var full_path := NodePath("%s:%s" % [npath, prop])
        var tidx := anim.add_track(Animation.TYPE_VALUE)
        anim.track_set_path(tidx, full_path)
        var keys_raw: Variant = td.get("keys", [])
        if keys_raw is Array:
            for raw_k in (keys_raw as Array):
                if raw_k is Dictionary:
                    var kd := raw_k as Dictionary
                    anim.track_insert_key(tidx, float(kd.get("time", 0.0)), kd.get("value"))
        tracks_added += 1

    if lib.has_animation(StringName(cname)):
        lib.remove_animation(StringName(cname))
    var err := lib.add_animation(StringName(cname), anim)
    if err != OK:
        return { "ok": false, "error": "No se pudo añadir animación '%s': %s" % [cname, error_string(err)] }

    return {
        "ok": true,
        "player_path": str(player.get_path()),
        "clip": cname,
        "duration": anim.length,
        "loop": loop,
        "tracks_added": tracks_added,
    }


static func control_playback(player: AnimationPlayer, action: String, clip: String = "", speed: float = 1.0, seek_time: float = 0.0) -> Dictionary:
    if player == null:
        return { "ok": false, "error": "El nodo no es un AnimationPlayer válido" }

    var act := action.strip_edges().to_lower()
    player.speed_scale = clampf(speed, -5.0, 5.0)

    match act:
        "play":
            var target_clip := clip.strip_edges()
            if target_clip != "":
                if not player.has_animation(StringName(target_clip)):
                    return { "ok": false, "error": "El clip no existe en AnimationPlayer: %s" % target_clip }
                player.play(StringName(target_clip))
            else:
                player.play()
        "pause":
            player.pause()
        "stop":
            player.stop()
        "seek":
            if clip.strip_edges() != "" and player.has_animation(StringName(clip.strip_edges())):
                player.assigned_animation = StringName(clip.strip_edges())
            player.seek(maxf(0.0, seek_time), true)
        _:
            return { "ok": false, "error": "Acción de animación desconocida (esperado: play, pause, stop, seek): %s" % act }

    var pos: float = player.current_animation_position if String(player.current_animation) != "" else 0.0
    return {
        "ok": true,
        "action": act,
        "playing": player.is_playing(),
        "current_animation": String(player.current_animation),
        "position": pos,
        "speed_scale": player.speed_scale,
    }
