# PUENTE.md — Mapa del puente del agente (GodotBridge)

Versión: 1.3 (2026-12-11). Referencia: `plan.md` v0.3.2 §7–§8 y `CORE_CONTRACTS.md`.
Capa 0 (24 herramientas + ping) validada en hardware Android y headless. Capa 1 reorganizada bajo arquitectura en 3 capas (servicios universales + bloques opt-in), sin supuestos de género.

## 0. Contrato de respuesta estándar

Toda herramienta del puente responde con la misma estructura. Sin excepciones.

```json
{
  "ok": true,
  "error": null,
  "evidencia": "lo que el motor devolvió: valor leído, ruta del nodo, líneas de log",
  "hash_estado": "resumen del estado del proyecto tras la acción (opcional)"
}
```

Reglas:

1. `verify` es parte de la herramienta, no un paso aparte: cada llamada confirma su
   efecto leyendo el estado real del motor antes de responder.
2. Si `ok` es false, `error` contiene el error REAL del motor (línea y carácter en
   scripts; nodo y propiedad en escenas). El agente corrige con ese texto, nunca con
   suposiciones.
3. `hash_estado` cambia si y solo si la acción modificó el proyecto. Sirve para
   detectar acciones que dicen hacer pero no hacen.

## 0bis. Transporte y convenciones (v1.2 — implementado y validado en Fase 0)

**Transporte Kotlin ↔ GDScript** (mismo proceso, decisión v0.3.1 §4): el plugin
Android `UnboundBridge` (Kotlin, `GodotPlugin`) emite la señal
`tool_request(id, herramienta, args_json)`; el autoload GDScript `GodotBridge`
la ejecuta contra el motor real y responde llamando a `UnboundBridge.toolResponse(id, respuesta_json)`
(`@UsedByGodot`). El lado Kotlin espera con un `CompletableFuture` + timeout.
Es el camino JNI oficialmente documentado de Godot 4.8 (verificado contra el AAR
de Maven Central). En headless (CI/sandbox) las llamadas entran por
`GodotBridge.dispatch_json()` / `dispatch_json_async()`.

**Arranque y handshake (v1.2 — lección del teléfono 11-dic-2026):** en el AAR
4.8.0.stable, `emitSignal` falla en silencio si la señal aún no se registró con
el nativo (ocurre en `onInitRenderView`, después de `initEngine`), y el autoload
conecta durante `Main::start`. Por eso el transporte tiene dos vallas: (1)
Kotlin no emite hasta `onGodotMainLoopStarted()` del plugin (bucle principal
arriba ⇒ registro nativo hecho y autoload ejecutado); (2) el autoload, tras
conectar `tool_request` con éxito, llama al handshake `puenteListo(version)`
(@UsedByGodot) para confirmar el camino de vuelta; Kotlin da 5 s de gracia y
reporta errores específicos ("motor sin arrancar" / "handshake ausente") en vez
de timeouts ciegos. La conexión GDScript reintenta hasta 300 frames antes de
rendirse y solo marca "conectado" si `connect()` devolvió OK.

**Contrato de marshalling JSON → Variant**: tipos complejos viajan como
`{"$type": "Vector3", "x": .., "y": .., "z": ..}` (también `Vector2`, `Vector2i`,
`Vector3i`, `Rect2`, `Color`, `NodePath`). El resto: números, strings, bools,
arrays y objetos anidados. La vuelta usa la misma convención.

**Síncrono vs asíncrono**: todas las herramientas responden al instante excepto
`game_input` y `run_headless_test`, que esperan frames del motor antes de
verificar (`dispatch_json_async`). El transporte con Kotlin cubre ambas.

**Rutas de escritura**: en CI/escritorio `res://` es escribible. En dispositivo,
`res://` es de solo lectura (APK): el puente redirige las escrituras a un espejo
`user://unbound/...` y la lectura prueba la ruta original y luego el espejo.
La persistencia real de ajustes en dispositivo va por el punto de control (§9.3
de la spec).

