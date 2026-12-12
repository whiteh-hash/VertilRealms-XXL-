extends Node
## Pruebas headless independientes para UnboundQualityService (CORE_CONTRACTS.md §6).

var _checks := 0
var _failures := 0
var _details: Array = []


func _ready() -> void:
    if get_tree().current_scene == self:
        await get_tree().process_frame
        var report := await run_all(self)
        print("REPORTE_QUALITY_SERVICE_JSON:" + JSON.stringify(report))
        print("SUITE_QUALITY_SERVICE: %d pruebas, %d fallos" % [report["pruebas"], report["fallos"]])
        get_tree().quit(1 if int(report["fallos"]) > 0 else 0)


func _check(name: String, cond: bool, detail: String = "") -> void:
    _checks += 1
    if cond:
        print("  OK  [QualityService] ", name)
    else:
        _failures += 1
        _details.append({ "prueba": name, "detalle": detail })
        printerr("  FALLO  [QualityService] ", name, " — ", detail)


func run_all(host: Node) -> Dictionary:
    _checks = 0
    _failures = 0
    _details.clear()

    var quality := UnboundQualityService.new()
    quality.name = "IsolatedQualityService"
    host.add_child(quality)

    var profile_events: Array = []
    var adapted_events: Array = []
    quality.profile_changed.connect(func(pid: String, settings: Dictionary):
        profile_events.append(pid))
    quality.quality_adapted.connect(func(reason: String, new_prof: String, fps: float):
        adapted_events.append({ "reason": reason, "profile": new_prof, "fps": fps }))

    var r_bad := quality.apply_profile("ultra_mega")
    _check("rechaza perfil desconocido", r_bad.get("ok", true) == false)

    var r_high := quality.apply_profile("high")
    _check("apply_profile high aplica ajustes esperados",
        r_high.get("ok", false)
        and quality.get_current_profile() == "high"
        and is_equal_approx(float(quality.get_effective_settings()["render_scale"]), 1.0)
        and Engine.max_fps == 60)

    var r_ov := quality.apply_profile("medium", { "render_scale": 0.82, "target_fps": 30 })
    _check("apply_profile permite custom_overrides seguros",
        r_ov.get("ok", false)
        and is_equal_approx(float(quality.get_effective_settings()["render_scale"]), 0.82)
        and Engine.max_fps == 30)

    # Adaptación determinista por ventanas de FPS bajos: high -> medium -> low
    quality.apply_profile("high")
    quality.set_adaptive_enabled(true, 30.0)
    _check("is_adaptive_enabled refleja estado activado", quality.is_adaptive_enabled() == true)

    # Alimentar muestras saludables primero (no debe degradar)
    for _i in range(6):
        quality.record_fps_sample(31.0)
    _check("muestras saludables (>=30 FPS) no degradan el perfil",
        quality.get_current_profile() == "high" and adapted_events.is_empty())

    # Alimentar muestras bajas (< 26 FPS) para disparar ventana consecutiva de degradación high -> medium
    var degraded_step1 := false
    for _i in range(UnboundQualityService.SAMPLE_WINDOW + UnboundQualityService.LOW_WINDOWS_TO_DEGRADE):
        var res := quality.record_fps_sample(20.0)
        if bool(res.get("adapted", false)):
            degraded_step1 = true
            break
    _check("degradación determinista high -> medium tras ventanas bajas",
        degraded_step1 and quality.get_current_profile() == "medium" and adapted_events.size() == 1)

    # Segunda caída degrada medium -> low
    var degraded_step2 := false
    for _i in range(UnboundQualityService.SAMPLE_WINDOW + UnboundQualityService.LOW_WINDOWS_TO_DEGRADE):
        var res := quality.record_fps_sample(18.0)
        if bool(res.get("adapted", false)):
            degraded_step2 = true
            break
    _check("segunda degradación medium -> low y emite quality_adapted",
        degraded_step2 and quality.get_current_profile() == "low" and adapted_events.size() == 2)

    # Restaurar Engine.max_fps por limpieza
    Engine.max_fps = 0
    quality.free()
    await host.get_tree().process_frame
    return { "servicio": "QualityService", "pruebas": _checks, "fallos": _failures, "detalle": _details }
