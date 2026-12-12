class_name GodotBridgeModules
extends RefCounted
## Capa 1 (§3.2) — Compuestos de Bloques Opt-In sobre addons/unbound/modules/.
## Ninguno es obligatorio; se adjuntan solo cuando el diseño del juego los solicita.

const _TouchControls = preload("res://addons/unbound/modules/touch_controls.gd")
const _CameraRig = preload("res://addons/unbound/modules/camera_rig.gd")
const _StatBag = preload("res://addons/unbound/modules/stat_bag.gd")
const _UiTemplates = preload("res://addons/unbound/modules/ui_templates.gd")
const _PointerSelector = preload("res://addons/unbound/modules/pointer_selector.gd")

const MODULE_TOOLS := [
    "touch_controls_attach",
    "camera_rig_attach",
    "stat_bag_attach",
    "ui_template_build",
    "pointer_selector_attach",
]


static func handles(herramienta: String) -> bool:
    return MODULE_TOOLS.has(herramienta)


static func dispatch(bridge: Node, core: Node, herramienta: String, args: Dictionary) -> Dictionary:
    match herramienta:
        "touch_controls_attach":
            return _t_touch_controls_attach(bridge, args)
        "camera_rig_attach":
            return _t_camera_rig_attach(bridge, args)
        "stat_bag_attach":
            return _t_stat_bag_attach(bridge, args)
        "ui_template_build":
            return _t_ui_template_build(bridge, core, args)
        "pointer_selector_attach":
            return _t_pointer_selector_attach(bridge, args)
        _:
            return { "handled": false }


