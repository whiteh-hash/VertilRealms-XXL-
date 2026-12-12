extends Node
## Validación agnóstica multi-género (plan.md v0.3.2 §15).
## Construye y ejecuta 5 juegos reales de géneros distintos usando SOLO
## Capa 0 (escenas .tscn y scripts .gd nativos con análisis estático) +
## los 6 Servicios Base universales (UnboundCore / Capa 1), sin módulos Opt-In:
##   1. Ajedrez (tablero 8x8 por turnos, cero física)
##   2. Juego de cartas (mazo, robo, fases de turno, descarte, cero 3D)
##   3. Rompecabezas deslizante 3x3 (tablero numérico, deshacer, condición de victoria)
##   4. Carreras arcade 3D (aceleración, dirección continua, vueltas/checkpoints)
##   5. Acción 3D (CharacterBody3D, impulso, objetivo espacial)

const CHESS_SRC := """extends Node
## Tablero de ajedrez 8x8 por turnos sin física ni nodos de combate.

var board: Dictionary = {}
var turn := "white"
var move_count := 0
var last_error := ""

func _ready() -> void:
    reset_board()

func reset_board() -> void:
    board = {
        "e1": "wK", "g1": "wN", "e2": "wP", "d2": "wP",
        "e8": "bK", "b8": "bN", "e7": "bP", "d7": "bP",
    }
    turn = "white"
    move_count = 0
    last_error = ""

func _coords(sq: String) -> Vector2i:
    if sq.length() != 2:
        return Vector2i(-1, -1)
    var file := sq.unicode_at(0) - "a".unicode_at(0)
    var rank := int(sq.substr(1, 1)) - 1
    if file < 0 or file > 7 or rank < 0 or rank > 7:
        return Vector2i(-1, -1)
    return Vector2i(file, rank)

func make_move(from_sq: String, to_sq: String) -> bool:
    if not board.has(from_sq):
        last_error = "no_piece"
        return false
    var piece: String = String(board[from_sq])
    var owner := "white" if piece.begins_with("w") else "black"
    if owner != turn:
        last_error = "wrong_turn"
        return false
    var c1 := _coords(from_sq)
    var c2 := _coords(to_sq)
    if c1.x < 0 or c2.x < 0:
        last_error = "invalid_square"
        return false
    var kind := piece.substr(1, 1)
    var dx := absi(c2.x - c1.x)
    var dy := c2.y - c1.y
    var valid := false
    if kind == "P":
        var dir := 1 if owner == "white" else -1
        valid = (dx == 0 and (dy == dir or dy == 2 * dir) and not board.has(to_sq))
    elif kind == "N":
        valid = (dx == 1 and absi(dy) == 2) or (dx == 2 and absi(dy) == 1)
    elif kind == "K":
        valid = (dx <= 1 and absi(dy) <= 1 and (dx + absi(dy) > 0))
    if not valid:
        last_error = "illegal_move"
        return false
    board.erase(from_sq)
    board[to_sq] = piece
    move_count += 1
    turn = "black" if turn == "white" else "white"
    last_error = ""
    UnboundCore.events.emit_event("chess_move_made", { "from": from_sq, "to": to_sq, "piece": piece, "next_turn": turn }, "chess")
    return true

func export_state() -> Dictionary:
    return { "board": board.duplicate(true), "turn": turn, "move_count": move_count }

func import_state(data: Dictionary) -> void:
    board = (data.get("board", {}) as Dictionary).duplicate(true)
    turn = String(data.get("turn", "white"))
    move_count = int(data.get("move_count", 0))
"""

