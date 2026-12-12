extends Node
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
