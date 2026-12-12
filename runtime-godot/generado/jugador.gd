extends CharacterBody3D
## Jugador del endless runner de cubos: tres carriles, cambio lateral y salto.

const FUERZA_SALTO := 5.5
const GRAVEDAD := 14.0
const SUAVIDAD_LATERAL := 8.0
const CARRILES := [-1.5, 0.0, 1.5]

var carril := 1
var accion_recibida := false

func _ready() -> void:
        var malla := MeshInstance3D.new()
        malla.name = "Malla"
        var cubo := BoxMesh.new()
        cubo.size = Vector3(0.8, 1.0, 0.8)
        malla.mesh = cubo
        malla.position = Vector3(0.0, 0.5, 0.0)
        var material := StandardMaterial3D.new()
        material.albedo_color = Color(0.35, 0.75, 0.9)
        malla.material_override = material
        add_child(malla)
        var colision := CollisionShape3D.new()
        var forma := BoxShape3D.new()
        forma.size = Vector3(0.8, 1.0, 0.8)
        colision.shape = forma
        colision.position = Vector3(0.0, 0.5, 0.0)
        add_child(colision)

func _physics_process(delta: float) -> void:
        if is_on_floor():
                if Input.is_action_just_pressed("saltar"):
                        velocity.y = FUERZA_SALTO
        else:
                velocity.y -= GRAVEDAD * delta
        var destino_x: float = CARRILES[carril]
        velocity.x = (destino_x - position.x) * SUAVIDAD_LATERAL
        velocity.z = 0.0
        move_and_slide()

func _input(evento: InputEvent) -> void:
        if evento is InputEventAction and evento.pressed:
                accion_recibida = true
                if evento.action == "mover_izquierda":
                        carril = maxi(0, carril - 1)
                elif evento.action == "mover_derecha":
                        carril = mini(CARRILES.size() - 1, carril + 1)
