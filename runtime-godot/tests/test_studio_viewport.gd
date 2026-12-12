extends Node
## Suite headless para verificar el Viewport 3D real de VertilRealms (main.tscn / main.gd):
## 1. Grilla de referencia infinita por ShaderMaterial sin límites de ±32m ni colisión física.
## 2. Gestos táctiles reales (InputEventScreenTouch / InputEventScreenDrag):
##    - 1 dedo: Orbit 360° real sin bloqueo de polos ni saltos bruscos.
##    - 2 dedos: Zoom (pinch in/out) con límites dinámicos anti-atravesamiento y Pan paralelo puro.
##    - Ignorar eventos de ratón sintetizados desde táctil (device = -1).
##    - Separación estricta entre navegación de cámara y transformaciones del modelo.
## 3. Encuadre automático (~55%–75% del viewport útil) para escalas muy distintas:
##    silla, vehículo, personaje, edificio y objeto muy pequeño.
## 4. Controles de recuperación (focus, reset_framing, reference_view, recenter).
## 5. Protección de la vista manual frente a mutaciones o peticiones de IA (source="ai").
## 6. Cesión automática de entorno/luces/cámara al proyecto o partida (game_run).

var _checks := 0
var _failures := 0
var _details: Array = []


func _ready() -> void:
	await get_tree().process_frame
	await _run_all()
	var report := { "pruebas": _checks, "fallos": _failures, "detalle": _details }
	print("REPORTE_STUDIO_VIEWPORT_JSON:" + JSON.stringify(report))
	print("SUITE_STUDIO_VIEWPORT: %d pruebas, %d fallos" % [_checks, _failures])
	get_tree().quit(1 if _failures > 0 else 0)


func _check(name: String, cond: bool, detail: String = "") -> void:
	_checks += 1
	if cond:
		print("  OK  [Viewport] ", name)
	else:
		_failures += 1
		_details.append({ "prueba": name, "detalle": detail })
		printerr("  FALLO  [Viewport] ", name, " — ", detail)


func _call(tool_name: String, args: Dictionary = {}) -> Dictionary:
	var parsed = JSON.parse_string(GodotBridge.dispatch_json(tool_name, JSON.stringify(args)))
	return parsed if parsed is Dictionary else { "ok": false, "error": "invalid json" }


