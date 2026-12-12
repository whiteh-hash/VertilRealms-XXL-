extends Node
## UnboundCore — Contenedor de los 6 Servicios Base universales (Capa 1).
## Independiente de cualquier módulo Opt-In opcional.

var flow: UnboundGameFlow = null
var save: UnboundSaveService = null
var events: UnboundEventBus = null
var input_router: UnboundInputRouter = null
var audio: UnboundAudioService = null
var quality: UnboundQualityService = null


func _ready() -> void:
    ensure_services()


func ensure_services() -> void:
    if flow == null:
        flow = UnboundGameFlow.new()
        flow.name = "GameFlow"
        add_child(flow)
    if save == null:
        save = UnboundSaveService.new()
        save.name = "SaveService"
        add_child(save)
    if events == null:
        events = UnboundEventBus.new()
        events.name = "EventBus"
        add_child(events)
    if input_router == null:
        input_router = UnboundInputRouter.new()
        input_router.name = "InputRouter"
        add_child(input_router)
    if audio == null:
        audio = UnboundAudioService.new()
        audio.name = "AudioService"
        add_child(audio)
        audio.ensure_default_buses()
    if quality == null:
        quality = UnboundQualityService.new()
        quality.name = "QualityService"
        add_child(quality)
