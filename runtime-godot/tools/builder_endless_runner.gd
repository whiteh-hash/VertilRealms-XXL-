extends Node
## Constructor del endless runner de cubos — caso de validación de la Fase 1
## (spec v0.3.1 §15 y §19). Simula al agente: construye el juego completo usando
## ÚNICAMENTE herramientas de Capa 0 del puente (dispatch_json / dispatch_json_async).
##
## Corre con: godot --headless --path <runtime> res://tools/builder_endless_runner.tscn
## Exit code 0 si el caso de validación pasa. Imprime REPORTE_BUILDER_JSON.

const CONFIG_SRC := """extends Node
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
"""

const JUGADOR_SRC := """extends CharacterBody3D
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
"""

const CAMARA_SRC := """extends Camera3D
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
"""

const JUEGO_SRC := """extends Node3D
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
"""

var _fallos := 0
var _pasos := 0


func _ready() -> void:
        await get_tree().process_frame
        await _construir()
        print("REPORTE_BUILDER_JSON:" + JSON.stringify({
                "pasos": _pasos,
                "fallos": _fallos,
                "caso": "endless runner de cubos vía Capa 0 (validación Fase 1)",
        }))
        print("BUILDER_RESULTADO: %d pasos, %d fallos" % [_pasos, _fallos])
        get_tree().quit(1 if _fallos > 0 else 0)


func _llamar(herramienta: String, args: Dictionary = {}) -> Dictionary:
        var parsed = JSON.parse_string(GodotBridge.dispatch_json(herramienta, JSON.stringify(args)))
        if parsed is Dictionary:
                return parsed
        return { "ok": false, "error": "respuesta no parseable" }


func _llamar_async(herramienta: String, args: Dictionary = {}) -> Dictionary:
        var parsed = JSON.parse_string(await GodotBridge.dispatch_json_async(herramienta, JSON.stringify(args)))
        if parsed is Dictionary:
                return parsed
        return { "ok": false, "error": "respuesta no parseable" }


func _verificar(nombre: String, respuesta: Variant, obligatorio := true) -> void:
        _pasos += 1
        var ok: bool
        var detalle := ""
        if respuesta is Dictionary:
                ok = bool(respuesta.get("ok", false))
                var err = respuesta.get("error")
                detalle = String(err) if err != null else "(ok pero sin evidencia esperada)"
        else:
                ok = bool(respuesta)
                detalle = "condición falsa"
        if ok:
                print("  OK  ", nombre)
        else:
                if obligatorio:
                        _fallos += 1
                printerr("  FALLO  ", nombre, " — ", detalle)


func _construir() -> void:
        print("== Constructor del endless runner de cubos (vía Capa 0) ==")

        # 1) Los cuatro scripts del juego, escritos con script_write (análisis estático incluido).
        _verificar("script_write config_input.gd",
                _llamar("script_write", { "ruta": "res://generado/config_input.gd", "fuente": CONFIG_SRC }))
        _verificar("script_write jugador.gd",
                _llamar("script_write", { "ruta": "res://generado/jugador.gd", "fuente": JUGADOR_SRC }))
        _verificar("script_write camara.gd",
                _llamar("script_write", { "ruta": "res://generado/camara.gd", "fuente": CAMARA_SRC }))
        _verificar("script_write juego.gd",
                _llamar("script_write", { "ruta": "res://generado/juego.gd", "fuente": JUEGO_SRC }))

        # 2) Compilación en vivo (§7.3.2): errores reales con código de motor.
        for script in ["config_input", "jugador", "camara", "juego"]:
                _verificar("script_compile %s.gd" % script,
                        _llamar("script_compile", { "ruta": "res://generado/%s.gd" % script }))

        # 3) La escena del juego se crea con node_create + script_attach.
        _verificar("node_create JuegoRunner",
                _llamar("node_create", { "padre": "/root", "clase": "Node3D", "nombre": "JuegoRunner" }))
        _verificar("script_attach juego.gd sobre JuegoRunner",
                _llamar("script_attach", { "nodo": "/root/JuegoRunner", "ruta_script": "res://generado/juego.gd" }))
        _verificar("node_create Luz direccional",
                _llamar("node_create", { "padre": "/root/JuegoRunner", "clase": "DirectionalLight3D", "nombre": "Luz" }))
        _verificar("node_set_property rotación de la luz",
                _llamar("node_set_property", {
                        "ruta": "/root/JuegoRunner/Luz", "propiedad": "rotation_degrees",
                        "valor": { "$type": "Vector3", "x": -45.0, "y": -30.0, "z": 0.0 },
                }))

        # 4) Guardado como .tscn real (persistencia §8.2 save).
        var r_save := _llamar("resource_save", { "ruta": "res://generado/endless_runner.tscn", "nodo": "/root/JuegoRunner" })
        _verificar("resource_save endless_runner.tscn", r_save)
        _verificar("limpieza del árbol de construcción",
                _llamar("node_delete", { "ruta": "/root/JuegoRunner" }))

        # 5) Validación automática (§9.2): el caso corre headless sin errores.
        _verificar("run_headless_test del endless runner (3 s)",
                await _llamar_async("run_headless_test", {
                        "escena": "res://generado/endless_runner.tscn", "segundos": 3.0,
                }))

        # 6) Prueba de interacción real: game_input con cambio esperado verificado.
        var r_run := _llamar("game_run", { "escena": "res://generado/endless_runner.tscn" })
        _verificar("game_run del endless runner", r_run)
        var ruta_instancia := String(r_run.get("evidencia", {}).get("ruta_instancia", ""))
        var r_input := await _llamar_async("game_input", {
                "accion": "mover_izquierda",
                "params": { "presionado": true },
                "cambio_esperado": { "ruta": ruta_instancia + "/Jugador", "propiedad": "accion_recibida", "valor": true },
        })
        _verificar("game_input mover_izquierda cambia el carril (verificado por el motor)", r_input)
        var r_dist := _llamar("node_get_property", { "ruta": ruta_instancia, "propiedad": "distancia" })
        _verificar("la distancia avanza (bucle de carrera activo)",
                r_dist.get("ok", false) == true and float(r_dist.get("evidencia", {}).get("valor", 0.0)) > 0.0)
        _verificar("game_stop del endless runner", _llamar("game_stop"))
