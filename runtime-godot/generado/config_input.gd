extends Node
## Registro de acciones abstractas de input (Capa 0: sin InputMap directo del agente).

const ACCIONES := {
        "mover_izquierda": [KEY_A, KEY_LEFT],
        "mover_derecha": [KEY_D, KEY_RIGHT],
        "saltar": [KEY_SPACE, KEY_W, KEY_UP],
}

func _ready() -> void:
        for accion in ACCIONES.keys():
                if not InputMap.has_action(accion):
                        InputMap.add_action(accion)
                for tecla in ACCIONES[accion]:
                        var evento := InputEventKey.new()
                        evento.physical_keycode = tecla
                        InputMap.action_add_event(accion, evento)