**hash_estado**: string derivado de {contador de escrituras, claves de
ProjectSettings cambiadas, número de nodos del árbol}. Cambia si y solo si la
acción modificó el proyecto. Las herramientas de lectura devuelven el mismo hash
en llamadas consecutivas.

**ping** (spike de Fase 0, §19): herramienta extra fuera de las 24 de Capa 0 —
echo de versiones (puente, Capa 0, motor) y frame actual. La latencia real la
mide el cliente Kotlin con nanotime alrededor de la llamada.

## 1. Regla de admisión de herramientas

Una herramienta nueva solo se crea si cumple las tres:

- **R1**: los genéricos de Capa 0 no lo resuelven en ≤2 llamadas.
- **R2**: el agente la necesita en más de un escenario recurrente (no es un caso único).
- **R3**: es agnóstica al género. Si su nombre o parámetros asumen un género
  ("spawn_tiger"), muere: se expresa como datos del documento de diseño (§12).

Cada herramienta documentada aquí necesita: nombre, argumentos, retorno, criterio de
verify y un test headless. Sin test no se implementa.

## 2. Capa 0 — Genéricos de reflexión (24 herramientas, Fase 1)

Tocan cualquier clase del motor porque clase, propiedad y método van como parámetros.
Reutilizan las implementaciones GDScript de Beckett Lite (§8.5 de la spec) sin su
envoltorio MCP.

| # | Herramienta | Argumentos | Verify |
|---|---|---|---|
| 1 | `classdb_list` | `filtro?` | lista devuelta; vacía solo si el filtro no matchea |
| 2 | `classdb_describe` | `clase` | la clase existe en ClassDB; devuelve propiedades, métodos y señales |
| 3 | `scene_tree_walk` | `ruta?` | devuelve el subárbol desde la raíz o la ruta |
| 4 | `node_create` | `padre, clase, nombre` | `get_node` existe y `get_class()` coincide |
| 5 | `node_delete` | `ruta` | `get_node` falla tras el borrado |
| 6 | `node_reparent` | `ruta, nuevo_padre` | el nuevo padre contiene el nodo |
| 7 | `node_set_property` | `ruta, propiedad, valor` | `node_get_property` devuelve el valor puesto |
| 8 | `node_get_property` | `ruta, propiedad` | valor real del motor |
| 9 | `node_call_method` | `ruta, metodo, args, esperado?` | sin error; retorno comparado si se declara `esperado` |
| 10 | `node_connect_signal` | `emisor, señal, receptor, metodo` | la conexión aparece en `get_signal_connection_list` |
| 11 | `script_write` | `ruta, fuente` | análisis estático pasa (lista blanca/negra recursiva, §7.3) y el archivo re-lee idéntico |
| 12 | `script_compile` | `ruta` | compila (`GDScript.reload() == OK`); si falla, error con código de motor y detalle línea/carácter en el log |
| 13 | `script_attach` | `nodo, ruta_script` | `get_script()` devuelve la ruta adjunta |
| 14 | `list_allowed_apis` | — | devuelve la lista negra vigente con su versión |
| 15 | `resource_load` | `ruta, tipo?` | recurso != null y tipo esperado |
| 16 | `resource_save` | `ruta, nodo?` | archivo existe y re-carga sin errores |
| 17 | `project_settings_get` | `clave` | valor real persistido |
| 18 | `project_settings_set` | `clave, valor` | lectura posterior == valor |
| 19 | `game_run` | `escena?, segundos_max?` | proceso arriba; errores capturados se devuelven |
| 20 | `game_stop` | — | proceso detenido y limpio |
| 21 | `game_errors` | `desde?` | responde siempre (aunque sea vacío) |
| 22 | `game_capture` | `ruta?` | imagen no vacía y no negra (heurística de histograma); honesto en headless |
| 23 | `game_input` *(async)* | `accion, params, cambio_esperado?` | sin crash; estado cambia si se declara |
| 24 | `run_headless_test` *(async)* | `escena, segundos, objetivo_fps?` | sin errores; FPS >= objetivo si se mide |

