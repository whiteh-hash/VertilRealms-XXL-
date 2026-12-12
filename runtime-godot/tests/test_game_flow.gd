extends Node
## Pruebas headless independientes para UnboundGameFlow (CORE_CONTRACTS.md §1).

var _checks := 0
var _failures := 0
var _details: Array = []


func _ready() -> void:
    if get_tree().current_scene == self:
        await get_tree().process_frame
        var report := await run_all(self)
        print("REPORTE_GAME_FLOW_JSON:" + JSON.stringify(report))
        print("SUITE_GAME_FLOW: %d pruebas, %d fallos" % [report["pruebas"], report["fallos"]])
        get_tree().quit(1 if int(report["fallos"]) > 0 else 0)


func _check(name: String, cond: bool, detail: String = "") -> void:
    _checks += 1
    if cond:
        print("  OK  [GameFlow] ", name)
    else:
        _failures += 1
        _details.append({ "prueba": name, "detalle": detail })
        printerr("  FALLO  [GameFlow] ", name, " — ", detail)


func run_all(host: Node) -> Dictionary:
    _checks = 0
    _failures = 0
    _details.clear()

    var flow := UnboundGameFlow.new()
    flow.name = "IsolatedGameFlow"
    host.add_child(flow)

    var scene_host := Node.new()
    scene_host.name = "FlowSceneHost"
    host.add_child(scene_host)
    flow.scene_host = scene_host

    var state_events: Array = []
    var rejected_events: Array = []
    var loaded_events: Array = []
    flow.state_changed.connect(func(prev: String, nxt: String, ctx: Dictionary):
        state_events.append({ "from": prev, "to": nxt, "ctx": ctx }))
    flow.transition_rejected.connect(func(from_s: String, to_s: String, reason: String):
        rejected_events.append({ "from": from_s, "to": to_s, "reason": reason }))
    flow.scene_loaded.connect(func(sid: String, spath: String):
        loaded_events.append({ "state": sid, "path": spath }))

    # 1. Cualquier juego puede arrancar en su propio estado sin secuencia rígida (ej. tablero directo).
    var r_empty := flow.register_state("")
    _check("rechaza state_id vacío", r_empty.get("ok", true) == false)

    var r1 := flow.register_state("board_turn", { "data": { "turn_owner": "white" } })
    var r2 := flow.register_state("paused_overlay", { "pauses_tree": true })
    var r3 := flow.register_state("minimal_stage", { "scene_path": "res://tests/data/escena_minima.tscn" })
    _check("registra estados personalizados sin secuencia obligatoria",
        r1.get("ok", false) and r2.get("ok", false) and r3.get("ok", false))
    _check("get_registered_states lista todos ordenados",
        flow.get_registered_states() == ["board_turn", "minimal_stage", "paused_overlay"])

    # 2. Modo libre por defecto: permite saltar entre cualquier estado registrado.
    var go1 := flow.go_to("board_turn", { "seed": 7 })
    _check("go_to inicial directo al estado del juego funciona",
        go1.get("ok", false) and flow.get_current_state() == "board_turn")
    var go_pause := flow.go_to("paused_overlay")
    _check("pauses_tree=true pausa el SceneTree",
        go_pause.get("ok", false) and get_tree().paused == true)
    var go_stage := flow.go_to("minimal_stage", {}, true)
    _check("go_to con instantiate_scene=true instancia escena y despausa el árbol",
        go_stage.get("ok", false) and bool(go_stage.get("scene_loaded", false))
        and get_tree().paused == false and scene_host.get_child_count() == 1
        and loaded_events.size() == 1)

    # 3. Modo estricto y triggers.
    flow.set_strict_transitions(true)
    var rej := flow.go_to("board_turn")
    _check("modo estricto rechaza transición no declarada",
        rej.get("ok", true) == false and rejected_events.size() == 1 and flow.get_current_state() == "minimal_stage")

    flow.register_transition("minimal_stage", "board_turn", "next_phase")
    flow.register_transition("*", "paused_overlay", "toggle_pause")
    var trig_ok := flow.trigger("next_phase", { "round": 2 })
    _check("trigger específico ejecuta transición autorizada",
        trig_ok.get("ok", false) and flow.get_current_state() == "board_turn")
    var trig_wild := flow.trigger("toggle_pause")
    _check("trigger wildcard '*' funciona desde cualquier estado",
        trig_wild.get("ok", false) and flow.get_current_state() == "paused_overlay" and get_tree().paused == true)

    var trig_bad := flow.trigger("unknown_trigger")
    _check("trigger inexistente falla limpio y emite transition_rejected",
        trig_bad.get("ok", true) == false and rejected_events.size() == 2)

    _check("historial de transiciones registra orden y contexto",
        flow.get_history().size() == 5 and state_events.size() == 5)

    flow.reset()
    _check("reset limpia estados, escena hospedada y pausa del árbol",
        flow.get_current_state() == "" and flow.get_registered_states().is_empty()
        and get_tree().paused == false and scene_host.get_child_count() == 0)

    scene_host.free()
    flow.free()
    await host.get_tree().process_frame
    return { "servicio": "GameFlow", "pruebas": _checks, "fallos": _failures, "detalle": _details }
