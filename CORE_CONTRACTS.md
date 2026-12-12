# CORE_CONTRACTS.md — Contratos de los 6 Servicios Base (Capa 1 del Núcleo)

Versión: 1.0 (2026-12-11). Referencia: `plan.md` v0.3.2 §7, `PUENTE.md` v1.3.

## Principios de diseño e invariantes globales

1. **Cero supuestos de género:** Ninguno de los 6 servicios menciona ni asume salud, enemigos, disparos, niveles, rondas, inventario, gravedad, turnos ni cuadrículas.
2. **Sin dependencias hacia módulos opcionales:** Los 6 servicios viven en `res://addons/unbound/core/` y NO pueden cargar ni depender de bloques Opt-In (`res://addons/unbound/modules/`). Cada juego funciona solo con los servicios base + escenas/scripts Godot nativos.
3. **Independientes y componibles:** Cada servicio puede instanciarse de forma aislada en pruebas headless o usarse como singleton/nodo hijo bajo un contenedor raíz.
4. **Cero red ni APIs prohibidas:** Ningún servicio usa `OS.execute`, red, hilos manuales sin control ni acceso a disco fuera de `user://` / `res://`.

---

## 1. `GameFlow` (`res://addons/unbound/core/game_flow.gd`)

**Responsabilidad:** Máquina de estados y transiciones definida por cada juego. **NO impone una secuencia rígida** (ni arranque→menú→nivel obligatorio); un puzle puede arrancar directo en el tablero, un juego narrativo en una escena única, o un título complejo en múltiples sub-estados.

### Contrato público
- **Señales:**
  - `state_changed(previous_state: String, new_state: String, context: Dictionary)`
  - `transition_rejected(from_state: String, to_state: String, reason: String)`
  - `scene_loaded(state_id: String, scene_path: String)`
- **Métodos:**
  - `register_state(state_id: String, config: Dictionary = {}) -> Dictionary`
    - `config` opcional: `{"scene_path": String, "pauses_tree": bool, "data": Dictionary}`.
    - Retorna `{"ok": bool, "error": Variant, "state_id": String}`.
  - `register_transition(from_state: String, to_state: String, trigger: String = "") -> Dictionary`
    - Si `from_state == "*"`, permite transición desde cualquier estado registrado.
    - Si un juego NO registra transiciones explícitas (`strict_transitions = false` por defecto), cualquier transición hacia un estado registrado es válida (libertad total); si `set_strict_transitions(true)`, solo permite las registradas.
  - `set_strict_transitions(strict: bool) -> void`
  - `go_to(state_id: String, context: Dictionary = {}, instantiate_scene: bool = false) -> Dictionary`
    - Cambia el estado actual, actualiza `get_tree().paused` solo si el estado declara `pauses_tree`, opcionalmente instancia/reemplaza la escena dentro de `scene_host` (nodo configurable) o la raíz configurada, y emite `state_changed`.
  - `trigger(trigger_name: String, context: Dictionary = {}, instantiate_scene: bool = false) -> Dictionary`
    - Resuelve y ejecuta la transición asociada a `(current_state, trigger_name)` o `("*", trigger_name)`.
  - `get_current_state() -> String`
  - `get_history() -> Array`
  - `get_registered_states() -> Array`
  - `reset() -> void`

---

## 2. `SaveService` (`res://addons/unbound/core/save_service.gd`)

**Responsabilidad:** Persistencia segura por slots de **cualquier estructura JSON serializable (`Dictionary`)**. No conoce el formato interno del juego (tablero de ajedrez, mazo de cartas, récord, estado 3D o progreso de puzle).

### Contrato público
- **Señales:**
  - `slot_saved(slot_id: String, metadata: Dictionary)`
  - `slot_loaded(slot_id: String, metadata: Dictionary)`
  - `slot_deleted(slot_id: String)`
