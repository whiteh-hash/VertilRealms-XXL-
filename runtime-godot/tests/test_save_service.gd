extends Node
## Pruebas headless independientes para UnboundSaveService (CORE_CONTRACTS.md §2).

var _checks := 0
var _failures := 0
var _details: Array = []


func _ready() -> void:
    if get_tree().current_scene == self:
        await get_tree().process_frame
        var report := await run_all(self)
        print("REPORTE_SAVE_SERVICE_JSON:" + JSON.stringify(report))
        print("SUITE_SAVE_SERVICE: %d pruebas, %d fallos" % [report["pruebas"], report["fallos"]])
        get_tree().quit(1 if int(report["fallos"]) > 0 else 0)


func _check(name: String, cond: bool, detail: String = "") -> void:
    _checks += 1
    if cond:
        print("  OK  [SaveService] ", name)
    else:
        _failures += 1
        _details.append({ "prueba": name, "detalle": detail })
        printerr("  FALLO  [SaveService] ", name, " — ", detail)


func run_all(host: Node) -> Dictionary:
    _checks = 0
    _failures = 0
    _details.clear()

    var save := UnboundSaveService.new()
    save.name = "IsolatedSaveService"
    host.add_child(save)

    var saved_signals: Array = []
    var loaded_signals: Array = []
    var deleted_signals: Array = []
    save.slot_saved.connect(func(id: String, meta: Dictionary): saved_signals.append(id))
    save.slot_loaded.connect(func(id: String, meta: Dictionary): loaded_signals.append(id))
    save.slot_deleted.connect(func(id: String): deleted_signals.append(id))

    # 1. Validación de seguridad en configure()
    var bad_dir1 := save.configure({ "base_dir": "res://hack" })
    var bad_dir2 := save.configure({ "base_dir": "user://../escape" })
    _check("configure rechaza rutas fuera de user://", bad_dir1.get("ok", true) == false)
    _check("configure rechaza path traversal '..'", bad_dir2.get("ok", true) == false)

    var cfg_ok := save.configure({ "base_dir": "user://unbound_test_saves", "schema_version": 3, "max_slots": 2 })
    _check("configure acepta subdirectorio seguro en user://", cfg_ok.get("ok", false))
    save.clear_all_in_dir()

    # 2. Sanitización de slot_id
    var bad_slot := save.save_slot("../etc/passwd", { "x": 1 })
    _check("save_slot rechaza slot_id con path traversal", bad_slot.get("ok", true) == false)

    # 3. Roundtrip con payload agnóstico arbitrario (ej. estado de ajedrez / cartas)
    var payload := {
        "board": [["r", "n"], ["P", "K"]],
        "turn": "black",
        "moves": [ { "from": "e2", "to": "e4" } ],
    }
    var meta := { "label": "Partida test" }
    var r_save := save.save_slot("slot_alpha-1", payload, meta)
    _check("save_slot guarda y verifica payload JSON arbitrario",
        r_save.get("ok", false) and save.has_slot("slot_alpha-1") and saved_signals == ["slot_alpha-1"])

    var r_load := save.load_slot("slot_alpha-1")
    _check("load_slot devuelve payload, metadata y schema_version idénticos",
        r_load.get("ok", false)
        and int(r_load.get("schema_version", 0)) == 3
        and r_load.get("payload", {}).get("turn", "") == "black"
        and r_load.get("metadata", {}).get("label", "") == "Partida test"
        and loaded_signals == ["slot_alpha-1"])

    # 4. Cuota max_slots y list_slots
    save.save_slot("slot_beta-2", { "deck": [1, 2, 3] })
    var slots := save.list_slots()
    _check("list_slots lista todos los slots ordenados",
        slots.size() == 2 and slots[0]["slot_id"] == "slot_alpha-1" and slots[1]["slot_id"] == "slot_beta-2")

    var r_quota := save.save_slot("slot_gamma-3", { "over": true })
    _check("cuota max_slots impide exceder límite", r_quota.get("ok", true) == false)

    # 5. Sobreescribir slot existente sí está permitido
    var r_overwrite := save.save_slot("slot_alpha-1", { "updated": true })
    _check("sobreescribir slot existente funciona dentro de la cuota", r_overwrite.get("ok", false))

    # 6. Delete + limpieza
    var r_del := save.delete_slot("slot_alpha-1")
    _check("delete_slot borra el slot y emite señal",
        r_del.get("ok", false) and not save.has_slot("slot_alpha-1") and deleted_signals == ["slot_alpha-1"])
    var r_missing := save.load_slot("slot_alpha-1")
    _check("load_slot de slot borrado falla limpio", r_missing.get("ok", true) == false)

    var cleared := save.clear_all_in_dir()
    _check("clear_all_in_dir limpia restantes", cleared == 1 and save.list_slots().is_empty())

    save.free()
    await host.get_tree().process_frame
    return { "servicio": "SaveService", "pruebas": _checks, "fallos": _failures, "detalle": _details }