const CARDS_SRC := """extends Node
## Juego de cartas por fases (draw -> play -> end_turn) usando GameFlow y EventBus.

var deck: Array = ["strike_1", "shield_2", "focus_3", "spark_4", "draw_5"]
var hand: Array = []
var discard: Array = []
var energy := 3
var turn_number := 1
var cards_played := 0

func setup_match() -> void:
    hand.clear()
    discard.clear()
    energy = 3
    turn_number = 1
    cards_played = 0
    UnboundCore.flow.reset()
    UnboundCore.flow.register_state("draw")
    UnboundCore.flow.register_state("play")
    UnboundCore.flow.register_state("end_turn")
    UnboundCore.flow.set_strict_transitions(true)
    UnboundCore.flow.register_transition("draw", "play", "drawn")
    UnboundCore.flow.register_transition("play", "end_turn", "pass")
    UnboundCore.flow.register_transition("end_turn", "draw", "next_turn")
    UnboundCore.flow.go_to("draw")

func draw_cards(n: int) -> int:
    if UnboundCore.flow.get_current_state() != "draw":
        return 0
    var count := 0
    for _i in range(n):
        if deck.is_empty():
            break
        hand.append(deck.pop_front())
        count += 1
    UnboundCore.flow.trigger("drawn", { "count": count })
    return count

func play_card(index: int) -> bool:
    if UnboundCore.flow.get_current_state() != "play":
        return false
    if index < 0 or index >= hand.size() or energy <= 0:
        return false
    var card_id: String = String(hand[index])
    hand.remove_at(index)
    discard.append(card_id)
    energy -= 1
    cards_played += 1
    UnboundCore.events.emit_event("card_played", { "card": card_id, "energy_left": energy }, "cards")
    return true

func end_turn() -> void:
    if UnboundCore.flow.get_current_state() == "play":
        UnboundCore.flow.trigger("pass")
        turn_number += 1
        energy = 3
        UnboundCore.flow.trigger("next_turn")
"""

const PUZZLE_SRC := """extends Node
## Rompecabezas deslizante 3x3 sin enemigos, salud ni temporizadores forzados.

var tiles: Array = [1, 2, 3, 4, 5, 6, 7, 0, 8]
var moves := 0
var undo_stack: Array = []
var solved := false

func slide_value(val: int) -> bool:
    var idx := tiles.find(val)
    var zero_idx := tiles.find(0)
    if idx == -1 or zero_idx == -1:
        return false
    var r1 := idx / 3
    var c1 := idx % 3
    var r2 := zero_idx / 3
    var c2 := zero_idx % 3
    if absi(r1 - r2) + absi(c1 - c2) != 1:
        return false
    undo_stack.append(tiles.duplicate())
    tiles[zero_idx] = val
    tiles[idx] = 0
    moves += 1
    solved = (tiles == [1, 2, 3, 4, 5, 6, 7, 8, 0])
    if solved:
        UnboundCore.events.emit_event("puzzle_solved", { "moves": moves }, "puzzle")
    return true

func undo() -> bool:
    if undo_stack.is_empty():
        return false
    tiles = undo_stack.pop_back()
    moves = maxi(0, moves - 1)
    solved = (tiles == [1, 2, 3, 4, 5, 6, 7, 8, 0])
    return true
"""

const RACING_SRC := """extends Node3D
## Vehículo arcade 3D con aceleración continua, dirección y checkpoints.

var speed := 0.0
var steer_angle := 0.0
var distance_driven := 0.0
var checkpoint := 0

func _physics_process(delta: float) -> void:
    if Input.is_action_pressed("race_throttle"):
        speed = minf(24.0, speed + 18.0 * delta)
    else:
        speed = maxf(0.0, speed - 6.0 * delta)
    if Input.is_action_pressed("race_steer_right"):
        steer_angle = 0.4
    elif Input.is_action_pressed("race_steer_left"):
        steer_angle = -0.4
    else:
        steer_angle = 0.0
    rotate_y(-steer_angle * delta)
    var step := speed * delta
    translate(Vector3(0.0, 0.0, -step))
    distance_driven += step
    if distance_driven >= 1.5 and checkpoint == 0:
        checkpoint = 1
"""

const ACTION3D_SRC := """extends Node3D
## Prototipo acción 3D sobre Arena Node3D con suelo StaticBody3D y CharacterBody3D.

var dash_triggered := false
var pos_z_moved := false
var hero: CharacterBody3D = null

func _ready() -> void:
    var floor_body := StaticBody3D.new()
    floor_body.name = "Floor"
    var col := CollisionShape3D.new()
    var shape := BoxShape3D.new()
    shape.size = Vector3(20.0, 1.0, 20.0)
    col.shape = shape
    col.position = Vector3(0.0, -0.5, 0.0)
    floor_body.add_child(col)
    add_child(floor_body)

    hero = CharacterBody3D.new()
    hero.name = "Hero"
    var pcol := CollisionShape3D.new()
    var pshape := BoxShape3D.new()
    pshape.size = Vector3(1.0, 1.0, 1.0)
    pcol.shape = pshape
    pcol.position = Vector3(0.0, 0.5, 0.0)
    hero.add_child(pcol)
    add_child(hero)

func _physics_process(delta: float) -> void:
    if hero == null:
        return
    if Input.is_action_pressed("action_dash"):
        dash_triggered = true
        hero.velocity.z = -8.0
    else:
        hero.velocity.z = 0.0
    if not hero.is_on_floor():
        hero.velocity.y -= 12.0 * delta
    hero.move_and_slide()
    if hero.position.z < -0.1:
        pos_z_moved = true
"""