## 2bis. Estado de implementación de la Capa 0 (v1.1, 2026-12-11)

Las 24 herramientas están **implementadas y probadas**: suite headless con 69
pruebas (0 fallos, binario oficial Godot 4.8.stable) en `runtime-godot/tests/`
y workflow `bridge-tests.yml`. El análisis estático de `script_write` aplica la
lista negra de §5 con línea/columna reales y análisis recursivo de
`load()/preload()` (§7.3 de la spec), probado con cargadores buenos y malos.
El caso de validación del endless runner de cubos (§15 de la spec) se construye
íntegramente vía estas 24 herramientas por `tools/builder_endless_runner.gd`
(19 pasos, 0 fallos headless).

## 3. Capa 1 — Compuestos universales y bloques Opt-In (Fase 1, v1.3)

Los compuestos existen para ahorrar llamadas al agente e integrar su propio `verify`, pero **no imponen mecánicas ni género**. Las mecánicas específicas de cada juego se construyen directamente en escenas `.tscn` y scripts `.gd` reales usando Capa 0 (§2).

### 3.1 Compuestos sobre los 6 Servicios Base (universales, cero supuestos de género)

| # | Herramienta | Qué hace | Verify |
|---|---|---|---|
| 25 | `flow_state_register` | registra un estado propio del juego en `GameFlow` (escena opcional, pausa, datos) | estado listado en `GameFlow.get_registered_states()` |
| 26 | `flow_transition_define` | define transición `(desde, hasta, trigger)` en `GameFlow` | transición resuelta al validar flujo |
| 27 | `flow_go` | ejecuta cambio de estado o trigger en `GameFlow` | `get_current_state() == destino` |
| 28 | `save_slot_configure` | configura directorio seguro (`user://`), versión de esquema y cuota en `SaveService` | configuración aplicada y leída |
| 29 | `save_write_read` | guarda o lee un payload JSON arbitrario en un slot de `SaveService` | roundtrip escribir/leer idéntico |
| 30 | `event_bus_emit` | emite o inspecciona eventos desacoplados en `EventBus` | evento en historial reciente y suscriptores notificados |
| 31 | `input_action_bind` | registra acciones abstractas y bindings en `InputRouter` (`InputMap` real) | `InputMap.has_action()` y eventos presentes |
| 32 | `audio_buses_setup` | crea/ajusta buses (`Master`, `Music`, `SFX`, `UI`), volúmenes y mute en `AudioService` | buses presentes en `AudioServer` con volumen leído |
| 33 | `quality_profile_configure` | aplica perfil (`low`/`medium`/`high`) y umbral adaptativo en `QualityService` | ajustes aplicados y perfil confirmado |
| 34 | `project_metadata_set` | nombre, icono, orientación e idiomas en `project.godot` | `ProjectSettings` refleja los valores |
| 35 | `test_run_design_checks` | ejecuta pruebas automáticas (§9.2) sobre cualquier escena/género sin asumir mecánicas | informe con cada prueba: pasada/fallada + evidencia |

### 3.2 Compuestos de Bloques Opt-In (solo si el género los solicita)

Ninguno es obligatorio para arrancar un juego; corresponden a `res://addons/unbound/modules/`.

| # | Herramienta | Qué hace | Verify |
|---|---|---|---|
| 36 | `touch_controls_attach` | adjunta controles táctiles virtuales (joystick/botones/gestos) conectados a `InputRouter` | nodos táctiles presentes y emitiendo al `InputRouter` |
| 37 | `camera_rig_attach` | adjunta cámara opcional (2D, 3D orbital/seguimiento/fija) sobre un objetivo o escena | cámara activa (`current == true`) en el árbol |
| 38 | `stat_bag_attach` | adjunta contenedor genérico de atributos (`Dictionary` reactivo, sin nombres fijos) | lectura/escritura de clave en el nodo confirmada |
| 39 | `ui_template_build` | genera pantallas base opcionales (menú, pausa, opciones, créditos, HUD data-driven) | escena guarda; señales conectadas sin errores |
| 40 | `pointer_selector_attach` | adjunta selector táctil/raycast 2D o 3D para juegos de tablero, cartas, puzle o estrategia | raycast/hit responde ante evento de toque |

