class_name UnboundAudioService
extends Node
## AudioService — Gestión agnóstica de buses de audio, volúmenes y pool seguro.
## Parte de los 6 Servicios Base universales (Capa 1, CORE_CONTRACTS.md §5).

signal bus_volume_changed(bus_name: String, linear_volume: float, muted: bool)
signal sound_played(channel: String, stream_path: String)

const DEFAULT_BUSES: PackedStringArray = ["Master", "Music", "SFX", "UI"]
const POOL_SIZE := 8
const MIN_DB := -80.0

var _players: Array[AudioStreamPlayer] = []
var _pool_cursor := 0
var _linear_volumes: Dictionary = {} # bus_name -> float


func _ready() -> void:
    ensure_default_buses()


func ensure_default_buses() -> Array:
    var out: Array = []
    for bus_name in DEFAULT_BUSES:
        var idx := AudioServer.get_bus_index(bus_name)
        if idx == -1 and bus_name != "Master":
            AudioServer.add_bus()
            idx = AudioServer.bus_count - 1
            AudioServer.set_bus_name(idx, bus_name)
            AudioServer.set_bus_send(idx, "Master")
        if idx != -1:
            if not _linear_volumes.has(bus_name):
                var db := AudioServer.get_bus_volume_db(idx)
                _linear_volumes[bus_name] = clampf(db_to_linear(db), 0.0, 1.0)
            out.append(bus_name)
    return out


func set_bus_volume(bus_name: String, linear_volume: float) -> Dictionary:
    var bname := bus_name.strip_edges()
    var idx := AudioServer.get_bus_index(bname)
    if idx == -1:
        return { "ok": false, "error": "Bus de audio inexistente: %s" % bname }

    var clamped := clampf(linear_volume, 0.0, 1.0)
    var db := linear_to_db(clamped) if clamped > 0.0001 else MIN_DB
    AudioServer.set_bus_volume_db(idx, db)
    _linear_volumes[bname] = clamped
    var muted := AudioServer.is_bus_mute(idx)
    bus_volume_changed.emit(bname, clamped, muted)
    return {
        "ok": true,
        "error": null,
        "bus": bname,
        "linear_volume": clamped,
        "db": db,
        "muted": muted,
    }


func get_bus_volume(bus_name: String) -> float:
    var bname := bus_name.strip_edges()
    var idx := AudioServer.get_bus_index(bname)
    if idx == -1:
        return -1.0
    if _linear_volumes.has(bname):
        return float(_linear_volumes[bname])
    var db := AudioServer.get_bus_volume_db(idx)
    if db <= MIN_DB + 0.01:
        return 0.0
    return clampf(db_to_linear(db), 0.0, 1.0)


func set_bus_muted(bus_name: String, muted: bool) -> Dictionary:
    var bname := bus_name.strip_edges()
    var idx := AudioServer.get_bus_index(bname)
    if idx == -1:
        return { "ok": false, "error": "Bus de audio inexistente: %s" % bname }
    AudioServer.set_bus_mute(idx, muted)
    var lin := get_bus_volume(bname)
    bus_volume_changed.emit(bname, lin, muted)
    return {
        "ok": true,
        "error": null,
        "bus": bname,
        "muted": muted,
        "linear_volume": lin,
    }


func is_bus_muted(bus_name: String) -> bool:
    var idx := AudioServer.get_bus_index(bus_name.strip_edges())
    if idx == -1:
        return false
    return AudioServer.is_bus_mute(idx)


func play_ui_or_music(stream: AudioStream, bus_name: String = "SFX", volume_db: float = 0.0) -> Dictionary:
    if stream == null:
        return { "ok": false, "error": "stream es null" }
    var bname := bus_name.strip_edges()
    if AudioServer.get_bus_index(bname) == -1:
        return { "ok": false, "error": "Bus de audio inexistente: %s" % bname }

    var player := _acquire_player()
    player.stream = stream
    player.bus = bname
    player.volume_db = clampf(volume_db, MIN_DB, 24.0)
    player.play()
    var spath := String(stream.resource_path)
    sound_played.emit(bname, spath)
    return {
        "ok": true,
        "error": null,
        "bus": bname,
        "stream_path": spath,
    }


func play_from_path(stream_path: String, bus_name: String = "SFX", volume_db: float = 0.0) -> Dictionary:
    var spath := stream_path.strip_edges()
    if spath == "" or not (spath.begins_with("res://") or spath.begins_with("user://")):
        return { "ok": false, "error": "Ruta de audio inválida (solo res:// o user://): %s" % spath }
    if not ResourceLoader.exists(spath) and not FileAccess.file_exists(spath):
        return { "ok": false, "error": "Recurso de audio no existe: %s" % spath }
    var loaded: Resource = load(spath)
    var stream := loaded as AudioStream
    if stream == null:
        return { "ok": false, "error": "El recurso no es un AudioStream válido: %s" % spath }
    return play_ui_or_music(stream, bus_name, volume_db)


func stop_channel(bus_name: String = "") -> int:
    var bname := bus_name.strip_edges()
    var stopped := 0
    for player in _players:
        if is_instance_valid(player) and player.playing:
            if bname == "" or String(player.bus) == bname:
                player.stop()
                stopped += 1
    return stopped


func get_state() -> Dictionary:
    var buses: Dictionary = {}
    for i in range(AudioServer.bus_count):
        var bname := AudioServer.get_bus_name(i)
        buses[bname] = {
            "linear_volume": get_bus_volume(bname),
            "muted": AudioServer.is_bus_mute(i),
        }
    var active := 0
    for p in _players:
        if is_instance_valid(p) and p.playing:
            active += 1
    return {
        "buses": buses,
        "pool_size": _players.size(),
        "active_players": active,
    }


func _acquire_player() -> AudioStreamPlayer:
    if _players.size() < POOL_SIZE:
        var p := AudioStreamPlayer.new()
        p.name = "PoolPlayer_%d" % _players.size()
        add_child(p)
        _players.append(p)
        return p
    for p in _players:
        if is_instance_valid(p) and not p.playing:
            return p
    var chosen := _players[_pool_cursor % _players.size()]
    _pool_cursor += 1
    chosen.stop()
    return chosen