var _checks := 0
var _failures := 0
var _details: Array = []


func _ready() -> void:
    await get_tree().process_frame
    await _run_suite()
    var report := { "pruebas": _checks, "fallos": _failures, "detalle": _details }
    print("REPORTE_AGNOSTIC_JSON:" + JSON.stringify(report))
    print("SUITE_AGNOSTIC_GENRES: %d pruebas, %d fallos" % [_checks, _failures])
    get_tree().quit(1 if _failures > 0 else 0)


func _check(name: String, cond: bool, detail: String = "") -> void:
    _checks += 1
    if cond:
        print("  OK  [Agnostic] ", name)
    else:
        _failures += 1
        _details.append({ "prueba": name, "detalle": detail })
        printerr("  FALLO  [Agnostic] ", name, " — ", detail)


func _call(tool_name: String, args: Dictionary = {}) -> Dictionary:
    var parsed = JSON.parse_string(GodotBridge.dispatch_json(tool_name, JSON.stringify(args)))
    return parsed if parsed is Dictionary else { "ok": false, "error": "invalid json" }


func _call_async(tool_name: String, args: Dictionary = {}) -> Dictionary:
    var parsed = JSON.parse_string(await GodotBridge.dispatch_json_async(tool_name, JSON.stringify(args)))
    return parsed if parsed is Dictionary else { "ok": false, "error": "invalid json" }


func _build_and_save_scene(script_path: String, script_src: String, root_class: String, root_name: String, scene_path: String) -> bool:
    var w := _call("script_write", { "ruta": script_path, "fuente": script_src })
    if not bool(w.get("ok", false)):
        _check("script_write sandbox pasa para %s" % script_path, false, str(w))
        return false
    var c := _call("script_compile", { "ruta": script_path })
    if not bool(c.get("ok", false)):
        _check("script_compile pasa para %s" % script_path, false, str(c))
        return false
    _check("script_write + script_compile limpio (%s)" % root_name, true)
    var cr := _call("node_create", { "padre": "/root", "clase": root_class, "nombre": root_name })
    var at := _call("script_attach", { "nodo": "/root/" + root_name, "ruta_script": script_path })
    var sv := _call("resource_save", { "ruta": scene_path, "nodo": "/root/" + root_name })
    _call("node_delete", { "ruta": "/root/" + root_name })
    return bool(cr.get("ok", false)) and bool(at.get("ok", false)) and bool(sv.get("ok", false))


