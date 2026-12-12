extends Camera3D
## Cámara en tercera persona: sigue al jugador con offset fijo (§15).

var objetivo: Node3D = null
var _offset := Vector3(0.0, 3.4, 6.0)

func _ready() -> void:
        if objetivo == null:
                objetivo = get_node_or_null("../Jugador") as Node3D

func _physics_process(_delta: float) -> void:
        if objetivo == null:
                return
        var destino := objetivo.global_position + _offset
        global_position = global_position.lerp(destino, 0.2)
        look_at(objetivo.global_position + Vector3(0.0, 0.9, -2.5))
