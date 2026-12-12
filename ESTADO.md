# ESTADO — Unbound Studio

Última actualización: 2026-12-11
Versión de la especificación: **v0.3.2** (arquitectura de Núcleo Agnóstico Profesional en 3 capas; `PUENTE.md` v1.3; `CORE_CONTRACTS.md` v1.0)
Fase actual: **Fase 0–5 COMPLETADAS (incl. Bloque A y Bloque B — Tienda CC0 e Importación glTF/PBR/HDRI)** (siguiente: **Fase 6 — Exportador ZIP + GitHub Actions**).

## Qué se hizo en Fase 5 — Bloque B (Tienda de Assets CC0 e Importación glTF/PBR/HDRI, 2026-12-11)
- **Puente GDScript de Assets en tiempo real (`runtime-godot/addons/unbound/bridge/godot_bridge_assets.gd`, `godot_bridge_capa1.gd`):**
  - Nuevas herramientas integradas con contrato `{ok, error, evidencia, hash_estado}`: `asset_import_gltf` (`GLTFDocument` + `GLTFState` para `.glb`/`.gltf` y `.tscn` con presupuesto móvil por defecto de `25 000` triángulos), `asset_apply_pbr_maps` (`albedo`, `normal`, `roughness` redimensionados a `max_texture_size` `1024`/`2048`), `asset_apply_hdri` (`PanoramaSkyMaterial` + `WorldEnvironment` ACES), `asset_validate_budget` (sin mutar `hash_estado`), `asset_register_license` (manifiesto `user://unbound/assets/licenses.json` rechazando `CC-BY-NC`/`CC-BY-ND`/propietario) y `store_cache_list`.
  - Nueva suite headless `runtime-godot/tests/test_fase5_assets.tscn` (`test_fase5_assets.gd`) conectada al workflow `.github/workflows/bridge-tests.yml`.
- **Cliente HTTP real CC0, caché local y política de licencias en Kotlin (`app/src/main/java/com/unboundstudio/app/assets/`):**
  - `AssetModels.kt` & `AssetLicensePolicy`: modelos tipados (`AssetSource`, `AssetKind`, `CatalogAsset`, `AssetLicenseRecord`) con bloqueo estricto de licencias no comerciales (`CC-BY-NC`/`CC-BY-ND`/propietario) permitiendo únicamente `CC0` y `CC-BY`.
  - `AssetStoreClient.kt`: consultas reales vía OkHttp a **Poly Haven** (`/assets`, `/files/{slug}` con dependencias `.gltf` `include`, mapas PBR `Diffuse`/`nor_gl`/`Rough` y HDRI) y **ambientCG** (`/api/v2/full_json` con extracción ZIP protegida contra Zip Slip).
  - `AssetCacheStore.kt` (`FileAssetCacheStore`): caché persistente en `filesDir/vertil_assets/catalog_cache.json` y espejo en `filesDir/unbound/assets/<slug>/` + `licenses.json` visible para Godot (`user://unbound/assets/`).
  - `AssetToolInterceptor.kt` (`AgentAssetBridgeGateway`): intercepta en Kotlin las llamadas de red del agente (`asset_search`, `asset_info`, `asset_resolve`, `store_cache_list`, `asset_register_license`) manteniendo la red fuera del sandbox GDScript (§5 de `PUENTE.md`) y delegando al motor las operaciones 3D.
- **Integración con el Director IA y UI Compose (`BridgeToolCatalog`, `AgentOrchestrator`, `AssetStoreTab`, `StudioViewModel`, `VertilRealmsApp`, `HomeTab`):**
  - Catálogo ampliado de 64 a **73 herramientas** (añadidas las 9 de `fase5_assets`) con priorización automática de herramientas de assets cuando el prompt o los assets adjuntos del proyecto lo requieren (`§18.5`).
  - Nueva pestaña **Assets** (`StudioTab.ASSETS` -> `AssetStoreTab.kt`): navegación entre **Poly Haven**, **ambientCG** y **Mi colección**, filtros por tipo y LODs, estados de carga/error con reintento/vacío, favoritos, descarga con barra de caché, vinculación al proyecto activo, importación directa al viewport 3D, modal de detalle con `BackHandler` y tarjeta **Manifiesto de Licencias**.

