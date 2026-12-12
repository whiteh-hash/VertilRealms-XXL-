extends Node
## Suite headless independiente para los 5 Bloques Opt-In (§3.2 PUENTE.md):
## TouchControls, CameraRig, StatBag, UiTemplates y PointerSelector.

var _checks := 0
var _failures := 0
var _details: Array = []


func _ready() -> void:
    await get_tree().process_frame
    await _run_all()
    var report := { "pruebas": _checks, "fallos": _failures, "detalle": _details }
    print("REPORTE_OPTIN_JSON:" + JSON.stringify(report))
    print("SUITE_OPTIN_MODULES: %d pruebas, %d fallos" % [_checks, _failures])
    get_tree().quit(1 if _failures > 0 else 0)


func _check(name: String, cond: bool, detail: String = "") -> void:
    _checks += 1
    if cond:
        print("  OK  [OptIn] ", name)
    else:
        _failures += 1
        _details.append({ "prueba": name, "detalle": detail })
        printerr("  FALLO  [OptIn] ", name, " — ", detail)


func _call(tool_name: String, args: Dictionary = {}) -> Dictionary:
    var parsed = JSON.parse_string(GodotBridge.dispatch_json(tool_name, JSON.stringify(args)))
    return parsed if parsed is Dictionary else { "ok": false, "error": "invalid json" }


func _run_all() -> void:
    print("== Suite Bloques Opt-In (addons/unbound/modules + Capa 1 §3.2) ==")
    await _test_touch_controls()
    await _test_camera_rig()
    await _test_stat_bag()
    await _test_ui_templates()
    await _test_pointer_selector()
    _test_modules_clean_and_optional()


func _test_touch_controls() -> void:
    print("-- TouchControls (touch_controls_attach)")
    var host := Node.new()
    host.name = "OptInTouchHost"
    get_tree().root.add_child(host)

    var r := _call("touch_controls_attach", {
        "padre": "/root/OptInTouchHost",
        "nombre": "MyTouch",
        "config": {
            "joystick": {
                "enabled": true,
                "action_left": "tc_left",
                "action_right": "tc_right",
            },
            "buttons": [
                { "action": "tc_jump", "label": "Jump" },
            ],
        },
    })
    _check("touch_controls_attach crea nodo y registra acciones en InputMap",
        r.get("ok", false) and InputMap.has_action("tc_jump") and InputMap.has_action("tc_right"))

    var tc := host.get_node("MyTouch") as UnboundTouchControls
    tc.simulate_button("tc_jump", true)
    await get_tree().process_frame
    var pressed := Input.is_action_pressed("tc_jump")
    tc.simulate_button("tc_jump", false)
    tc.simulate_joystick(Vector2(0.9, 0.0))
    await get_tree().process_frame
    var stick_right := Input.is_action_pressed("tc_right")
    tc.simulate_joystick(Vector2.ZERO)
    _check("TouchControls dispara acciones reales en InputRouter e Input de Godot",
        pressed == true and stick_right == true)

    host.free()
    UnboundCore.input_router.reset_registered_actions()


func _test_camera_rig() -> void:
    print("-- CameraRig (camera_rig_attach)")
    var host := Node3D.new()
    host.name = "OptInCamHost"
    get_tree().root.add_child(host)

    var target := Node3D.new()
    target.name = "CamTarget"
    target.position = Vector3(10.0, 0.0, -5.0)
    host.add_child(target)

    var r3d := _call("camera_rig_attach", {
        "padre": "/root/OptInCamHost",
        "nombre": "Rig3D",
        "config": {
            "mode": "3d_follow",
            "target": "/root/OptInCamHost/CamTarget",
            "offset3d": { "x": 0.0, "y": 4.0, "z": 6.0 },
        },
    })
    _check("camera_rig_attach 3d_follow deja Camera3D activa en el árbol",
        r3d.get("ok", false) and bool(r3d.get("evidencia", {}).get("current", false)))

    var rig := host.get_node("Rig3D") as UnboundCameraRig
    var cam3 := rig.get_active_camera() as Camera3D
    _check("CameraRig sigue la posición del objetivo",
        cam3 != null and cam3.global_position.distance_to(Vector3(10.0, 4.0, 1.0)) < 0.05)

    rig.configure({ "mode": "3d_orbital", "target": "/root/OptInCamHost/CamTarget", "distance": 5.0 })
    var pos_before := (rig.get_active_camera() as Camera3D).global_position
    rig.orbit(1.2, 0.2)
    rig.step_update(0.0)
    var pos_after := (rig.get_active_camera() as Camera3D).global_position
    _check("CameraRig 3d_orbital rota al llamar orbit()", pos_before.distance_to(pos_after) > 0.5)

    var r2d := _call("camera_rig_attach", {
        "padre": "/root/OptInCamHost",
        "nombre": "Rig2D",
        "config": { "mode": "2d_fixed", "zoom": 1.5 },
    })
    _check("camera_rig_attach soporta modo 2D sin errores",
        r2d.get("ok", false) and not bool(r2d.get("evidencia", {}).get("is_3d", true)))

    host.free()


