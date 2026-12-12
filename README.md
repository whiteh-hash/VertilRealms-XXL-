# Unbound Studio

Cualquier persona describe un juego y un agente de IA lo construye — completo y
jugable — sobre el motor Godot 4.8 embebido en una app Android. Sin Termux, sin
editor, sin computadora propia: ni el usuario final ni quien desarrolla este
proyecto necesita un PC.

## Documentos

| Archivo | Qué es |
|---|---|
| [plan.md](plan.md) | Especificación técnica v0.3.1 |
| [ESTADO.md](ESTADO.md) | Estado vivo del proyecto — empezar aquí |
| [PUENTE.md](PUENTE.md) | Mapa del puente: herramientas, esquemas y verify (v1.1) |
| [AGENTS.md](AGENTS.md) | Reglas para asistentes de IA y colaboradores |

## Estado

Fase 0 (Validación técnica) en curso — **código completo y validado headless**:
- minSdk y pin Maven confirmados contra el AAR real (`org.godotengine:godot:4.8.0.stable`, minSdk 24).
- App Android esqueleto con Godot embebido y spike del puente en Compose.
- Capa 0 del puente completa: **24 herramientas + ping, 69 pruebas headless, 0 fallos**.
- Endless runner de cubos construido íntegramente vía Capa 0 (**19 pasos, 0 fallos**).
- Workflows: `build.yml` (APK vía export AAR + Gradle), `bridge-tests.yml` (tests), `assets.yml` (Blender).

Lo que falta de la Fase 0 corre en el teléfono real: latencia y rotación del
puente, FPS/RAM del motor vacío, KTX2. Detalles en `ESTADO.md`.

## Estructura

```
unbound-studio/
├── plan.md                  especificación técnica v0.3.1
├── ESTADO.md                estado vivo: qué se hizo / qué sigue
├── PUENTE.md                mapa del puente en dos capas (v1.1)
├── AGENTS.md                reglas del entorno
├── README.md                este archivo
├── settings.gradle.kts      proyecto Gradle de la app
├── build.gradle.kts         plugins raíz (AGP 8.7.3, Kotlin 2.1.21)
├── app/
│   ├── build.gradle.kts     app Android: org.godotengine:godot:4.8.0.stable, minSdk 24
│   └── src/main/
│       ├── java/com/unboundstudio/app/
│       │   ├── MainActivity.kt         GodotHost + GodotFragment (embedding oficial)
│       │   ├── bridge/
│       │   │   ├── UnboundBridgePlugin.kt  plugin JNI: señal tool_request ↔ toolResponse
│       │   │   └── GodotBridgeClient.kt    cliente tipado del contrato {ok,error,evidencia,hash}
│       │   └── spike/SpikeScreen.kt    pantalla Compose del spike (latencia x10, tools)
│       ├── res/                        tema, layout y icono
│       └── AndroidManifest.xml         sin permisos; configChanges para el spike de rotación
├── runtime-godot/           proyecto Godot del runtime (esqueleto Fase 0)
│   ├── project.godot        Compatibility (GLES3); autoload GodotBridge
│   ├── addons/unbound/bridge/
│   │   ├── godot_bridge.gd          Capa 0 completa: 24 herramientas + ping + verify
│   │   └── godot_bridge_analysis.gd análisis estático §7.3 (lista negra recursiva)
│   ├── main/                escena de arranque del runtime
│   ├── tools/
│   │   └── builder_endless_runner.gd  caso de validación §15 vía Capa 0 (19 pasos)
│   ├── tests/               suite headless: 69 pruebas + datos de análisis estático
│   └── export_presets.cfg   preset "Android AAR" para el flujo de embedding
├── scripts/assets/
│   └── decimate_lods.py     reducción y LODs con Blender headless (CI)
└── .github/workflows/
    ├── build.yml            app APK: export AAR oficial + Gradle (§17.1)
    ├── bridge-tests.yml     suite Capa 0 + builder en Actions
    └── assets.yml           procesa assets con Blender en el runner (Capa 2 §10.3)
```

## Cómo construir desde el teléfono (cero PC)

1. Subir este repo a GitHub (branch `main`).
2. En Actions, correr **Build app** → descargar `app-debug.apk` del artifact.
3. Instalar el APK en el teléfono; el spike del puente mide latencia x10 y
   supervivencia a rotación. Registrar resultados en `ESTADO.md`.

## Próximo paso

Correr `build.yml` en GitHub Actions y el spike del puente en el teléfono real.
Todo el detalle en `ESTADO.md` → "Qué sigue".
