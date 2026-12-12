extends Node
## Runner unificado de los 6 Servicios Base + aislamiento sin módulos Opt-In.
## Cada suite también puede correrse por separado con su .tscn individual.

const SUITES := [
    "res://tests/test_game_flow.gd",
    "res://tests/test_save_service.gd",
    "res://tests/test_event_bus.gd",
    "res://tests/test_input_router.gd",
    "res://tests/test_audio_service.gd",
    "res://tests/test_quality_service.gd",
    "res://tests/test_core_isolation.gd",
]


func _ready() -> void:
    await get_tree().process_frame
    print("== Suite Servicios Base (Capa 1) + Aislamiento ==")
    var total_pruebas := 0
    var total_fallos := 0
    var resultados: Array = []

    for script_path in SUITES:
        var scr := load(script_path) as GDScript
        var runner: Node = scr.new()
        add_child(runner)
        var rep: Dictionary = await runner.run_all(self)
        total_pruebas += int(rep.get("pruebas", 0))
        total_fallos += int(rep.get("fallos", 0))
        resultados.append(rep)
        runner.free()

    var report := {
        "pruebas": total_pruebas,
        "fallos": total_fallos,
        "suites": resultados,
    }
    print("REPORTE_CORE_SERVICES_JSON:" + JSON.stringify(report))
    print("SUITE_CORE_SERVICES: %d pruebas, %d fallos" % [total_pruebas, total_fallos])
    get_tree().quit(1 if total_fallos > 0 else 0)