## Corrección Viewport 3D: Grilla Infinita y Mundos Abiertos (2026-12-11)
- **Diagnóstico verificado en código:** El viewport es **100% nativo de Godot 4.8** (`GodotFragment` en `MainActivity.kt` + `Viewport` raíz de `res://main/main.tscn`, sin `SubViewport`, `ViewportTexture` ni visor paralelo), pero `main.gd` generaba `_studio_grid` como un `ImmediateMesh` cuadrado estático de `±32 m` (`64×64 m`) y restringía la cámara (`far = 600.0`, zoom `1.5..120.0`, auto-focus `5.0..95.0`).
- **Corrección implementada (`runtime-godot/main/main.gd`, `godot_bridge.gd`, `world_streaming.gd`, `camera_rig.gd`, `AgentOrchestrator.kt`):**
  - Reemplazado el `ImmediateMesh` limitado de `±32 m` por una **grilla infinita basada en `ShaderMaterial`** (`PlaneMesh` siguiendo la cámara en XZ con coordenadas de mundo real, subdivisión adaptativa `1m / 10m / 100m` anti-aliased vía `fwidth`, ejes globales X ámbar / Z azul-plata, `depth_draw_never` sin colisión y degradación radial + rasante hacia el horizonte).
  - Eliminados los topes artificiales de cámara: órbita libre `0.5..10000.0 m`, auto-encuadre `2.0..8000.0 m`, clipping dinámico `far` `4000..32000 m` y `near` adaptativo `0.05..2.5 m`, sombras direccionales dinámicas `150..2500 m`, y `UnboundWorldStreaming` ampliado (`active_radius` hasta `10`, `height_amplitude` hasta `512 m`).
  - Nueva suite GDScript `res://tests/test_studio_viewport.tscn` agregada a `.github/workflows/bridge-tests.yml`.

## Qué se hizo en Fase 5 — Bloque A (Proyectos, Ficha Guiada y Flujo Plan-Aprobación, 2026-12-11)
- **Persistencia local de proyectos, checkpoints y diario de sesión (`app/src/main/java/com/unboundstudio/app/projects/`):**
  - `ProjectModels.kt` & `ProjectStore.kt` (`FileProjectStore`): almacenamiento atómico en `filesDir/vertil_projects/projects.json` de `StudioProject`, `GameSheet`, `DesignDocument`, lista de `ProjectCheckpoint` y `ProjectJournal` (`wasInterrupted`, `pendingPrompt`, `currentPhase`).
  - Banner real **"Continuar donde se quedó"** en `WorkspaceTab` cuando una sesión anterior se interrumpió antes de completar.
  - Guardado y restauración real de escenas Godot (`godot_bridge.gd`): `_t_resource_save` asigna recursivamente `owner` para empaquetar nodos dinámicos dentro de `.tscn`, y nuevo comando `sandbox_restore` (`_t_sandbox_restore`) reemplaza `/root/VertilSandbox` con el checkpoint seleccionado y notifica al viewport.
- **Ficha Guiada de Juego sin restricciones de género (`plan.md` §11, `ProjectSheetDialogs.kt`, `HomeTab.kt`):**
  - Creación y edición de ficha (`nombre`, `orientación`, `cámara inicial`, `calidad`, `idiomas`, `país`, prompt inicial opcional) que aplica perfil de calidad y cámara al motor al abrir o crear proyecto.
  - Gestión completa en **Escenas** (`HomeTab`): Crear, Abrir/Estudio, Guardar punto de control, Ver versiones y Restaurar, Editar ficha, Duplicar, Renombrar y Borrar con confirmación.
- **Flujo en 2 pasos del Director IA (`AgentOrchestrator.kt`, `WorkspacePanels.kt`, `SettingsTab.kt`):**
  - `proposeDesignPlan(...)` genera un `DesignDocument` JSON (`vision`, `interaccion_y_controles`, `mecanicas_y_reglas`, `criterios_de_aceptacion`).
  - `PlanApprovalCard` inline en **Prompt** con acciones **Aprobar**, **Ajustar** (con feedback del usuario) y **Descartar**; al completar la construcción se guarda un punto de control automático.
  - Nuevos ajustes en `LlmSettingsStore` / `SettingsTab`: interruptor `"Proponer plan antes de construir"` y selector de **País** (`ES`, `MX`, `AR`, `CO`, `US`, `GB`, `FR`).
- **Verificación Robolectric + Compose (`15/15`):** `StudioWorkspaceUiTest` (6/6), `AgentOrchestratorTest` (4/4) y `Phase5BlockATest` (5/5).

## Qué se hizo en el Rediseño Estudio Autónomo y Viewport 3D (2026-12-11)
- **Viewport 3D real estilo Blender (`runtime-godot/main/main.gd`, `main.tscn`):**
  - Entorno de estudio PBR automático (`WorldEnvironment` con cielo obsidiana-pizarra y tonemap ACES, `DirectionalLight3D` principal con sombras + relleno, grilla espacial procedural con ejes X ámbar / Z azul / Y verde) sin ventana gris vacía ni etiquetas de debug.
  - Cámara orbital interactiva (`StudioOrbitCamera`): órbita con 1 dedo, zoom/paneo con 2 dedos (y ratón/rueda), presets `perspective`/`top`/`front`/`side`, encuadre automático progresivo de `/root/VertilSandbox` cuando el agente muta la escena y cesión automática al proyecto o `game_run` si define su propia cámara, luz o `WorldEnvironment`.
