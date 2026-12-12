extends Node3D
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
