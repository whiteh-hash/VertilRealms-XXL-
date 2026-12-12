class_name UnboundSpatialAudioFx
extends RefCounted
## SpatialAudioFx (Fase 2 Opt-In + Universal Runtime Audio)
## Audio posicional 2D/3D/Global y carga real de WAV/OGG/MP3 desde user:// o res://.


static func load_audio_stream_runtime(stream_path: String) -> Dictionary:
    var clean := stream_path.strip_edges()
    if clean == "":
        return { "ok": false, "error": "Ruta de audio vacía" }
    if not (clean.begins_with("res://") or clean.begins_with("user://")):
        return { "ok": false, "error": "Ruta de audio inválida: %s" % clean }
    if not ResourceLoader.exists(clean) and not FileAccess.file_exists(clean):
        return { "ok": false, "error": "El archivo de audio no existe: %s" % clean }

    if ResourceLoader.exists(clean):
        var loaded := load(clean) as AudioStream
        if loaded != null:
            return {
                "ok": true,
                "stream": loaded,
                "format": clean.get_extension().to_lower(),
                "length_sec": loaded.get_length(),
            }

    var ext := clean.get_extension().to_lower()
    match ext:
        "ogg":
            if ClassDB.class_exists("AudioStreamOggVorbis"):
                var ogg: AudioStream = AudioStreamOggVorbis.load_from_file(clean)
                if ogg != null:
                    return {
                        "ok": true,
                        "stream": ogg,
                        "format": "ogg",
                        "length_sec": ogg.get_length(),
                    }
            return { "ok": false, "error": "No se pudo decodificar Ogg Vorbis desde: %s" % clean }
        "mp3":
            var mp3_bytes := FileAccess.get_file_as_bytes(clean)
            if mp3_bytes.is_empty():
                return { "ok": false, "error": "Archivo MP3 vacío o ilegible: %s" % clean }
            var mp3 := AudioStreamMP3.new()
            mp3.data = mp3_bytes
            return {
                "ok": true,
                "stream": mp3,
                "format": "mp3",
                "length_sec": mp3.get_length(),
            }
        "wav":
            return _parse_wav_bytes(FileAccess.get_file_as_bytes(clean), clean)
        _:
            var fallback := load(clean) as AudioStream
            if fallback != null:
                return {
                    "ok": true,
                    "stream": fallback,
                    "format": ext,
                    "length_sec": fallback.get_length(),
                }
            return { "ok": false, "error": "Formato de audio no soportado en runtime: %s" % ext }


static func _parse_wav_bytes(bytes: PackedByteArray, path: String) -> Dictionary:
    if bytes.size() < 44:
        return { "ok": false, "error": "Archivo WAV incompleto (<44 bytes): %s" % path }
    if bytes.slice(0, 4).get_string_from_ascii() != "RIFF" or bytes.slice(8, 12).get_string_from_ascii() != "WAVE":
        return { "ok": false, "error": "Cabecera RIFF/WAVE inválida: %s" % path }

    var audio_fmt := 1
    var channels := 1
    var sample_rate := 44100
    var bits_per_sample := 16
    var pcm_data := PackedByteArray()
    var pos := 12

    while pos + 8 <= bytes.size():
        var chunk_id := bytes.slice(pos, pos + 4).get_string_from_ascii()
        var chunk_size := bytes.decode_u32(pos + 4)
        pos += 8
        if chunk_id == "fmt " and pos + 16 <= bytes.size():
            audio_fmt = bytes.decode_u16(pos)
            channels = bytes.decode_u16(pos + 2)
            sample_rate = int(bytes.decode_u32(pos + 4))
            bits_per_sample = bytes.decode_u16(pos + 14)
        elif chunk_id == "data":
            var end_pos := mini(bytes.size(), pos + int(chunk_size))
            pcm_data = bytes.slice(pos, end_pos)
            break
        pos += int(chunk_size)
        if chunk_size % 2 == 1:
            pos += 1

    if pcm_data.is_empty():
        return { "ok": false, "error": "WAV sin chunk 'data' válido: %s" % path }
    if audio_fmt != 1:
        return { "ok": false, "error": "Solo WAV PCM sin comprimir (fmt=1); recibido fmt=%d" % audio_fmt }

    var wav := AudioStreamWAV.new()
    wav.mix_rate = maxi(8000, sample_rate)
    wav.stereo = channels >= 2
    match bits_per_sample:
        8:
            wav.format = AudioStreamWAV.FORMAT_8_BITS
        16:
            wav.format = AudioStreamWAV.FORMAT_16_BITS
        _:
            return { "ok": false, "error": "WAV con bits_per_sample no soportado (%d; usa 8 o 16 bits)" % bits_per_sample }
    wav.data = pcm_data

    return {
        "ok": true,
        "stream": wav,
        "format": "wav",
        "mix_rate": wav.mix_rate,
        "stereo": wav.stereo,
        "bits_per_sample": bits_per_sample,
        "length_sec": wav.get_length(),
    }