func _create_box_model(parent_path: String, node_name: String, size_m: Vector3, pos_m: Vector3, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var parent := get_tree().root.get_node_or_null(NodePath(parent_path))
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var box := BoxMesh.new()
	box.size = size_m
	mi.mesh = box
	mi.position = pos_m
	mi.rotation_degrees = rot_deg
	parent.add_child(mi)
	return mi


func _send_touch(target: Node, idx: int, pressed: bool, pos: Vector2) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = idx
	ev.pressed = pressed
	ev.position = pos
	target._unhandled_input(ev)


func _send_drag(target: Node, idx: int, pos: Vector2, rel: Vector2) -> void:
	var ev := InputEventScreenDrag.new()
	ev.index = idx
	ev.position = pos
	ev.relative = rel
	target._unhandled_input(ev)


func _run_all() -> void:
	print("== Suite Viewport 3D — Navegación Táctil, Encuadre Automático y Recuperación ==")
	var principal_packed := load("res://main/main.tscn") as PackedScene
	var principal := principal_packed.instantiate() as Node3D
	get_tree().root.add_child(principal)
	await get_tree().process_frame

	var grid := principal.get_node_or_null("StudioGrid") as MeshInstance3D
	var cam := principal.get_node_or_null("StudioOrbitCamera") as Camera3D
	_check("StudioGrid usa PlaneMesh + ShaderMaterial sin cuerpo físico",
		grid != null and grid.mesh is PlaneMesh and grid.material_override is ShaderMaterial
		and grid.get_child_count() == 0)

	_check("StudioOrbitCamera arranca activa con clipping far >= 4000m",
		cam != null and cam.current and cam.far >= 4000.0)

	# ---------------------------------------------------------
	# Bloque A: Encuadre automático multi-escala (55%–75% viewport)
	# ---------------------------------------------------------
	_call("node_create", { "padre": "/root", "clase": "Node3D", "nombre": "VertilSandbox" })

	var chair := _create_box_model("/root/VertilSandbox", "SillaEstudio", Vector3(0.55, 0.95, 0.55), Vector3(4.0, 0.475, -2.0), Vector3(0.0, 25.0, 0.0))
	var vehicle := _create_box_model("/root/VertilSandbox", "VehiculoDeportivo", Vector3(2.1, 1.55, 4.6), Vector3(-18.0, 0.775, 14.0), Vector3(0.0, -40.0, 0.0))
	var character := _create_box_model("/root/VertilSandbox", "PersonajeHeroe", Vector3(0.70, 1.78, 0.45), Vector3(26.0, 0.89, 8.0))
	var building := _create_box_model("/root/VertilSandbox", "EdificioTorre", Vector3(24.0, 36.0, 18.0), Vector3(-120.0, 18.0, -90.0))
	var tiny_obj := _create_box_model("/root/VertilSandbox", "ObjetoMuyPequeno", Vector3(0.05, 0.04, 0.05), Vector3(12.0, 0.02, 16.0))

	var specimens := [
		{ "label": "Silla", "node": chair, "orig_pos": chair.position, "orig_rot": chair.rotation_degrees },
		{ "label": "Vehículo", "node": vehicle, "orig_pos": vehicle.position, "orig_rot": vehicle.rotation_degrees },
		{ "label": "Personaje", "node": character, "orig_pos": character.position, "orig_rot": character.rotation_degrees },
		{ "label": "Edificio", "node": building, "orig_pos": building.position, "orig_rot": building.rotation_degrees },
		{ "label": "Objeto muy pequeño (5 cm)", "node": tiny_obj, "orig_pos": tiny_obj.position, "orig_rot": tiny_obj.rotation_degrees },
	]

	for spec in specimens:
		var n: MeshInstance3D = spec["node"]
		var r_f := _call("studio_camera_control", {
			"accion": "focus",
			"ruta": str(n.get_path()),
			"source": "user",
		})
		var ev_f: Dictionary = r_f.get("evidencia", {})
		var occ := float(ev_f.get("projected_occupancy", 0.0))
		var dist := float(ev_f.get("distance", 0.0))
		var min_d := float(ev_f.get("min_orbit_distance", 0.0))
		var max_d := float(ev_f.get("max_orbit_distance", 0.0))
		_check("Encuadre automático %s ocupa 55%%–75%% del viewport y respeta escala original" % spec["label"],
			bool(r_f.get("ok", false))
			and occ >= 0.55 and occ <= 0.75
			and min_d > 0.0 and min_d < dist and max_d > dist
			and n.scale.is_equal_approx(Vector3.ONE)
			and n.position.is_equal_approx(spec["orig_pos"] as Vector3)
			and n.rotation_degrees.is_equal_approx(spec["orig_rot"] as Vector3),
			"occ=%.3f dist=%.3f min=%.3f max=%.3f scale=%s" % [occ, dist, min_d, max_d, str(n.scale)])

	# ---------------------------------------------------------
	# Bloque B: Gestos táctiles (1 dedo Orbit 360°, 2 dedos Zoom/Pan)
	# ---------------------------------------------------------
	_call("studio_camera_control", { "accion": "focus", "ruta": str(chair.get_path()), "source": "user" })
	await get_tree().process_frame

	var chair_pos_before := chair.position
	var chair_rot_before := chair.rotation_degrees
	var chair_scale_before := chair.scale

	# 1. Orbit 360° horizontal y vertical con 1 dedo
	var yaw_start := float(principal._desired_yaw)
	var pitch_start := float(principal._desired_pitch)
	_send_touch(principal, 0, true, Vector2(200.0, 300.0))
	for i in range(12):
		_send_drag(principal, 0, Vector2(200.0 + (i + 1) * 90.0, 300.0), Vector2(90.0, 0.0))
	var yaw_after_h := float(principal._desired_yaw)
	_check("1 dedo — Orbit horizontal permite giro completo > 360° sin bloqueos",
		absf(yaw_after_h - yaw_start) > TAU,
		"delta_yaw=%.3f" % absf(yaw_after_h - yaw_start))

	for i in range(12):
		_send_drag(principal, 0, Vector2(1280.0, 300.0 + (i + 1) * 35.0), Vector2(0.0, 35.0))
	var pitch_after_v := float(principal._desired_pitch)
	principal._actualizar_transform_camara(1.0)
	_check("1 dedo — Orbit vertical cubre rango elevado sin gimbal lock ni inversión del horizonte",
		absf(pitch_after_v - pitch_start) > 0.8
		and absf(pitch_after_v) <= float(principal.MAX_ORBIT_PITCH) + 0.001
		and cam.global_transform.basis.is_finite()
		and cam.global_transform.basis.y.y > 0.0,
		"delta_pitch=%.3f pitch=%.3f up_y=%.3f" % [absf(pitch_after_v - pitch_start), pitch_after_v, cam.global_transform.basis.y.y])

	# Verificar que eventos de ratón emulados (device = -1) son ignorados durante toque activo
	var yaw_before_emulated := float(principal._desired_yaw)
	var mb_emu := InputEventMouseButton.new()
	mb_emu.device = -1
	mb_emu.button_index = MOUSE_BUTTON_LEFT
	mb_emu.pressed = true
	principal._unhandled_input(mb_emu)
	var mm_emu := InputEventMouseMotion.new()
	mm_emu.device = -1
	mm_emu.relative = Vector2(200.0, 120.0)
	principal._unhandled_input(mm_emu)
	_check("Eventos de ratón sintetizados (device=-1) no duplican ni alteran la cámara táctil",
		is_equal_approx(float(principal._desired_yaw), yaw_before_emulated))

	_send_touch(principal, 0, false, Vector2(1280.0, 1320.0))

	# 2. Zoom con 2 dedos (separar acerca, juntar aleja, sin atravesar ni perder referencia)
	var dist_before_pinch := float(principal._desired_distance)
	var yaw_before_pinch := float(principal._desired_yaw)
	var pitch_before_pinch := float(principal._desired_pitch)
	_send_touch(principal, 0, true, Vector2(400.0, 300.0))
	_send_touch(principal, 1, true, Vector2(500.0, 300.0))
	# Separar dedos -> acercar cámara
	for i in range(6):
		_send_drag(principal, 0, Vector2(400.0 - (i + 1) * 28.0, 300.0), Vector2(-28.0, 0.0))
		_send_drag(principal, 1, Vector2(500.0 + (i + 1) * 28.0, 300.0), Vector2(28.0, 0.0))
	var dist_after_zoom_in := float(principal._desired_distance)
	_check("2 dedos — Separar dedos acerca la cámara sin atravesar el objeto ni rotar",
		dist_after_zoom_in < dist_before_pinch
		and dist_after_zoom_in >= float(principal._min_orbit_distance)
		and absf(float(principal._desired_yaw) - yaw_before_pinch) < 0.001
		and absf(float(principal._desired_pitch) - pitch_before_pinch) < 0.001,
		"before=%.3f after=%.3f min=%.3f" % [dist_before_pinch, dist_after_zoom_in, float(principal._min_orbit_distance)])

	# Juntar dedos -> alejar cámara (respetando límite máximo para no perder referencia)
	for i in range(8):
		_send_drag(principal, 0, Vector2(232.0 + (i + 1) * 18.0, 300.0), Vector2(18.0, 0.0))
		_send_drag(principal, 1, Vector2(668.0 - (i + 1) * 18.0, 300.0), Vector2(-18.0, 0.0))
	var dist_after_zoom_out := float(principal._desired_distance)
	_check("2 dedos — Juntar dedos aleja suavemente dentro del rango de referencia",
		dist_after_zoom_out > dist_after_zoom_in
		and dist_after_zoom_out <= float(principal._max_orbit_distance),
		"in=%.3f out=%.3f max=%.3f" % [dist_after_zoom_in, dist_after_zoom_out, float(principal._max_orbit_distance)])

	# Soltar solo 1 de 2 dedos y enviar drag con el restante NO debe provocar salto de órbita
	_send_touch(principal, 1, false, Vector2(524.0, 300.0))
	_send_drag(principal, 0, Vector2(440.0, 320.0), Vector2(64.0, 20.0))
	_check("Soltar un dedo tras gesto de 2 dedos no dispara rotación brusca",
		absf(float(principal._desired_yaw) - yaw_before_pinch) < 0.001)
	_send_touch(principal, 0, false, Vector2(440.0, 320.0))

	# 3. Pan con 2 dedos paralelos (traslada target sin rotación ni zoom accidental)
	var target_before_pan: Vector3 = principal._desired_target
	var yaw_before_pan := float(principal._desired_yaw)
	var pitch_before_pan := float(principal._desired_pitch)
	var dist_before_pan := float(principal._desired_distance)
	_send_touch(principal, 0, true, Vector2(360.0, 360.0))
	_send_touch(principal, 1, true, Vector2(520.0, 360.0))
	for i in range(5):
		_send_drag(principal, 0, Vector2(360.0 + (i + 1) * 24.0, 360.0 - (i + 1) * 16.0), Vector2(24.0, -16.0))
		_send_drag(principal, 1, Vector2(520.0 + (i + 1) * 24.0, 360.0 - (i + 1) * 16.0), Vector2(24.0, -16.0))
	_send_touch(principal, 0, false, Vector2(480.0, 280.0))
	_send_touch(principal, 1, false, Vector2(640.0, 280.0))

	var pan_moved := target_before_pan.distance_to(principal._desired_target as Vector3)
	_check("2 dedos — Pan paralelo traslada cámara sin rotación ni zoom accidental",
		pan_moved > 0.05
		and absf(float(principal._desired_yaw) - yaw_before_pan) < 0.001
		and absf(float(principal._desired_pitch) - pitch_before_pan) < 0.001
		and absf(float(principal._desired_distance) - dist_before_pan) < 0.001,
		"pan_moved=%.3f dyaw=%.4f ddist=%.4f" % [pan_moved, absf(float(principal._desired_yaw) - yaw_before_pan), absf(float(principal._desired_distance) - dist_before_pan)])

	# 4. Navegación no altera transformaciones del modelo
	_check("Navegación de cámara no modifica posición, rotación ni escala del modelo",
		chair.position.is_equal_approx(chair_pos_before)
		and chair.rotation_degrees.is_equal_approx(chair_rot_before)
		and chair.scale.is_equal_approx(chair_scale_before))

	# ---------------------------------------------------------
	# Bloque C: Controles de recuperación y no interferencia IA
	# ---------------------------------------------------------
	# Mover cámara muy lejos fuera de vista y comprobar recenter
	_call("studio_camera_control", { "accion": "pan", "dx": 900.0, "dy": 500.0 })
	var r_recenter := _call("studio_camera_control", { "accion": "recenter", "ruta": str(chair.get_path()), "source": "user" })
	var target_recenter := principal._desired_target as Vector3
	_check("recenter vuelve a centrar el objeto cuando se ha perdido de vista",
		bool(r_recenter.get("ok", false)) and target_recenter.distance_to(chair.global_position) < 0.15)

	# Ocultar grilla, rotar lejos, y volver a vista de referencia
	_call("studio_camera_control", { "accion": "toggle_grid", "visible": false })
	var r_ref := _call("studio_camera_control", { "accion": "reference_view", "source": "user" })
	_check("reference_view restaura ángulo de referencia, grilla y encuadre del proyecto",
		bool(r_ref.get("ok", false)) and grid.visible
		and absf(float(principal._desired_yaw) - principal.DEFAULT_YAW) < 0.01)

	# reset_framing sobre objeto específico
	_call("studio_camera_control", { "accion": "orbit", "dyaw": 1.8, "dpitch": 0.4 })
	var r_reset := _call("studio_camera_control", { "accion": "reset_framing", "ruta": str(vehicle.get_path()), "source": "user" })
	_check("reset_framing restablece ángulo y distancia sobre el objeto activo",
		bool(r_reset.get("ok", false))
		and absf(float(principal._desired_yaw) - principal.DEFAULT_YAW) < 0.01
		and (principal._desired_target as Vector3).distance_to(vehicle.global_position) < 0.15)

	# IA no interrumpe si el usuario está manipulando activamente la cámara
	var saved_target: Vector3 = principal._desired_target
	var saved_dist := float(principal._desired_distance)
	_send_touch(principal, 0, true, Vector2(300.0, 300.0))
	var r_ai_focus := _call("studio_camera_control", {
		"accion": "focus",
		"ruta": str(building.get_path()),
		"source": "ai",
	})
	var ev_ai: Dictionary = r_ai_focus.get("evidencia", {})
	_check("IA no desplaza la cámara mientras el usuario está manipulando el viewport",
		bool(ev_ai.get("deferred_by_user_interaction", false))
		and (principal._desired_target as Vector3).distance_to(saved_target) < 0.001
		and absf(float(principal._desired_distance) - saved_dist) < 0.001)
	_send_touch(principal, 0, false, Vector2(300.0, 300.0))

	# ---------------------------------------------------------
	# Bloque D: Mundos abiertos (> 3 km) sin topes de 95m/120m
	# ---------------------------------------------------------
	_call("node_delete", { "ruta": "/root/VertilSandbox" })
	await get_tree().process_frame
	_call("node_create", { "padre": "/root", "clase": "Node3D", "nombre": "VertilSandbox" })
	_create_box_model("/root/VertilSandbox", "WestPeak", Vector3(80.0, 120.0, 80.0), Vector3(-1500.0, 60.0, -900.0))
	_create_box_model("/root/VertilSandbox", "EastHarbor", Vector3(100.0, 40.0, 100.0), Vector3(1500.0, 20.0, 900.0))

	var r_focus := _call("studio_camera_control", { "accion": "focus", "source": "user" })
	var ev_focus: Dictionary = r_focus.get("evidencia", {})
	var focus_dist := float(ev_focus.get("distance", 0.0))
	var focus_far := float(ev_focus.get("far", 0.0))
	_check("focus encuadra mundo >3km sin tope de 95m y extiende clipping far",
		bool(r_focus.get("ok", false)) and focus_dist > 1000.0 and focus_far >= focus_dist * 4.0,
		"distance=%s far=%s" % [str(focus_dist), str(focus_far)])

	var r_zoom := _call("studio_camera_control", { "accion": "zoom", "factor": 2.0 })
	var ev_zoom: Dictionary = r_zoom.get("evidencia", {})
	_check("zoom permite superar 120m en mundos abiertos",
		bool(r_zoom.get("ok", false)) and float(ev_zoom.get("distance", 0.0)) > 2000.0)

	_call("studio_camera_control", { "accion": "pan", "dx": 400.0, "dy": -120.0 })
	await get_tree().process_frame
	var dx_grid := absf(grid.global_position.x - cam.global_position.x)
	var dz_grid := absf(grid.global_position.z - cam.global_position.z)
	_check("StudioGrid acompaña a la cámara en XZ sin desaparecer al desplazarse",
		dx_grid < 1.0 and dz_grid < 1.0 and grid.scale.x >= 400.0,
		"dx=%s dz=%s scale=%s" % [str(dx_grid), str(dz_grid), str(grid.scale.x)])

	# Cesión de entorno al proyecto
	var studio_env := principal.get_node("StudioEnvironment") as WorldEnvironment
	_call("environment_setup", { "padre": "/root/VertilSandbox", "nombre": "WorldEnv", "background_mode": "sky" })
	await get_tree().process_frame
	_check("StudioEnvironment cede cuando el proyecto define WorldEnvironment",
		studio_env.environment == null)

	_call("node_delete", { "ruta": "/root/VertilSandbox" })
	await get_tree().process_frame
	_check("StudioEnvironment se restaura al limpiar /root/VertilSandbox",
		studio_env.environment != null)

	principal.free()
