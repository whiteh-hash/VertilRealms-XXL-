class_name UnboundPointerSelector
extends Node
## PointerSelector (Opt-In) — Selector táctil / raycast 2D, 3D o cuadrícula lógica.
## Capa 2 / Módulo Opt-In (§3.2 PUENTE.md): útil para tablero, cartas, puzle o estrategia.

signal selected(info: Dictionary)
signal selection_cleared()

const MODES := ["grid", "2d", "3d"]

var _mode := "grid"
var _grid_origin := Vector2.ZERO
var _cell_size := Vector2(64.0, 64.0)
var _grid_cols := 8
var _grid_rows := 8
var _ray_length := 500.0
var _collision_mask := 0xFFFFFFFF
var _last_selection: Dictionary = {}
var _event_scope := ""


func configure(config: Dictionary) -> Dictionary:
    var mode := String(config.get("mode", "grid")).strip_edges().to_lower()
    if not MODES.has(mode):
        return { "ok": false, "error": "Modo de PointerSelector desconocido: %s" % mode }

    _mode = mode
    _event_scope = String(config.get("event_scope", ""))
    _ray_length = maxf(1.0, float(config.get("ray_length", 500.0)))
    _collision_mask = int(config.get("collision_mask", 0xFFFFFFFF))

    if config.has("origin") and config["origin"] is Vector2:
        _grid_origin = config["origin"]
    if config.has("cell_size") and config["cell_size"] is Vector2:
        var cs: Vector2 = config["cell_size"]
        _cell_size = Vector2(maxf(4.0, cs.x), maxf(4.0, cs.y))
    _grid_cols = maxi(1, int(config.get("cols", 8)))
    _grid_rows = maxi(1, int(config.get("rows", 8)))
    _last_selection = {}

    return {
        "ok": true,
        "mode": _mode,
        "cols": _grid_cols,
        "rows": _grid_rows,
        "cell_size": _cell_size,
    }


func _unhandled_input(event: InputEvent) -> void:
    if event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed:
        pick_at_screen_pos((event as InputEventScreenTouch).position)
    elif event is InputEventMouseButton:
        var mb := event as InputEventMouseButton
        if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
            pick_at_screen_pos(mb.position)


func pick_at_screen_pos(screen_pos: Vector2) -> Dictionary:
    var res: Dictionary
    match _mode:
        "grid":
            res = _pick_grid(screen_pos)
        "2d":
            res = _pick_2d(screen_pos)
        "3d":
            res = _pick_3d(screen_pos)
        _:
            res = { "hit": false }

    if bool(res.get("hit", false)):
        _last_selection = res.duplicate(true)
        selected.emit(res)
        _emit_bus("pointer_selected", res)
    else:
        _last_selection = {}
        selection_cleared.emit()
    return res


func get_last_selection() -> Dictionary:
    return _last_selection.duplicate(true)


func clear_selection() -> void:
    _last_selection = {}
    selection_cleared.emit()


func _pick_grid(screen_pos: Vector2) -> Dictionary:
    var local := screen_pos - _grid_origin
    var col := int(floorf(local.x / _cell_size.x))
    var row := int(floorf(local.y / _cell_size.y))
    if col < 0 or col >= _grid_cols or row < 0 or row >= _grid_rows:
        return { "hit": false, "mode": "grid", "screen_pos": screen_pos }
    return {
        "hit": true,
        "mode": "grid",
        "cell": Vector2i(col, row),
        "col": col,
        "row": row,
        "screen_pos": screen_pos,
    }


func _pick_2d(screen_pos: Vector2) -> Dictionary:
    var vp := get_viewport()
    if vp == null:
        return { "hit": false, "mode": "2d", "error": "Sin viewport" }
    var world_2d := vp.find_world_2d()
    if world_2d == null:
        return { "hit": false, "mode": "2d", "error": "Sin World2D" }
    var world_pos := vp.get_canvas_transform().affine_inverse() * screen_pos
    var query := PhysicsPointQueryParameters2D.new()
    query.position = world_pos
    query.collision_mask = _collision_mask
    query.collide_with_areas = true
    query.collide_with_bodies = true
    var hits := world_2d.direct_space_state.intersect_point(query, 1)
    if hits.is_empty():
        return { "hit": false, "mode": "2d", "world_pos": world_pos }
    var collider: Object = hits[0].get("collider")
    return {
        "hit": true,
        "mode": "2d",
        "world_pos": world_pos,
        "target_path": str((collider as Node).get_path()) if collider is Node else "",
        "target_name": String((collider as Node).name) if collider is Node else str(collider),
    }


func _pick_3d(screen_pos: Vector2) -> Dictionary:
    var vp := get_viewport()
    if vp == null:
        return { "hit": false, "mode": "3d", "error": "Sin viewport" }
    var cam := vp.get_camera_3d()
    if cam == null:
        return { "hit": false, "mode": "3d", "error": "No hay Camera3D activa en el viewport" }
    var world_3d := vp.find_world_3d()
    if world_3d == null:
        return { "hit": false, "mode": "3d", "error": "Sin World3D" }
    var from := cam.project_ray_origin(screen_pos)
    var to := from + cam.project_ray_normal(screen_pos) * _ray_length
    var query := PhysicsRayQueryParameters3D.create(from, to, _collision_mask)
    query.collide_with_areas = true
    query.collide_with_bodies = true
    var hit := world_3d.direct_space_state.intersect_ray(query)
    if hit.is_empty():
        return { "hit": false, "mode": "3d", "from": from, "to": to }
    var collider: Object = hit.get("collider")
    return {
        "hit": true,
        "mode": "3d",
        "position": hit.get("position", Vector3.ZERO),
        "normal": hit.get("normal", Vector3.UP),
        "target_path": str((collider as Node).get_path()) if collider is Node else "",
        "target_name": String((collider as Node).name) if collider is Node else str(collider),
    }


func _emit_bus(ev_name: String, payload: Dictionary) -> void:
    if _event_scope == "" or not is_inside_tree() or get_tree() == null:
        return
    var core := get_tree().root.get_node_or_null(NodePath("UnboundCore"))
    if core != null:
        var bus := core.get("events") as UnboundEventBus
        if bus != null:
            bus.emit_event(ev_name, payload, _event_scope)
