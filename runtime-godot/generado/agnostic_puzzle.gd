extends Node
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
