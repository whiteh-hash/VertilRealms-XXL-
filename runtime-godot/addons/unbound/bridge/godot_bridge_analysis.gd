class_name GodotBridgeAnalysis
## Análisis estático de scripts generados por el agente (spec v0.3.1 §7.3).
##
## Mitigación, no garantía (así lo dice la spec): rechaza por adelantado los
## scripts que toquen la lista negra de PUENTE.md §5 y aplica la regla
## recursiva — un script generado que hace load()/preload() de otro script del
## proyecto hereda las mismas restricciones.
##
## Reglas (v0.3.1 §21 decisión 1: lista blanca amplia + lista negra explícita):
##   - Todo lo que no está en la lista negra está permitido.
##   - La lista negra es fija para procesos y red; nunca se amplía por defecto.

const VERSION_LISTA_NEGRA := "v0.3.1"

## Clases y singletons prohibidos (PUENTE.md §5).
const LISTA_NEGRA_CLASES := [
        "OS", "Expression", "Marshalls", "Time",
        "Thread", "Mutex", "Semaphore",
        "DirAccess", "FileAccess",
        "HTTPRequest", "StreamPeerTCP", "StreamPeerTLS",
        "PacketPeerUDP", "WebSocketPeer", "UDPServer", "TCPServer",
        "Engine",
]

## Notas por clase, para dar al agente un error explicativo y no un rechazo mudo.
const NOTAS := {
        "OS": "Procesos, rutas del sistema y tiempo real están prohibidos para scripts del juego.",
        "Expression": "Evaluación dinámica de expresiones prohibida (superficie de escape).",
        "Marshalls": "Codificación base64/UTF-8 directa prohibida para scripts del juego.",
        "Time": "Tiempo real del sistema prohibido; usar el delta que entrega el motor.",
        "Thread": "El runtime decide el paralelismo; los scripts del juego no crean hilos.",
        "Mutex": "El runtime decide el paralelismo; los scripts del juego no crean hilos.",
        "Semaphore": "El runtime decide el paralelismo; los scripts del juego no crean hilos.",
        "DirAccess": "Acceso a archivos fuera del proyecto prohibido; usar los módulos y el puente.",
        "FileAccess": "Acceso a archivos fuera del proyecto prohibido; usar los módulos y el puente.",
        "HTTPRequest": "La red vive en Kotlin (app), nunca en los scripts del juego.",
        "StreamPeerTCP": "La red vive en Kotlin (app), nunca en los scripts del juego.",
        "StreamPeerTLS": "La red vive en Kotlin (app), nunca en los scripts del juego.",
        "PacketPeerUDP": "La red vive en Kotlin (app), nunca en los scripts del juego.",
        "WebSocketPeer": "La red vive en Kotlin (app), nunca en los scripts del juego.",
        "UDPServer": "La red vive en Kotlin (app), nunca en los scripts del juego.",
        "TCPServer": "La red vive en Kotlin (app), nunca en los scripts del juego.",
        "Engine": "Control de motor (incluye Engine.crash y APIs internas) reservado al runtime.",
}

const MAX_PROFUNDIDAD := 8


## Analiza `fuente` (el texto del script en `ruta`) y, de forma recursiva, los
## scripts que este cargue vía load()/preload() dentro del proyecto.
##
## `resolver_fuente` es un Callable(ruta: String) -> String que devuelve el
## contenido del script o cadena vacía si no existe (lo provee el puente para
## resolver res:// y el espejo en user://).
##
## Devuelve: { "ok": bool, "errores": [ {"linea", "columna", "texto"} ], "cargados": [rutas] }
static func analizar(ruta: String, fuente: String, resolver_fuente: Callable) -> Dictionary:
        var resultado := { "ok": true, "errores": [], "cargados": [] }
        _analizar_recursivo(ruta, fuente, resolver_fuente, resultado, {}, 0)
        resultado["ok"] = resultado["errores"].is_empty()
        return resultado


