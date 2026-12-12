# INSTALAR.md — Probar la Fase 0 en tu teléfono

Este documento explica cómo instalar el APK debug de la Fase 0 y qué esperar
al abrirlo. APK **r2** (versionCode 2, `0.3.1-fase0.1`), compilado el 11-dic-2026
con el flujo completo validado (editor Godot 4.8 → AAR → Gradle; ver `ESTADO.md`,
secciones "Compilación local" y "Primera prueba en teléfono").

> **r2 corrige el timeout del puente** visto en la primera prueba (la emisión
> `tool_request` se perdía en silencio porque disparaba antes del arranque del
> motor). Ahora el ping automático espera al motor y hay handshake explícito.

## Requisitos

- Teléfono Android **7.0 o superior** (API 24) con CPU **arm64-v8a** (todos los
  teléfonos modernos: Pixel, Samsung, Xiaomi, Motorola desde ~2016, etc.).
- ~300 MB de espacio libre (el APK pesa ~74 MB; el motor ocupa más al instalarse).
- Ningún permiso especial: la app no pide internet ni almacenamiento (§1 del plan).

## Instalación

1. **Desinstala primero la app anterior** ("Unbound Studio") si la tenías: el
   rebuild r2 está firmado con otro certificado debug y Android no permite
   actualizar sobre una firma distinta.
2. Copia `unbound-studio-v0.3.1-fase0-debug.apk` al teléfono (cable USB, Drive,
   WhatsApp a ti mismo, etc.).
3. Ábrelo desde el explorador de archivos. Android avisará que la app no es de
   una tienda: elige **"Instalar de todas formas" / "Permitir de esta fuente"**.
   (Es normal: APK firmado con certificado *debug*, sin Play Protect.)
4. Instala y abre **"Unbound Studio"**.

Si Play Protect muestra un aviso al abrir: "Enviar / No enviar" — elige no enviar
y continúa; es el aviso estándar para APKs fuera de Play Store.

## Qué vas a ver

- El **motor Godot 4.8 vivo** renderizando detrás (fondo negro con la escena main
  del runtime).
- Un **panel oscuro abajo** titulado *"Spike del puente — Fase 0 (punto 4)"* con
  6 botones sobre el motor:

| Botón | Qué hace |
|---|---|
| **Ping** | round-trip Kotlin → JNI → `GodotBridge.ping()` → Kotlin; muestra latencia en ms |
| **Latencia x10** | 10 pings seguidos y estadística (media/mín/máx) |
| **list_allowed_apis** | la lista blanca de APIs de la Capa 0 + lista negra |
| **classdb_list** | clases de Godot cuyo nombre contenga "CharacterBody" |
| **node_create** | crea un Label en `/root` y lo borra (manipulación real del árbol) |
| **game_errors** | contador de errores del motor capturados por el puente |

Al abrir la app, el panel muestra **"Arrancando el motor…"** mientras Godot
termina de subir (unos segundos). Cuando el puente está listo se dispara el
ping automático y verás `ping ok — X.XX ms · 4.8.stable · puente 1.0.1`.
La etiqueta superior del motor dice *"puente conectado al plugin Kotlin"* solo
cuando la conexión GDScript → Kotlin se confirmó de verdad (handshake).

## Qué medir (checklist de la Fase 0)

1. **Latencia del puente**: botón *Latencia x10* — apunta media y máx.
2. **Rotación**: gira el teléfono 90° y vuelve a pulsar *Ping*. El panel debe
   seguir funcionando SIN reiniciar el motor (el manifest declara
   `configChanges`; el GodotFragment sobrevive).
3. **FPS/memoria**: Activar opciones de desarrollador → *Perfil de inicio de GPU*
   o `adb shell dumpsys gfxinfo com.unboundstudio.app`.
4. **Estabilidad**: deja la app 2-3 minutos abierta y pulsa *game_errors*.

## Si algo falla

- **"App no instalada"**: verifica que el archivo sea el `.apk` completo (74 MB);
  si la transferencia lo truncó, reenvíalo. Si ya tenías la app vieja instalada,
  **desinstálala antes** (firma distinta entre builds).
- **Pantalla negra sin panel**: el motor crasheó al arrancar — avísanos con el
  modelo del teléfono; puede faltar soporte GLES3 (poco probable en arm64 moderno).
- **El ping da `timeout de 20000 ms`**: el motor arrancó pero la herramienta no
  respondió; pulsa *Ping* otra vez. Si el error dice *"puente no listo"* con
  *"handshake ausente"*, el autoload del PCK no conectó — reinicia la app y si
  persiste, avísanos con el modelo del teléfono.

## Desinstalar

Desinstalación normal desde ajustes. Los datos del motor viven en el almacenamiento
privado de la app y se borran con ella.