- **Puente y construcción progresiva en tiempo real (`godot_bridge.gd`, `godot_bridge_fase2_visual.gd`, `BridgeToolCatalog.kt`, `AgentOrchestrator.kt`):**
  - Nueva herramienta `studio_camera_control` (`focus`, `orbit`, `zoom`, `pan`, `preset`, `toggle_grid`, `camera_mode`), soporte `$type` en `node_set_property` para `BoxMesh`/`SphereMesh`/`CylinderMesh`/`CapsuleMesh`/`PlaneMesh`, resolución unificada de `material_assign_mesh` y `ruta` completa en `scene_tree_walk` (`_subarbol`).
  - Indicador en vivo por paso y refresco progresivo del árbol de escena mientras el Director IA construye; reconstrucción segura de rutas en `StudioViewModel.aplanarArbol` y claves compuestas en `WorkspaceSceneTreePane` corrigiendo el cierre/crash al abrir la sub-pestaña **Escena**.
- **Estudio compacto y viewport persistente (`VertilRealmsApp`, `WorkspaceTab`, `WorkspacePanels`, `HomeTab`, `SettingsTab`, `ToolsLabTab`, `Theme`):**
  - La app abre directamente en el **Estudio**; `WorkspaceTab` y `GodotFragment` permanecen siempre montados debajo de overlays translúcidos al cambiar entre pestañas (`Estudio`, `Escenas`, `Avanzado`, `IA y Motor`).
  - Proporciones reducidas, paleta obsidiana/ámbar/plata conservada, controles de cámara en barra superior, diagnósticos técnicos plegados por defecto y **10/10 pruebas unitarias/Compose Robolectric** pasando (`StudioWorkspaceUiTest` 6/6 + `AgentOrchestratorTest` 4/4).

## Qué se hizo en Fase 4 — Orquestador Tool-Calling BYOK en Kotlin (2026-12-11)
- **Adaptador agnóstico multi-proveedor (`app/src/main/java/com/unboundstudio/app/agent/`):**
  - `LlmModels.kt` & `LlmProviderAdapter.kt` (OkHttp): soporte nativo de tool-calling para **OpenAI-Compatible** (`/v1/chat/completions`), **Anthropic** (`/v1/messages`) y **Google Gemini** (`:generateContent`), más verificación real de conexión + soporte de `tool_calls` mediante sonda `ping`.
  - `BridgeToolCatalog.kt`: catálogo tipado con esquemas JSON de las **64 herramientas** (`62 + ping + studio_camera_control`) y filtrado inteligente por fase (`Auto ~22–34`, `Capa 0+1`, `Visual FX`, `Mundo 3D`, `Todas`).
  - `AgentOrchestrator.kt`: bucle `inspect -> plan -> act -> verify -> save` contra `BridgeGateway` (`GodotBridgeClient`), recuperación ante errores reales del motor, compactación de historial en sesiones largas y cancelación limpia.
  - `LlmSettingsStore.kt`: persistencia local BYOK con Jetpack DataStore Preferences (`provider`, `apiKey`, `model`, `baseUrl`, `maxSteps` 50..500, `toolScope`).
  - Integración en `StudioViewModel`, `HomeTab`, `WorkspaceTab`, `WorkspacePanels` y `SettingsTab`.
  - Permiso `INTERNET` añadido en `AndroidManifest.xml`.

## Qué se hizo en Fase 3 y Diseño VertilRealms (2026-12-11)
- **Identidad y diseño VertilRealms en Android (`app/src/main/`):**
  - Marca oficial **VertilRealms** (*«Crea. Desarrolla. Juega.»*) sincronizada en `strings.xml`, `metadata.json`, `settings.gradle.kts` y `project.godot`.
  - Ícono adaptativo vectorial propio (V bimetálica plata/ámbar + arco orbital sobre obsidiana `#0B0E14`) + PNGs en todas las densidades (`mipmap-*`).
  - Tipografías locales instaladas (`Space Grotesk`, `Plus Jakarta Sans`, `JetBrains Mono`) y tema centralizado `VertilRealmsTheme`.
  - **Estudio centrado en el viewport real de Godot (`StudioModels`, `StudioViewModel`, `VertilRealmsApp`, `HomeTab`, `WorkspaceTab`, `WorkspacePanels`, `ToolsLabTab`, `SettingsTab`):**
    - El `GodotFragment` real permanece vivo y centrado; las zonas transparentes fuera del panel no bloquean toques hacia el juego y el estado del motor se preserva al expandir/contraer/ocultar o alternar inmersión.
    - Panel desplegable de **3 estados** (`Oculto`, `Compacto`, `Expandido`) con **gestos de arrastre** (`detectVerticalDragGestures` / `detectHorizontalDragGestures`) y **controles visuales** dedicados, adaptado a teléfonos Android en retrato (sheet inferior) y horizontal (dock lateral en `Expandido`, barra inferior compacta en `Compacto`, `NavigationRail`).
    - En estado `Expandido` expone 4 sub-pestañas conectadas en vivo a `BridgeGateway`/`GodotBridgeClient`: **Prompt**, **Registro** (bitácora de herramientas), **Escena** (`scene_tree_walk`) e **Inspector** (`node_get_property`/`node_set_property`).
    - Botón dedicado de **Modo Inmersivo** (`WindowInsetsControllerCompat` + `BackHandler`) para probar el videojuego sin elementos de edición distractores.
    - Verificado con **5 pruebas UI Compose/Robolectric (`StudioWorkspaceUiTest`: 5/5)** cubriendo los 3 estados vía botones y gestos de arrastre, las 4 sub-pestañas contra el puente, modo inmersivo + botón Atrás y diseño apaisado.