static func _ok(evidencia: Variant, mutated := true) -> Dictionary:
    return {
        "handled": true,
        "ok": true,
        "error": null,
        "evidencia": evidencia,
        "mutated": mutated,
        "settings_mutated": false,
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


static func _resolve_parent(bridge: Node, args: Dictionary) -> Node:
    var p := String(args.get("padre", "/root")).strip_edges()
    if p == "":
        p = "/root"
    return bridge.get_tree().root.get_node_or_null(NodePath(p))


static func _set_owner_recursive(node: Node, owner: Node) -> void:
    for c in node.get_children():
        c.owner = owner
        _set_owner_recursive(c, owner)


static func _t_touch_controls_attach(bridge: Node, args: Dictionary) -> Dictionary:
    var parent := _resolve_parent(bridge, args)
    if parent == null:
        return _err("El nodo padre no existe: %s" % String(args.get("padre", "")))
    var node_name := String(args.get("nombre", "TouchControls")).strip_edges()
    if node_name == "":
        node_name = "TouchControls"

    var tc: CanvasLayer = _TouchControls.new()
    tc.name = node_name
    parent.add_child(tc)
    var cfg: Dictionary = args.get("config", args) if args.get("config", args) is Dictionary else args
    var res: Variant = tc.configure(cfg)
    if not bool(res.get("ok", false)):
        parent.remove_child(tc)
        tc.free()
        return _err(String(res.get("error", "Error configurando TouchControls")), res)

    # Verify: en el árbol y todas las acciones registradas en InputMap.
    var verified := parent.get_node_or_null(NodePath(node_name))
    if verified == null or not verified.is_inside_tree():
        return _err("verify falló: TouchControls no quedó en el árbol")
    var actions: Array = tc.get_button_actions()
    for act in actions:
        if not InputMap.has_action(String(act)):
            return _err("verify falló: acción táctil no registrada en InputMap: %s" % String(act))

    return _ok({
        "ruta": str(tc.get_path()),
        "buttons": actions,
        "joystick_enabled": res.get("joystick_enabled", false),
    })


static func _t_camera_rig_attach(bridge: Node, args: Dictionary) -> Dictionary:
    var parent := _resolve_parent(bridge, args)
    if parent == null:
        return _err("El nodo padre no existe: %s" % String(args.get("padre", "")))
    var node_name := String(args.get("nombre", "CameraRig")).strip_edges()
    if node_name == "":
        node_name = "CameraRig"

    var rig: Node = _CameraRig.new()
    rig.name = node_name
    parent.add_child(rig)

    var cfg: Dictionary = (args.get("config", args) as Dictionary).duplicate(true)
    if cfg.has("offset3d") and cfg["offset3d"] is Dictionary:
        var d: Dictionary = cfg["offset3d"]
        cfg["offset3d"] = Vector3(float(d.get("x", 0.0)), float(d.get("y", 3.5)), float(d.get("z", 6.5)))
    if cfg.has("offset2d") and cfg["offset2d"] is Dictionary:
        var d2: Dictionary = cfg["offset2d"]
        cfg["offset2d"] = Vector2(float(d2.get("x", 0.0)), float(d2.get("y", 0.0)))

    var res: Variant = rig.configure(cfg)
    if not bool(res.get("ok", false)):
        parent.remove_child(rig)
        rig.free()
        return _err(String(res.get("error", "Error configurando CameraRig")), res)

    # Verify: cámara activa (current == true) en el árbol.
    if rig.get_active_camera() == null or not rig.is_camera_current():
        return _err("verify falló: la cámara adjunta no quedó activa", res)

    return _ok({
        "ruta": str(rig.get_path()),
        "mode": rig.get_mode(),
        "is_3d": rig.is_3d(),
        "current": rig.is_camera_current(),
        "camera_path": res.get("camera_path", ""),
    })


static func _t_stat_bag_attach(bridge: Node, args: Dictionary) -> Dictionary:
    var parent := _resolve_parent(bridge, args)
    if parent == null:
        return _err("El nodo padre no existe: %s" % String(args.get("padre", "")))
    var node_name := String(args.get("nombre", "StatBag")).strip_edges()
    if node_name == "":
        node_name = "StatBag"

    var bag: Node = _StatBag.new()
    bag.name = node_name
    bag.event_scope = String(args.get("event_scope", ""))
    parent.add_child(bag)

    var stats_arg: Variant = args.get("stats", {})
    if stats_arg is Dictionary:
        for k in (stats_arg as Dictionary).keys():
            var v: Variant = stats_arg[k]
            if v is Dictionary and (v as Dictionary).has("initial"):
                var vd := v as Dictionary
                bag.define_stat(String(k), vd["initial"], vd.get("min", null), vd.get("max", null))
            else:
                bag.define_stat(String(k), v)
    elif stats_arg is Array:
        for raw in (stats_arg as Array):
            if raw is Dictionary:
                var item := raw as Dictionary
                bag.define_stat(String(item.get("key", "")), item.get("initial", 0), item.get("min", null), item.get("max", null))

    # Verify: lectura/escritura confirmada en el nodo.
    var all_stats: Variant = bag.get_all()
    for k in all_stats.keys():
        var read_val: Variant = bag.get_stat(String(k))
        if read_val != all_stats[k]:
            return _err("verify falló leyendo clave '%s' en StatBag" % String(k))

    return _ok({
        "ruta": str(bag.get_path()),
        "keys": all_stats.keys(),
        "values": all_stats,
    })


static func _t_ui_template_build(bridge: Node, core: Node, args: Dictionary) -> Dictionary:
    var template_id := String(args.get("template", "menu")).strip_edges()
    var cfg: Dictionary = args.get("config", {}) if args.get("config", {}) is Dictionary else {}
    var built := _UiTemplates.build_template(template_id, cfg, core)
    if not bool(built.get("ok", false)):
        return _err(String(built.get("error", "Error generando plantilla UI")), built)

    var ui_node := built["node"] as CanvasLayer
    var ruta_tscn := String(args.get("ruta", "")).strip_edges()
    var saved_ok := false
    if ruta_tscn != "":
        if not (ruta_tscn.begins_with("res://") or ruta_tscn.begins_with("user://unbound/")) or not ruta_tscn.ends_with(".tscn"):
            ui_node.free()
            return _err("ruta de plantilla UI debe ser .tscn dentro de res:// o user://unbound/: %s" % ruta_tscn)
        _set_owner_recursive(ui_node, ui_node)
        var packed := PackedScene.new()
        var pack_err := packed.pack(ui_node)
        if pack_err != OK:
            ui_node.free()
            return _err("PackedScene.pack() falló: %s" % error_string(pack_err))
        var phys := String(bridge.call("_ruta_escritura", ruta_tscn))
        DirAccess.make_dir_recursive_absolute(phys.get_base_dir())
        var save_err := ResourceSaver.save(packed, phys)
        if save_err != OK:
            ui_node.free()
            return _err("ResourceSaver.save() falló: %s" % error_string(save_err))
        var reloaded := load(phys) as PackedScene
        if reloaded == null:
            ui_node.free()
            return _err("verify falló: la plantilla UI guardada no re-carga")
        saved_ok = true

    var attached_path := ""
    if args.has("padre") and String(args.get("padre", "")) != "":
        var parent := _resolve_parent(bridge, args)
        if parent == null:
            ui_node.free()
            return _err("El nodo padre no existe: %s" % String(args.get("padre", "")))
        parent.add_child(ui_node)
        attached_path = str(ui_node.get_path())
    else:
        ui_node.free()

    return _ok({
        "template": built["template"],
        "ruta": ruta_tscn,
        "saved": saved_ok,
        "attached_path": attached_path,
    })


static func _t_pointer_selector_attach(bridge: Node, args: Dictionary) -> Dictionary:
    var parent := _resolve_parent(bridge, args)
    if parent == null:
        return _err("El nodo padre no existe: %s" % String(args.get("padre", "")))
    var node_name := String(args.get("nombre", "PointerSelector")).strip_edges()
    if node_name == "":
        node_name = "PointerSelector"

    var sel: Node = _PointerSelector.new()
    sel.name = node_name
    parent.add_child(sel)

    var cfg: Dictionary = (args.get("config", args) as Dictionary).duplicate(true)
    if cfg.has("origin") and cfg["origin"] is Dictionary:
        var od: Dictionary = cfg["origin"]
        cfg["origin"] = Vector2(float(od.get("x", 0.0)), float(od.get("y", 0.0)))
    if cfg.has("cell_size") and cfg["cell_size"] is Dictionary:
        var cd: Dictionary = cfg["cell_size"]
        cfg["cell_size"] = Vector2(float(cd.get("x", 64.0)), float(cd.get("y", 64.0)))

    var res: Variant = sel.configure(cfg)
    if not bool(res.get("ok", false)):
        parent.remove_child(sel)
        sel.free()
        return _err(String(res.get("error", "Error configurando PointerSelector")), res)

    var test_pick_res: Variant = null
    if args.has("test_pick") and args.get("test_pick") is Dictionary:
        var tp: Dictionary = args["test_pick"]
        test_pick_res = sel.pick_at_screen_pos(Vector2(float(tp.get("x", 0.0)), float(tp.get("y", 0.0))))

    return _ok({
        "ruta": str(sel.get_path()),
        "mode": res.get("mode", "grid"),
        "cols": res.get("cols", 8),
        "rows": res.get("rows", 8),
        "test_pick": test_pick_res,
    })
