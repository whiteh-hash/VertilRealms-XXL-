class_name UnboundUiTemplates
extends RefCounted
## UiTemplates (Opt-In) — Generador data-driven de pantallas base opcionales
## (menu, pause, options, credits, hud) conectables a UnboundCore.
## Capa 2 / Módulo Opt-In (§3.2 PUENTE.md): opcional y agnóstico al género.

const TEMPLATES := ["menu", "pause", "options", "credits", "hud"]
const MIN_TOUCH_HEIGHT := 48.0


static func build_template(template_id: String, config: Dictionary = {}, core: Node = null) -> Dictionary:
    var tid := template_id.strip_edges().to_lower()
    if not TEMPLATES.has(tid):
        return { "ok": false, "error": "Plantilla UI desconocida: %s" % template_id }

    var root := CanvasLayer.new()
    root.name = String(config.get("name", "Ui_%s" % tid.capitalize()))
    root.layer = int(config.get("layer", 10))

    match tid:
        "menu":
            _build_menu(root, config, core)
        "pause":
            _build_pause(root, config, core)
        "options":
            _build_options(root, config, core)
        "credits":
            _build_credits(root, config, core)
        "hud":
            _build_hud(root, config, core)

    return {
        "ok": true,
        "template": tid,
        "node": root,
    }


static func _make_center_box(parent: CanvasLayer, title_text: String) -> VBoxContainer:
    var bg := ColorRect.new()
    bg.name = "Backdrop"
    bg.set_anchors_preset(Control.PRESET_FULL_RECT)
    bg.color = Color(0.07, 0.09, 0.14, 0.88)
    parent.add_child(bg)

    var center := CenterContainer.new()
    center.name = "Center"
    center.set_anchors_preset(Control.PRESET_FULL_RECT)
    parent.add_child(center)

    var vbox := VBoxContainer.new()
    vbox.name = "Box"
    vbox.custom_minimum_size = Vector2(360.0, 0.0)
    vbox.add_theme_constant_override("separation", 12)
    center.add_child(vbox)

    var title := Label.new()
    title.name = "Title"
    title.text = title_text
    title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    vbox.add_child(title)
    return vbox


static func _build_menu(root: CanvasLayer, config: Dictionary, core: Node) -> void:
    var vbox := _make_center_box(root, String(config.get("title", "Unbound Game")))
    var items: Variant = config.get("actions", [
        { "label": "Start", "flow_trigger": "start" },
        { "label": "Options", "flow_trigger": "options" },
    ])
    if items is Array:
        var idx := 0
        for raw in (items as Array):
            if not (raw is Dictionary):
                continue
            var item := raw as Dictionary
            var btn := Button.new()
            btn.name = "Action_%d" % idx
            btn.text = String(item.get("label", "Action"))
            btn.custom_minimum_size = Vector2(220.0, MIN_TOUCH_HEIGHT)
            var trig := String(item.get("flow_trigger", ""))
            var target_state := String(item.get("flow_state", ""))
            var event_name := String(item.get("event", ""))
            btn.pressed.connect(func():
                if core != null:
                    var flow := core.get("flow") as UnboundGameFlow
                    var bus := core.get("events") as UnboundEventBus
                    if trig != "" and flow != null:
                        flow.trigger(trig)
                    elif target_state != "" and flow != null:
                        flow.go_to(target_state)
                    if event_name != "" and bus != null:
                        bus.emit_event(event_name, { "source": "menu" }))
            vbox.add_child(btn)
            idx += 1


