class_name UnboundCameraRig
extends Node
## CameraRig (Opt-In) — Cámara configurable 2D/3D (fija, seguimiento u orbital).
## Capa 2 / Módulo Opt-In (§3.2 PUENTE.md): opcional, no obligatorio.

signal camera_configured(mode: String, active_camera_path: String)

const MODES := ["2d_fixed", "2d_follow", "3d_fixed", "3d_follow", "3d_orbital", "3d_top_down"]

var _mode := "3d_follow"
var _target_path: NodePath = NodePath("")
var _target_node: Node = null
var _cam2d: Camera2D = null
var _cam3d: Camera3D = null
var _offset3d := Vector3(0.0, 3.5, 6.5)
var _look_offset3d := Vector3(0.0, 0.8, 0.0)
var _offset2d := Vector2.ZERO
var _smoothing := 8.0
var _yaw := 0.0
var _pitch := -0.45
var _distance := 7.0
var _zoom2d := Vector2.ONE


func configure(config: Dictionary) -> Dictionary:
    var mode := String(config.get("mode", "3d_follow")).strip_edges().to_lower()
    if not MODES.has(mode):
        return { "ok": false, "error": "Modo de cámara no soportado: %s" % mode }

    _mode = mode
    _smoothing = clampf(float(config.get("smoothing", 8.0)), 0.0, 60.0)
    _yaw = float(config.get("yaw", 0.0))
    _pitch = clampf(float(config.get("pitch", -0.45)), -1.4, 0.6)
    _distance = maxf(0.5, float(config.get("distance", 7.0)))

    if config.has("target") and String(config.get("target", "")) != "":
        _target_path = NodePath(String(config.get("target", "")))
        _target_node = get_node_or_null(_target_path)
    else:
        _target_path = NodePath("")
        _target_node = null

    if config.has("offset3d") and config.get("offset3d") is Vector3:
        _offset3d = config["offset3d"]
    if config.has("look_offset3d") and config.get("look_offset3d") is Vector3:
        _look_offset3d = config["look_offset3d"]
    if config.has("offset2d") and config.get("offset2d") is Vector2:
        _offset2d = config["offset2d"]
    if config.has("zoom"):
        var z := clampf(float(config.get("zoom", 1.0)), 0.2, 5.0)
        _zoom2d = Vector2(z, z)

    _rebuild_camera(config)
    step_update(0.0)

    var cam := get_active_camera()
    var cam_path := str(cam.get_path()) if (cam != null and cam.is_inside_tree()) else ""
    camera_configured.emit(_mode, cam_path)
    return {
        "ok": true,
        "mode": _mode,
        "is_3d": is_3d(),
        "current": is_camera_current(),
        "camera_path": cam_path,
    }


func set_target(target: Node) -> void:
    _target_node = target
    _target_path = target.get_path() if (target != null and target.is_inside_tree()) else NodePath("")


func orbit(delta_yaw: float, delta_pitch: float) -> void:
    _yaw += delta_yaw
    _pitch = clampf(_pitch + delta_pitch, -1.4, 0.6)


func set_zoom(factor: float) -> void:
    var z := clampf(factor, 0.2, 5.0)
    _zoom2d = Vector2(z, z)
    if _cam2d != null:
        _cam2d.zoom = _zoom2d


func get_active_camera() -> Node:
    return _cam3d if is_3d() else _cam2d


func is_3d() -> bool:
    return _mode.begins_with("3d")


func is_camera_current() -> bool:
    if _cam3d != null and is_instance_valid(_cam3d):
        return _cam3d.current
    if _cam2d != null and is_instance_valid(_cam2d):
        return _cam2d.enabled
    return false


func get_mode() -> String:
    return _mode


func _physics_process(delta: float) -> void:
    step_update(delta)


func step_update(delta: float) -> void:
    if _target_node == null and _target_path != NodePath("") and is_inside_tree():
        _target_node = get_tree().root.get_node_or_null(_target_path)

    if is_3d():
        _update_3d(delta)
    else:
        _update_2d(delta)


func _update_2d(delta: float) -> void:
    if _cam2d == null or not is_instance_valid(_cam2d):
        return
    if _mode == "2d_follow" and _target_node is Node2D:
        var desired := (_target_node as Node2D).global_position + _offset2d
        if delta <= 0.0 or _smoothing <= 0.0:
            _cam2d.global_position = desired
        else:
            _cam2d.global_position = _cam2d.global_position.lerp(desired, clampf(_smoothing * delta, 0.0, 1.0))


func _update_3d(delta: float) -> void:
    if _cam3d == null or not is_instance_valid(_cam3d):
        return
    var anchor := (_target_node as Node3D).global_position if (_target_node is Node3D) else Vector3.ZERO
    var desired := _cam3d.global_position
    match _mode:
        "3d_fixed":
            desired = _offset3d
        "3d_follow":
            desired = anchor + _offset3d
        "3d_top_down":
            desired = anchor + Vector3(0.0, maxf(4.0, _offset3d.y), maxf(0.1, _offset3d.z * 0.25))
        "3d_orbital":
            var cos_p := cos(_pitch)
            var orbit_vec := Vector3(
                sin(_yaw) * cos_p,
                -sin(_pitch),
                cos(_yaw) * cos_p
            ) * _distance
            desired = anchor + orbit_vec

    if _mode != "3d_fixed":
        if delta <= 0.0 or _smoothing <= 0.0:
            _cam3d.global_position = desired
        else:
            _cam3d.global_position = _cam3d.global_position.lerp(desired, clampf(_smoothing * delta, 0.0, 1.0))
        var look_target := anchor + _look_offset3d
        if _cam3d.global_position.distance_to(look_target) > 0.01:
            _cam3d.look_at(look_target, Vector3.UP)
    else:
        _cam3d.global_position = desired


func _rebuild_camera(config: Dictionary) -> void:
    for c in get_children():
        remove_child(c)
        c.free()
    _cam2d = null
    _cam3d = null

    if is_3d():
        _cam3d = Camera3D.new()
        _cam3d.name = "Camera3D"
        _cam3d.fov = clampf(float(config.get("fov", 70.0)), 20.0, 120.0)
        _cam3d.near = clampf(float(config.get("near", 0.08)), 0.01, 5.0)
        _cam3d.far = clampf(float(config.get("far", 8000.0)), 100.0, 32000.0)
        _cam3d.current = true
        add_child(_cam3d)
        _cam3d.position = _offset3d
    else:
        _cam2d = Camera2D.new()
        _cam2d.name = "Camera2D"
        _cam2d.zoom = _zoom2d
        _cam2d.enabled = true
        add_child(_cam2d)
        _cam2d.make_current()
        _cam2d.position = _offset2d