- **3 módulos Opt-In en `runtime-godot/addons/unbound/modules/` + 8 herramientas (`godot_bridge_fase3_world.gd`):**
  - `world_streaming.gd` (`UnboundWorldStreaming`): streaming dinámico de chunks por foco, semilla procedural determinista (`FastNoiseLite`), registro de biomas y presupuestos móviles de densidad (`chunk_stream_configure`, `biome_define`, `procedural_seed_set`, `entity_density_define`).
  - `world_optimization.gd` (`UnboundWorldOptimization`): población determinista de `MultiMeshInstance3D`, generación de `OccluderInstance3D` (`Box`/`Quad`/`ArrayOccluder3D`) e impostores billboard por distancia (`multimesh_populate`, `occluder_generate`, `impostor_assign`).
  - `node_pool.gd` (`UnboundNodePool`): pool reutilizable de nodos con pre-calentamiento (`pool_configure`).
- **Verificación headless en Godot `4.8.stable.official.6b1d9928d`:**
  - `test_fase3_world.tscn`: **18 pruebas, 0 fallos** (cubre las 8 herramientas, rechazos por datos inválidos, showcase streaming `res://generado/fase3_world_showcase.tscn` validado con `test_run_design_checks` y `run_headless_test`).
  - CI actualizada en `.github/workflows/bridge-tests.yml`.

## Qué se hizo en Fase 2 — Presentación y Feedback Opt-In (2026-12-11)
- **4 módulos Opt-In en `runtime-godot/addons/unbound/modules/`** (sin dependencias desde `core/` y libres de APIs prohibidas):
  - `visual_fx.gd` (`UnboundVisualFx`): creación y validación de `.gdshader`, materiales PBR (`StandardMaterial3D`), `WorldEnvironment` (`ProceduralSkyMaterial`/fog/glow/ACES), luces con sombras (`DirectionalLight3D`/`OmniLight3D`/`SpotLight3D`) y emisores de partículas (`CPUParticles3D`/`GPUParticles3D`/`CPUParticles2D`).
  - `animation_fx.gd` (`UnboundAnimationFx`): creación procedural de clips y pistas clave en `AnimationPlayer` + control de reproducción (`play`, `pause`, `stop`, `seek`, `speed`).
  - `spatial_audio_fx.gd` (`UnboundSpatialAudioFx`): audio posicional 2D/3D (`AudioStreamPlayer2D`/`AudioStreamPlayer3D`) con archivo o tono sintético y acople automático de SFX a señales arbitrarias con `Callable.unbind()`.
  - `mesh_pipeline_fx.gd` (`UnboundMeshPipelineFx`): configuración de rangos LOD/visibilidad (`visibility_range_*`, `lod_bias`) e inspección de vértices/triángulos/normales contra presupuesto móvil (`budget_triangles`).
- **14 herramientas del puente con `verify` integrado (`godot_bridge_fase2_visual.gd` + `godot_bridge_fase2_media.gd`):**
  `shader_create`, `shader_set_param`, `material_create_pbr`, `material_set_param`, `material_assign_mesh`, `environment_setup`, `light_setup_shadows`, `animation_add_clip`, `animation_play_control`, `particles_emit_setup`, `audio_play_2d3d`, `audio_attach_sfx`, `mesh_lod_generate`, `mesh_import_validate`.
- **Verificación headless en Godot `4.8.stable.official.6b1d9928d`:**
  - `test_fase2_presentation.tscn`: **28 pruebas, 0 fallos** (cubre las 14 herramientas, rechazos por shader/bus/presupuesto inválido, preservación de `hash_estado` en lectura y showcase 3D completo `res://generado/fase2_showcase.tscn` ejecutado con `test_run_design_checks` + `run_headless_test`).
  - CI actualizada en `.github/workflows/bridge-tests.yml` para correr `test_fase2_presentation.tscn`.

## Qué se hizo en Fase 1 — Núcleo Agnóstico de 3 Capas (2026-12-11)
- **Especificación y contratos (`plan.md` v0.3.2, `PUENTE.md` v1.3, `CORE_CONTRACTS.md` v1.0):**
  - Adoptado el Núcleo Agnóstico Profesional en 3 capas: Capa 1 (6 Servicios Base universales), Capa 2 (Bloques Opt-In independientes) y Capa 3 (libertad directa sobre Godot 4 `.tscn` / `.gd` vía Capa 0 sin DSL intermedio).
  - Corregida §12 de `plan.md` (diseño descriptivo libre sin imponer `entidades`/`salud`/`inventarios`/`spawns`).
  - Reorganizada Capa 1 de `PUENTE.md` en compuestos universales (§3.1) y módulos Opt-In (§3.2).