func _test_stat_bag() -> void:
    print("-- StatBag (stat_bag_attach)")
    var host := Node.new()
    host.name = "OptInStatHost"
    get_tree().root.add_child(host)

    var r := _call("stat_bag_attach", {
        "padre": "/root/OptInStatHost",
        "nombre": "Bag",
        "event_scope": "stats_test",
        "stats": {
            "morale": { "initial": 80, "min": 0, "max": 100 },
            "moves_left": 5,
            "mode_tag": "classic",
        },
    })
    _check("stat_bag_attach define atributos arbitrarios sin nombres fijos",
        r.get("ok", false) and int(r.get("evidencia", {}).get("values", {}).get("morale", 0)) == 80)

    var bag := host.get_node("Bag") as UnboundStatBag
    var bus_events: Array = []
    UnboundCore.events.subscribe("stat_changed", func(p: Dictionary): bus_events.append(p), "stats_test")
    var min_hits: Array = []
    bag.stat_min_reached.connect(func(k: String, v):
        if k == "morale":
            min_hits.append(v))

    bag.modify_stat("morale", -120.0)
    _check("StatBag aplica límites min/max, emite señales y publica en EventBus",
        is_equal_approx(float(bag.get_stat("morale", -1)), 0.0)
        and min_hits.size() == 1 and bus_events.size() == 1)

    var snap := bag.to_dict()
    var clone := UnboundStatBag.new()
    clone.from_dict(snap)
    _check("StatBag to_dict/from_dict preserva definición para guardado",
        int(clone.get_stat("moves_left", 0)) == 5 and String(clone.get_stat("mode_tag", "")) == "classic")

    clone.free()
    UnboundCore.events.unsubscribe_scope("stats_test")
    host.free()


func _test_ui_templates() -> void:
    print("-- UiTemplates (ui_template_build)")
    var host := Node.new()
    host.name = "OptInUiHost"
    get_tree().root.add_child(host)

    UnboundCore.flow.reset()
    UnboundCore.flow.register_state("menu_state")
    UnboundCore.flow.register_state("play_state")
    UnboundCore.flow.register_transition("menu_state", "play_state", "start_now")
    UnboundCore.flow.go_to("menu_state")

    var r_menu := _call("ui_template_build", {
        "template": "menu",
        "padre": "/root/OptInUiHost",
        "ruta": "res://generado/ui_menu_optin_test.tscn",
        "config": {
            "title": "Test Game",
            "actions": [
                { "label": "Play", "flow_trigger": "start_now" },
            ],
        },
    })
    var menu_node := host.get_node_or_null("Ui_Menu")
    var start_btn := host.get_node_or_null("Ui_Menu/Center/Box/Action_0") as Button
    if start_btn != null:
        start_btn.pressed.emit()
    _check("ui_template_build menu guarda .tscn, instancia hijos y dispara GameFlow",
        r_menu.get("ok", false) and bool(r_menu.get("evidencia", {}).get("saved", false))
        and menu_node != null and start_btn != null
        and UnboundCore.flow.get_current_state() == "play_state")

    var r_opt := _call("ui_template_build", { "template": "options", "padre": "/root/OptInUiHost" })
    var vol_slider := host.get_node_or_null("Ui_Options/Center/Box/MasterVolumeSlider") as HSlider
    var q_low_btn := host.get_node_or_null("Ui_Options/Center/Box/QualityRow/Quality_low") as Button
    if vol_slider != null:
        vol_slider.value = 0.4
    if q_low_btn != null:
        q_low_btn.pressed.emit()
    _check("ui_template_build options conecta slider de AudioService y botones de QualityService",
        r_opt.get("ok", false)
        and is_equal_approx(UnboundCore.audio.get_bus_volume("Master"), 0.4)
        and UnboundCore.quality.get_current_profile() == "low")
    UnboundCore.audio.set_bus_volume("Master", 1.0)
    Engine.max_fps = 0

    var r_pause := _call("ui_template_build", { "template": "pause" })
    var r_cred := _call("ui_template_build", { "template": "credits" })
    var r_hud := _call("ui_template_build", {
        "template": "hud",
        "config": { "items": [{ "id": "turns", "label": "Turns", "initial": "1" }] },
    })
    _check("ui_template_build soporta pause, credits y hud data-driven",
        r_pause.get("ok", false) and r_cred.get("ok", false) and r_hud.get("ok", false))

    UnboundCore.flow.reset()
    host.free()


