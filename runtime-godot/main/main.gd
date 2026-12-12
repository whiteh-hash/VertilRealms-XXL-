extends Node3D
## Escena principal de VertilRealms — Viewport 3D de Estudio en Tiempo Real.
## Provee cámara orbital táctil profesional (órbita 360° con 1 dedo,
## zoom y paneo separados con 2 dedos, ratón/rueda reales sin duplicación emulada),
## encuadre automático por AABB global y proyección en perspectiva (55%–75% del viewport),
## controles de recuperación (enfocar, restablecer encuadre, vista de referencia, recentrar),
## iluminación y cielo de estudio PBR, grilla espacial infinita estilo Blender,
## cesión automática al proyecto/juego y protección frente a actualizaciones de IA.

const STUDIO_ENV_NAME := "StudioEnvironment"
const STUDIO_KEY_LIGHT_NAME := "StudioKeyLight"
const STUDIO_FILL_LIGHT_NAME := "StudioFillLight"
const STUDIO_GRID_NAME := "StudioGrid"
const STUDIO_CAM_NAME := "StudioOrbitCamera"

const DEFAULT_YAW := 0.65
const DEFAULT_PITCH := -0.44
const MIN_ORBIT_PITCH := -1.48
const MAX_ORBIT_PITCH := 1.48
const MAX_TERRAIN_ORBIT_PITCH := 0.35
const DEFAULT_DISTANCE := 12.0
const DEFAULT_MIN_ORBIT_DISTANCE := 0.25
const DEFAULT_MAX_ORBIT_DISTANCE := 10000.0
const TARGET_VIEWPORT_FILL := 0.65
const AI_TOUCH_COOLDOWN_MSEC := 1500

enum GestureMode {
	NONE,
	ORBIT,
	TWO_FINGER_DECIDING,
	ZOOM,
	PAN,
}

var _studio_env_node: WorldEnvironment = null
var _studio_env_res: Environment = null
var _studio_key_light: DirectionalLight3D = null
var _studio_fill_light: DirectionalLight3D = null
var _studio_grid: MeshInstance3D = null
var _studio_grid_mat: ShaderMaterial = null
var _studio_cam: Camera3D = null

# Estado de cámara orbital estilo Blender (Y-up) sin bloqueo de polos (360° reales)
var _target := Vector3.ZERO
var _desired_target := Vector3.ZERO
var _yaw := DEFAULT_YAW
var _desired_yaw := DEFAULT_YAW
var _pitch := DEFAULT_PITCH
var _desired_pitch := DEFAULT_PITCH
var _distance := DEFAULT_DISTANCE
var _desired_distance := DEFAULT_DISTANCE
var _min_orbit_distance := DEFAULT_MIN_ORBIT_DISTANCE
var _max_orbit_distance := DEFAULT_MAX_ORBIT_DISTANCE

var _auto_frame_enabled := true
var _grid_visible := true
var _prefer_game_camera := false
var _active_subject_path := ""

# Tracking multi-táctil estricto con máquina de estados y protección anti-emulación
var _touches: Dictionary = {}
var _gesture_mode: int = GestureMode.NONE
var _suppress_orbit_until_released := false
var _finger_a_id := -1
var _finger_b_id := -1
var _gesture_start_p0 := Vector2.ZERO
var _gesture_start_p1 := Vector2.ZERO
var _gesture_start_dist := 0.0
var _gesture_start_mid := Vector2.ZERO
var _last_two_finger_dist := 0.0
var _last_two_finger_mid := Vector2.ZERO
var _orbit_start_pos := Vector2.ZERO
var _orbit_deadzone_passed := false
var _drag_events_a := 0
var _drag_events_b := 0
var _drag_events_total := 0

var _orbit_mouse_active := false
var _pan_mouse_active := false
var _user_interacting_camera := false
var _user_took_camera_control := false
var _last_user_interaction_msec := 0
var _frames := 0


func _ready() -> void:
	_construir_entorno_estudio()
	_conectar_senales_puente()


func _construir_entorno_estudio() -> void:
	# 1. Entorno de estudio PBR con cielo sutil obsidiana-pizarra y ACES
	_studio_env_node = WorldEnvironment.new()
	_studio_env_node.name = STUDIO_ENV_NAME
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.055, 0.075, 0.115)
	sky_mat.sky_horizon_color = Color(0.115, 0.140, 0.195)
	sky_mat.ground_bottom_color = Color(0.035, 0.042, 0.065)
	sky_mat.ground_horizon_color = Color(0.095, 0.115, 0.160)
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.65
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.glow_enabled = true
	env.glow_intensity = 0.35
	_studio_env_res = env
	_studio_env_node.environment = env
	add_child(_studio_env_node)

	# 2. Luz principal con sombras suaves + luz de relleno fría
	_studio_key_light = DirectionalLight3D.new()
	_studio_key_light.name = STUDIO_KEY_LIGHT_NAME
	_studio_key_light.light_color = Color(1.0, 0.96, 0.90)
	_studio_key_light.light_energy = 1.25
	_studio_key_light.shadow_enabled = true
	_studio_key_light.shadow_bias = 0.04
	_studio_key_light.directional_shadow_max_distance = 180.0
	_studio_key_light.rotation_degrees = Vector3(-42.0, 34.0, 0.0)
	add_child(_studio_key_light)

	_studio_fill_light = DirectionalLight3D.new()
	_studio_fill_light.name = STUDIO_FILL_LIGHT_NAME
	_studio_fill_light.light_color = Color(0.72, 0.84, 1.0)
	_studio_fill_light.light_energy = 0.38
	_studio_fill_light.shadow_enabled = false
	_studio_fill_light.rotation_degrees = Vector3(22.0, -140.0, 0.0)
	add_child(_studio_fill_light)

	# 3. Grilla espacial infinita basada en Shader (sin límites fijos ni colisión)
	_studio_grid = _crear_grilla_estudio()
	_studio_grid.name = STUDIO_GRID_NAME
	add_child(_studio_grid)

	# 4. Cámara orbital de estudio (rango dinámico adaptativo desde milímetros hasta kilómetros)
	_studio_cam = Camera3D.new()
	_studio_cam.name = STUDIO_CAM_NAME
	_studio_cam.fov = 52.0
	_studio_cam.near = 0.05
	_studio_cam.far = 4000.0
	_studio_cam.current = true
	add_child(_studio_cam)
	_actualizar_transform_camara(1.0)


