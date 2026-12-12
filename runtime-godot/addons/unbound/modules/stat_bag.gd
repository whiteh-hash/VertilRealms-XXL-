class_name UnboundStatBag
extends Node
## StatBag (Opt-In) — Contenedor reactivo genérico de atributos clave-valor.
## Capa 2 / Módulo Opt-In (§3.2 PUENTE.md): cero nombres de atributos impuestos.

signal stat_changed(key: String, old_value: Variant, new_value: Variant)
signal stat_min_reached(key: String, value: Variant)
signal stat_max_reached(key: String, value: Variant)

@export var event_scope := ""

var _stats: Dictionary = {} # key -> { "value": Variant, "has_min": bool, "min": float, "has_max": bool, "max": float }


func define_stat(key: String, initial_value: Variant, min_value: Variant = null, max_value: Variant = null) -> Dictionary:
    var k := key.strip_edges()
    if k == "":
        return { "ok": false, "error": "La clave del atributo no puede estar vacía" }

    var has_min := min_value != null and (min_value is int or min_value is float)
    var has_max := max_value != null and (max_value is int or max_value is float)
    var min_f := float(min_value) if has_min else 0.0
    var max_f := float(max_value) if has_max else 0.0
    if has_min and has_max and min_f > max_f:
        var tmp := min_f
        min_f = max_f
        max_f = tmp

    var val: Variant = _apply_bounds(initial_value, has_min, min_f, has_max, max_f)
    _stats[k] = {
        "value": val,
        "has_min": has_min,
        "min": min_f,
        "has_max": has_max,
        "max": max_f,
    }
    return { "ok": true, "key": k, "value": val }


func set_stat(key: String, value: Variant) -> Dictionary:
    var k := key.strip_edges()
    if k == "":
        return { "ok": false, "error": "Clave vacía" }
    if not _stats.has(k):
        return define_stat(k, value)

    var entry: Dictionary = _stats[k]
    var old_val: Variant = entry["value"]
    var new_val: Variant = _apply_bounds(
        value,
        bool(entry["has_min"]),
        float(entry["min"]),
        bool(entry["has_max"]),
        float(entry["max"])
    )
    entry["value"] = new_val
    _stats[k] = entry

    if old_val != new_val:
        stat_changed.emit(k, old_val, new_val)
        _emit_bus_if_configured(k, old_val, new_val)

    if bool(entry["has_min"]) and (new_val is int or new_val is float) and float(new_val) <= float(entry["min"]):
        stat_min_reached.emit(k, new_val)
    if bool(entry["has_max"]) and (new_val is int or new_val is float) and float(new_val) >= float(entry["max"]):
        stat_max_reached.emit(k, new_val)

    return { "ok": true, "key": k, "old_value": old_val, "value": new_val }


func modify_stat(key: String, delta: float) -> Dictionary:
    var k := key.strip_edges()
    if not _stats.has(k):
        return { "ok": false, "error": "Atributo no definido: %s" % k }
    var cur: Variant = _stats[k]["value"]
    if not (cur is int or cur is float):
        return { "ok": false, "error": "El atributo '%s' no es numérico" % k }
    var next_val: Variant = int(cur) + int(delta) if (cur is int and is_equal_approx(delta, roundf(delta))) else float(cur) + delta
    return set_stat(k, next_val)


func get_stat(key: String, default_value: Variant = null) -> Variant:
    var k := key.strip_edges()
    if not _stats.has(k):
        return default_value
    return _stats[k]["value"]


func has_stat(key: String) -> bool:
    return _stats.has(key.strip_edges())


func remove_stat(key: String) -> bool:
    return _stats.erase(key.strip_edges())


func get_all() -> Dictionary:
    var out := {}
    for k in _stats.keys():
        out[k] = _stats[k]["value"]
    return out


func to_dict() -> Dictionary:
    return _stats.duplicate(true)


func from_dict(data: Dictionary) -> void:
    _stats = data.duplicate(true)


func _apply_bounds(val: Variant, has_min: bool, min_f: float, has_max: bool, max_f: float) -> Variant:
    if not (val is int or val is float):
        return val
    var f := float(val)
    if has_min:
        f = maxf(f, min_f)
    if has_max:
        f = minf(f, max_f)
    if val is int:
        return int(roundf(f))
    return f


func _emit_bus_if_configured(key: String, old_val: Variant, new_val: Variant) -> void:
    if event_scope == "" or not is_inside_tree() or get_tree() == null:
        return
    var core := get_tree().root.get_node_or_null(NodePath("UnboundCore"))
    if core != null:
        var bus := core.get("events") as UnboundEventBus
        if bus != null:
            bus.emit_event("stat_changed", { "key": key, "old": old_val, "value": new_val }, event_scope)
