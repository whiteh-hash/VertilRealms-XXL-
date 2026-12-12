class_name UnboundSaveService
extends Node
## SaveService — Persistencia segura por slots de cualquier estructura JSON.
## Parte de los 6 Servicios Base universales (Capa 1, CORE_CONTRACTS.md §2).
## No conoce el contenido ni el género del juego.

signal slot_saved(slot_id: String, metadata: Dictionary)
signal slot_loaded(slot_id: String, metadata: Dictionary)
signal slot_deleted(slot_id: String)

const DEFAULT_BASE_DIR := "user://unbound_saves"
const SLOT_ID_PATTERN := "^[a-zA-Z0-9_-]{1,64}$"

var _base_dir := DEFAULT_BASE_DIR
var _schema_version := 1
var _max_slots := 20


func configure(config: Dictionary) -> Dictionary:
    var new_base := _base_dir
    if config.has("base_dir"):
        new_base = String(config.get("base_dir", "")).strip_edges()
        var dir_err := _validate_base_dir(new_base)
        if dir_err != "":
            return { "ok": false, "error": dir_err }
        while new_base.ends_with("/") and new_base.length() > "user://".length():
            new_base = new_base.left(new_base.length() - 1)
        if new_base == "user://":
            return { "ok": false, "error": "base_dir debe apuntar a un subdirectorio dentro de user://" }

    var new_schema := _schema_version
    if config.has("schema_version"):
        new_schema = maxi(1, int(config.get("schema_version", 1)))

    var new_max := _max_slots
    if config.has("max_slots"):
        new_max = maxi(1, int(config.get("max_slots", 20)))

    _base_dir = new_base
    _schema_version = new_schema
    _max_slots = new_max
    return {
        "ok": true,
        "error": null,
        "base_dir": _base_dir,
        "schema_version": _schema_version,
        "max_slots": _max_slots,
    }


func save_slot(slot_id: String, payload: Dictionary, metadata: Dictionary = {}) -> Dictionary:
    var clean_id := _sanitize_slot_id(slot_id)
    if clean_id == "":
        return { "ok": false, "error": "slot_id inválido (solo [a-zA-Z0-9_-], 1..64 caracteres)" }

    if not has_slot(clean_id) and list_slots().size() >= _max_slots:
        return { "ok": false, "error": "Cuota de slots alcanzada (%d)" % _max_slots }

    var dir_err := DirAccess.make_dir_recursive_absolute(_base_dir)
    if dir_err != OK and dir_err != ERR_ALREADY_EXISTS:
        return { "ok": false, "error": "No se pudo crear el directorio de guardado: %s" % error_string(dir_err) }

    var envelope := {
        "schema_version": _schema_version,
        "saved_at_unix": int(Time.get_unix_time_from_system()),
        "slot_id": clean_id,
        "metadata": metadata.duplicate(true),
        "payload": payload.duplicate(true),
    }
    var encoded := JSON.stringify(envelope)
    var path := _slot_path(clean_id)

    var f := FileAccess.open(path, FileAccess.WRITE)
    if f == null:
        return { "ok": false, "error": "No se pudo abrir archivo para escribir: %s" % path }
    f.store_string(encoded)
    f.close()

    # Verify inmediato: re-leer y parsear el JSON persistido.
    var raw_check := FileAccess.get_file_as_string(path)
    var parsed_check: Variant = JSON.parse_string(raw_check)
    if not (parsed_check is Dictionary) or String((parsed_check as Dictionary).get("slot_id", "")) != clean_id:
        return { "ok": false, "error": "verify falló: el archivo guardado no re-parsea correctamente" }

    slot_saved.emit(clean_id, (envelope["metadata"] as Dictionary).duplicate(true))
    return {
        "ok": true,
        "error": null,
        "slot_id": clean_id,
        "schema_version": _schema_version,
        "path": path,
    }