**Estado de Fase 1 (§3.1 + §3.2):** las **16 herramientas de Capa 1** (`godot_bridge_capa1.gd` + `godot_bridge_modules.gd`) y las **24 + ping de Capa 0** están implementadas y verificadas en headless (`test_core_services.tscn`: 77/77, `test_optin_modules.tscn`: 20/20, `test_agnostic_genres.tscn`: 15/15).

## 4. Capa 1 — Compuestos especializados de fases siguientes (todos Opt-In)

Permanecen como módulos opcionales activados solo cuando el diseño los pide, cumpliendo R1–R3:

**Fase 2 — presentación y feedback (opt-in — IMPLEMENTADA y verificada, 14 herramientas):**
Implementadas en `godot_bridge_fase2_visual.gd`, `godot_bridge_fase2_media.gd` y los módulos opcionales `visual_fx.gd`, `animation_fx.gd`, `spatial_audio_fx.gd` y `mesh_pipeline_fx.gd`.

| # | Herramienta | Qué hace | Verify |
|---|---|---|---|
| 41 | `shader_create` | crea y valida `Shader` (`.gdshader`) y opcionalmente `ShaderMaterial` (`.tres`) | `shader_type` válido; archivo y `.tres` re-cargan sin error |
| 42 | `shader_set_param` | modifica uniforme en `ShaderMaterial` (por `.tres` o nodo vivo) | lectura de `get_shader_parameter()` coincide |
| 43 | `material_create_pbr` | crea `StandardMaterial3D` PBR (albedo, metallic, roughness, emisión, cull, alpha) | `.tres` guardado re-carga como `StandardMaterial3D` |
| 44 | `material_set_param` | ajusta propiedad de `StandardMaterial3D` y guarda si aplica | lectura posterior `get(propiedad)` coincide |
| 45 | `material_assign_mesh` | asigna material `.tres` o inline PBR a `GeometryInstance3D` / superficie | `material_override` o `surface_override_material` coincide |
| 46 | `environment_setup` | crea/actualiza `WorldEnvironment` (`ProceduralSkyMaterial`/color, fog, glow, tonemap) | nodo activo en el árbol con `Environment` asignado |
| 47 | `light_setup_shadows` | configura `DirectionalLight3D`, `OmniLight3D` o `SpotLight3D` con sombras | luz activa en árbol con energía y `shadow_enabled` confirmados |
| 48 | `animation_add_clip` | crea clip procedural (`AnimationPlayer` + `AnimationLibrary` + tracks/keyframes) | `player.has_animation(clip)` verdadero |
| 49 | `animation_play_control` | controla reproducción (`play`, `pause`, `stop`, `seek`, `speed`) | estado de reproducción, clip y posición devueltos |
| 50 | `particles_emit_setup` | configura emisor `3d_cpu`, `3d_gpu` o `2d_cpu` | nodo de partículas en árbol con `amount` y `emitting` |
| 51 | `audio_play_2d3d` | crea/actualiza `AudioStreamPlayer2D`/`AudioStreamPlayer3D` en bus real | bus existente en `AudioServer` y reproductor en árbol |
| 52 | `audio_attach_sfx` | adjunta reproductor SFX a cualquier señal de nodo (con `unbind` automático) | conexión confirmada en `get_signal_connection_list()` |
| 53 | `mesh_lod_generate` | configura `visibility_range_*`, fade y `lod_bias` en `GeometryInstance3D` | rangos aplicados + estadísticas de malla inspeccionadas |
| 54 | `mesh_import_validate` | valida vértices, triángulos y normales contra presupuesto móvil (sin mutar estado) | conteo <= `budget_triangles` y normales presentes si se exigen |

