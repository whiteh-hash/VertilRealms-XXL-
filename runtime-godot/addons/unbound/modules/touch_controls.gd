class_name UnboundTouchControls
extends CanvasLayer
## TouchControls (Opt-In) — Controles táctiles virtuales conectados a InputRouter.
## Capa 2 / Módulo Opt-In (§3.2 PUENTE.md): opcional, ningún juego está obligado a usarlo.

signal virtual_button_changed(action_name: String, pressed: bool)
signal virtual_stick_changed(vector: Vector2)

const MIN_BUTTON_SIZE := Vector2(64.0, 64.0)

var _config: Dictionary = {}
var _buttons: Dictionary = {} # action_name -> Button
var _stick_panel: Control = null
var _stick_knob: Control = null
var _stick_vector := Vector2.ZERO
var _stick_actions: Dictionary = {
    "left": "",
    "right": "",
    "up": "",
    "down": "",
}
var _stick_deadzone := 0.2


func configure(config: Dictionary) -> Dictionary:
    _config = config.duplicate(true)
    _clear_children()
    _buttons.clear()
    _stick_panel = null
    _stick_knob = null

    layer = int(config.get("layer", 20))

    var root_ui := Control.new()
    root_ui.name = "TouchRoot"
    root_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
    root_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
    add_child(root_ui)

    var router := _get_input_router()

    # 1. Joystick virtual opcional
    var stick_cfg: Variant = config.get("joystick", {})
    if stick_cfg is Dictionary and bool((stick_cfg as Dictionary).get("enabled", false)):
        var sd := stick_cfg as Dictionary
        _stick_deadzone = clampf(float(sd.get("deadzone", 0.2)), 0.05, 0.8)
        _stick_actions = {
            "left": String(sd.get("action_left", "")),
            "right": String(sd.get("action_right", "")),
            "up": String(sd.get("action_up", "")),
            "down": String(sd.get("action_down", "")),
        }
        if router != null:
            for k in _stick_actions.keys():
                var act := String(_stick_actions[k])
                if act != "" and not router.has_action(act):
                    router.register_action(act, [])

        var panel := Panel.new()
        panel.name = "VirtualJoystick"
        var radius := maxf(48.0, float(sd.get("radius", 64.0)))
        panel.custom_minimum_size = Vector2(radius * 2.0, radius * 2.0)
        panel.size = panel.custom_minimum_size
        panel.position = Vector2(36.0, 360.0)
        root_ui.add_child(panel)
        _stick_panel = panel

        var knob := ColorRect.new()
        knob.name = "Knob"
        knob.size = Vector2(36.0, 36.0)
        knob.position = panel.size * 0.5 - knob.size * 0.5
        knob.color = Color(0.9, 0.95, 1.0, 0.85)
        panel.add_child(knob)
        _stick_knob = knob

    # 2. Botones táctiles configurables
    var btns_raw: Variant = config.get("buttons", [])
    if btns_raw is Array:
        var idx := 0
        for raw_btn in (btns_raw as Array):
            if not (raw_btn is Dictionary):
                continue
            var bdict := raw_btn as Dictionary
            var action_name := String(bdict.get("action", "")).strip_edges()
            if action_name == "":
                continue
            if router != null and not router.has_action(action_name):
                router.register_action(action_name, [])

            var btn := Button.new()
            btn.name = "Btn_%s" % action_name
            btn.text = String(bdict.get("label", action_name))
            var w := maxf(MIN_BUTTON_SIZE.x, float(bdict.get("width", 88.0)))
            var h := maxf(MIN_BUTTON_SIZE.y, float(bdict.get("height", 88.0)))
            btn.custom_minimum_size = Vector2(w, h)
            btn.size = btn.custom_minimum_size
            btn.position = Vector2(
                float(bdict.get("x", 920.0 - idx * (w + 16.0))),
                float(bdict.get("y", 480.0))
            )
            btn.button_down.connect(func(): simulate_button(action_name, true))
            btn.button_up.connect(func(): simulate_button(action_name, false))
            root_ui.add_child(btn)
            _buttons[action_name] = btn
            idx += 1

    return {
        "ok": true,
        "buttons": _buttons.keys(),
        "joystick_enabled": _stick_panel != null,
    }


func simulate_button(action_name: String, pressed: bool) -> Dictionary:
    var act := action_name.strip_edges()
    if act == "" or not _buttons.has(act):
        return { "ok": false, "error": "Botón virtual no configurado: %s" % act }
    _emit_to_input_router(act, pressed, 1.0 if pressed else 0.0)
    virtual_button_changed.emit(act, pressed)
    return { "ok": true, "action": act, "pressed": pressed }


func simulate_joystick(vec: Vector2) -> Dictionary:
    if _stick_panel == null:
        return { "ok": false, "error": "Joystick virtual no está habilitado" }
    var clamped := vec.limit_length(1.0)
    _stick_vector = clamped
    if _stick_knob != null and is_instance_valid(_stick_knob):
        var half := _stick_panel.size * 0.5
        _stick_knob.position = half + clamped * (half.x * 0.5) - _stick_knob.size * 0.5

    _update_stick_axis(_stick_actions["left"], -clamped.x)
    _update_stick_axis(_stick_actions["right"], clamped.x)
    _update_stick_axis(_stick_actions["up"], -clamped.y)
    _update_stick_axis(_stick_actions["down"], clamped.y)

    virtual_stick_changed.emit(_stick_vector)
    return { "ok": true, "vector": _stick_vector }


func get_stick_vector() -> Vector2:
    return _stick_vector


func get_button_actions() -> Array:
    var keys := _buttons.keys()
    keys.sort()
    return keys


func _update_stick_axis(action_name: String, raw_val: float) -> void:
    if action_name == "":
        return
    var active := raw_val > _stick_deadzone
    var strength := clampf(raw_val, 0.0, 1.0) if active else 0.0
    _emit_to_input_router(action_name, active, strength)


func _emit_to_input_router(action_name: String, pressed: bool, strength: float) -> void:
    var router := _get_input_router()
    if router != null:
        router.trigger_virtual(action_name, pressed, strength)
        return
    if InputMap.has_action(action_name):
        var ev := InputEventAction.new()
        ev.action = action_name
        ev.pressed = pressed
        ev.strength = strength
        Input.parse_input_event(ev)


func _get_input_router() -> UnboundInputRouter:
    if not is_inside_tree() or get_tree() == null:
        return null
    var core := get_tree().root.get_node_or_null(NodePath("UnboundCore"))
    if core == null:
        return null
    return core.get("input_router") as UnboundInputRouter


func _clear_children() -> void:
    for c in get_children():
        remove_child(c)
        c.free()