- **Seguridad de rutas:**
  - Los slots se almacenan exclusivamente bajo `base_dir` (por defecto `user://unbound_saves/`), sanitizando `slot_id` (solo `[a-zA-Z0-9_-]`) para impedir path traversal.
- **Métodos:**
  - `configure(config: Dictionary) -> Dictionary`
    - Permite ajustar `base_dir` (siempre dentro de `user://`), `schema_version: int`, `max_slots: int`.
  - `save_slot(slot_id: String, payload: Dictionary, metadata: Dictionary = {}) -> Dictionary`
    - Escribe `{ "schema_version": ..., "saved_at_unix": ..., "slot_id": ..., "metadata": ..., "payload": payload }`.
    - Verifica re-leyendo y parseando el JSON guardado antes de retornar `{"ok": true, ...}`.
  - `load_slot(slot_id: String) -> Dictionary`
    - Retorna `{"ok": bool, "error": Variant, "payload": Dictionary, "metadata": Dictionary, "schema_version": int}`.
  - `has_slot(slot_id: String) -> bool`
  - `list_slots() -> Array` (devuelve metadatos sin cargar payloads completos si no hace falta).
  - `delete_slot(slot_id: String) -> Dictionary`
  - `clear_all_in_dir() -> int` (útil en tests y reinicio limpio).

---

## 3. `EventBus` (`res://addons/unbound/core/event_bus.gd`)

**Responsabilidad:** Bus de mensajería desacoplado por nombre de evento y ámbito (`scope`). Permite que nodos, scripts generados por el agente, UI y servicios se comuniquen sin referencias rígidas entre sí.

### Contrato público
- **Señales:**
  - `event_dispatched(event_name: String, payload: Dictionary, scope: String)`
- **Métodos:**
  - `subscribe(event_name: String, callback: Callable, scope: String = "global") -> Dictionary`
    - Registra un `Callable` válido; evita duplicados exactos `(event_name, callback, scope)`.
  - `unsubscribe(event_name: String, callback: Callable, scope: String = "global") -> bool`
  - `unsubscribe_scope(scope: String) -> int`
    - Limpia en bloque todos los listeners de una escena/nivel/módulo al descargarse (evita fugas y callbacks muertos).
  - `emit_event(event_name: String, payload: Dictionary = {}, scope: String = "global") -> Dictionary`
    - Limpia callables inválidos automáticamente, invoca los suscriptores activos en orden de registro y emite `event_dispatched`.
    - Retorna `{"ok": true, "delivered": int, "event": event_name, "scope": scope}`.
  - `get_subscriber_count(event_name: String = "", scope: String = "") -> int`
  - `get_recent_events(limit: int = 20) -> Array` (ring buffer para depuración/verificación en tests).
  - `clear() -> void`

---

## 4. `InputRouter` (`res://addons/unbound/core/input_router.gd`)

**Responsabilidad:** Registro dinámico de acciones abstractas en `InputMap` (teclado, ratón, táctil/acciones virtuales y gamepad) más emisión de acciones virtuales desde cualquier UI o módulo táctil opcional.

### Contrato público
- **Señales:**
  - `action_triggered(action_name: String, strength: float, pressed: bool)`
  - `action_registered(action_name: String, bindings_count: int)`
  - `sensitivity_changed(sensitivity: float, invert_y: bool)`
- **Métodos:**
  - `register_action(action_name: String, bindings: Array = [], deadzone: float = 0.2) -> Dictionary`
    - Acepta bindings declarativos:
      - `{"type": "key", "keycode": "W" | int}`
      - `{"type": "mouse_button", "button": 1..5}`
      - `{"type": "joy_button", "button": int}`
      - `{"type": "joy_axis", "axis": int, "value": float}`
    - Registra en `InputMap` real de Godot y guarda la definición del perfil.
  - `unregister_action(action_name: String) -> bool`
  - `trigger_virtual(action_name: String, pressed: bool = true, strength: float = 1.0) -> Dictionary`
    - Inyecta `InputEventAction` real en `Input.parse_input_event()` para que `Input.is_action_pressed` / `is_action_just_pressed` funcionen idéntico con controles táctiles o teclado, y emite `action_triggered`.
  - `set_sensitivity(sensitivity: float, invert_y: bool = false) -> void`
  - `get_sensitivity() -> float`
  - `is_y_inverted() -> bool`
  - `has_action(action_name: String) -> bool`
  - `list_actions() -> Array`
  - `reset_registered_actions() -> void`

