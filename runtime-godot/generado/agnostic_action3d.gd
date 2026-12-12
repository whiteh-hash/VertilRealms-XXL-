extends Node3D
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
