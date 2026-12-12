extends Node
## Pruebas headless independientes para UnboundInputRouter (CORE_CONTRACTS.md §4).

var _checks := 0
var _failures := 0
var _details: Array = []


func _ready() -> void:
    if get_tree().current_scene == self:
        await get_tree().process_frame
        var report := await run_all(self)
        print("REPORTE_INPUT_ROUTER_JSON:" + JSON.stringify(report))
        print("SUITE_INPUT_ROUTER: %d pruebas, %d fallos" % [report["pruebas"], report["fallos"]])
        get_tree().quit(1 if int(report["fallos"]) > 0 else 0)


func _check(name: String, cond: bool, detail: String = "") -> void:
    _checks += 1
    if cond:
        print("  OK  [InputRouter] ", name)
    else:
        _failures += 1
        _details.append({ "prueba": name, "detalle": detail })
        printerr("  FALLO  [InputRouter] ", name, " — ", detail)


func run_all(host: Node) -> Dictionary:
    _checks = 0
    _failures = 0
    _details.clear()

    var router := UnboundInputRouter.new()
    router.name = "IsolatedInputRouter"
    host.add_child(router)

    var triggered: Array = []
    var sens_changes: Array = []
    router.action_triggered.connect(func(act: String, strength: float, pressed: bool):
        triggered.append({ "action": act, "strength": strength, "pressed": pressed }))
    router.sensitivity_changed.connect(func(s: float, inv: bool):
        sens_changes.append({ "s": s, "inv": inv }))

    var r_bad := router.register_action("bad_act", [{ "type": "unknown_dev" }])
    _check("rechaza binding desconocido", r_bad.get("ok", true) == false)

    var r_ok := router.register_action("test_select_tile", [
        { "type": "key", "keycode": "SPACE" },
        { "type": "mouse_button", "button": 1 },
        { "type": "joy_button", "button": 0 },
    ], 0.15)
    _check("register_action crea acción real en InputMap con múltiples bindings",
        r_ok.get("ok", false)
        and int(r_ok.get("bindings_count", 0)) == 3
        and router.has_action("test_select_tile")
        and InputMap.has_action("test_select_tile")
        and InputMap.action_get_events("test_select_tile").size() == 3)

    var tv_press := router.trigger_virtual("test_select_tile", true, 0.8)
    await host.get_tree().process_frame
    var pressed_state := Input.is_action_pressed("test_select_tile")
    var tv_rel := router.trigger_virtual("test_select_tile", false, 0.0)
    await host.get_tree().process_frame
    var released_state := Input.is_action_pressed("test_select_tile")
    _check("trigger_virtual inyecta eventos reales en Godot Input y emite señal",
        tv_press.get("ok", false) and pressed_state == true
        and tv_rel.get("ok", false) and released_state == false
        and triggered.size() == 2)

    var tv_bad := router.trigger_virtual("unregistered_xyz")
    _check("trigger_virtual rechaza acción no registrada", tv_bad.get("ok", true) == false)

    router.set_sensitivity(2.4, true)
    _check("sensibilidad e invert_y se actualizan con señal",
        is_equal_approx(router.get_sensitivity(), 2.4) and router.is_y_inverted() == true and sens_changes.size() == 1)

    router.reset_registered_actions()
    _check("reset_registered_actions limpia acciones añadidas sin romper ui_*",
        not InputMap.has_action("test_select_tile") and router.list_actions().is_empty() and InputMap.has_action("ui_accept"))

    router.free()
    await host.get_tree().process_frame
    return { "servicio": "InputRouter", "pruebas": _checks, "fallos": _failures, "detalle": _details }