static func create_or_update_spatial(parent: Node, name_str: String, dimension: String, cfg: Dictionary, pos: Variant) -> Dictionary:
    var dim := dimension.strip_edges().to_lower()
    if dim != "2d" and dim != "3d" and dim != "global":
        return { "ok": false, "error": "dimension debe ser '2d', '3d' o 'global': %s" % dimension }

    var bus := String(cfg.get("bus", "SFX")).strip_edges()
    if AudioServer.get_bus_index(bus) == -1:
        return { "ok": false, "error": "Bus de audio inexistente: %s" % bus }

    var stream: AudioStream = null
    var stream_meta := {}
    var stream_path := String(cfg.get("stream_path", "")).strip_edges()
    if stream_path != "":
        var loaded := load_audio_stream_runtime(stream_path)
        if not bool(loaded.get("ok", false)):
            return loaded
        stream = loaded["stream"] as AudioStream
        stream_meta = loaded
    elif bool(cfg.get("synthetic_tone", false)):
        var gen := AudioStreamGenerator.new()
        gen.mix_rate = 22050.0
        gen.buffer_length = 0.2
        stream = gen

    var vol_db := clampf(float(cfg.get("volume_db", 0.0)), -80.0, 24.0)
    var autoplay_now := bool(cfg.get("autoplay_now", false))

    if dim == "global":
        var existing_g := parent.get_node_or_null(NodePath(name_str)) as AudioStreamPlayer
        var pg := existing_g if existing_g != null else AudioStreamPlayer.new()
        if existing_g == null:
            pg.name = name_str
            parent.add_child(pg)
        pg.bus = bus
        pg.volume_db = vol_db
        if stream != null:
            pg.stream = stream
        if autoplay_now and pg.stream != null:
            pg.play()
        return {
            "ok": true,
            "ruta": str(pg.get_path()),
            "dimension": "global",
            "bus": String(pg.bus),
            "playing": pg.playing,
            "has_stream": pg.stream != null,
            "length_sec": stream_meta.get("length_sec", pg.stream.get_length() if pg.stream != null else 0.0),
        }
    elif dim == "2d":
        var existing2 := parent.get_node_or_null(NodePath(name_str)) as AudioStreamPlayer2D
        var p2 := existing2 if existing2 != null else AudioStreamPlayer2D.new()
        if existing2 == null:
            p2.name = name_str
            parent.add_child(p2)
        p2.bus = bus
        p2.volume_db = vol_db
        if cfg.has("max_distance"):
            p2.max_distance = maxf(1.0, float(cfg["max_distance"]))
        if pos is Vector2:
            p2.position = pos
        if stream != null:
            p2.stream = stream
        if autoplay_now and p2.stream != null:
            p2.play()
        return {
            "ok": true,
            "ruta": str(p2.get_path()),
            "dimension": "2d",
            "bus": String(p2.bus),
            "playing": p2.playing,
            "has_stream": p2.stream != null,
            "length_sec": stream_meta.get("length_sec", p2.stream.get_length() if p2.stream != null else 0.0),
        }
    else:
        var existing3 := parent.get_node_or_null(NodePath(name_str)) as AudioStreamPlayer3D
        var p3 := existing3 if existing3 != null else AudioStreamPlayer3D.new()
        if existing3 == null:
            p3.name = name_str
            parent.add_child(p3)
        p3.bus = bus
        p3.volume_db = vol_db
        if cfg.has("max_distance"):
            p3.max_distance = maxf(0.0, float(cfg["max_distance"]))
        if pos is Vector3:
            p3.position = pos
        if stream != null:
            p3.stream = stream
        if autoplay_now and p3.stream != null:
            p3.play()
        return {
            "ok": true,
            "ruta": str(p3.get_path()),
            "dimension": "3d",
            "bus": String(p3.bus),
            "playing": p3.playing,
            "has_stream": p3.stream != null,
            "length_sec": stream_meta.get("length_sec", p3.stream.get_length() if p3.stream != null else 0.0),
        }


