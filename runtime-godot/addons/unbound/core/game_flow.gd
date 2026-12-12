class_name UnboundGameFlow
extends Node
## GameFlow — Máquina de estados y transiciones definida por cada juego.
## Parte de los 6 Servicios Base universales (Capa 1, CORE_CONTRACTS.md §1).
## NO impone secuencia rígida de pantallas ni supuestos de género.

signal state_changed(previous_state: String, new_state: String, context: Dictionary)
signal transition_rejected(from_state: String, to_state: String, reason: String)
signal scene_loaded(state_id: String, scene_path: String)

var scene_host: Node = null

var _states: Dictionary = {}
var _transitions: Dictionary = {} # key: "%s::%s" % [from_state, trigger_name] -> to_state
var _allowed_edges: Dictionary = {} # key: "%s->%s" % [from_state, to_state] -> true
var _strict_transitions := false
var _current_state := ""
var _history: Array = []
var _active_scene_node: Node = null


func register_state(state_id: String, config: Dictionary = {}) -> Dictionary:
    var id := state_id.strip_edges()
    if id == "":
        return { "ok": false, "error": "state_id no puede estar vacío", "state_id": "" }
    var data_val: Variant = config.get("data", {})
    var data_dict: Dictionary = data_val.duplicate(true) if data_val is Dictionary else {}
    _states[id] = {
        "scene_path": String(config.get("scene_path", "")),
        "pauses_tree": bool(config.get("pauses_tree", false)),
        "data": data_dict,
    }
    return { "ok": true, "error": null, "state_id": id }


func register_transition(from_state: String, to_state: String, trigger_name: String = "") -> Dictionary:
    var from_id := from_state.strip_edges()
    var to_id := to_state.strip_edges()
    if from_id == "" or to_id == "":
        return { "ok": false, "error": "from_state y to_state son obligatorios" }
    var trig := trigger_name.strip_edges()
    if trig == "":
        trig = to_id
    _transitions["%s::%s" % [from_id, trig]] = to_id
    _allowed_edges["%s->%s" % [from_id, to_id]] = true
    return {
        "ok": true,
        "error": null,
        "from_state": from_id,
        "to_state": to_id,
        "trigger": trig,
    }


func set_strict_transitions(strict: bool) -> void:
    _strict_transitions = strict


func is_strict_transitions() -> bool:
    return _strict_transitions


func go_to(state_id: String, context: Dictionary = {}, instantiate_scene: bool = false) -> Dictionary:
    return _execute_go_to(state_id, context, instantiate_scene, false)


func trigger(trigger_name: String, context: Dictionary = {}, instantiate_scene: bool = false) -> Dictionary:
    var trig := trigger_name.strip_edges()
    if trig == "":
        var reason := "trigger vacío"
        transition_rejected.emit(_current_state, "", reason)
        return { "ok": false, "error": reason, "state_id": _current_state }
    var target := ""
    var specific_key := "%s::%s" % [_current_state, trig]
    var wildcard_key := "*::%s" % trig
    if _transitions.has(specific_key):
        target = String(_transitions[specific_key])
    elif _transitions.has(wildcard_key):
        target = String(_transitions[wildcard_key])
    else:
        var reason := "No existe transición para trigger '%s' desde '%s'" % [trig, _current_state]
        transition_rejected.emit(_current_state, "", reason)
        return { "ok": false, "error": reason, "state_id": _current_state }
    return _execute_go_to(target, context, instantiate_scene, true)


func _execute_go_to(state_id: String, context: Dictionary, instantiate_scene: bool, via_trigger: bool) -> Dictionary:
    var target_id := state_id.strip_edges()
    if not _states.has(target_id):
        var reason := "Estado no registrado: %s" % target_id
        transition_rejected.emit(_current_state, target_id, reason)
        return { "ok": false, "error": reason, "state_id": _current_state }

    if _strict_transitions and not via_trigger and _current_state != "" and _current_state != target_id:
        var direct_edge := "%s->%s" % [_current_state, target_id]
        var wild_edge := "*->%s" % target_id
        if not _allowed_edges.has(direct_edge) and not _allowed_edges.has(wild_edge):
            var reason := "Transición rechazada en modo estricto: '%s' -> '%s'" % [_current_state, target_id]
            transition_rejected.emit(_current_state, target_id, reason)
            return { "ok": false, "error": reason, "state_id": _current_state }

    var cfg: Dictionary = _states[target_id]
    var scene_path := String(cfg.get("scene_path", ""))
    var did_load_scene := false
    if instantiate_scene and scene_path != "":
        var load_res := _mount_scene(target_id, scene_path)
        if not bool(load_res.get("ok", false)):
            var reason := String(load_res.get("error", "Error cargando escena"))
            transition_rejected.emit(_current_state, target_id, reason)
            return { "ok": false, "error": reason, "state_id": _current_state }
        did_load_scene = true

    var prev := _current_state
    _current_state = target_id
    var ctx_copy: Dictionary = context.duplicate(true)
    _history.append({
        "from": prev,
        "to": target_id,
        "context": ctx_copy,
    })

    if is_inside_tree() and get_tree() != null:
        get_tree().paused = bool(cfg.get("pauses_tree", false))

    state_changed.emit(prev, target_id, ctx_copy)
    return {
        "ok": true,
        "error": null,
        "previous_state": prev,
        "state_id": target_id,
        "scene_loaded": did_load_scene,
    }


func _mount_scene(state_id: String, scene_path: String) -> Dictionary:
    if not ResourceLoader.exists(scene_path):
        return { "ok": false, "error": "Escena no encontrada: %s" % scene_path }
    var packed := load(scene_path) as PackedScene
    if packed == null:
        return { "ok": false, "error": "El recurso no es PackedScene: %s" % scene_path }
    var instance := packed.instantiate()
    if instance == null:
        return { "ok": false, "error": "No se pudo instanciar la escena: %s" % scene_path }
    if _active_scene_node != null and is_instance_valid(_active_scene_node):
        if _active_scene_node.get_parent() != null:
            _active_scene_node.get_parent().remove_child(_active_scene_node)
        _active_scene_node.free()
        _active_scene_node = null
    var host: Node = scene_host if (scene_host != null and is_instance_valid(scene_host)) else self
    host.add_child(instance)
    _active_scene_node = instance
    scene_loaded.emit(state_id, scene_path)
    return { "ok": true }


func get_current_state() -> String:
    return _current_state


func get_state_config(state_id: String) -> Dictionary:
    if not _states.has(state_id):
        return {}
    return (_states[state_id] as Dictionary).duplicate(true)


func get_history() -> Array:
    return _history.duplicate(true)


func get_registered_states() -> Array:
    var keys := _states.keys()
    keys.sort()
    return keys


func reset() -> void:
    if is_inside_tree() and get_tree() != null:
        get_tree().paused = false
    if _active_scene_node != null and is_instance_valid(_active_scene_node):
        if _active_scene_node.get_parent() != null:
            _active_scene_node.get_parent().remove_child(_active_scene_node)
        _active_scene_node.free()
    _active_scene_node = null
    _states.clear()
    _transitions.clear()
    _allowed_edges.clear()
    _strict_transitions = false
    _current_state = ""
    _history.clear()
