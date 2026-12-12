extends Node
## Pruebas headless independientes para UnboundEventBus (CORE_CONTRACTS.md §3).

var _checks := 0
var _failures := 0
var _details: Array = []


func _ready() -> void:
    if get_tree().current_scene == self:
        await get_tree().process_frame
        var report := await run_all(self)
        print("REPORTE_EVENT_BUS_JSON:" + JSON.stringify(report))
        print("SUITE_EVENT_BUS: %d pruebas, %d fallos" % [report["pruebas"], report["fallos"]])
        get_tree().quit(1 if int(report["fallos"]) > 0 else 0)


func _check(name: String, cond: bool, detail: String = "") -> void:
    _checks += 1
    if cond:
        print("  OK  [EventBus] ", name)
    else:
        _failures += 1
        _details.append({ "prueba": name, "detalle": detail })
        printerr("  FALLO  [EventBus] ", name, " — ", detail)


class _DummyReceiver extends Object:
    var received: Array = []
    func on_event(payload: Dictionary) -> void:
        received.append(payload)


func run_all(host: Node) -> Dictionary:
    _checks = 0
    _failures = 0
    _details.clear()

    var bus := UnboundEventBus.new()
    bus.name = "IsolatedEventBus"
    host.add_child(bus)

    var signal_log: Array = []
    bus.event_dispatched.connect(func(ev: String, payload: Dictionary, scope: String):
        signal_log.append({ "ev": ev, "scope": scope, "payload": payload }))

    var log_global: Array = []
    var log_scene_a: Array = []
    var cb_global := func(p: Dictionary): log_global.append(p)
    var cb_scene_a := func(p: Dictionary): log_scene_a.append(p)

    var s1 := bus.subscribe("move_made", cb_global, "global")
    var s_dup := bus.subscribe("move_made", cb_global, "global")
    var s2 := bus.subscribe("move_made", cb_scene_a, "scene_a")
    _check("subscribe evita duplicados exactos y registra scopes",
        s1.get("ok", false) and not bool(s1.get("already_subscribed", true))
        and bool(s_dup.get("already_subscribed", false))
        and s2.get("ok", false)
        and bus.get_subscriber_count("move_made") == 2)

    # Emisión global alcanza todos los listeners del evento; emisión scoped solo a su scope.
    var e1 := bus.emit_event("move_made", { "from": "a2", "to": "a4" }, "global")
    _check("emit_event global entrega a todos los suscriptores y emite señal",
        int(e1.get("delivered", 0)) == 2 and log_global.size() == 1 and log_scene_a.size() == 1 and signal_log.size() == 1)

    var e2 := bus.emit_event("move_made", { "from": "b2", "to": "b3" }, "scene_a")
    _check("emit_event con scope específico filtra suscriptores",
        int(e2.get("delivered", 0)) == 1 and log_global.size() == 1 and log_scene_a.size() == 2)

    # Limpieza de Callable muerto sin crashear
    var dummy := _DummyReceiver.new()
    bus.subscribe("card_drawn", Callable(dummy, "on_event"), "scene_a")
    dummy.free()
    var e3 := bus.emit_event("card_drawn", { "id": 9 }, "scene_a")
    _check("poda automática de Callables liberados sin error",
        e3.get("ok", false) and int(e3.get("delivered", -1)) == 0 and bus.get_subscriber_count("card_drawn") == 0)

    # unsubscribe_scope y unsubscribe individual
    var removed := bus.unsubscribe_scope("scene_a")
    _check("unsubscribe_scope elimina todos los listeners de scene_a",
        removed == 1 and bus.get_subscriber_count("", "scene_a") == 0 and bus.get_subscriber_count("", "global") == 1)
    _check("unsubscribe individual remueve listener restante",
        bus.unsubscribe("move_made", cb_global, "global") and bus.get_subscriber_count() == 0)

    var recent := bus.get_recent_events(10)
    _check("ring buffer guarda historial reciente", recent.size() == 3)

    bus.clear()
    _check("clear limpia listeners e historial",
        bus.get_subscriber_count() == 0 and bus.get_recent_events(10).is_empty())

    bus.free()
    await host.get_tree().process_frame
    return { "servicio": "EventBus", "pruebas": _checks, "fallos": _failures, "detalle": _details }