- **Implementación de los 6 Servicios Base en `runtime-godot/addons/unbound/core/`:**
  - `game_flow.gd` (`UnboundGameFlow`): máquina de estados definida por cada juego sin secuencia fija ni supuestos de género.
  - `save_service.gd` (`UnboundSaveService`): persistencia JSON por slots con sanitización de `slot_id` y confinamiento estricto en `user://`.
  - `event_bus.gd` (`UnboundEventBus`): bus desacoplado por evento y scope con limpieza de ámbitos y poda de callables muertos.
  - `input_router.gd` (`UnboundInputRouter`): registro dinámico en `InputMap` (teclado, ratón, gamepad) e inyección virtual `InputEventAction`.
  - `audio_service.gd` (`UnboundAudioService`): buses `Master`/`Music`/`SFX`/`UI` en `AudioServer` + pool de `AudioStreamPlayer`.
  - `quality_service.gd` (`UnboundQualityService`): perfiles `low`/`medium`/`high` y degradación adaptativa por ventana deslizante de FPS.
  - `unbound_core.gd` (autoload `UnboundCore` en `project.godot`) y `godot_bridge_capa1.gd` (11 compuestos universales §3.1 integrados en `GodotBridge` conservando las 24 herramientas Capa 0 + `ping` y todas las reglas del sandbox).
- **Implementación de los 5 Bloques Opt-In en `runtime-godot/addons/unbound/modules/` + `godot_bridge_modules.gd`:**
  - `touch_controls.gd` (`UnboundTouchControls` / `touch_controls_attach`): joystick y botones táctiles virtuales conectados a `InputRouter`.
  - `camera_rig.gd` (`UnboundCameraRig` / `camera_rig_attach`): cámara 2D/3D (`2d_fixed`, `2d_follow`, `3d_fixed`, `3d_follow`, `3d_orbital`, `3d_top_down`).
  - `stat_bag.gd` (`UnboundStatBag` / `stat_bag_attach`): contenedor reactivo genérico de atributos clave-valor sin nombres fijos.
  - `ui_templates.gd` (`UnboundUiTemplates` / `ui_template_build`): pantallas opcionales data-driven (`menu`, `pause`, `options`, `credits`, `hud`).
  - `pointer_selector.gd` (`UnboundPointerSelector` / `pointer_selector_attach`): selector táctil en modo `grid`, `2d` o `3d` raycast.
- **Verificación headless con binario oficial Godot `4.8.stable.official.6b1d9928d`:**
  - `test_runner.tscn` (Capa 0): **69 pruebas, 0 fallos**.
  - Suites independientes de los 6 Servicios Base + aislamiento sin módulos Opt-In (`test_core_services.tscn` y `.tscn` individuales): **77 pruebas, 0 fallos** (`GameFlow` 12/12, `SaveService` 12/12, `EventBus` 8/8, `InputRouter` 6/6, `AudioService` 7/7, `QualityService` 7/7, `CoreIsolation+Capa1` 25/25).
  - Suite de Bloques Opt-In (`test_optin_modules.tscn`): **20 pruebas, 0 fallos**.
  - Validación agnóstica multi-género (`test_agnostic_genres.tscn`): **15 pruebas, 0 fallos** construyendo y ejecutando vía puente **Ajedrez 8x8**, **Cartas**, **Rompecabezas 3x3**, **Carreras arcade 3D** y **Acción 3D (`CharacterBody3D`)**.
  - Caso de validación endless runner (`builder_endless_runner.tscn`): **19 pasos, 0 fallos**.
  - CI actualizada en `.github/workflows/bridge-tests.yml` para ejecutar todas las suites anteriores en Ubuntu.

## Qué se hizo en Fase 0 (base previa)
- **Fase 0, punto 1 (minSdk): RESUELTO.** Godot 4.8.0.stable exige **minSdk 24** —
  leído del manifiesto del AAR real descargado de Maven Central, no de documentación
  secundaria. Fijado `minSdk = 24` en `app/build.gradle.kts`.
- **Fase 0, punto 2 (pin de Maven): RESUELTO.** El artefacto
  `org.godotengine:godot:4.8.0.stable` **existe en Maven Central** (publicado
  10-dic-2026; verificado por listado directo de repo1.maven.org y POM del AAR).
  Pin fijado a `4.8.0.stable`. Actualizar Godot sigue siendo decisión manual (§5).
- **Spike del puente implementado (punto 4, versión código):** transporte
  Kotlin → JNI → GDScript vía el API oficial de plugins (`GodotPlugin`,
  `@UsedByGodot`, `SignalInfo`, `emitSignal`), con contrato JSON completo
  {ok, error, evidencia, hash_estado} y cliente tipado `GodotBridgeClient`.
  La medición de latencia real (x10) está en la pantalla Compose del spike, lista
  para correr en el teléfono.
- **App Android esqueleto:** Gradle Kotlin DSL, `MainActivity` como `GodotHost`
  con `GodotFragment` (flujo oficial de embedding), plugin registrado vía
  `getHostPlugins()`, pantalla Compose del spike sobre el motor, sin permisos.