---

## 5. `AudioService` (`res://addons/unbound/core/audio_service.gd`)

**Responsabilidad:** Gestión agnóstica de buses de audio (`Master`, `Music`, `SFX`, `UI`), volúmenes, silencio (mute) y reproducción segura con pool de nodos (`AudioStreamPlayer` / `2D` / `3D`) sin crashear en headless o sin stream.

### Contrato público
- **Señales:**
  - `bus_volume_changed(bus_name: String, linear_volume: float, muted: bool)`
  - `sound_played(channel: String, stream_path: String)`
- **Métodos:**
  - `ensure_default_buses() -> Array`
    - Garantiza la existencia de los buses `"Master"`, `"Music"`, `"SFX"`, `"UI"` en `AudioServer` si no existen aún.
  - `set_bus_volume(bus_name: String, linear_volume: float) -> Dictionary` (`0.0..1.0`, clamp seguro + conversión a dB en `AudioServer`).
  - `get_bus_volume(bus_name: String) -> float`
  - `set_bus_muted(bus_name: String, muted: bool) -> Dictionary`
  - `is_bus_muted(bus_name: String) -> bool`
  - `play_ui_or_music(stream: AudioStream, bus_name: String = "SFX", volume_db: float = 0.0) -> Dictionary`
  - `play_from_path(stream_path: String, bus_name: String = "SFX", volume_db: float = 0.0) -> Dictionary`
    - Valida existencia antes de cargar; si el recurso no existe o es inválido devuelve `{"ok": false, "error": ...}` sin romper la escena.
  - `stop_channel(bus_name: String = "") -> int`
  - `get_state() -> Dictionary`

---

## 6. `QualityService` (`res://addons/unbound/core/quality_service.gd`)

**Responsabilidad:** Gestión de perfiles gráficos (`low`, `medium`, `high`), resolución adaptativa, sombras/distancia y monitorización de FPS para mantener la meta de 30 FPS estables en gama baja (4 GB RAM) sin atar al juego a un renderizador ni género concreto.

### Contrato público
- **Señales:**
  - `profile_changed(profile_id: String, settings: Dictionary)`
  - `quality_adapted(reason: String, new_profile: String, measured_fps: float)`
- **Perfiles base (`low`, `medium`, `high`):**
  - `render_scale` (`0.75`, `0.9`, `1.0`), `msaa_3d` (`0`, `0`, `1`), `shadow_quality` (`0`, `1`, `2`), `target_fps` (`30`, `30`, `60`), `texture_max_size` (`1024`, `1024`, `2048`).
- **Métodos:**
  - `apply_profile(profile_id: String, custom_overrides: Dictionary = {}) -> Dictionary`
    - Aplica ajustes reales sobre `Viewport` (cuando exista) / `RenderingServer` / `Engine.max_fps` y devuelve la configuración efectiva.
  - `set_adaptive_enabled(enabled: bool, target_fps: float = 30.0) -> void`
  - `record_fps_sample(fps: float) -> Dictionary`
    - Permite alimentar muestras reales de rendimiento (tanto desde `_process` como desde tests deterministas sin esperar segundos reales); si el promedio móvil cae por debajo de `target_fps - 4.0` tras N muestras consecutivas, degrada automáticamente (`high -> medium -> low`) y emite `quality_adapted`.
  - `get_current_profile() -> String`
  - `get_effective_settings() -> Dictionary`
  - `is_adaptive_enabled() -> bool`
