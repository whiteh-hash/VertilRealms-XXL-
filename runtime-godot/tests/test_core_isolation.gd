extends Node
## Verificación de aislamiento de los 6 Servicios Base + compuestos Capa 1 (PUENTE.md §3.1).
## Verifica que NO haya dependencias obligatorias ni referencias a módulos Opt-In
## (addons/unbound/modules/) ni APIs prohibidas (OS.execute, red, etc.).

var _checks := 0
var _failures := 0
var _details: Array = []


func _ready() -> void:
    if get_tree().current_scene == self:
        await get_tree().process_frame
        var report := await run_all(self)
        print("REPORTE_CORE_ISOLATION_JSON:" + JSON.stringify(report))
        print("SUITE_CORE_ISOLATION: %d pruebas, %d fallos" % [report["pruebas"], report["fallos"]])
        get_tree().quit(1 if int(report["fallos"]) > 0 else 0)


func _check(name: String, cond: bool, detail: String = "") -> void:
    _checks += 1
    if cond:
        print("  OK  [Isolation+Capa1] ", name)
    else:
        _failures += 1
        _details.append({ "prueba": name, "detalle": detail })
        printerr("  FALLO  [Isolation+Capa1] ", name, " — ", detail)


func _llamar(herramienta: String, args: Dictionary = {}) -> Dictionary:
    var parsed = JSON.parse_string(GodotBridge.dispatch_json(herramienta, JSON.stringify(args)))
    if parsed is Dictionary:
        return parsed
    return { "ok": false, "error": "respuesta no parseable" }