**Estado de Fase 2 (§4):** las **14 herramientas Opt-In** están implementadas y verificadas en headless (`test_fase2_presentation.tscn`: 28/28, incluyendo escena showcase 3D `res://generado/fase2_showcase.tscn` validada con `test_run_design_checks` y `run_headless_test`).

**Fase 3 — mundos extensos / streaming (opt-in — IMPLEMENTADA y verificada, 8 herramientas):**
Implementadas en `godot_bridge_fase3_world.gd` y los módulos opcionales `world_streaming.gd`, `world_optimization.gd` y `node_pool.gd`.

| # | Herramienta | Qué hace | Verify |
|---|---|---|---|
| 55 | `chunk_stream_configure` | configura streaming de chunks alrededor de un foco (`chunk_size`, `active_radius`, descarga lejana) | `UnboundWorldStreaming` activo en el árbol y chunks cargados |
| 56 | `biome_define` | registra definiciones de biomas por rango de altura y acabado PBR | `total_biomes` actualizado sin supuestos de género |
| 57 | `procedural_seed_set` | fija semilla determinista y parámetros `FastNoiseLite` (`frequency`, `height_amplitude`) | semilla y muestra de altura determinista devueltas |
| 58 | `multimesh_populate` | puebla `MultiMeshInstance3D` con transformaciones y colores opcionales sembrados | `multimesh.instance_count == count` |
| 59 | `occluder_generate` | genera `OccluderInstance3D` (`BoxOccluder3D`, `QuadOccluder3D`, `ArrayOccluder3D` desde malla) | nodo activo con `occluder != null` |
| 60 | `impostor_assign` | asigna rango cercano al detalle y proxy `Billboard` lejano (`QuadMesh` unshaded) | `visibility_range_begin/end` confirmados en detalle y proxy |
| 61 | `pool_configure` | crea y pre-calienta `UnboundNodePool` reutilizable (`prewarm`, `max_capacity`, `scene_path`/`node_class`) | conteo `free_count == prewarm` y reutilización sin basura |
| 62 | `entity_density_define` | registra presupuestos móviles de densidad (`per_chunk_max`, `total_cap`, `min_spacing`, `lod_end`) | regla registrada en `UnboundWorldStreaming` |

**Estado de Fase 3 (§4):** las **8 herramientas Opt-In** están implementadas y verificadas en headless (`test_fase3_world.tscn`: 18/18, incluyendo showcase streaming `res://generado/fase3_world_showcase.tscn` validado con `test_run_design_checks` y `run_headless_test`).

**Fase 5 Bloque B — Tienda CC0 e importación runtime glTF/PBR/HDRI (IMPLEMENTADA, 9 herramientas):**
Las consultas de red (`asset_search`, `asset_info`, `asset_resolve`, `store_cache_list`) se interceptan en Kotlin (`AgentAssetBridgeGateway` + `AssetStoreClient`, fuera del sandbox GDScript §5) contra Poly Haven y ambientCG descargando a `user://unbound/assets/<slug>/`, y las operaciones de motor/importación corren en `godot_bridge_assets.gd` (`GodotBridgeAssets`):