static func _build_pause(root: CanvasLayer, config: Dictionary, core: Node) -> void:
    root.process_mode = Node.PROCESS_MODE_WHEN_PAUSED
    var vbox := _make_center_box(root, String(config.get("title", "Paused")))
    var resume_btn := Button.new()
    resume_btn.name = "ResumeButton"
    resume_btn.text = String(config.get("resume_label", "Resume"))
    resume_btn.custom_minimum_size = Vector2(220.0, MIN_TOUCH_HEIGHT)
    var resume_trig := String(config.get("resume_trigger", "resume"))
    resume_btn.pressed.connect(func():
        if core != null:
            var flow := core.get("flow") as UnboundGameFlow
            if flow != null:
                flow.trigger(resume_trig))
    vbox.add_child(resume_btn)

    var quit_btn := Button.new()
    quit_btn.name = "BackButton"
    quit_btn.text = String(config.get("back_label", "Back"))
    quit_btn.custom_minimum_size = Vector2(220.0, MIN_TOUCH_HEIGHT)
    var back_trig := String(config.get("back_trigger", "back_to_menu"))
    quit_btn.pressed.connect(func():
        if core != null:
            var flow := core.get("flow") as UnboundGameFlow
            if flow != null:
                flow.trigger(back_trig))
    vbox.add_child(quit_btn)


static func _build_options(root: CanvasLayer, config: Dictionary, core: Node) -> void:
    var vbox := _make_center_box(root, String(config.get("title", "Options")))

    var master_lbl := Label.new()
    master_lbl.name = "MasterVolumeLabel"
    master_lbl.text = "Master Volume"
    vbox.add_child(master_lbl)

    var master_slider := HSlider.new()
    master_slider.name = "MasterVolumeSlider"
    master_slider.min_value = 0.0
    master_slider.max_value = 1.0
    master_slider.step = 0.05
    master_slider.value = 1.0
    master_slider.custom_minimum_size = Vector2(260.0, MIN_TOUCH_HEIGHT)
    master_slider.value_changed.connect(func(v: float):
        if core != null:
            var audio := core.get("audio") as UnboundAudioService
            if audio != null:
                audio.set_bus_volume("Master", v))
    vbox.add_child(master_slider)

    var quality_row := HBoxContainer.new()
    quality_row.name = "QualityRow"
    quality_row.add_theme_constant_override("separation", 8)
    vbox.add_child(quality_row)

    for prof in ["low", "medium", "high"]:
        var qbtn := Button.new()
        qbtn.name = "Quality_%s" % prof
        qbtn.text = prof.capitalize()
        qbtn.custom_minimum_size = Vector2(100.0, MIN_TOUCH_HEIGHT)
        var pid := String(prof)
        qbtn.pressed.connect(func():
            if core != null:
                var quality := core.get("quality") as UnboundQualityService
                if quality != null:
                    quality.apply_profile(pid))
        quality_row.add_child(qbtn)


static func _build_credits(root: CanvasLayer, config: Dictionary, _core: Node) -> void:
    var vbox := _make_center_box(root, String(config.get("title", "Credits")))
    var entries: Array = []
    if config.has("entries") and config["entries"] is Array:
        entries = config["entries"]
    if entries.is_empty():
        entries = [
            "Engine: Godot Engine (MIT License)",
            "Runtime Core: Unbound Studio Modules (MIT License)",
        ]
    var idx := 0
    for line in entries:
        var lbl := Label.new()
        lbl.name = "Credit_%d" % idx
        lbl.text = String(line)
        lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        vbox.add_child(lbl)
        idx += 1


static func _build_hud(root: CanvasLayer, config: Dictionary, _core: Node) -> void:
    var margin := MarginContainer.new()
    margin.name = "HudMargin"
    margin.set_anchors_preset(Control.PRESET_TOP_WIDE)
    margin.add_theme_constant_override("margin_left", 20)
    margin.add_theme_constant_override("margin_top", 20)
    margin.add_theme_constant_override("margin_right", 20)
    root.add_child(margin)

    var row := HBoxContainer.new()
    row.name = "HudItems"
    row.add_theme_constant_override("separation", 24)
    margin.add_child(row)

    var bindings: Variant = config.get("items", [{ "id": "status", "label": "Status", "initial": "-" }])
    if bindings is Array:
        for raw in (bindings as Array):
            if not (raw is Dictionary):
                continue
            var item := raw as Dictionary
            var item_id := String(item.get("id", "item"))
            var lbl := Label.new()
            lbl.name = "Hud_%s" % item_id
            var prefix := String(item.get("label", item_id))
            var initial := String(item.get("initial", "0"))
            lbl.text = "%s: %s" % [prefix, initial]
            row.add_child(lbl)
