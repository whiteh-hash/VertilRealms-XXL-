class_name GodotBridgeCapa1
extends RefCounted
## Capa 1 — Compuestos universales sobre los 6 Servicios Base (PUENTE.md §3.1).
## Cero supuestos de género y cero dependencias sobre módulos Opt-In.

const _Modules = preload("res://addons/unbound/bridge/godot_bridge_modules.gd")
const _Fase2Visual = preload("res://addons/unbound/bridge/godot_bridge_fase2_visual.gd")
const _Fase2Media = preload("res://addons/unbound/bridge/godot_bridge_fase2_media.gd")
const _Fase3World = preload("res://addons/unbound/bridge/godot_bridge_fase3_world.gd")
const _Assets = preload("res://addons/unbound/bridge/godot_bridge_assets.gd")
const _Universal = preload("res://addons/unbound/bridge/godot_bridge_universal.gd")

const CAPA1_TOOLS := [
    "flow_state_register",
    "flow_transition_define",
    "flow_go",
    "save_slot_configure",
    "save_write_read",
    "event_bus_emit",
    "input_action_bind",
    "audio_buses_setup",
    "quality_profile_configure",
    "project_metadata_set",
    "test_run_design_checks",
]


static func handles(herramienta: String) -> bool:
    return CAPA1_TOOLS.has(herramienta) \
        or _Modules.handles(herramienta) \
        or _Fase2Visual.handles(herramienta) \
        or _Fase2Media.handles(herramienta) \
        or _Fase3World.handles(herramienta) \
        or _Assets.handles(herramienta) \
        or _Universal.handles(herramienta)


## Retorna: { "handled": bool, "ok": bool, "error": Variant, "evidencia": Variant, "mutated": bool, "settings_mutated": bool }
static func dispatch(bridge: Node, herramienta: String, args: Dictionary) -> Dictionary:
    if not handles(herramienta):
        return { "handled": false }

    if _Fase2Visual.handles(herramienta):
        return _Fase2Visual.dispatch(bridge, herramienta, args)
    if _Fase2Media.handles(herramienta):
        return _Fase2Media.dispatch(bridge, herramienta, args)
    if _Fase3World.handles(herramienta):
        return _Fase3World.dispatch(bridge, herramienta, args)
    if _Assets.handles(herramienta):
        return _Assets.dispatch(bridge, herramienta, args)
    if _Universal.handles(herramienta):
        return _Universal.dispatch(bridge, herramienta, args)

    var core: Node = bridge.get_tree().root.get_node_or_null(NodePath("UnboundCore"))
    if core == null:
        return _err("UnboundCore autoload no está disponible en /root/UnboundCore")
    core.ensure_services()

    if _Modules.handles(herramienta):
        return _Modules.dispatch(bridge, core, herramienta, args)

    match herramienta:
        "flow_state_register":
            return _t_flow_state_register(core, args)
        "flow_transition_define":
            return _t_flow_transition_define(core, args)
        "flow_go":
            return _t_flow_go(core, args)
        "save_slot_configure":
            return _t_save_slot_configure(core, args)
        "save_write_read":
            return _t_save_write_read(core, args)
        "event_bus_emit":
            return _t_event_bus_emit(core, args)
        "input_action_bind":
            return _t_input_action_bind(core, args)
        "audio_buses_setup":
            return _t_audio_buses_setup(core, args)
        "quality_profile_configure":
            return _t_quality_profile_configure(core, args)
        "project_metadata_set":
            return _t_project_metadata_set(args)
        "test_run_design_checks":
            return _t_test_run_design_checks(bridge, args)
        _:
            return { "handled": false }


static func _ok(evidencia: Variant, mutated := false, settings_mutated := false) -> Dictionary:
    return {
        "handled": true,
        "ok": true,
        "error": null,
        "evidencia": evidencia,
        "mutated": mutated,
        "settings_mutated": settings_mutated,
    }


static func _err(msg: String, evidencia: Variant = null) -> Dictionary:
    return {
        "handled": true,
        "ok": false,
        "error": msg,
        "evidencia": evidencia,
        "mutated": false,
        "settings_mutated": false,
    }


static func _t_flow_state_register(core: Node, args: Dictionary) -> Dictionary:
    var flow: Variant = core.get("flow")
    var state_id := String(args.get("state_id", ""))
    var cfg := {
        "scene_path": String(args.get("scene_path", "")),
        "pauses_tree": bool(args.get("pauses_tree", false)),
        "data": args.get("data", {}) if args.get("data", {}) is Dictionary else {},
    }
    var res: Variant = flow.register_state(state_id, cfg)
    if not bool(res.get("ok", false)):
        return _err(String(res.get("error", "Error registrando estado")), res)
    var registered: Variant = flow.get_registered_states()
    if not registered.has(String(res.get("state_id", ""))):
        return _err("verify falló: el estado no aparece en get_registered_states()", res)
    return _ok({ "state_id": res["state_id"], "registered_states": registered }, true)