func _crear_grilla_estudio() -> MeshInstance3D:
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

uniform vec3 grid_camera_pos = vec3(0.0, 0.0, 0.0);
uniform float grid_fade_radius = 260.0;
uniform float grid_distance = 12.0;
uniform vec4 minor_color : source_color = vec4(0.30, 0.36, 0.46, 0.28);
uniform vec4 major_color : source_color = vec4(0.46, 0.54, 0.68, 0.52);
uniform vec4 macro_color : source_color = vec4(0.60, 0.68, 0.82, 0.64);
uniform vec4 axis_x_color : source_color = vec4(1.0, 0.48, 0.05, 0.92);
uniform vec4 axis_z_color : source_color = vec4(0.36, 0.68, 0.98, 0.90);

varying vec3 v_world_pos;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float grid_line(vec2 coord, float step_size, float thickness) {
	vec2 scaled = coord / step_size;
	vec2 deriv = max(fwidth(scaled), vec2(0.0001));
	vec2 grid = abs(fract(scaled - 0.5) - 0.5) / (deriv * thickness);
	float line = min(grid.x, grid.y);
	return 1.0 - min(line, 1.0);
}

void fragment() {
	vec2 xz = v_world_pos.xz;

	// Tres niveles de subdivisión según distancia para evitar moiré y dar escala en mundos grandes
	float l1 = grid_line(xz, 1.0, 1.05) * (1.0 - smoothstep(45.0, 150.0, grid_distance));
	float l10 = grid_line(xz, 10.0, 1.25) * (1.0 - smoothstep(450.0, 1600.0, grid_distance));
	float l100 = grid_line(xz, 100.0, 1.45) * smoothstep(65.0, 220.0, grid_distance);

	vec3 out_rgb = vec3(0.0);
	float out_a = 0.0;

	if (l1 > 0.001) {
		out_rgb = minor_color.rgb;
		out_a = l1 * minor_color.a;
	}
	if (l10 > 0.001) {
		out_rgb = mix(out_rgb, major_color.rgb, l10);
		out_a = max(out_a, l10 * major_color.a);
	}
	if (l100 > 0.001) {
		out_rgb = mix(out_rgb, macro_color.rgb, l100);
		out_a = max(out_a, l100 * macro_color.a);
	}

	// Ejes globales X (ámbar VertilRealms, z == 0) y Z (azul-plata, x == 0)
	vec2 axis_deriv = max(fwidth(xz), vec2(0.0001));
	float axis_x = 1.0 - min(abs(xz.y) / (axis_deriv.y * 1.9), 1.0);
	float axis_z = 1.0 - min(abs(xz.x) / (axis_deriv.x * 1.9), 1.0);
	if (axis_x > 0.001) {
		out_rgb = mix(out_rgb, axis_x_color.rgb, axis_x);
		out_a = max(out_a, axis_x * axis_x_color.a);
	}
	if (axis_z > 0.001) {
		out_rgb = mix(out_rgb, axis_z_color.rgb, axis_z);
		out_a = max(out_a, axis_z * axis_z_color.a);
	}

	// Degradación radial progresiva desde la cámara y suavizado hacia el horizonte
	float dist_cam = length(xz - grid_camera_pos.xz);
	float radial_fade = 1.0 - smoothstep(grid_fade_radius * 0.22, grid_fade_radius, dist_cam);
	vec3 to_cam_vec = grid_camera_pos - v_world_pos;
	float to_cam_len = max(length(to_cam_vec), 0.0001);
	float horizon_fade = smoothstep(0.015, 0.14, abs(to_cam_vec.y) / to_cam_len);

	float final_alpha = out_a * radial_fade * (0.35 + 0.65 * horizon_fade);
	if (final_alpha < 0.003) {
		discard;
	}
	ALBEDO = out_rgb;
	ALPHA = final_alpha;
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.render_priority = -1
	_studio_grid_mat = mat

	var plane := PlaneMesh.new()
	plane.size = Vector2(2.0, 2.0)

	var mi := MeshInstance3D.new()
	mi.mesh = plane
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 512.0
	return mi


func _conectar_senales_puente() -> void:
	if GodotBridge != null and GodotBridge.has_method("registrar_viewport_estudio"):
		GodotBridge.registrar_viewport_estudio(self)


func _process(delta: float) -> void:
	_frames += 1
	if _frames == 60 and GodotBridge != null:
		var errores = JSON.parse_string(GodotBridge.dispatch_json("game_errors", "{}"))
		if errores is Dictionary and errores.get("total", 1) > 0:
			printerr("[runtime] errores acumulados: ", errores.get("errores", []))

	_sincronizar_cesion_escena()
	var factor := clampf(delta * 14.0, 0.0, 1.0)
	_actualizar_transform_camara(factor)


func _calcular_base_orbita(yaw_val: float, pitch_val: float) -> Basis:
	var clamped_pitch := clampf(pitch_val, MIN_ORBIT_PITCH, MAX_ORBIT_PITCH)
	return (Basis(Vector3.UP, yaw_val) * Basis(Vector3.RIGHT, clamped_pitch)).orthonormalized()


func _obtener_streamer_activo() -> Node:
	if not is_inside_tree() or get_tree() == null:
		return null
	var sandbox := get_tree().root.get_node_or_null(NodePath("VertilSandbox"))
	if sandbox != null:
		var ws_sb := _encontrar_world_streaming(sandbox)
		if ws_sb != null:
			return ws_sb
	return _encontrar_world_streaming(get_tree().root)


func _limitar_pitch(pitch_val: float, ws: Node) -> float:
	var max_p := MAX_TERRAIN_ORBIT_PITCH if ws != null else MAX_ORBIT_PITCH
	return clampf(pitch_val, MIN_ORBIT_PITCH, max_p)


func _actualizar_transform_camara(factor: float) -> void:
	if _studio_cam == null or not is_instance_valid(_studio_cam):
		return
	var ws := _obtener_streamer_activo()
	_desired_pitch = _limitar_pitch(_desired_pitch, ws)
	if factor >= 0.999:
		_target = _desired_target
		_yaw = _desired_yaw
		_pitch = _desired_pitch
		_distance = _desired_distance
	else:
		_target = _target.lerp(_desired_target, factor)
		_yaw = _yaw + wrapf(_desired_yaw - _yaw, -PI, PI) * factor
		_pitch = lerpf(_pitch, _desired_pitch, factor)
		_distance = lerpf(_distance, _desired_distance, factor)
	_pitch = _limitar_pitch(_pitch, ws)

	var cam_basis := _calcular_base_orbita(_yaw, _pitch)
	var cam_pos := _target + cam_basis.z * _distance
	if ws != null and ws.has_method("sample_height"):
		var min_cam_y := float(ws.call("sample_height", cam_pos.x, cam_pos.z)) + 0.85
		if cam_pos.y < min_cam_y:
			cam_pos.y = min_cam_y
			var look_dir := _target - cam_pos
			if look_dir.length_squared() > 0.0001:
				var look_n := look_dir.normalized()
				if absf(look_n.dot(Vector3.UP)) < 0.995:
					cam_basis = Basis.looking_at(look_n, Vector3.UP).orthonormalized()

	_studio_cam.global_transform = Transform3D(cam_basis, cam_pos)
	_studio_cam.far = clampf(maxf(4000.0, _distance * 6.0), 4000.0, 32000.0)
	_studio_cam.near = clampf(_distance * 0.02, 0.002, 2.5)

	if _studio_key_light != null and is_instance_valid(_studio_key_light):
		_studio_key_light.directional_shadow_max_distance = clampf(_distance * 3.5, 150.0, 2500.0)

	_actualizar_grid_infinito()


func _actualizar_grid_infinito() -> void:
	if _studio_grid == null or not is_instance_valid(_studio_grid) or _studio_cam == null:
		return
	var cam_pos := _studio_cam.global_position
	var fade_radius := clampf(maxf(_distance * 4.5, absf(cam_pos.y) * 6.0 + 260.0), 260.0, 12000.0)
	var plane_half_extent := clampf(fade_radius * 1.45, 400.0, 18000.0)

	_studio_grid.global_position = Vector3(cam_pos.x, -0.002, cam_pos.z)
	_studio_grid.scale = Vector3(plane_half_extent, 1.0, plane_half_extent)

	if _studio_grid_mat != null:
		_studio_grid_mat.set_shader_parameter("grid_camera_pos", cam_pos)
		_studio_grid_mat.set_shader_parameter("grid_fade_radius", fade_radius)
		_studio_grid_mat.set_shader_parameter("grid_distance", _distance)


func _esta_jugando() -> bool:
	return get_tree().root.get_node_or_null(NodePath("GameRoot")) != null


func _sincronizar_cesion_escena() -> void:
	var jugando := _esta_jugando()
	if _studio_grid != null and is_instance_valid(_studio_grid):
		_studio_grid.visible = _grid_visible and not jugando

	# Si el proyecto o el juego definen su propio WorldEnvironment, ceder automáticamente
	var custom_env := _buscar_nodo_proyecto("WorldEnvironment", _studio_env_node)
	if _studio_env_node != null and is_instance_valid(_studio_env_node):
		if custom_env != null:
			_studio_env_node.environment = null
		elif _studio_env_node.environment == null:
			_studio_env_node.environment = _studio_env_res

	# Si el proyecto o el juego definen su propia DirectionalLight3D, atenuar las luces guía
	var custom_light := _buscar_nodo_proyecto("DirectionalLight3D", _studio_key_light)
	if custom_light == _studio_fill_light:
		custom_light = null
	var usar_luces_estudio := (custom_light == null)
	if _studio_key_light != null and is_instance_valid(_studio_key_light):
		_studio_key_light.visible = usar_luces_estudio
	if _studio_fill_light != null and is_instance_valid(_studio_fill_light):
		_studio_fill_light.visible = usar_luces_estudio

	# Cámara activa: ceder durante game_run o si el usuario elige cámara del proyecto
	var custom_cam := _buscar_camara_proyecto()
	if _studio_cam != null and is_instance_valid(_studio_cam):
		if (jugando or _prefer_game_camera) and custom_cam != null:
			custom_cam.current = true
			_studio_cam.current = false
		else:
			_studio_cam.current = true


func _buscar_nodo_proyecto(clase: String, ignorar: Node) -> Node:
	var root := get_tree().root
	return _buscar_recursivo(root, clase, ignorar)


func _buscar_recursivo(nodo: Node, clase: String, ignorar: Node) -> Node:
	if nodo != ignorar and nodo != _studio_fill_light and nodo != _studio_key_light and nodo != _studio_env_node:
		if nodo.get_class() == clase and nodo.is_inside_tree():
			return nodo
	for c in nodo.get_children():
		var found := _buscar_recursivo(c, clase, ignorar)
		if found != null:
			return found
	return null


func _buscar_camara_proyecto() -> Camera3D:
	var root := get_tree().root
	return _buscar_cam3d_recursivo(root) as Camera3D


func _buscar_cam3d_recursivo(nodo: Node) -> Node:
	if nodo is Camera3D and nodo != _studio_cam and nodo.is_inside_tree():
		return nodo
	for c in nodo.get_children():
		var found := _buscar_cam3d_recursivo(c)
		if found != null:
			return found
	return null


## ------------------------------------------------------ Gestos táctiles 3D

func _registrar_interaccion_usuario(en_curso: bool) -> void:
	_user_interacting_camera = en_curso
	_user_took_camera_control = true
	_auto_frame_enabled = false
	_last_user_interaction_msec = Time.get_ticks_msec()


func _esta_usuario_manipulando_camara() -> bool:
	if _user_interacting_camera or not _touches.is_empty() or _orbit_mouse_active or _pan_mouse_active:
		return true
	if _user_took_camera_control and (Time.get_ticks_msec() - _last_user_interaction_msec) < AI_TOUCH_COOLDOWN_MSEC:
		return true
	return false


func _anclar_dos_dedos() -> void:
	var keys := _touches.keys()
	keys.sort()
	_finger_a_id = int(keys[0])
	_finger_b_id = int(keys[1])
	_gesture_start_p0 = _touches[_finger_a_id] as Vector2
	_gesture_start_p1 = _touches[_finger_b_id] as Vector2
	_gesture_start_dist = _gesture_start_p0.distance_to(_gesture_start_p1)
	_gesture_start_mid = (_gesture_start_p0 + _gesture_start_p1) * 0.5
	_last_two_finger_dist = _gesture_start_dist
	_last_two_finger_mid = _gesture_start_mid
	_drag_events_a = 0
	_drag_events_b = 0
	_drag_events_total = 0


func _unhandled_input(event: InputEvent) -> void:
	if _esta_jugando() or _prefer_game_camera:
		return

	if event is InputEventScreenTouch:
		var te := event as InputEventScreenTouch
		if te.pressed:
			_touches[te.index] = te.position
			_registrar_interaccion_usuario(true)
			if _touches.size() == 1:
				if not _suppress_orbit_until_released:
					_gesture_mode = GestureMode.ORBIT
					_orbit_start_pos = te.position
					_orbit_deadzone_passed = false
			elif _touches.size() == 2:
				_suppress_orbit_until_released = true
				_gesture_mode = GestureMode.TWO_FINGER_DECIDING
				_anclar_dos_dedos()
			else:
				_suppress_orbit_until_released = true
		else:
			_touches.erase(te.index)
			if _touches.is_empty():
				_gesture_mode = GestureMode.NONE
				_suppress_orbit_until_released = false
				_finger_a_id = -1
				_finger_b_id = -1
				_registrar_interaccion_usuario(false)
			elif _touches.size() == 1:
				# Al levantar uno de los dos dedos, no saltar abruptamente a órbita de 1 dedo
				_gesture_mode = GestureMode.NONE
				_finger_a_id = -1
				_finger_b_id = -1
				_last_user_interaction_msec = Time.get_ticks_msec()
			elif _touches.size() == 2:
				_gesture_mode = GestureMode.TWO_FINGER_DECIDING
				_anclar_dos_dedos()
				_last_user_interaction_msec = Time.get_ticks_msec()
	elif event is InputEventScreenDrag:
		var de := event as InputEventScreenDrag
		if not _touches.has(de.index):
			_touches[de.index] = de.position
			if _touches.size() == 2:
				_suppress_orbit_until_released = true
				_gesture_mode = GestureMode.TWO_FINGER_DECIDING
				_anclar_dos_dedos()
		else:
			_touches[de.index] = de.position
		_registrar_interaccion_usuario(true)

		if _touches.size() == 1:
			if _suppress_orbit_until_released:
				return
			if _gesture_mode != GestureMode.ORBIT:
				_gesture_mode = GestureMode.ORBIT
				_orbit_start_pos = de.position - de.relative
				_orbit_deadzone_passed = false
			if not _orbit_deadzone_passed:
				var moved := de.position.distance_to(_orbit_start_pos)
				if moved < 3.0 and de.relative.length() < 3.0:
					return
				_orbit_deadzone_passed = true
			_aplicar_orbita(de.relative)
		elif _touches.size() >= 2:
			if not _touches.has(_finger_a_id) or not _touches.has(_finger_b_id):
				_anclar_dos_dedos()
			if de.index == _finger_a_id:
				_drag_events_a += 1
			elif de.index == _finger_b_id:
				_drag_events_b += 1
			_drag_events_total += 1

			var p0 := _touches[_finger_a_id] as Vector2
			var p1 := _touches[_finger_b_id] as Vector2
			var dist := p0.distance_to(p1)
			var mid := (p0 + p1) * 0.5

			if _gesture_mode == GestureMode.TWO_FINGER_DECIDING:
				var v0 := p0 - _gesture_start_p0
				var v1 := p1 - _gesture_start_p1
				var m0 := v0.length()
				var m1 := v1.length()
				var dist_delta := absf(dist - _gesture_start_dist)
				var mid_delta := mid.distance_to(_gesture_start_mid)

				var both_moved := m0 >= 5.0 and m1 >= 5.0
				var single_finger_pinch := (_drag_events_total >= 3 and maxf(m0, m1) >= 18.0 and dist_delta >= 12.0)

				if both_moved:
					var dot_dir := v0.normalized().dot(v1.normalized())
					if dot_dir >= 0.35 and mid_delta >= dist_delta * 0.9:
						_gesture_mode = GestureMode.PAN
						_aplicar_paneo(mid - _gesture_start_mid)
					elif dot_dir <= -0.15 or dist_delta > mid_delta:
						_gesture_mode = GestureMode.ZOOM
						_aplicar_zoom_ratio(_gesture_start_dist / maxf(1.0, dist))
					else:
						_gesture_mode = GestureMode.PAN
						_aplicar_paneo(mid - _gesture_start_mid)
					_last_two_finger_dist = dist
					_last_two_finger_mid = mid
				elif single_finger_pinch:
					_gesture_mode = GestureMode.ZOOM
					_aplicar_zoom_ratio(_gesture_start_dist / maxf(1.0, dist))
					_last_two_finger_dist = dist
					_last_two_finger_mid = mid
			elif _gesture_mode == GestureMode.ZOOM:
				if _last_two_finger_dist > 1.0 and dist > 1.0:
					_aplicar_zoom_ratio(_last_two_finger_dist / dist)
				_last_two_finger_dist = dist
				_last_two_finger_mid = mid
			elif _gesture_mode == GestureMode.PAN:
				_aplicar_paneo(mid - _last_two_finger_mid)
				_last_two_finger_dist = dist
				_last_two_finger_mid = mid
	elif event is InputEventMagnifyGesture:
		var mg := event as InputEventMagnifyGesture
		_registrar_interaccion_usuario(false)
		_aplicar_zoom_ratio(1.0 / maxf(0.2, mg.factor))
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		# Ignorar eventos de ratón sintetizados desde pantalla táctil (device == -1) o mientras haya dedos activos
		if mb.device < 0 or not _touches.is_empty():
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT or mb.button_index == MOUSE_BUTTON_LEFT:
			_orbit_mouse_active = mb.pressed
			_registrar_interaccion_usuario(mb.pressed)
		elif mb.button_index == MOUSE_BUTTON_MIDDLE:
			_pan_mouse_active = mb.pressed
			_registrar_interaccion_usuario(mb.pressed)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_registrar_interaccion_usuario(false)
			_aplicar_zoom_ratio(0.88)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_registrar_interaccion_usuario(false)
			_aplicar_zoom_ratio(1.14)
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if mm.device < 0 or not _touches.is_empty():
			return
		if _pan_mouse_active:
			_registrar_interaccion_usuario(true)
			_aplicar_paneo(mm.relative)
		elif _orbit_mouse_active:
			_registrar_interaccion_usuario(true)
			_aplicar_orbita(mm.relative)


func _aplicar_orbita(rel: Vector2) -> void:
	_desired_yaw -= rel.x * 0.0072
	var ws := _obtener_streamer_activo()
	var next_pitch := _limitar_pitch(_desired_pitch - rel.y * 0.0065, ws)
	if ws != null and ws.has_method("sample_height") and next_pitch > _desired_pitch:
		var cand_basis := _calcular_base_orbita(_desired_yaw, next_pitch)
		var cand_pos := _desired_target + cand_basis.z * _desired_distance
		var min_cam_y := float(ws.call("sample_height", cand_pos.x, cand_pos.z)) + 0.85
		if cand_pos.y < min_cam_y:
			return
	_desired_pitch = next_pitch


func _aplicar_zoom_ratio(ratio: float) -> void:
	var clamped_ratio := clampf(ratio, 0.5, 2.0)
	_desired_distance = clampf(_desired_distance * clamped_ratio, _min_orbit_distance, _max_orbit_distance)


func _aplicar_paneo(rel: Vector2) -> void:
	if _studio_cam == null:
		return
	var cam_basis := _calcular_base_orbita(_desired_yaw, _desired_pitch)
	var vp_h := 1080.0
	if get_viewport() != null:
		var rect_sz := get_viewport().get_visible_rect().size
		if rect_sz.y > 1.0:
			vp_h = rect_sz.y
	var pixel_scale := (2.0 * _desired_distance * tan(deg_to_rad(_studio_cam.fov * 0.5))) / vp_h
	_desired_target -= cam_basis.x * (rel.x * pixel_scale)
	_desired_target += cam_basis.y * (rel.y * pixel_scale)


## ---------------------------------------- Hooks desde GodotBridge / Studio

func _encontrar_world_streaming(nodo: Node) -> Node:
	if nodo == null:
		return null
	if (nodo is UnboundWorldStreaming) or (nodo.has_method("configure_streaming") and nodo.has_method("sample_height")):
		return nodo
	for c in nodo.get_children():
		var found := _encontrar_world_streaming(c)
		if found != null:
			return found
	return null


func _tiene_world_streaming(nodo: Node) -> bool:
	return _encontrar_world_streaming(nodo) != null


func _aplicar_panorama_world_streaming(ws: Node, force_snap: bool) -> void:
	var ground_h := 0.0
	if ws != null and ws.has_method("sample_height"):
		ground_h = float(ws.call("sample_height", 0.0, 0.0))
	_desired_target = Vector3(0.0, ground_h + 2.4, 0.0)
	_desired_yaw = DEFAULT_YAW
	_desired_pitch = -0.28
	_desired_distance = 28.0
	_min_orbit_distance = 1.5
	_max_orbit_distance = 600.0
	if ws != null and ws.has_method("sample_height"):
		var cam_basis := _calcular_base_orbita(_desired_yaw, _desired_pitch)
		var cam_pos := _desired_target + cam_basis.z * _desired_distance
		var ground_cam := float(ws.call("sample_height", cam_pos.x, cam_pos.z))
		if cam_pos.y < ground_cam + 3.5:
			_desired_pitch = -0.40
	if force_snap:
		_actualizar_transform_camara(1.0)


func notificar_mutacion_puente(herramienta: String, args: Dictionary, evidencia: Variant = null) -> void:
	_sincronizar_cesion_escena()
	# Si el usuario está manipulando la cámara o ya tomó el control manual, no moverle la vista inesperadamente
	if _esta_usuario_manipulando_camara() or not _auto_frame_enabled:
		return
	var mutaciones_espaciales := [
		"node_create",
		"node_delete",
		"node_reparent",
		"node_set_property",
		"multimesh_populate",
		"chunk_stream_configure",
		"particles_emit_setup",
		"asset_import_gltf",
		"asset_import_universal",
		"asset_import_heightmap",
		"asset_preview_material_or_shader",
		"sandbox_restore",
	]
	if mutaciones_espaciales.has(herramienta):
		var target_hint := ""
		if evidencia is Dictionary:
			target_hint = String((evidencia as Dictionary).get("nodo", "")).strip_edges()
		if target_hint == "" and args.has("ruta") and herramienta == "node_set_property":
			target_hint = _active_subject_path
		var obj_root := _resolver_objetivo_encuadre(target_hint)
		var ws := _encontrar_world_streaming(obj_root)
		if ws != null and (target_hint == "" or target_hint == "/root/VertilSandbox"):
			_aplicar_panorama_world_streaming(ws, false)
			return
		enfocar_ruta_o_sandbox(target_hint, false)


func ejecutar_comando_camara(args: Dictionary) -> Dictionary:
	var accion := String(args.get("accion", "focus")).strip_edges().to_lower()
	var source := String(args.get("source", "user")).strip_edges().to_lower()
	var ruta := String(args.get("ruta", "")).strip_edges()
	var deferred := false

	match accion:
		"focus":
			if source == "ai" and _esta_usuario_manipulando_camara():
				deferred = true
			else:
				if source == "user":
					_auto_frame_enabled = false
					_user_took_camera_control = true
				else:
					_auto_frame_enabled = true
				if ruta != "":
					_active_subject_path = ruta
				var res_focus := enfocar_ruta_o_sandbox(ruta if ruta != "" else _active_subject_path, true)
				res_focus["accion"] = "focus"
				return res_focus
		"reset_framing":
			_desired_yaw = DEFAULT_YAW
			_desired_pitch = DEFAULT_PITCH
			_user_interacting_camera = false
			if ruta != "":
				_active_subject_path = ruta
			var res_reset := enfocar_ruta_o_sandbox(ruta if ruta != "" else _active_subject_path, true)
			res_reset["accion"] = "reset_framing"
			return res_reset
		"reference_view":
			_desired_yaw = DEFAULT_YAW
			_desired_pitch = DEFAULT_PITCH
			_grid_visible = true
			_user_interacting_camera = false
			var ref_path := ruta if ruta != "" else "/root/VertilSandbox"
			var res_ref := enfocar_ruta_o_sandbox(ref_path, true)
			res_ref["accion"] = "reference_view"
			res_ref["grid_visible"] = _grid_visible
			return res_ref
		"recenter":
			_user_interacting_camera = false
			var rec_path := ruta if ruta != "" else _active_subject_path
			var res_rec := recentrar_ruta_o_sandbox(rec_path, true)
			res_rec["accion"] = "recenter"
			return res_rec
		"orbit":
			_auto_frame_enabled = false
			_user_took_camera_control = true
			_desired_yaw += float(args.get("dyaw", 0.4))
			_desired_pitch = _limitar_pitch(_desired_pitch + float(args.get("dpitch", 0.0)), _obtener_streamer_activo())
		"zoom":
			_auto_frame_enabled = false
			_user_took_camera_control = true
			var factor := clampf(float(args.get("factor", 0.85)), 0.05, 25.0)
			_desired_distance = clampf(_desired_distance * factor, _min_orbit_distance, _max_orbit_distance)
		"pan":
			_auto_frame_enabled = false
			_user_took_camera_control = true
			_aplicar_paneo(Vector2(float(args.get("dx", 0.0)), float(args.get("dy", 0.0))))
		"preset":
			var vista := String(args.get("vista", "perspective")).strip_edges().to_lower()
			match vista:
				"top":
					_desired_yaw = 0.0
					_desired_pitch = -1.48
				"front":
					_desired_yaw = 0.0
					_desired_pitch = -0.18
				"side":
					_desired_yaw = PI * 0.5
					_desired_pitch = -0.22
				_:
					_desired_yaw = DEFAULT_YAW
					_desired_pitch = DEFAULT_PITCH
			if source == "user" or not _esta_usuario_manipulando_camara():
				enfocar_ruta_o_sandbox(_active_subject_path, true)
		"toggle_grid":
			_grid_visible = bool(args.get("visible", not _grid_visible))
		"camera_mode":
			var modo := String(args.get("modo", "studio")).strip_edges().to_lower()
			_prefer_game_camera = (modo == "game")
			_sincronizar_cesion_escena()
		_:
			return { "ok": false, "error": "Acción de cámara desconocida: %s" % accion }

	if not deferred:
		_actualizar_transform_camara(1.0)
	return _estado_camara_dict(accion, deferred)


func _estado_camara_dict(accion: String, deferred: bool = false, extra: Dictionary = {}) -> Dictionary:
	var out := {
		"ok": true,
		"accion": accion,
		"deferred_by_user_interaction": deferred,
		"active_subject": _active_subject_path,
		"target": { "$type": "Vector3", "x": _desired_target.x, "y": _desired_target.y, "z": _desired_target.z },
		"distance": _desired_distance,
		"min_orbit_distance": _min_orbit_distance,
		"max_orbit_distance": _max_orbit_distance,
		"yaw": _desired_yaw,
		"pitch": _desired_pitch,
		"far": _studio_cam.far if _studio_cam != null else 4000.0,
		"near": _studio_cam.near if _studio_cam != null else 0.05,
		"infinite_grid": true,
		"grid_visible": _grid_visible,
		"prefer_game_camera": _prefer_game_camera,
	}
	for k in extra.keys():
		out[k] = extra[k]
	return out


func enfocar_escena_activa(force_snap: bool = false) -> void:
	enfocar_ruta_o_sandbox(_active_subject_path, force_snap)


func _resolver_objetivo_encuadre(ruta: String) -> Node:
	var target_root: Node = null
	if ruta != "":
		target_root = get_tree().root.get_node_or_null(NodePath(ruta))
	if target_root == null and _active_subject_path != "":
		target_root = get_tree().root.get_node_or_null(NodePath(_active_subject_path))
	if target_root == null:
		target_root = get_tree().root.get_node_or_null(NodePath("/root/VertilSandbox"))
	if target_root == null:
		target_root = get_tree().root.get_node_or_null(NodePath("/root/GameRoot"))
	return target_root


func recentrar_ruta_o_sandbox(ruta: String, force_snap: bool = true) -> Dictionary:
	var target_root := _resolver_objetivo_encuadre(ruta)
	if target_root == null:
		_desired_target = Vector3.ZERO
		_desired_distance = DEFAULT_DISTANCE
		_min_orbit_distance = DEFAULT_MIN_ORBIT_DISTANCE
		_max_orbit_distance = DEFAULT_MAX_ORBIT_DISTANCE
		if force_snap:
			_actualizar_transform_camara(1.0)
		return _estado_camara_dict("recenter", false, { "framed": "origin" })

	var metric := _calcular_encuadre_nodo(target_root)
	_desired_target = metric["center"] as Vector3
	var ideal_dist := float(metric["fit_distance"])
	_min_orbit_distance = float(metric["min_distance"])
	_max_orbit_distance = float(metric["max_distance"])
	if _desired_distance < ideal_dist * 0.65 or _desired_distance > ideal_dist * 1.65:
		_desired_distance = ideal_dist
	else:
		_desired_distance = clampf(_desired_distance, _min_orbit_distance, _max_orbit_distance)
	if force_snap:
		_actualizar_transform_camara(1.0)
	return _estado_camara_dict("recenter", false, {
		"framed": str(target_root.get_path()),
		"projected_occupancy": _medir_ocupacion_proyectada(metric["corners"] as Array[Vector3]),
		"aabb_size": _vec3_json(metric["size"] as Vector3),
	})


func enfocar_ruta_o_sandbox(ruta: String, force_snap: bool = true) -> Dictionary:
	var target_root := _resolver_objetivo_encuadre(ruta)
	if target_root == null:
		_desired_target = Vector3.ZERO
		_desired_distance = DEFAULT_DISTANCE
		_min_orbit_distance = DEFAULT_MIN_ORBIT_DISTANCE
		_max_orbit_distance = DEFAULT_MAX_ORBIT_DISTANCE
		if force_snap:
			_actualizar_transform_camara(1.0)
		return _estado_camara_dict("focus", false, { "framed": "origin" })

	var ws := _encontrar_world_streaming(target_root)
	if ws != null and (ruta == "" or target_root.name == "VertilSandbox"):
		_aplicar_panorama_world_streaming(ws, force_snap)
		return _estado_camara_dict("focus", false, {
			"framed": str(target_root.get_path()),
			"world_streaming_panorama": true,
		})

	var metric := _calcular_encuadre_nodo(target_root)
	_desired_target = metric["center"] as Vector3
	_desired_distance = float(metric["fit_distance"])
	_min_orbit_distance = float(metric["min_distance"])
	_max_orbit_distance = float(metric["max_distance"])

	if force_snap:
		_actualizar_transform_camara(1.0)
	return _estado_camara_dict("focus", false, {
		"framed": str(target_root.get_path()),
		"projected_occupancy": _medir_ocupacion_proyectada(metric["corners"] as Array[Vector3]),
		"aabb_min": _vec3_json(metric["min"] as Vector3),
		"aabb_max": _vec3_json(metric["max"] as Vector3),
		"aabb_size": _vec3_json(metric["size"] as Vector3),
	})


func _calcular_encuadre_nodo(target_root: Node) -> Dictionary:
	var visual_pts: Array[Vector3] = []
	var fallback_pts: Array[Vector3] = []
	_recolectar_posiciones_3d(target_root, visual_pts, fallback_pts)
	var pts := visual_pts if not visual_pts.is_empty() else fallback_pts

	if pts.is_empty():
		var origin := (target_root as Node3D).global_position if target_root is Node3D else Vector3.ZERO
		var half := Vector3(0.5, 0.5, 0.5)
		var fallback_corners := _aabb_corners(origin - half, origin + half)
		return {
			"center": origin,
			"min": origin - half,
			"max": origin + half,
			"size": Vector3.ONE,
			"corners": fallback_corners,
			"fit_distance": DEFAULT_DISTANCE,
			"min_distance": DEFAULT_MIN_ORBIT_DISTANCE,
			"max_distance": DEFAULT_MAX_ORBIT_DISTANCE,
		}

	var min_v := pts[0]
	var max_v := pts[0]
	for p in pts:
		min_v = Vector3(minf(min_v.x, p.x), minf(min_v.y, p.y), minf(min_v.z, p.z))
		max_v = Vector3(maxf(max_v.x, p.x), maxf(max_v.y, p.y), maxf(max_v.z, p.z))

	var center := (min_v + max_v) * 0.5
	var size := max_v - min_v
	var corners := _aabb_corners(min_v, max_v)
	var bounding_radius := maxf(size.length() * 0.5, 0.015)

	var cam_basis := _calcular_base_orbita(_desired_yaw, _desired_pitch)
	var half_w := 0.0
	var half_h := 0.0
	var half_z := 0.0
	for c in corners:
		var rel := c - center
		half_w = maxf(half_w, absf(rel.dot(cam_basis.x)))
		half_h = maxf(half_h, absf(rel.dot(cam_basis.y)))
		half_z = maxf(half_z, absf(rel.dot(cam_basis.z)))

	var aspect := _obtener_aspecto_viewport()
	var fov_deg := _studio_cam.fov if _studio_cam != null else 52.0
	var tan_v := tan(deg_to_rad(fov_deg * 0.5))
	var tan_h := maxf(tan_v * aspect, 0.001)

	var d := maxf(half_h / (TARGET_VIEWPORT_FILL * tan_v), half_w / (TARGET_VIEWPORT_FILL * tan_h)) + half_z * 0.55
	d = maxf(d, half_z * 1.28 + 0.02)

	# Refinamiento iterativo usando proyección perspectiva real para garantizar 55%–75% del viewport útil
	for _iter in range(3):
		var occ := _proyectar_ocupacion_con_pose(corners, center, cam_basis, d, tan_h, tan_v)
		if occ > 0.001:
			var next_d := d * (occ / TARGET_VIEWPORT_FILL)
			d = maxf(next_d, half_z * 1.25 + 0.015)

	d = clampf(d, 0.05, 16000.0)
	var min_safe := maxf(half_z * 1.12, bounding_radius * 0.52)
	var min_dist := clampf(min_safe, 0.02, minf(d * 0.72, 500.0))
	var max_dist := clampf(maxf(bounding_radius * 26.0, d * 6.0), 2.5, 32000.0)

	return {
		"center": center,
		"min": min_v,
		"max": max_v,
		"size": size,
		"corners": corners,
		"fit_distance": d,
		"min_distance": min_dist,
		"max_distance": max_dist,
	}


func _obtener_aspecto_viewport() -> float:
	var vp_size := Vector2(1152.0, 648.0)
	if get_viewport() != null:
		var rect_size := get_viewport().get_visible_rect().size
		if rect_size.x > 1.0 and rect_size.y > 1.0:
			vp_size = rect_size
	return vp_size.x / maxf(vp_size.y, 1.0)


func _proyectar_ocupacion_con_pose(
	corners: Array[Vector3],
	center: Vector3,
	cam_basis: Basis,
	dist: float,
	tan_h: float,
	tan_v: float,
) -> float:
	var min_x := 1e9
	var max_x := -1e9
	var min_y := 1e9
	var max_y := -1e9
	var cam_pos := center + cam_basis.z * dist
	for c in corners:
		var to_pt := c - cam_pos
		var depth := maxf(to_pt.dot(-cam_basis.z), 0.001)
		var ndc_x := to_pt.dot(cam_basis.x) / (depth * tan_h)
		var ndc_y := to_pt.dot(cam_basis.y) / (depth * tan_v)
		min_x = minf(min_x, ndc_x)
		max_x = maxf(max_x, ndc_x)
		min_y = minf(min_y, ndc_y)
		max_y = maxf(max_y, ndc_y)
	var span_x := clampf((max_x - min_x) * 0.5, 0.0, 2.0)
	var span_y := clampf((max_y - min_y) * 0.5, 0.0, 2.0)
	return maxf(span_x, span_y)


func _medir_ocupacion_proyectada(corners: Array[Vector3]) -> float:
	if corners.is_empty():
		return 0.0
	var cam_basis := _calcular_base_orbita(_desired_yaw, _desired_pitch)
	var fov_deg := _studio_cam.fov if _studio_cam != null else 52.0
	var tan_v := tan(deg_to_rad(fov_deg * 0.5))
	var tan_h := maxf(tan_v * _obtener_aspecto_viewport(), 0.001)
	return _proyectar_ocupacion_con_pose(corners, _desired_target, cam_basis, _desired_distance, tan_h, tan_v)


func _aabb_corners(p: Vector3, e: Vector3) -> Array[Vector3]:
	return [
		Vector3(p.x, p.y, p.z),
		Vector3(e.x, p.y, p.z),
		Vector3(p.x, e.y, p.z),
		Vector3(e.x, e.y, p.z),
		Vector3(p.x, p.y, e.z),
		Vector3(e.x, p.y, e.z),
		Vector3(p.x, e.y, e.z),
		Vector3(e.x, e.y, e.z),
	]


func _vec3_json(v: Vector3) -> Dictionary:
	return { "$type": "Vector3", "x": v.x, "y": v.y, "z": v.z }


func _recolectar_posiciones_3d(nodo: Node, visual_out: Array[Vector3], fallback_out: Array[Vector3]) -> void:
	if nodo is VisualInstance3D and nodo != _studio_grid:
		var vi := nodo as VisualInstance3D
		var aabb := vi.get_aabb()
		if aabb.size == Vector3.ZERO:
			aabb = _fallback_aabb_para_nodo(vi)
		var xf := vi.global_transform
		if aabb.size == Vector3.ZERO:
			visual_out.append(xf.origin)
		else:
			var p := aabb.position
			var e := aabb.position + aabb.size
			for c in _aabb_corners(p, e):
				visual_out.append(xf * c)
	elif nodo is Node3D and not (nodo is Light3D) and not (nodo is Camera3D) and nodo.get_child_count() == 0:
		fallback_out.append((nodo as Node3D).global_position)
	for c in nodo.get_children():
		_recolectar_posiciones_3d(c, visual_out, fallback_out)


func _fallback_aabb_para_nodo(vi: VisualInstance3D) -> AABB:
	if vi is MeshInstance3D and (vi as MeshInstance3D).mesh != null:
		return (vi as MeshInstance3D).mesh.get_aabb()
	if vi is CSGBox3D:
		var s := (vi as CSGBox3D).size
		return AABB(-s * 0.5, s)
	if vi is CSGSphere3D:
		var r := (vi as CSGSphere3D).radius
		return AABB(Vector3(-r, -r, -r), Vector3(r * 2.0, r * 2.0, r * 2.0))
	if vi is CSGCylinder3D:
		var cyl := vi as CSGCylinder3D
		var r := cyl.radius
		var h := cyl.height
		return AABB(Vector3(-r, -h * 0.5, -r), Vector3(r * 2.0, h, r * 2.0))
	return AABB()
