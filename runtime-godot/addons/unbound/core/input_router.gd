class_name UnboundInputRouter
extends Node
## InputRouter — Registro dinámico de acciones en InputMap y emisión virtual.
## Parte de los 6 Servicios Base universales (Capa 1, CORE_CONTRACTS.md §4).

signal action_triggered(action_name: String, strength: float, pressed: bool)
signal action_registered(action_name: String, bindings_count: int)
signal sensitivity_changed(sensitivity: float, invert_y: bool)

const KEY_NAMES := {
    "A": KEY_A, "B": KEY_B, "C": KEY_C, "D": KEY_D, "E": KEY_E, "F": KEY_F,
    "G": KEY_G, "H": KEY_H, "I": KEY_I, "J": KEY_J, "K": KEY_K, "L": KEY_L,
    "M": KEY_M, "N": KEY_N, "O": KEY_O, "P": KEY_P, "Q": KEY_Q, "R": KEY_R,
    "S": KEY_S, "T": KEY_T, "U": KEY_U, "V": KEY_V, "W": KEY_W, "X": KEY_X,
    "Y": KEY_Y, "Z": KEY_Z,
    "0": KEY_0, "1": KEY_1, "2": KEY_2, "3": KEY_3, "4": KEY_4,
    "5": KEY_5, "6": KEY_6, "7": KEY_7, "8": KEY_8, "9": KEY_9,
    "SPACE": KEY_SPACE, "ENTER": KEY_ENTER, "RETURN": KEY_ENTER,
    "ESCAPE": KEY_ESCAPE, "ESC": KEY_ESCAPE, "TAB": KEY_TAB,
    "BACKSPACE": KEY_BACKSPACE, "SHIFT": KEY_SHIFT, "CTRL": KEY_CTRL, "ALT": KEY_ALT,
    "LEFT": KEY_LEFT, "RIGHT": KEY_RIGHT, "UP": KEY_UP, "DOWN": KEY_DOWN,
    "F1": KEY_F1, "F2": KEY_F2, "F3": KEY_F3, "F4": KEY_F4,
    "F5": KEY_F5, "F6": KEY_F6, "F7": KEY_F7, "F8": KEY_F8,
    "F9": KEY_F9, "F10": KEY_F10, "F11": KEY_F11, "F12": KEY_F12,
}

var _registered_actions: Dictionary = {} # action_name -> { "bindings": Array, "deadzone": float }
var _sensitivity := 1.0
var _invert_y := false


func register_action(action_name: String, bindings: Array = [], deadzone: float = 0.2) -> Dictionary:
    var act := action_name.strip_edges()
    if act == "":
        return { "ok": false, "error": "action_name vacío" }

    var dz := clampf(deadzone, 0.0, 1.0)
    var built_events: Array[InputEvent] = []
    for raw_binding in bindings:
        if not (raw_binding is Dictionary):
            return { "ok": false, "error": "Cada binding debe ser un Dictionary" }
        var res := _build_event(raw_binding as Dictionary)
        if not bool(res.get("ok", false)):
            return { "ok": false, "error": String(res.get("error", "Binding inválido")) }
        built_events.append(res["event"] as InputEvent)

    if not InputMap.has_action(act):
        InputMap.add_action(act, dz)
    else:
        InputMap.action_set_deadzone(act, dz)
        InputMap.action_erase_events(act)

    for ev in built_events:
        InputMap.action_add_event(act, ev)

    _registered_actions[act] = {
        "bindings": bindings.duplicate(true),
        "deadzone": dz,
    }
    action_registered.emit(act, built_events.size())
    return {
        "ok": true,
        "error": null,
        "action": act,
        "bindings_count": built_events.size(),
        "deadzone": dz,
    }


func unregister_action(action_name: String) -> bool:
    var act := action_name.strip_edges()
    var existed := _registered_actions.has(act) or InputMap.has_action(act)
    _registered_actions.erase(act)
    if InputMap.has_action(act):
        InputMap.erase_action(act)
    return existed


func trigger_virtual(action_name: String, pressed: bool = true, strength: float = 1.0) -> Dictionary:
    var act := action_name.strip_edges()
    if act == "":
        return { "ok": false, "error": "action_name vacío" }
    if not InputMap.has_action(act):
        return { "ok": false, "error": "Acción no registrada en InputMap: %s" % act }

    var clamped_strength := clampf(strength, 0.0, 1.0)
    var ev := InputEventAction.new()
    ev.action = act
    ev.pressed = pressed
    ev.strength = clamped_strength
    Input.parse_input_event(ev)
    action_triggered.emit(act, clamped_strength, pressed)
    return {
        "ok": true,
        "error": null,
        "action": act,
        "pressed": pressed,
        "strength": clamped_strength,
    }


func set_sensitivity(sensitivity: float, invert_y: bool = false) -> void:
    _sensitivity = clampf(sensitivity, 0.05, 10.0)
    _invert_y = invert_y
    sensitivity_changed.emit(_sensitivity, _invert_y)


func get_sensitivity() -> float:
    return _sensitivity


func is_y_inverted() -> bool:
    return _invert_y


func has_action(action_name: String) -> bool:
    return InputMap.has_action(action_name.strip_edges())


func list_actions() -> Array:
    var keys := _registered_actions.keys()
    keys.sort()
    return keys


func reset_registered_actions() -> void:
    for act in _registered_actions.keys():
        if InputMap.has_action(String(act)):
            InputMap.erase_action(String(act))
    _registered_actions.clear()
    _sensitivity = 1.0
    _invert_y = false


func _build_event(spec: Dictionary) -> Dictionary:
    var btype := String(spec.get("type", "")).strip_edges()
    match btype:
        "key":
            var raw_code: Variant = spec.get("keycode", null)
            var keycode := _resolve_keycode(raw_code)
            if keycode == KEY_NONE:
                return { "ok": false, "error": "keycode inválido: %s" % str(raw_code) }
            var ev := InputEventKey.new()
            ev.physical_keycode = keycode as Key
            return { "ok": true, "event": ev }
        "mouse_button":
            var btn := int(spec.get("button", 0))
            if btn < 1 or btn > 9:
                return { "ok": false, "error": "mouse_button fuera de rango (1..9): %d" % btn }
            var ev := InputEventMouseButton.new()
            ev.button_index = btn as MouseButton
            return { "ok": true, "event": ev }
        "joy_button":
            var btn := int(spec.get("button", -1))
            if btn < 0:
                return { "ok": false, "error": "joy_button inválido: %d" % btn }
            var ev := InputEventJoypadButton.new()
            ev.button_index = btn as JoyButton
            return { "ok": true, "event": ev }
        "joy_axis":
            var axis := int(spec.get("axis", -1))
            if axis < 0:
                return { "ok": false, "error": "joy_axis inválido: %d" % axis }
            var ev := InputEventJoypadMotion.new()
            ev.axis = axis as JoyAxis
            ev.axis_value = clampf(float(spec.get("value", 1.0)), -1.0, 1.0)
            return { "ok": true, "event": ev }
        _:
            return { "ok": false, "error": "Tipo de binding no soportado: %s" % btype }


func _resolve_keycode(raw_code: Variant) -> int:
    if raw_code is int or raw_code is float:
        var k := int(raw_code)
        return k if k > 0 else KEY_NONE
    var name_upper := String(raw_code).strip_edges().to_upper()
    if KEY_NAMES.has(name_upper):
        return int(KEY_NAMES[name_upper])
    return KEY_NONE