- **Runtime Godot (esqueleto) + Capa 0 del puente completa:** autoload
  `GodotBridge` con las **24 herramientas de PUENTE.md §2** + `ping`, cada una con
  su verify integrado y el contrato estándar. Análisis estático §7.3 con lista
  negra recursiva (load/preload) y línea/columna reales por error.
- **Pruebas automáticas:** suite headless con **69 pruebas, 0 fallos** (ejecutada
  con el binario oficial Godot 4.8.stable), cubriendo contrato, 24 herramientas,
  análisis estático (OS, red, sintaxis, recursivo), recursos, ajustes, partida
  completa (game_run/input/errors/capture/stop) y semántica de hash_estado.
- **Caso de validación Fase 1 (§15) construido por el puente:** endless runner de
  cubos (tres carriles, salto, obstáculos procedurales, cámara tercera persona,
  HUD de distancia) generado **íntegramente con herramientas de Capa 0** por
  `tools/builder_endless_runner.gd` — **19 pasos, 0 fallos** headless, con
  `game_input` y avance de distancia verificados por el motor.
- **Workflows:** `build.yml` real (plantillas de exportación + export AAR oficial
  + Gradle) y nuevo `bridge-tests.yml` (suite + builder en Actions). YAML validado.
- PUENTE.md actualizado a **v1.3** (transporte, convenciones JSON, sync/async,
  espejo user:// y compuestos universales).

## Qué se rompió
- Nada rompiendo: no había código previo. Dos hallazgos de diseño registrados
  (no contradicen la spec, la concretan):
  1. `game_input` y `run_headless_test` son **asíncronas** (esperan frames del
     motor para verificar): el puente expone `dispatch_json_async` para ellas y
     el resto responde síncrono. Documentado en PUENTE.md v1.1+.
  2. En dispositivo `res://` es de solo lectura (APK): el puente redirige las
     escrituras a un espejo `user://unbound/` (PUENTE.md v1.1+) y la persistencia
     real de ajustes va por el punto de control (§9.3).

## Compilación local (11-dic-2026): APK debug producido y verificado

Cadena ejecutada de punta a punta en sandbox Linux (2 núcleos, 3 GB RAM):
editor Godot `4.8.stable.official.6b1d9928d` headless → export AAR
("Android AAR", export_format=2, flujo Gradle con plantilla 4.8: wrapper Gradle
8.14.5 + AGP 8.13.2) → `unbound-runtime.aar` (210 KB, **fused library**) →
Gradle 8.10.2 + AGP 8.7.3 (app) → `app-debug.apk` **74 MB, arm64-v8a, firmado
con certificado debug y verificado con aapt2 + apksigner**.

Hallazgos y correcciones (todos aplicados al repo):
1. **Bug de CI corregido:** las plantillas de Godot se publican como `.tpz`
   (formato ZIP), no `.tgz`. El workflow usaba `tar`; ahora `unzip`.
2. **Estructura de plantillas cambió en 4.8:** ya no existe
   `android/release/release.aar` precompilado; solo `android_source.zip` (208 MB,
   ahora incluye `libs/debug` y `libs/release` con los godot-lib AAR completos).
3. **Plantilla instalada a mano exige marcadores:** `android/.build_version`
   (identificador de versión, validado por `ExportTemplateManager`) y
   `android/build/.gdignore`. Sin ellos el export rechaza `res://android/build`.
   Ambos se crean ahora en el workflow.
4. **El export exige rutas en Editor Settings** (`export/android/java_sdk_path` y
   `android_sdk_path`): NO lee ANDROID_HOME/JAVA_HOME del entorno. Paso nuevo en
   el workflow que escribe `editor_settings-4.tres`.
5. **El AAR exportado en 4.8 es una "fused library":** contiene SOLO los assets
   del proyecto (`project.binary`, `_cl_`, sparsepck, autoloads .gdc) sin motor.
   La app consume el motor de Maven (`org.godotengine:godot:4.8.0.stable`, que es
   byte-a-byte el `godot-lib.template_release.aar` de las plantillas — 101,307,689
   bytes verificados) + el AAR fused. Requiere
   `android.experimental.fusedLibrarySupport=true` en `gradle.properties`.
6. **Rate-limit 429 de Maven Central** (repo.maven.apache.org y repo1) bajo
   ráfagas de Gradle desde redes compartidas: espejos Aliyun/Tencent añadidos en
   `settings.gradle.kts` (oficiales quedan de respaldo).
7. **Código:** `org.json.JSONArray.joinToString` no compila (no es Iterable) →
   helper `unir()` en SpikeScreen; `MainActivity` endurecido (init del plugin con
   fallback `Godot.getInstance(Context)`, `getHostPlugins` sin `!!`);
   `fragment-ktx` alineado a 1.8.6 (versión de la plantilla Godot); `abiFilters`
   arm64-v8a (el APK pasaría de 74 MB a ~250 MB sin él); `buildToolsVersion`
   36.1.0 y `suppressUnsupportedCompileSdk=36` (AGP 8.7.3 aún no declara API 36).
8. **APK verificado:** package `com.unboundstudio.app` v0.3.1-fase0, minSdk 24,
   targetSdk 36, launchable `MainActivity`, assets del proyecto embebidos,
   `libgodot_android.so` arm64 (65 MB), meta-data fusionados correctos
   (`rendering.method=gl_compatibility`, `editor.version=4.8.stable`,
   `library.version=4.8.0.stable`), firma debug OK.
9. **Añadidos:** `.gitignore` (artefactos regenerables fuera del repo) e
   `INSTALAR.md` (guía de instalación en teléfono + checklist de medición).

## Primera prueba en teléfono (11-dic-2026): timeout del puente — causa raíz y arreglo

Síntoma en el dispositivo: el motor arranca y la escena principal muestra
"puente conectado al plugin Kotlin", pero el ping automático del spike termina en
`timeout de 20000 ms esperando al motor para ping`.

**Causa raíz (verificada desensamblando el AAR 4.8.0.stable real, no documentación):**
1. En Godot 4.8, `GodotPlugin.emitSignal(...)` lanza
   `IllegalArgumentException("Signal X is not registered for this plugin")` si la
   señal aún no se registró con el nativo, y el `catch` interno lo **traga con un
   simple `Log.w`** — la emisión se pierde en silencio, sin crash.
2. Las señales se registran (`registeredSignals`) en
   `onRegisterPluginWithGodotNative()`, que `GodotFragment` invoca desde
   `onInitRenderView` — **después** de `initEngine`.
3. El autoload GDScript conecta la señal durante `Main::start` (aún más tarde), y
   el ping automático de la UI (`LaunchedEffect(Unit)`) disparaba en cuanto se
   componía la pantalla — **antes que todo lo anterior**. Tres carreras contra el
   arranque del motor; la UI ganaba siempre y perdía la emisión.

**Arreglo (tres capas defensivas, todas en el repo):**
- **Kotlin `UnboundBridgePlugin`:** espera activa antes de emitir — hasta
  `onGodotMainLoopStarted()` (bucle principal arriba ⇒ plugin registrado y
  autoload ejecutado) y hasta 5 s de gracia por el **handshake** nuevo
  `puenteListo(version)` (@UsedByGodot): el autoload confirma el camino
  GDScript → Kotlin en cuanto conecta. Si algo no llega, el error es específico
  ("motor sin arrancar" vs "handshake ausente") en vez de un timeout ciego.
- **GDScript `godot_bridge.gd` (v1.0.1):** `_conectar_plugin()` reintenta hasta
  300 frames (solo Android), exige `has_signal("tool_request")` y éxito de
  `connect()`, y solo entonces marca `_plugin` (estado honesto para
  `esta_conectado_al_plugin()`) y manda el handshake.
- **UI `SpikeScreen`:** el ping automático espera al arranque mostrando
  "Arrancando el motor…"; `main.gd` también espera la conexión antes de poner la
  etiqueta de estado.

**Rebuild r2 (versionCode 2, `0.3.1-fase0.1`):** export AAR + Gradle reejecutados;
verificado que el `.gdc` del puente dentro del APK final contiene el fix
(bytecode comprimido ZSTD descomprimido y comprobado). Suite 69/69, builder 19/19
y smoke OK tras el cambio. Nota: el certificado debug del rebuild es nuevo (el
keystore de la primera build no persistió) → **desinstalar la app vieja antes de
instalar la r2**.

**Prueba exitosa en teléfono real (11-dic-2026, post-fix `has_java_method`):**
- **Causa del fallo en `r2`:** en Godot 4, `JNISingleton.has_method()` siempre
  devuelve `false` para métodos Java/Kotlin `@UsedByGodot`; el método real de
  inspección en `JNISingleton` es `has_java_method()`.
- **Fix aplicado:** `_plugin_tiene_metodo()` en `godot_bridge.gd` (usa
  `has_java_method()` con fallback a `has_method()`) + `plugin.connect("tool_request", _on_tool_request)` + lookup en `GodotPluginRegistry` en `MainActivity.kt`.
- **Resultados medidos en dispositivo físico:**
  - Estado del motor: `Unbound Studio — motor vivo, puente conectado al plugin Kotlin`
  - Primer ping: `61.74 ms · 4.8.0-stable · puente 1.0.1`
  - **Latencia ping x10:** media **15.76 ms** · mín **9.85 ms** · máx **17.13 ms**
  - `classdb_list(CharacterBody)`: `CharacterBody2D, CharacterBody3D`
  - `node_create + node_delete`: crear `true` (`/root/NodoDelSpike`) · borrar `true`
  - `list_allowed_apis`: lista negra completa devuelta
  - `game_errors`: `total 0`

## Qué sigue (Fase 6 — Exportador ZIP + GitHub Actions e integraciones finales)
1. **Exportador a proyecto Godot / ZIP + GitHub Actions (Fase 6 / §16):** generar paquete `.zip` completo con `project.godot`, escenas `.tscn`, scripts `.gd`, assets cacheados en `assets/`, manifiesto de licencias `licenses.json` y flujo de compilación sin PC.
2. **Validaciones hardware opcionales restantes de Fase 0:** supervivencia a rotación, FPS/RAM base, KTX2 en `GLTFDocument`, Terrain3D/LimboAI/meshoptimizer en CI y ciclo cero-PC con `assets.yml`.

## Decisiones
Decididas (v0.3.1–v0.3.2, 2026-12-11):
- [x] Arquitectura en 3 capas agnóstica al género: 6 Servicios Base universales + bloques Opt-In + construcción libre en Godot 4 (`.tscn`/`.gd` reales, sin DSL intermedio).
- [x] Esquema de capacidades: lista blanca amplia + lista negra explícita y recursiva.
- [x] Meta de rendimiento: 30 FPS estables en 4 GB con Compatibility.
- [x] Alcance del agente en v1: datos + scripts restringidos.
- [x] Conteo del puente: dos capas, ~100–130 herramientas en v1.
- [x] **Pin Maven: `org.godotengine:godot:4.8.0.stable`** (verificado en Maven Central).
- [x] **minSdk = 24** (manifiesto del AAR 4.8.0.stable).
- [x] Transporte del puente: API oficial de plugins Android (`GodotPlugin` + `@UsedByGodot` + `emitSignal`) validado en teléfono físico.

Resueltas / Pendientes de marca:
- [x] Nombre no comercial elegido: **VertilRealms** (resuelve el conflicto previo de marca en Play Store; la dirección visual combina fondo obsidiana `#0B0E14`, acento ámbar `#FF7A00` y el logotipo oficial integrado — ciudadela flotante + V bimetálica + anillo orbital + palabra clave — en íconos adaptativos/legacy `mipmap-*`, `VertilRealmsMark` y `VertilRealmsFullLogo`).
- [ ] Verificar licencia de TRELLIS antes de integrarlo.
- [ ] `applicationId`/paquete actual: `com.unboundstudio.app` (se mantiene estable para compatibilidad de firma y builds; solo se cambiaría si se migra el ID de paquete antes de publicar).

## Estado de fases
- [x] Fase 0 — Validación técnica: puente Kotlin ↔ Godot 4.8 validado en hardware real (`15.76 ms` media) y CI headless verde.
- [x] Fase 1 — Núcleo general + puente mínimo: **COMPLETADA** (Capa 0 24+ping `69/69`, Servicios Base 6/6 + aislamiento `77/77`, Bloques Opt-In 5/5 `20/20`, validación agnóstica 5 géneros `15/15`, endless runner `19/19`).
- [x] Fase 2 — Presentación y feedback Opt-In: **COMPLETADA** (14 herramientas Opt-In: shaders, PBR, WorldEnvironment, luces/sombras, animación, partículas, audio espacial/SFX y mallas/LOD; `test_fase2_presentation.tscn` **28/28** + showcase 3D)
- [x] Fase 3 — Streaming, mundos extensos y diseño VertilRealms: **COMPLETADA** (8 herramientas Opt-In + `test_fase3_world.tscn` **18/18** + UI Jetpack Compose Obsidian-Amber integrada al puente en vivo)
- [x] Fase 4 — Agente Kotlin completo: **COMPLETADA** (Orquestador Tool-Calling BYOK OpenAI/Anthropic/Gemini sobre las 64 herramientas + `AgentOrchestratorTest`)
- [x] Fase 5 — App Compose completa: **COMPLETADA** (**Bloque A**: Proyectos, Checkpoints + `sandbox_restore`, Ficha Guiada sin género, Plan-Aprobación Director IA y banner de reanudación; **Bloque B**: Tienda de assets CC0 Poly Haven / ambientCG, caché `user://unbound/assets/`, política de licencias CC0/CC-BY, importación runtime glTF/PBR/HDRI, 73 herramientas + `Phase5BlockBAssetStoreTest`)
- [ ] Fase 6 — Exportador ZIP + GitHub Actions
- [ ] Fase 7 — Repositorio propio de assets

## Riesgos activos
- Rendimiento en 4 GB: 30 FPS alcanzable, 60 FPS en mundo abierto no.
- ~~Artefacto Maven de Godot 4.8 puede tardar~~ → RESUELTO: 4.8.0.stable ya en
  Maven Central y fijado como pin.
- ~~La primera corrida de `build.yml` es la que revela fricciones~~ → MITIGADO:
  el flujo completo se ejecutó y depuró localmente (11-dic-2026); los bugs
  encontrados están corregidos en el workflow (ver "Compilación local").
- La latencia y supervivencia a rotación del puente solo se miden en hardware:
  el spike Compose está listo para eso.
- KTX2 en runtime sin soporte completo confirmado (godot-proposals #13660). La
  validación en teléfono decide la cadena de fallback.

## Cómo continuar
Leer `AGENTS.md`, `plan.md` (§16 Exportador ZIP), `PUENTE.md` (v1.3) y `ESTADO.md`. Retomar por **Fase 6 — Exportador ZIP + GitHub Actions**.