func load_slot(slot_id: String) -> Dictionary:
    var clean_id := _sanitize_slot_id(slot_id)
    if clean_id == "":
        return { "ok": false, "error": "slot_id inválido (solo [a-zA-Z0-9_-], 1..64 caracteres)", "payload": {}, "metadata": {}, "schema_version": 0 }
    var path := _slot_path(clean_id)
    if not FileAccess.file_exists(path):
        return { "ok": false, "error": "Slot no existe: %s" % clean_id, "payload": {}, "metadata": {}, "schema_version": 0 }

    var raw := FileAccess.get_file_as_string(path)
    var parsed: Variant = JSON.parse_string(raw)
    if not (parsed is Dictionary):
        return { "ok": false, "error": "Slot corrupto (JSON inválido): %s" % clean_id, "payload": {}, "metadata": {}, "schema_version": 0 }

    var data := parsed as Dictionary
    var payload_val: Variant = data.get("payload", {})
    var meta_val: Variant = data.get("metadata", {})
    if not (payload_val is Dictionary):
        return { "ok": false, "error": "Slot sin payload Dictionary válido: %s" % clean_id, "payload": {}, "metadata": {}, "schema_version": 0 }

    var payload_dict := (payload_val as Dictionary).duplicate(true)
    var meta_dict := (meta_val as Dictionary).duplicate(true) if meta_val is Dictionary else {}
    var ver := int(data.get("schema_version", 1))
    slot_loaded.emit(clean_id, meta_dict.duplicate(true))
    return {
        "ok": true,
        "error": null,
        "slot_id": clean_id,
        "payload": payload_dict,
        "metadata": meta_dict,
        "schema_version": ver,
        "saved_at_unix": int(data.get("saved_at_unix", 0)),
    }


func has_slot(slot_id: String) -> bool:
    var clean_id := _sanitize_slot_id(slot_id)
    if clean_id == "":
        return false
    return FileAccess.file_exists(_slot_path(clean_id))


func list_slots() -> Array:
    var result: Array = []
    if not DirAccess.dir_exists_absolute(_base_dir):
        return result
    var dir := DirAccess.open(_base_dir)
    if dir == null:
        return result
    dir.list_dir_begin()
    var file_name := dir.get_next()
    while file_name != "":
        if not dir.current_is_dir() and file_name.ends_with(".json"):
            var slot_id := file_name.left(file_name.length() - 5)
            var raw := FileAccess.get_file_as_string(_base_dir + "/" + file_name)
            var parsed: Variant = JSON.parse_string(raw)
            if parsed is Dictionary:
                var d := parsed as Dictionary
                var meta_val: Variant = d.get("metadata", {})
                result.append({
                    "slot_id": String(d.get("slot_id", slot_id)),
                    "schema_version": int(d.get("schema_version", 1)),
                    "saved_at_unix": int(d.get("saved_at_unix", 0)),
                    "metadata": (meta_val as Dictionary).duplicate(true) if meta_val is Dictionary else {},
                })
        file_name = dir.get_next()
    dir.list_dir_end()
    result.sort_custom(func(a: Dictionary, b: Dictionary): return String(a.get("slot_id", "")) < String(b.get("slot_id", "")))
    return result


func delete_slot(slot_id: String) -> Dictionary:
    var clean_id := _sanitize_slot_id(slot_id)
    if clean_id == "":
        return { "ok": false, "error": "slot_id inválido" }
    var path := _slot_path(clean_id)
    if not FileAccess.file_exists(path):
        return { "ok": false, "error": "Slot no existe: %s" % clean_id }
    var err := DirAccess.remove_absolute(path)
    if err != OK:
        return { "ok": false, "error": "No se pudo borrar el slot: %s" % error_string(err) }
    if FileAccess.file_exists(path):
        return { "ok": false, "error": "verify falló: el archivo sigue existiendo tras borrar" }
    slot_deleted.emit(clean_id)
    return { "ok": true, "error": null, "slot_id": clean_id }


func clear_all_in_dir() -> int:
    if not DirAccess.dir_exists_absolute(_base_dir):
        return 0
    var dir := DirAccess.open(_base_dir)
    if dir == null:
        return 0
    var to_delete: Array[String] = []
    dir.list_dir_begin()
    var file_name := dir.get_next()
    while file_name != "":
        if not dir.current_is_dir() and file_name.ends_with(".json"):
            to_delete.append(_base_dir + "/" + file_name)
        file_name = dir.get_next()
    dir.list_dir_end()
    var removed := 0
    for full_path in to_delete:
        if DirAccess.remove_absolute(full_path) == OK:
            removed += 1
    return removed


func get_config() -> Dictionary:
    return {
        "base_dir": _base_dir,
        "schema_version": _schema_version,
        "max_slots": _max_slots,
    }


func _slot_path(clean_id: String) -> String:
    return "%s/%s.json" % [_base_dir, clean_id]


func _validate_base_dir(path: String) -> String:
    if not path.begins_with("user://"):
        return "base_dir debe permanecer dentro de user://"
    if path.contains("..") or path.contains("\\"):
        return "base_dir no puede contener traversal ('..' o '\\')"
    return ""


func _sanitize_slot_id(slot_id: String) -> String:
    var regex := RegEx.new()
    regex.compile(SLOT_ID_PATTERN)
    var m := regex.search(slot_id)
    if m == null:
        return ""
    return slot_id