func _test_pointer_selector() -> void:
    print("-- PointerSelector (pointer_selector_attach)")
    var host := Node3D.new()
    host.name = "OptInPtrHost"
    get_tree().root.add_child(host)

    # 1. Grid mode (tablero ajedrez/puzle sin colisionadores)
    var r_grid := _call("pointer_selector_attach", {
        "padre": "/root/OptInPtrHost",
        "nombre": "GridSel",
        "config": {
            "mode": "grid",
            "cols": 8,
            "rows": 8,
            "cell_size": { "x": 50.0, "y": 50.0 },
            "event_scope": "ptr_test",
        },
        "test_pick": { "x": 120.0, "y": 210.0 },
    })
    var tp: Dictionary = r_grid.get("evidencia", {}).get("test_pick", {})
    var sel_grid := host.get_node("GridSel") as UnboundPointerSelector
    var out_pick := sel_grid.pick_at_screen_pos(Vector2(900.0, 900.0))
    _check("PointerSelector modo grid mapea casillas exactas y rechaza fuera de tablero",
        r_grid.get("ok", false) and bool(tp.get("hit", false))
        and int(tp.get("col", -1)) == 2 and int(tp.get("row", -1)) == 4
        and bool(out_pick.get("hit", true)) == false)

    # 2. 3D Raycast mode con Camera3D + StaticBody3D real
    var cam := Camera3D.new()
    cam.position = Vector3(0.0, 0.0, 5.0)
    cam.current = true
    host.add_child(cam)
    cam.look_at(Vector3.ZERO, Vector3.UP)

    var target_body := StaticBody3D.new()
    target_body.name = "BoardPiece3D"
    var col := CollisionShape3D.new()
    var box := BoxShape3D.new()
    box.size = Vector3(4.0, 4.0, 1.0)
    col.shape = box
    target_body.add_child(col)
    host.add_child(target_body)

    # Esperar ticks de física para registrar el cuerpo en PhysicsServer3D
    await get_tree().physics_frame
    await get_tree().physics_frame

    var r_3d := _call("pointer_selector_attach", {
        "padre": "/root/OptInPtrHost",
        "nombre": "Sel3D",
        "config": { "mode": "3d" },
    })
    var sel_3d := host.get_node("Sel3D") as UnboundPointerSelector
    var vp_center := get_viewport().get_visible_rect().size * 0.5
    var hit_3d := sel_3d.pick_at_screen_pos(vp_center)
    _check("PointerSelector modo 3d hace raycast real contra StaticBody3D",
        r_3d.get("ok", false) and bool(hit_3d.get("hit", false))
        and String(hit_3d.get("target_name", "")) == "BoardPiece3D")

    UnboundCore.events.unsubscribe_scope("ptr_test")
    host.free()


func _test_modules_clean_and_optional() -> void:
    print("-- Verificación estática de módulos Opt-In")
    var mod_dir := "res://addons/unbound/modules"
    var dir := DirAccess.open(mod_dir)
    _check("existe res://addons/unbound/modules con los 5 módulos Opt-In",
        dir != null
        and FileAccess.file_exists(mod_dir + "/touch_controls.gd")
        and FileAccess.file_exists(mod_dir + "/camera_rig.gd")
        and FileAccess.file_exists(mod_dir + "/stat_bag.gd")
        and FileAccess.file_exists(mod_dir + "/ui_templates.gd")
        and FileAccess.file_exists(mod_dir + "/pointer_selector.gd"))

    var forbidden := ["OS.execute", "HTTPRequest", "Expression", "Marshalls", "WebSocketPeer"]
    for fname in ["touch_controls.gd", "camera_rig.gd", "stat_bag.gd", "ui_templates.gd", "pointer_selector.gd"]:
        var src := FileAccess.get_file_as_string(mod_dir + "/" + fname)
        var bad: Array = []
        for f in forbidden:
            if src.contains(f):
                bad.append(f)
        _check("%s libre de APIs prohibidas" % fname, bad.is_empty(), str(bad))