| # | Herramienta | Qué hace | Verify |
|---|---|---|---|
| 63 | `asset_search` | busca assets CC0 en Poly Haven, ambientCG y caché local | lista devuelta con `id`, `license` y estado de caché |
| 64 | `asset_info` | consulta metadatos, licencia CC0/CC-BY y archivos disponibles | metadatos + URLs/archivos compatibles devueltos |
| 65 | `asset_resolve` | descarga, valida política §10.2 (CC0/CC-BY), cachea en `user://unbound/assets/` y registra licencia | archivos en disco + entrada en `licenses.json` |
| 66 | `asset_import_gltf` | importa `.glb`/`.gltf`/`.tscn` en tiempo real validando `budget_triangles` (defecto 25 000) | nodo instanciado en escena con conteo `<= budget` |
| 67 | `asset_apply_pbr_maps` | aplica mapas PBR (`albedo`, `normal`, `roughness`) con redimensionado a `max_texture_size` (`1024`/`2048`) | `StandardMaterial3D` asignado al nodo 3D |
| 68 | `asset_apply_hdri` | configura `WorldEnvironment` + `PanoramaSkyMaterial` + tonemap ACES desde `.hdr`/`.exr`/`.jpg` | `WorldEnvironment` activo con cielo asignado |
| 69 | `asset_validate_budget` | inspecciona triángulos, vértices y materiales contra presupuesto móvil (sin mutar estado) | `hash_estado` idéntico y evaluación de presupuesto |
| 70 | `asset_register_license` | registra atribución CC0/CC-BY en `user://unbound/assets/licenses.json` (rechaza NC/ND) | licencia permitida y persistida en manifiesto JSON |
| 71 | `store_cache_list` | lista assets cacheados localmente y registros de licencia | resumen consistente de caché y manifiesto |

**Fases 5–6 restantes — soporte del agente y de la app:**
`i18n_add_locale`, `i18n_translate_key`,
`accessibility_set`, `options_bind`, `profile_capture`, `export_zip_build`,
`credits_manifest_build`, `dialogue_tree_define`,
`physics_setup_body` (opt-in), `vehicle_setup` (opt-in), `joint_setup` (opt-in),
`navmesh_bake` (opt-in), `ai_behavior_define` (opt-in), `tilemap_paint_rule` (opt-in),
`network_deny_audit`.

**Dominios postergados explícitamente (v1 no los implementa):**
XR (dominio 23) y Networking en tiempo de juego (dominio 14) quedan sin herramientas
en v1; el mapa de cobertura los lista para que no queden huérfanos, pero el costo no
se paga hasta que haya demanda real.

## 5. Lista negra (§8.3 formalizada)

Prohibida para los scripts del juego generado; auditada recursivamente (§7.3):

- Clases/singleton: `OS`, `Expression`, `Marshalls`, `Time` en modo tiempo real del
  sistema (solo uso permitido: delta del motor).
- Archivos: `DirAccess` y `FileAccess` fuera de `res://` del proyecto.
- Procesos e hilos: `OS.execute`, `OS.create_process`, `Thread`, `Mutex`,
  `Semaphore` (el runtime decide el paralelismo).
- Red desde scripts del juego: `HTTPRequest`, `StreamPeerTCP`, `StreamPeerTLS`,
  `PacketPeerUDP`, `WebSocketPeer`, `UDPServer`, `TCPServer`. La red de la app (IA,
  assets) vive en Kotlin, fuera del sandbox de scripts.
- Motor: `Engine.crash` y cualquier API marcada como interna.

Modo técnico (§18.6): el usuario puede ampliar la lista blanca; la lista negra de
procesos y red nunca se amplía por defecto.

## 6. Mapa de implementaciones en cifras

| Concepto | Cifra |
|---|---|
| Capa 0 (genéricos de reflexión) | 24 (+ `ping` y `studio_camera_control`) |
| Capa 1 (compuestos mínimos + Opt-In Fase 1) | 16 |
| Compuestos Fase 2 (presentación y feedback Opt-In) | 14 (implementados) |
| Compuestos Fase 3 (streaming y mundos extensos Opt-In) | 8 (implementados) |
| **Herramientas Fase 5 Bloque B (Tienda CC0 + glTF/PBR/HDRI)** | **9 (implementadas)** |
| **Total implementado actual** | **71 (+ `ping` y `studio_camera_control` = 73)** |
| Compuestos Fase 5–6 restantes | ~10–15 |
| **Total previsto v1** | **~100–130** |
| Dominios de cobertura garantizados | 34 |
| Herramientas por prompt del agente | 15–34 (filtrado por fase) |
