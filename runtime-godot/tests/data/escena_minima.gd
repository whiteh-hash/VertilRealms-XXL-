extends Node3D
## Escena mínima para game_run / run_headless_test / game_input.
## Registra si llega la acción abstracta "mover_izquierda".

var accion_recibida := false
var t := 0.0

func _process(delta: float) -> void:
	t += delta

func _input(evento: InputEvent) -> void:
	if evento is InputEventAction and evento.action == "mover_izquierda" and evento.pressed:
		accion_recibida = true
