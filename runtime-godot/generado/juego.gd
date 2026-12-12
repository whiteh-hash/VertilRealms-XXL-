extends Node3D
## Endless runner de cubos: bucle infinito, obstáculos procedurales por carril,
## cámara en tercera persona y HUD de distancia (spec §15, caso mínimo).

const VELOCIDAD_MUNDO := 6.0
const DISTANCIA_SPAWN := -30.0
const MEDIDA_SUELO := Vector3(7.0, 0.4, 260.0)

var distancia := 0.0
var esquivados := 0
var _acumulado := 0.0
var _etiqueta: Label = null

func _ready() -> void:
        _construir_input()
        _construir_mundo()
        _construir_jugador()
        _construir_camara()
        _construir_ui()

func _construir_input() -> void:
        var nodo_input := Node.new()
        nodo_input.name = "ConfigInput"
        nodo_input.set_script(load("res://generado/config_input.gd"))
        add_child(nodo_input)

func _construir_mundo() -> void:
        var suelo := StaticBody3D.new()
        suelo.name = "Suelo"
        var malla := MeshInstance3D.new()
        var caja := BoxMesh.new()
        caja.size = MEDIDA_SUELO
        malla.mesh = caja
        malla.position = Vector3(0.0, -0.2, -MEDIDA_SUELO.z * 0.5 + 30.0)
        var material := StandardMaterial3D.new()
        material.albedo_color = Color(0.25, 0.28, 0.34)
        malla.material_override = material
        suelo.add_child(malla)
        var colision := CollisionShape3D.new()
        var forma := BoxShape3D.new()
        forma.size = MEDIDA_SUELO
        colision.shape = forma
        colision.position = malla.position
        suelo.add_child(colision)
        add_child(suelo)

func _construir_jugador() -> void:
        var jugador := CharacterBody3D.new()
        jugador.name = "Jugador"
        jugador.set_script(load("res://generado/jugador.gd"))
        jugador.position = Vector3(0.0, 0.1, 0.0)
        add_child(jugador)

func _construir_camara() -> void:
        var camara := Camera3D.new()
        camara.name = "Camara"
        camara.set_script(load("res://generado/camara.gd"))
        add_child(camara)

func _construir_ui() -> void:
        var capa := CanvasLayer.new()
        capa.name = "HUD"
        add_child(capa)
        _etiqueta = Label.new()
        _etiqueta.position = Vector2(24.0, 24.0)
        _etiqueta.text = "Distancia 0 m - esquivados 0"
        capa.add_child(_etiqueta)

func _physics_process(delta: float) -> void:
        distancia += VELOCIDAD_MUNDO * delta
        _acumulado += VELOCIDAD_MUNDO * delta
        if _acumulado >= 3.5:
                _acumulado = 0.0
                _spawn_obstaculo()
        for obstaculo in get_tree().get_nodes_in_group("obstaculos"):
                obstaculo.position.z += VELOCIDAD_MUNDO * delta
                if obstaculo.position.z > 12.0:
                        esquivados += 1
                        obstaculo.queue_free()
        if _etiqueta != null:
                _etiqueta.text = "Distancia %d m - esquivados %d" % [int(distancia), esquivados]

func _spawn_obstaculo() -> void:
        var obstaculo := StaticBody3D.new()
        obstaculo.add_to_group("obstaculos")
        var carriles := [-1.5, 0.0, 1.5]
        obstaculo.position = Vector3(carriles.pick_random(), 0.5, DISTANCIA_SPAWN)
        var malla := MeshInstance3D.new()
        var caja := BoxMesh.new()
        caja.size = Vector3(1.0, 1.0, 1.0)
        malla.mesh = caja
        var material := StandardMaterial3D.new()
        material.albedo_color = Color(0.9, 0.45, 0.3)
        malla.material_override = material
        obstaculo.add_child(malla)
        var colision := CollisionShape3D.new()
        var forma := BoxShape3D.new()
        forma.size = Vector3(1.0, 1.0, 1.0)
        colision.shape = forma
        obstaculo.add_child(colision)
        add_child(obstaculo)
