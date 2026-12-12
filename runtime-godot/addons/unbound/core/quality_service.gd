class_name UnboundQualityService
extends Node
## QualityService — Perfiles gráficos (low/medium/high) y adaptación por FPS.
## Parte de los 6 Servicios Base universales (Capa 1, CORE_CONTRACTS.md §6).

signal profile_changed(profile_id: String, settings: Dictionary)
signal quality_adapted(reason: String, new_profile: String, measured_fps: float)

const PROFILES := {
    "low": {
        "render_scale": 0.75,
        "msaa_3d": 0,
        "shadow_quality": 0,
        "target_fps": 30,
        "texture_max_size": 1024,
    },
    "medium": {
        "render_scale": 0.9,
        "msaa_3d": 0,
        "shadow_quality": 1,
        "target_fps": 30,
        "texture_max_size": 1024,
    },
    "high": {
        "render_scale": 1.0,
        "msaa_3d": 1,
        "shadow_quality": 2,
        "target_fps": 60,
        "texture_max_size": 2048,
    },
}

const SAMPLE_WINDOW := 5
const LOW_WINDOWS_TO_DEGRADE := 3

var _current_profile := "medium"
var _effective_settings: Dictionary = PROFILES["medium"].duplicate(true)
var _adaptive_enabled := false
var _adaptive_target_fps := 30.0
var _fps_samples: Array[float] = []
var _low_windows_count := 0


func apply_profile(profile_id: String, custom_overrides: Dictionary = {}) -> Dictionary:
    var pid := profile_id.strip_edges().to_lower()
    if not PROFILES.has(pid):
        return { "ok": false, "error": "Perfil de calidad desconocido: %s" % profile_id }

    var merged: Dictionary = (PROFILES[pid] as Dictionary).duplicate(true)
    if custom_overrides.has("render_scale"):
        merged["render_scale"] = clampf(float(custom_overrides["render_scale"]), 0.5, 1.5)
    if custom_overrides.has("msaa_3d"):
        merged["msaa_3d"] = clampi(int(custom_overrides["msaa_3d"]), 0, 3)
    if custom_overrides.has("shadow_quality"):
        merged["shadow_quality"] = clampi(int(custom_overrides["shadow_quality"]), 0, 3)
    if custom_overrides.has("target_fps"):
        merged["target_fps"] = clampi(int(custom_overrides["target_fps"]), 15, 120)
    if custom_overrides.has("texture_max_size"):
        merged["texture_max_size"] = clampi(int(custom_overrides["texture_max_size"]), 256, 4096)

    _current_profile = pid
    _effective_settings = merged
    _fps_samples.clear()
    _low_windows_count = 0

    _apply_to_engine(_effective_settings)
    profile_changed.emit(_current_profile, _effective_settings.duplicate(true))
    return {
        "ok": true,
        "error": null,
        "profile": _current_profile,
        "settings": _effective_settings.duplicate(true),
    }


func set_adaptive_enabled(enabled: bool, target_fps: float = 30.0) -> void:
    _adaptive_enabled = enabled
    _adaptive_target_fps = maxf(15.0, target_fps)
    _fps_samples.clear()
    _low_windows_count = 0


func record_fps_sample(fps: float) -> Dictionary:
    _fps_samples.append(maxf(0.0, fps))
    if _fps_samples.size() > SAMPLE_WINDOW:
        _fps_samples = _fps_samples.slice(_fps_samples.size() - SAMPLE_WINDOW)

    var avg := _compute_avg_fps()
    var adapted := false
    var new_profile := _current_profile

    if _adaptive_enabled and _fps_samples.size() == SAMPLE_WINDOW:
        if avg < (_adaptive_target_fps - 4.0):
            _low_windows_count += 1
        else:
            _low_windows_count = 0

        if _low_windows_count >= LOW_WINDOWS_TO_DEGRADE:
            var degraded := _next_lower_profile(_current_profile)
            if degraded != _current_profile:
                apply_profile(degraded)
                new_profile = degraded
                adapted = true
                quality_adapted.emit("fps_below_target", new_profile, avg)
            else:
                _low_windows_count = 0

    return {
        "ok": true,
        "adapted": adapted,
        "profile": new_profile,
        "avg_fps": avg,
        "samples": _fps_samples.size(),
        "low_windows": _low_windows_count,
    }


func get_current_profile() -> String:
    return _current_profile


func get_effective_settings() -> Dictionary:
    return _effective_settings.duplicate(true)


func is_adaptive_enabled() -> bool:
    return _adaptive_enabled


func _compute_avg_fps() -> float:
    if _fps_samples.is_empty():
        return 0.0
    var total := 0.0
    for s in _fps_samples:
        total += s
    return total / float(_fps_samples.size())


func _next_lower_profile(current: String) -> String:
    match current:
        "high":
            return "medium"
        "medium":
            return "low"
        _:
            return "low"


func _apply_to_engine(settings: Dictionary) -> void:
    Engine.max_fps = int(settings.get("target_fps", 30))
    if is_inside_tree() and get_viewport() != null:
        var vp := get_viewport()
        vp.scaling_3d_scale = float(settings.get("render_scale", 0.9))
        vp.msaa_3d = int(settings.get("msaa_3d", 0)) as Viewport.MSAA