func run_all(_host: Node) -> Dictionary:
    _checks = 0
    _failures = 0
    _details.clear()

    # 1. Verificación estática de todos los scripts en res://addons/unbound/core/
    var core_dir := "res://addons/unbound/core"
    var dir := DirAccess.open(core_dir)
    _check("existe directorio res://addons/unbound/core", dir != null)

    var core_files: Array[String] = []
    if dir != null:
        dir.list_dir_begin()
        var fname := dir.get_next()
        while fname != "":
            if not dir.current_is_dir() and fname.ends_with(".gd"):
                core_files.append(fname)
            fname = dir.get_next()
        dir.list_dir_end()

    _check("contiene los 6 servicios base + contenedor unbound_core.gd",
        core_files.has("game_flow.gd")
        and core_files.has("save_service.gd")
        and core_files.has("event_bus.gd")
        and core_files.has("input_router.gd")
        and core_files.has("audio_service.gd")
        and core_files.has("quality_service.gd")
        and core_files.has("unbound_core.gd"))

    var forbidden_patterns := [
        "addons/unbound/modules",
        "OS.execute",
        "OS.create_process",
        "HTTPRequest",
        "StreamPeer",
        "WebSocketPeer",
        "UDPServer",
        "TCPServer",
        "Expression",
        "Marshalls",
    ]
    var genre_assumptions := [
        "salud",
        "health",
        "enemigo",
        "enemy",
        "inventario",
        "inventory",
        "spawn",
    ]

    for fname in core_files:
        var full_path := core_dir + "/" + fname
        var src := FileAccess.get_file_as_string(full_path)
        var found_forbidden: Array = []
        for pat in forbidden_patterns:
            if src.contains(pat):
                found_forbidden.append(pat)
        _check("%s no referencia módulos Opt-In ni APIs prohibidas" % fname,
            found_forbidden.is_empty(), str(found_forbidden))

        var lower := src.to_lower()
        var found_genre: Array = []
        for g in genre_assumptions:
            if lower.contains(g):
                found_genre.append(g)
        _check("%s no contiene supuestos de género" % fname,
            found_genre.is_empty(), str(found_genre))

    # 2. Verificación de que el árbol activo de UnboundCore funciona sin addons/unbound/modules/
    _check("res://addons/unbound/modules no es requerido para arrancar UnboundCore",
        UnboundCore != null and UnboundCore.flow != null and UnboundCore.save != null
        and UnboundCore.events != null and UnboundCore.input_router != null
        and UnboundCore.audio != null and UnboundCore.quality != null)

    # 3. Verificación end-to-end de los 11 compuestos universales Capa 1 vía GodotBridge
    var h0 := String(_llamar("ping").get("hash_estado", ""))
    var f_reg := _llamar("flow_state_register", { "state_id": "iso_state_a" })
    var f_reg2 := _llamar("flow_state_register", { "state_id": "iso_state_b" })
    var f_tr := _llamar("flow_transition_define", { "from_state": "iso_state_a", "to_state": "iso_state_b", "trigger": "go_b", "strict": true })
    var f_go1 := _llamar("flow_go", { "state_id": "iso_state_a" })
    var f_go2 := _llamar("flow_go", { "trigger": "go_b", "context": { "ok": 1 } })
    _check("Capa 1 flow_state_register / flow_transition_define / flow_go funcionan vía puente",
        f_reg.get("ok", false) and f_reg2.get("ok", false) and f_tr.get("ok", false)
        and f_go1.get("ok", false) and f_go2.get("ok", false)
        and String(f_go2.get("evidencia", {}).get("current_state", "")) == "iso_state_b")
    _check("hash_estado cambia tras mutación Capa 1", String(f_go2.get("hash_estado", "")) != h0)

    var s_cfg := _llamar("save_slot_configure", { "base_dir": "user://unbound_test_capa1", "schema_version": 2, "max_slots": 5 })
    var s_wr := _llamar("save_write_read", { "mode": "write", "slot_id": "c1_slot", "payload": { "kind": "puzzle", "moves": 4 } })
    var s_rd := _llamar("save_write_read", { "mode": "read", "slot_id": "c1_slot" })
    var s_ls := _llamar("save_write_read", { "mode": "list" })
    var s_dl := _llamar("save_write_read", { "mode": "delete", "slot_id": "c1_slot" })
    _check("Capa 1 save_slot_configure y save_write_read roundtrip completo",
        s_cfg.get("ok", false) and s_wr.get("ok", false) and s_rd.get("ok", false)
        and int(s_rd.get("evidencia", {}).get("payload", {}).get("moves", 0)) == 4
        and int(s_ls.get("evidencia", {}).get("total", 0)) >= 1
        and s_dl.get("ok", false))

    var ev_em := _llamar("event_bus_emit", { "mode": "emit", "event": "capa1_ping", "payload": { "v": 99 } })
    var ev_rc := _llamar("event_bus_emit", { "mode": "recent", "limit": 5 })
    _check("Capa 1 event_bus_emit funciona y verifica historial",
        ev_em.get("ok", false) and int(ev_rc.get("evidencia", {}).get("total", 0)) >= 1)

    var in_bd := _llamar("input_action_bind", {
        "action": "capa1_test_action",
        "bindings": [{ "type": "key", "keycode": "K" }],
        "trigger_virtual": true,
    })
    _check("Capa 1 input_action_bind registra acción en InputMap",
        in_bd.get("ok", false) and bool(in_bd.get("evidencia", {}).get("virtual_triggered", false)))

    var au_st := _llamar("audio_buses_setup", { "volumes": { "Music": 0.6 }, "muted": { "UI": true } })
    _check("Capa 1 audio_buses_setup configura buses en AudioServer",
        au_st.get("ok", false)
        and is_equal_approx(float(au_st.get("evidencia", {}).get("buses", {}).get("Music", {}).get("linear_volume", 0.0)), 0.6)
        and bool(au_st.get("evidencia", {}).get("buses", {}).get("UI", {}).get("muted", false)) == true)
    _llamar("audio_buses_setup", { "volumes": { "Music": 1.0 }, "muted": { "UI": false } })

    var qu_cf := _llamar("quality_profile_configure", { "profile": "low", "adaptive_enabled": true, "target_fps": 30 })
    _check("Capa 1 quality_profile_configure aplica perfil y modo adaptativo",
        qu_cf.get("ok", false)
        and String(qu_cf.get("evidencia", {}).get("profile", "")) == "low"
        and bool(qu_cf.get("evidencia", {}).get("adaptive_enabled", false)) == true)

    var dc := _llamar("test_run_design_checks", {
        "scene": "res://tests/data/escena_minima.tscn",
        "checks": [
            { "type": "node_exists", "node": "." },
            { "type": "property_equals", "node": ".", "property": "accion_recibida", "equals": false },
        ],
    })
    _check("Capa 1 test_run_design_checks ejecuta comprobaciones agnósticas sobre escena",
        dc.get("ok", false) and int(dc.get("evidencia", {}).get("passed", 0)) == 2)

    # Limpieza de estado global tras pruebas de Capa 1
    UnboundCore.flow.reset()
    UnboundCore.events.clear()
    UnboundCore.input_router.reset_registered_actions()
    UnboundCore.save.clear_all_in_dir()
    UnboundCore.quality.set_adaptive_enabled(false)
    Engine.max_fps = 0

    return { "servicio": "CoreIsolation+Capa1", "pruebas": _checks, "fallos": _failures, "detalle": _details }
