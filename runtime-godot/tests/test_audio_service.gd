extends Node
## Pruebas headless independientes para UnboundAudioService (CORE_CONTRACTS.md §5).

var _checks := 0
var _failures := 0
var _details: Array = []


func _ready() -> void:
    if get_tree().current_scene == self:
        await get_tree().process_frame
        var report := await run_all(self)
        print("REPORTE_AUDIO_SERVICE_JSON:" + JSON.stringify(report))
        print("SUITE_AUDIO_SERVICE: %d pruebas, %d fallos" % [report["pruebas"], report["fallos"]])
        get_tree().quit(1 if int(report["fallos"]) > 0 else 0)


func _check(name: String, cond: bool, detail: String = "") -> void:
    _checks += 1
    if cond:
        print("  OK  [AudioService] ", name)
    else:
        _failures += 1
        _details.append({ "prueba": name, "detalle": detail })
        printerr("  FALLO  [AudioService] ", name, " — ", detail)


func run_all(host: Node) -> Dictionary:
    _checks = 0
    _failures = 0
    _details.clear()

    var audio := UnboundAudioService.new()
    audio.name = "IsolatedAudioService"
    host.add_child(audio)

    var vol_signals: Array = []
    var play_signals: Array = []
    audio.bus_volume_changed.connect(func(b: String, lin: float, muted: bool):
        vol_signals.append({ "bus": b, "lin": lin, "muted": muted }))
    audio.sound_played.connect(func(ch: String, sp: String):
        play_signals.append({ "channel": ch, "path": sp }))

    var buses := audio.ensure_default_buses()
    _check("ensure_default_buses garantiza Master, Music, SFX, UI",
        buses == ["Master", "Music", "SFX", "UI"]
        and AudioServer.get_bus_index("Music") != -1
        and AudioServer.get_bus_index("SFX") != -1
        and AudioServer.get_bus_index("UI") != -1)

    var v_ok := audio.set_bus_volume("Music", 0.5)
    var v_zero := audio.set_bus_volume("SFX", 0.0)
    var v_bad := audio.set_bus_volume("BusFantasma", 0.5)
    _check("set_bus_volume/get_bus_volume funcionan con clamp seguro y rechazo de bus inválido",
        v_ok.get("ok", false) and is_equal_approx(audio.get_bus_volume("Music"), 0.5)
        and v_zero.get("ok", false) and is_equal_approx(audio.get_bus_volume("SFX"), 0.0)
        and v_bad.get("ok", true) == false)

    var m_ok := audio.set_bus_muted("UI", true)
    _check("set_bus_muted / is_bus_muted funcionan",
        m_ok.get("ok", false) and audio.is_bus_muted("UI") == true and vol_signals.size() >= 3)
    audio.set_bus_muted("UI", false)
    audio.set_bus_volume("SFX", 1.0)

    # Reproducción segura sin crashear en headless (usando AudioStreamGenerator sintético)
    var missing_res := audio.play_from_path("res://no_existe_audio.ogg", "SFX")
    _check("play_from_path rechaza ruta inexistente sin crash", missing_res.get("ok", true) == false)
    var outside_res := audio.play_from_path("/etc/passwd", "SFX")
    _check("play_from_path rechaza rutas fuera de res:// / user://", outside_res.get("ok", true) == false)

    var gen := AudioStreamGenerator.new()
    var p_ok := audio.play_ui_or_music(gen, "UI", -3.0)
    _check("play_ui_or_music reproduce AudioStream válido sobre bus UI en pool",
        p_ok.get("ok", false) and play_signals.size() == 1)

    audio.stop_channel("UI")
    var state := audio.get_state()
    _check("get_state expone buses y pool sin errores",
        state.get("buses", {}).has("Master") and int(state.get("pool_size", 0)) >= 1)

    audio.free()
    await host.get_tree().process_frame
    return { "servicio": "AudioService", "pruebas": _checks, "fallos": _failures, "detalle": _details }