static func _t_flow_transition_define(core: Node, args: Dictionary) -> Dictionary:
    var flow: Variant = core.get("flow")
    if args.has("strict"):
        flow.set_strict_transitions(bool(args.get("strict", false)))
    var from_s := String(args.get("from_state", ""))
    var to_s := String(args.get("to_state", ""))
    var trig := String(args.get("trigger", ""))
    var res: Variant = flow.register_transition(from_s, to_s, trig)
    if not bool(res.get("ok", false)):
        return _err(String(res.get("error", "Error registrando transición")), res)
    res["strict"] = flow.is_strict_transitions()
    return _ok(res, true)


static func _t_flow_go(core: Node, args: Dictionary) -> Dictionary:
    var flow: Variant = core.get("flow")
    var ctx: Dictionary = args.get("context", {}) if args.get("context", {}) is Dictionary else {}
    var instantiate_scene := bool(args.get("instantiate_scene", false))
    var res: Dictionary
    if args.has("trigger") and String(args.get("trigger", "")) != "":
        res = flow.trigger(String(args.get("trigger", "")), ctx, instantiate_scene)
    else:
        res = flow.go_to(String(args.get("state_id", "")), ctx, instantiate_scene)
    if not bool(res.get("ok", false)):
        return _err(String(res.get("error", "Error en transición de GameFlow")), res)
    var current: Variant = flow.get_current_state()
    if current != String(res.get("state_id", "")):
        return _err("verify falló: get_current_state() no coincide con el destino", res)
    res["current_state"] = current
    res["history_size"] = flow.get_history().size()
    return _ok(res, true)


static func _t_save_slot_configure(core: Node, args: Dictionary) -> Dictionary:
    var save: Variant = core.get("save")
    var res: Variant = save.configure(args)
    if not bool(res.get("ok", false)):
        return _err(String(res.get("error", "Error configurando SaveService")), res)
    return _ok(save.get_config(), true)


static func _t_save_write_read(core: Node, args: Dictionary) -> Dictionary:
    var save: Variant = core.get("save")
    var mode := String(args.get("mode", "read")).strip_edges().to_lower()
    var slot_id := String(args.get("slot_id", ""))
    match mode:
        "write":
            var payload: Dictionary = args.get("payload", {}) if args.get("payload", {}) is Dictionary else {}
            var meta: Dictionary = args.get("metadata", {}) if args.get("metadata", {}) is Dictionary else {}
            var res: Variant = save.save_slot(slot_id, payload, meta)
            if not bool(res.get("ok", false)):
                return _err(String(res.get("error", "Error guardando slot")), res)
            var verify_load: Variant = save.load_slot(slot_id)
            if not bool(verify_load.get("ok", false)):
                return _err("verify falló al re-leer el slot guardado", verify_load)
            return _ok({
                "mode": "write",
                "slot_id": slot_id,
                "schema_version": verify_load.get("schema_version", 1),
                "payload": verify_load.get("payload", {}),
            }, true)
        "read":
            var res: Variant = save.load_slot(slot_id)
            if not bool(res.get("ok", false)):
                return _err(String(res.get("error", "Error leyendo slot")), res)
            return _ok(res, false)
        "list":
            var slots: Variant = save.list_slots()
            return _ok({ "mode": "list", "total": slots.size(), "slots": slots }, false)
        "delete":
            var res: Variant = save.delete_slot(slot_id)
            if not bool(res.get("ok", false)):
                return _err(String(res.get("error", "Error borrando slot")), res)
            return _ok(res, true)
        _:
            return _err("mode inválido en save_write_read (esperado: write, read, list, delete): %s" % mode)


