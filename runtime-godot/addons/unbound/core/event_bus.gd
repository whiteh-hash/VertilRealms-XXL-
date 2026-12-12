class_name UnboundEventBus
extends Node
## EventBus — Bus de eventos desacoplado por nombre y ámbito (scope).
## Parte de los 6 Servicios Base universales (Capa 1, CORE_CONTRACTS.md §3).

signal event_dispatched(event_name: String, payload: Dictionary, scope: String)

const MAX_RECENT_EVENTS := 100

var _listeners: Dictionary = {} # event_name -> Array[{ "callback": Callable, "scope": String }]
var _recent_events: Array = []


func subscribe(event_name: String, callback: Callable, scope: String = "global") -> Dictionary:
    var ev := event_name.strip_edges()
    var sc := scope.strip_edges()
    if sc == "":
        sc = "global"
    if ev == "":
        return { "ok": false, "error": "event_name vacío" }
    if not callback.is_valid():
        return { "ok": false, "error": "callback inválido" }

    var entries: Array = _listeners.get(ev, [])
    for entry in entries:
        if entry["callback"] == callback and entry["scope"] == sc:
            return { "ok": true, "error": null, "event": ev, "scope": sc, "already_subscribed": true }

    entries.append({ "callback": callback, "scope": sc })
    _listeners[ev] = entries
    return { "ok": true, "error": null, "event": ev, "scope": sc, "already_subscribed": false }


func unsubscribe(event_name: String, callback: Callable, scope: String = "global") -> bool:
    var ev := event_name.strip_edges()
    var sc := scope.strip_edges()
    if sc == "":
        sc = "global"
    if not _listeners.has(ev):
        return false
    var entries: Array = _listeners[ev]
    var kept: Array = []
    var removed := false
    for entry in entries:
        if not removed and entry["callback"] == callback and entry["scope"] == sc:
            removed = true
            continue
        kept.append(entry)
    if kept.is_empty():
        _listeners.erase(ev)
    else:
        _listeners[ev] = kept
    return removed


func unsubscribe_scope(scope: String) -> int:
    var sc := scope.strip_edges()
    if sc == "":
        return 0
    var removed_total := 0
    var keys := _listeners.keys()
    for ev in keys:
        var entries: Array = _listeners[ev]
        var kept: Array = []
        for entry in entries:
            if entry["scope"] == sc:
                removed_total += 1
            else:
                kept.append(entry)
        if kept.is_empty():
            _listeners.erase(ev)
        else:
            _listeners[ev] = kept
    return removed_total


func emit_event(event_name: String, payload: Dictionary = {}, scope: String = "global") -> Dictionary:
    var ev := event_name.strip_edges()
    var sc := scope.strip_edges()
    if sc == "":
        sc = "global"
    if ev == "":
        return { "ok": false, "error": "event_name vacío", "delivered": 0, "event": "", "scope": sc }

    var payload_copy := payload.duplicate(true)
    var delivered := 0

    if _listeners.has(ev):
        var entries: Array = _listeners[ev]
        var alive: Array = []
        var to_call: Array[Callable] = []
        for entry in entries:
            var cb: Callable = entry["callback"]
            if not cb.is_valid():
                continue
            alive.append(entry)
            # En scope "global" reciben todos los suscriptores del evento (su scope sirve para limpieza);
            # en scope específico solo reciben los suscriptores de ese scope.
            if sc == "global" or entry["scope"] == sc:
                to_call.append(cb)
        if alive.is_empty():
            _listeners.erase(ev)
        else:
            _listeners[ev] = alive

        for cb in to_call:
            if cb.is_valid():
                cb.call(payload_copy.duplicate(true))
                delivered += 1

    _recent_events.append({
        "event": ev,
        "payload": payload_copy,
        "scope": sc,
        "delivered": delivered,
    })
    if _recent_events.size() > MAX_RECENT_EVENTS:
        _recent_events = _recent_events.slice(_recent_events.size() - MAX_RECENT_EVENTS)

    event_dispatched.emit(ev, payload_copy.duplicate(true), sc)
    return {
        "ok": true,
        "error": null,
        "delivered": delivered,
        "event": ev,
        "scope": sc,
    }


func get_subscriber_count(event_name: String = "", scope: String = "") -> int:
    var ev := event_name.strip_edges()
    var sc := scope.strip_edges()
    var count := 0
    var keys := [ev] if ev != "" else _listeners.keys()
    for k in keys:
        if not _listeners.has(k):
            continue
        var entries: Array = _listeners[k]
        for entry in entries:
            if not (entry["callback"] as Callable).is_valid():
                continue
            if sc == "" or entry["scope"] == sc:
                count += 1
    return count


func get_recent_events(limit: int = 20) -> Array:
    if limit <= 0 or _recent_events.is_empty():
        return []
    var start := maxi(0, _recent_events.size() - limit)
    return _recent_events.slice(start).duplicate(true)


func clear() -> void:
    _listeners.clear()
    _recent_events.clear()