static func _analizar_recursivo(ruta: String, fuente: String, resolver_fuente: Callable,
                resultado: Dictionary, visitados: Dictionary, profundidad: int) -> void:
        if profundidad > MAX_PROFUNDIDAD:
                resultado["errores"].append({
                        "linea": 0, "columna": 0,
                        "texto": "Cadena de load()/preload() demasiado profunda (> %d) en %s" % [MAX_PROFUNDIDAD, ruta],
                })
                return
        if visitados.has(ruta):
                return  # Ciclo: ya analizado, no duplicar errores.
        visitados[ruta] = true

        var limpio := _quitar_comentarios_y_strings(fuente)

        # 1) Lista negra de clases/singletons con límites de palabra (case-sensitive).
        var patron_clases := "\\b(" + "|".join(LISTA_NEGRA_CLASES) + ")\\b"
        var regex_clases := RegEx.new()
        regex_clases.compile(patron_clases)
        var matcheo: RegExMatch = regex_clases.search(limpio)
        while matcheo != null:
                var clase := matcheo.get_string(1)
                resultado["errores"].append({
                        "linea": _linea_de(limpio, matcheo.get_start()),
                        "columna": _columna_de(limpio, matcheo.get_start()),
                        "texto": "API prohibida \"%s\" (lista negra %s). %s" % [
                                clase, VERSION_LISTA_NEGRA, NOTAS.get(clase, "")],
                })
                matcheo = regex_clases.search(limpio, matcheo.get_end())

        # 2) Cargas de scripts dentro del proyecto → análisis recursivo (§7.3).
        var regex_cargas := RegEx.new()
        regex_cargas.compile("(?:load|preload)\\s*\\(\\s*[\"']([^\"']+)[\"']")
        var matcheo_carga: RegExMatch = regex_cargas.search(fuente)
        while matcheo_carga != null:
                var destino := matcheo_carga.get_string(1)
                var linea_carga := _linea_de(fuente, matcheo_carga.get_start())
                matcheo_carga = regex_cargas.search(fuente, matcheo_carga.get_end())
                if not destino.get_extension() == "gd":
                        continue
                resultado["cargados"].append(destino)
                if destino.begins_with("res://") or destino.begins_with("user://"):
                        var fuente_hija := String(resolver_fuente.call(destino))
                        if fuente_hija == "":
                                resultado["errores"].append({
                                        "linea": linea_carga,
                                        "columna": 0,
                                        "texto": "load()/preload() hacia un script que no existe o no se puede leer: %s" % destino,
                                })
                                continue
                        _analizar_recursivo(destino, fuente_hija, resolver_fuente, resultado, visitados, profundidad + 1)
                # load() con ruta dinámica (variable) no se puede resolver en estático:
                # documentado como límite de la mitigación (§7.3).


## Quita comentarios (#...) y literales de cadena, conservando saltos de línea
## y posiciones para poder reportar línea/columna reales.
static func _quitar_comentarios_y_strings(fuente: String) -> String:
        var lineas := fuente.split("\n")
        var salida := PackedStringArray()
        for linea in lineas:
                var construida := ""
                var comilla: String = ""
                var i := 0
                while i < linea.length():
                        var c := linea[i]
                        if comilla != "":
                                if c == comilla:
                                        comilla = ""
                                else:
                                        construida += " "
                        elif c == "\"" or c == "'":
                                comilla = c
                                construida += " "
                        elif c == "#":
                                break  # Resto de la línea es comentario.
                        else:
                                construida += c
                        i += 1
                salida.append(construida)
        return "\n".join(salida)


static func _linea_de(texto: String, posicion: int) -> int:
        var linea := 1
        for i in mini(posicion, texto.length()):
                if texto[i] == "\n":
                        linea += 1
        return linea


static func _columna_de(texto: String, posicion: int) -> int:
        var ultima := texto.rfind("\n", maxi(posicion - 1, 0))
        return posicion - ultima