static func attach_sfx_on_signal(emitter: Node, signal_name: String, cfg: Dictionary) -> Dictionary:
    if emitter == null:
        return { "ok": false, "error": "El nodo emisor no existe" }
    var sig := signal_name.strip_edges()
    if sig == "" or not emitter.has_signal(sig):
        return { "ok": false, "error": "La señal '%s' no existe en %s" % [sig, emitter.name] }

    var bus := String(cfg.get("bus", "SFX")).strip_edges()
    if AudioServer.get_bus_index(bus) == -1:
        return { "ok": false, "error": "Bus de audio inexistente: %s" % bus }

    var player_name := String(cfg.get("nombre", "Sfx_%s" % sig)).strip_edges()
    var dim := String(cfg.get("dimension", "global")).strip_edges().to_lower()
    var player: Node = emitter.get_node_or_null(NodePath(player_name))
    if player == null:
        match dim:
            "2d":
                player = AudioStreamPlayer2D.new()
            "3d":
                player = AudioStreamPlayer3D.new()
            _:
                player = AudioStreamPlayer.new()
        player.name = player_name
        emitter.add_child(player)

    player.set("bus", bus)
    player.set("volume_db", clampf(float(cfg.get("volume_db", 0.0)), -80.0, 24.0))

    var stream_path := String(cfg.get("stream_path", "")).strip_edges()
    if stream_path != "":
        var loaded := load_audio_stream_runtime(stream_path)
        if not bool(loaded.get("ok", false)):
            return loaded
        player.set("stream", loaded["stream"])
    elif bool(cfg.get("synthetic_tone", false)):
        var gen := AudioStreamGenerator.new()
        gen.mix_rate = 22050.0
        gen.buffer_length = 0.15
        player.set("stream", gen)

    var sig_args := _signal_arg_count(emitter, sig)
    var cb := Callable(player, "play")
    if sig_args > 0:
        cb = cb.unbind(sig_args)
    if not emitter.is_connected(sig, cb):
        var err := emitter.connect(sig, cb)
        if err != OK:
            return { "ok": false, "error": "Error conectando señal '%s': %s" % [sig, error_string(err)] }

    var connected := false
    for c in emitter.get_signal_connection_list(sig):
        var ccb: Callable = c.get("callable")
        if ccb.get_object() == player:
            connected = true
            break

    if not connected:
        return { "ok": false, "error": "verify falló: conexión SFX no visible en get_signal_connection_list" }

    return {
        "ok": true,
        "emisor": str(emitter.get_path()),
        "senal": sig,
        "player_path": str(player.get_path()),
        "dimension": dim,
        "bus": bus,
    }


static func _signal_arg_count(obj: Object, sig: String) -> int:
    for s in obj.get_signal_list():
        if String(s.get("name", "")) == sig:
            var args: Variant = s.get("args", [])
            return (args as Array).size() if args is Array else 0
    return 0