static func _t_event_bus_emit(core: Node, args: Dictionary) -> Dictionary:
    var events_bus: Variant = core.get("events")
    var mode := String(args.get("mode", "emit")).strip_edges().to_lower()
    var scope := String(args.get("scope", "global"))
    match mode:
        "emit":
            var ev := String(args.get("event", ""))
            var payload: Dictionary = args.get("payload", {}) if args.get("payload", {}) is Dictionary else {}
            var res: Variant = events_bus.emit_event(ev, payload, scope)
            if not bool(res.get("ok", false)):
                return _err(String(res.get("error", "Error emitiendo evento")), res)
            var recent: Variant = events_bus.get_recent_events(1)
            if recent.is_empty() or String(recent[0].get("event", "")) != ev.strip_edges():
                return _err("verify falló: evento no quedó en el historial reciente", res)
            return _ok(res, true)
        "recent":
            var limit := int(args.get("limit", 20))
            var events: Variant = events_bus.get_recent_events(limit)
            return _ok({ "total": events.size(), "events": events }, false)
        "stats":
            var ev := String(args.get("event", ""))
            return _ok({
                "subscribers": events_bus.get_subscriber_count(ev, String(args.get("scope", ""))),
                "recent_count": events_bus.get_recent_events(100).size(),
            }, false)
        _:
            return _err("mode inválido en event_bus_emit (esperado: emit, recent, stats): %s" % mode)


static func _t_input_action_bind(core: Node, args: Dictionary) -> Dictionary:
    var router: Variant = core.get("input_router")
    var action := String(args.get("action", ""))
    var bindings: Array = args.get("bindings", []) if args.get("bindings", []) is Array else []
    var deadzone := float(args.get("deadzone", 0.2))
    var res: Variant = router.register_action(action, bindings, deadzone)
    if not bool(res.get("ok", false)):
        return _err(String(res.get("error", "Error registrando acción")), res)
    if not InputMap.has_action(String(res["action"])):
        return _err("verify falló: InputMap no contiene la acción registrada", res)
    if args.has("trigger_virtual") and bool(args.get("trigger_virtual", false)):
        var trig_res: Variant = router.trigger_virtual(String(res["action"]), true, 1.0)
        res["virtual_triggered"] = trig_res.get("ok", false)
    res["events_in_input_map"] = InputMap.action_get_events(String(res["action"])).size()
    return _ok(res, true)


static func _t_audio_buses_setup(core: Node, args: Dictionary) -> Dictionary:
    var audio: Variant = core.get("audio")
    var buses: Array = []
    if bool(args.get("ensure_defaults", true)):
        buses = audio.ensure_default_buses()

    var volumes: Variant = args.get("volumes", {})
    if volumes is Dictionary:
        for bus_name in (volumes as Dictionary).keys():
            var vres: Variant = audio.set_bus_volume(String(bus_name), float(volumes[bus_name]))
            if not bool(vres.get("ok", false)):
                return _err(String(vres.get("error", "Error ajustando volumen")), vres)

    var muted: Variant = args.get("muted", {})
    if muted is Dictionary:
        for bus_name in (muted as Dictionary).keys():
            var mres: Variant = audio.set_bus_muted(String(bus_name), bool(muted[bus_name]))
            if not bool(mres.get("ok", false)):
                return _err(String(mres.get("error", "Error ajustando mute")), mres)

    var state: Variant = audio.get_state()
    state["ensured_defaults"] = buses
    return _ok(state, true)


static func _t_quality_profile_configure(core: Node, args: Dictionary) -> Dictionary:
    var quality: Variant = core.get("quality")
    var profile := String(args.get("profile", quality.get_current_profile()))
    var overrides: Dictionary = args.get("overrides", {}) if args.get("overrides", {}) is Dictionary else {}
    var res: Variant = quality.apply_profile(profile, overrides)
    if not bool(res.get("ok", false)):
        return _err(String(res.get("error", "Error aplicando perfil de calidad")), res)
    if args.has("adaptive_enabled"):
        var target_fps := float(args.get("target_fps", 30.0))
        quality.set_adaptive_enabled(bool(args.get("adaptive_enabled", false)), target_fps)
    res["adaptive_enabled"] = quality.is_adaptive_enabled()
    return _ok(res, true)


static func _t_project_metadata_set(args: Dictionary) -> Dictionary:
    var changed: Dictionary = {}
    if args.has("name"):
        var app_name := String(args.get("name", "")).strip_edges()
        if app_name == "":
            return _err("name no puede estar vacío")
        ProjectSettings.set_setting("application/config/name", app_name)
        changed["application/config/name"] = ProjectSettings.get_setting("application/config/name")
    if args.has("icon"):
        var icon_path := String(args.get("icon", "")).strip_edges()
        ProjectSettings.set_setting("application/config/icon", icon_path)
        changed["application/config/icon"] = ProjectSettings.get_setting("application/config/icon")
    if args.has("orientation"):
        var ori := String(args.get("orientation", "")).strip_edges()
        ProjectSettings.set_setting("display/window/handheld/orientation", ori)
        changed["display/window/handheld/orientation"] = ProjectSettings.get_setting("display/window/handheld/orientation")
    if args.has("locales"):
        var locales: Variant = args.get("locales", [])
        ProjectSettings.set_setting("unbound/metadata/locales", locales)
        changed["unbound/metadata/locales"] = ProjectSettings.get_setting("unbound/metadata/locales")

    if changed.is_empty():
        return _err("Pasa al menos un campo de metadatos (name, icon, orientation, locales)")

    var save_err := ProjectSettings.save()
    return _ok({
        "changed": changed,
        "persisted": save_err == OK,
    }, true, true)