func _run_suite() -> void:
    print("== Validación agnóstica multi-género (5 géneros sobre UnboundCore + Capa 0) ==")

    # 1. AJEDREZ (Tablero por turnos, cero física)
    print("-- Género 1: Ajedrez (tablero 8x8 por turnos)")
    var ok_chess := _build_and_save_scene("res://generado/agnostic_chess.gd", CHESS_SRC, "Node", "ChessMatch", "res://generado/agnostic_chess.tscn")
    _check("Ajedrez: escena generada vía Capa 0", ok_chess)
    _call("save_slot_configure", { "base_dir": "user://unbound_agnostic_saves", "schema_version": 1, "max_slots": 10 })
    UnboundCore.save.clear_all_in_dir()
    var chess_events: Array = []
    UnboundCore.events.subscribe("chess_move_made", func(p: Dictionary): chess_events.append(p), "chess")
    var run_chess := _call("game_run", { "escena": "res://generado/agnostic_chess.tscn" })
    var chess_node := "/root/GameRoot/ChessMatch"
    var m1 := _call("node_call_method", { "ruta": chess_node, "metodo": "make_move", "args": ["e2", "e4"], "esperado": true })
    var m_bad := _call("node_call_method", { "ruta": chess_node, "metodo": "make_move", "args": ["d2", "d4"], "esperado": false }) # turno de negras
    var m2 := _call("node_call_method", { "ruta": chess_node, "metodo": "make_move", "args": ["b8", "c6"], "esperado": true })
    var exported := _call("node_call_method", { "ruta": chess_node, "metodo": "export_state" })
    var saved_chess := _call("save_write_read", {
        "mode": "write",
        "slot_id": "chess_match_1",
        "payload": exported.get("evidencia", {}).get("retorno", {}),
    })
    _call("node_call_method", { "ruta": chess_node, "metodo": "reset_board" })
    var loaded_chess := _call("save_write_read", { "mode": "read", "slot_id": "chess_match_1" })
    _call("node_call_method", { "ruta": chess_node, "metodo": "import_state", "args": [loaded_chess.get("evidencia", {}).get("payload", {})] })
    var turn_after := _call("node_get_property", { "ruta": chess_node, "propiedad": "turn" })
    _call("game_stop")
    UnboundCore.events.unsubscribe_scope("chess")
    _check("Ajedrez: movimientos legales, turnos alternos, EventBus y persistencia SaveService",
        run_chess.get("ok", false) and m1.get("ok", false) and m_bad.get("ok", false) and m2.get("ok", false)
        and chess_events.size() == 2 and saved_chess.get("ok", false)
        and String(turn_after.get("evidencia", {}).get("valor", "")) == "white")

    # 2. JUEGO DE CARTAS (Fases de turno, mazo, descarte)
    print("-- Género 2: Juego de cartas")
    var ok_cards := _build_and_save_scene("res://generado/agnostic_cards.gd", CARDS_SRC, "Node", "CardsMatch", "res://generado/agnostic_cards.tscn")
    _check("Cartas: escena generada vía Capa 0", ok_cards)
    var card_events: Array = []
    UnboundCore.events.subscribe("card_played", func(p: Dictionary): card_events.append(p), "cards")
    _call("game_run", { "escena": "res://generado/agnostic_cards.tscn" })
    var cards_node := "/root/GameRoot/CardsMatch"
    _call("node_call_method", { "ruta": cards_node, "metodo": "setup_match" })
    var dr := _call("node_call_method", { "ruta": cards_node, "metodo": "draw_cards", "args": [3], "esperado": 3 })
    var pl := _call("node_call_method", { "ruta": cards_node, "metodo": "play_card", "args": [0], "esperado": true })
    _call("node_call_method", { "ruta": cards_node, "metodo": "end_turn" })
    var turn_num := _call("node_get_property", { "ruta": cards_node, "propiedad": "turn_number" })
    _call("game_stop")
    UnboundCore.events.unsubscribe_scope("cards")
    _check("Cartas: flujo draw->play->end_turn en GameFlow, robo/descarte y EventBus",
        dr.get("ok", false) and pl.get("ok", false) and card_events.size() == 1
        and int(turn_num.get("evidencia", {}).get("valor", 0)) == 2
        and UnboundCore.flow.get_current_state() == "draw")
    UnboundCore.flow.reset()

    # 3. ROMPECABEZAS DESLIZANTE 3x3
    print("-- Género 3: Rompecabezas deslizante 3x3")
    var ok_puzzle := _build_and_save_scene("res://generado/agnostic_puzzle.gd", PUZZLE_SRC, "Node", "PuzzleBoard", "res://generado/agnostic_puzzle.tscn")
    _check("Rompecabezas: escena generada vía Capa 0", ok_puzzle)
    var puzzle_events: Array = []
    UnboundCore.events.subscribe("puzzle_solved", func(p: Dictionary): puzzle_events.append(p), "puzzle")
    _call("game_run", { "escena": "res://generado/agnostic_puzzle.tscn" })
    var pz_node := "/root/GameRoot/PuzzleBoard"
    var mv_bad := _call("node_call_method", { "ruta": pz_node, "metodo": "slide_value", "args": [1], "esperado": false })
    var mv_ok := _call("node_call_method", { "ruta": pz_node, "metodo": "slide_value", "args": [8], "esperado": true })
    var solved_val := _call("node_get_property", { "ruta": pz_node, "propiedad": "solved" })
    var undid := _call("node_call_method", { "ruta": pz_node, "metodo": "undo", "esperado": true })
    var solved_after_undo := _call("node_get_property", { "ruta": pz_node, "propiedad": "solved" })
    _call("game_stop")
    UnboundCore.events.unsubscribe_scope("puzzle")
    _check("Rompecabezas: validación de adyacencia, victoria, EventBus y undo",
        mv_bad.get("ok", false) and mv_ok.get("ok", false)
        and bool(solved_val.get("evidencia", {}).get("valor", false)) == true
        and puzzle_events.size() == 1
        and undid.get("ok", false)
        and bool(solved_after_undo.get("evidencia", {}).get("valor", true)) == false)

    # 4. CARRERAS ARCADE 3D
    print("-- Género 4: Carreras arcade 3D")
    var ok_race := _build_and_save_scene("res://generado/agnostic_racing.gd", RACING_SRC, "Node3D", "RaceVehicle", "res://generado/agnostic_racing.tscn")
    _check("Carreras 3D: escena generada vía Capa 0", ok_race)
    _call("quality_profile_configure", { "profile": "low" })
    _call("audio_buses_setup", { "volumes": { "SFX": 0.8 } })
    _call("input_action_bind", { "action": "race_throttle", "bindings": [{ "type": "key", "keycode": "W" }] })
    _call("input_action_bind", { "action": "race_steer_right", "bindings": [{ "type": "key", "keycode": "D" }] })
    _call("input_action_bind", { "action": "race_steer_left", "bindings": [{ "type": "key", "keycode": "A" }] })
    _call("game_run", { "escena": "res://generado/agnostic_racing.tscn" })
    var race_node := "/root/GameRoot/RaceVehicle"
    await _call_async("game_input", { "accion": "race_throttle", "params": { "presionado": true } })
    await _call_async("game_input", { "accion": "race_steer_right", "params": { "presionado": true } })
    for _f in range(18):
        await get_tree().process_frame
    await _call_async("game_input", { "accion": "race_throttle", "params": { "presionado": false } })
    await _call_async("game_input", { "accion": "race_steer_right", "params": { "presionado": false } })
    var dist := float(_call("node_get_property", { "ruta": race_node, "propiedad": "distance_driven" }).get("evidencia", {}).get("valor", 0.0))
    var chk_pt := int(_call("node_get_property", { "ruta": race_node, "propiedad": "checkpoint" }).get("evidencia", {}).get("valor", 0))
    _call("game_stop")
    _check("Carreras 3D: input continuo, avance físico y checkpoint vía InputRouter + QualityService",
        dist > 1.5 and chk_pt == 1)

    # 5. ACCIÓN 3D (Node3D Arena + CharacterBody3D)
    print("-- Género 5: Acción 3D (CharacterBody3D)")
    var ok_act := _build_and_save_scene("res://generado/agnostic_action3d.gd", ACTION3D_SRC, "Node3D", "ActionHero", "res://generado/agnostic_action3d.tscn")
    _check("Acción 3D: escena generada vía Capa 0", ok_act)
    _call("input_action_bind", { "action": "action_dash", "bindings": [{ "type": "key", "keycode": "SPACE" }] })
    _call("game_run", { "escena": "res://generado/agnostic_action3d.tscn" })
    var act_node := "/root/GameRoot/ActionHero"
    var inp_act := await _call_async("game_input", {
        "accion": "action_dash",
        "params": { "presionado": true },
        "cambio_esperado": { "ruta": act_node, "propiedad": "dash_triggered", "valor": true },
    })
    for _f in range(8):
        await get_tree().process_frame
    await _call_async("game_input", { "accion": "action_dash", "params": { "presionado": false } })
    var moved := bool(_call("node_get_property", { "ruta": act_node, "propiedad": "pos_z_moved" }).get("evidencia", {}).get("valor", false))
    _call("game_stop")
    var dc := _call("test_run_design_checks", {
        "scene": "res://generado/agnostic_action3d.tscn",
        "checks": [ { "type": "node_exists", "node": "." }, { "type": "node_exists", "node": "Hero" } ],
    })
    _check("Acción 3D: movimiento real CharacterBody3D + game_input + design checks",
        inp_act.get("ok", false) and moved and dc.get("ok", false))

    # Limpieza global
    UnboundCore.input_router.reset_registered_actions()
    UnboundCore.save.clear_all_in_dir()
    UnboundCore.events.clear()
    UnboundCore.quality.set_adaptive_enabled(false)
    Engine.max_fps = 0