static func _t_test_run_design_checks(bridge: Node, args: Dictionary) -> Dictionary:
    var scene_path := String(args.get("scene", "")).strip_edges()
    var checks_raw: Variant = args.get("checks", [])
    if not (checks_raw is Array):
        return _err("checks debe ser un Array de comprobaciones")

    var host: Node = null
    var instance: Node = null
    if scene_path != "":
        if not ResourceLoader.exists(scene_path):
            return _err("Escena no encontrada para design checks: %s" % scene_path)
        var packed := load(scene_path) as PackedScene
        if packed == null:
            return _err("El recurso no es PackedScene: %s" % scene_path)
        instance = packed.instantiate()
        if instance == null:
            return _err("No se pudo instanciar la escena: %s" % scene_path)
        host = Node.new()
        host.name = "DesignChecksHost"
        bridge.get_tree().root.add_child(host)
        host.add_child(instance)

    var base_root: Node = instance if instance != null else bridge.get_tree().root
    var results: Array = []
    var failed := 0

    for raw_chk in (checks_raw as Array):
        if not (raw_chk is Dictionary):
            failed += 1
            results.append({ "ok": false, "error": "Cada check debe ser Dictionary" })
            continue
        var chk := raw_chk as Dictionary
        var ctype := String(chk.get("type", "node_exists"))
        var res := _run_single_check(base_root, ctype, chk)
        if not bool(res.get("ok", false)):
            failed += 1
        results.append(res)

    if host != null and is_instance_valid(host):
        host.get_parent().remove_child(host)
        host.free()

    var summary := {
        "scene": scene_path,
        "total": results.size(),
        "passed": results.size() - failed,
        "failed": failed,
        "results": results,
    }
    if failed > 0:
        return {
            "handled": true,
            "ok": false,
            "error": "%d comprobaciones fallaron en test_run_design_checks" % failed,
            "evidencia": summary,
            "mutated": false,
            "settings_mutated": false,
        }
    return _ok(summary, false)


static func _run_single_check(root: Node, ctype: String, chk: Dictionary) -> Dictionary:
    var node_path := String(chk.get("node", "."))
    var target: Node = root if (node_path == "." or node_path == "") else root.get_node_or_null(NodePath(node_path))
    match ctype:
        "node_exists":
            return {
                "type": ctype,
                "node": node_path,
                "ok": target != null,
                "error": null if target != null else "Nodo no encontrado: %s" % node_path,
            }
        "property_equals":
            if target == null:
                return { "type": ctype, "node": node_path, "ok": false, "error": "Nodo no encontrado: %s" % node_path }
            var prop := String(chk.get("property", ""))
            var actual: Variant = target.get(prop)
            var expected: Variant = chk.get("equals")
            var eq: bool = (actual == expected) or ((actual is float or actual is int) and (expected is float or expected is int) and is_equal_approx(float(actual), float(expected))) or str(actual) == str(expected)
            return {
                "type": ctype,
                "node": node_path,
                "property": prop,
                "actual": actual,
                "expected": expected,
                "ok": eq,
                "error": null if eq else "Valor distinto en %s.%s" % [node_path, prop],
            }
        "method_returns":
            if target == null:
                return { "type": ctype, "node": node_path, "ok": false, "error": "Nodo no encontrado: %s" % node_path }
            var method := String(chk.get("method", ""))
            if not target.has_method(method):
                return { "type": ctype, "node": node_path, "method": method, "ok": false, "error": "Método inexistente: %s" % method }
            var margs: Array = chk.get("args", []) if chk.get("args", []) is Array else []
            var ret: Variant = target.callv(method, margs)
            var expected: Variant = chk.get("equals")
            var eq: bool = (ret == expected) or ((ret is float or ret is int) and (expected is float or expected is int) and is_equal_approx(float(ret), float(expected))) or str(ret) == str(expected)
            return {
                "type": ctype,
                "node": node_path,
                "method": method,
                "returned": ret,
                "expected": expected,
                "ok": eq,
                "error": null if eq else "Retorno distinto en %s.%s()" % [node_path, method],
            }
        _:
            return { "type": ctype, "ok": false, "error": "Tipo de check desconocido: %s" % ctype }
