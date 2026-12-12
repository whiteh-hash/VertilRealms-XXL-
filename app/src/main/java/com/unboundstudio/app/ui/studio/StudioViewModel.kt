package com.unboundstudio.app.ui.studio

import android.media.MediaPlayer
import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.viewModelScope
import com.unboundstudio.app.agent.AgentEvent
import com.unboundstudio.app.agent.AgentOrchestrator
import com.unboundstudio.app.agent.AgentToolScope
import com.unboundstudio.app.agent.LlmConfig
import com.unboundstudio.app.agent.LlmProviderClient
import com.unboundstudio.app.agent.LlmProviderType
import com.unboundstudio.app.agent.LlmSettingsRepository
import com.unboundstudio.app.assets.AgentAssetBridgeGateway
import com.unboundstudio.app.assets.AssetCacheRepository
import com.unboundstudio.app.assets.AssetKind
import com.unboundstudio.app.assets.AssetLicensePolicy
import com.unboundstudio.app.assets.AssetPreviewRenderer
import com.unboundstudio.app.assets.AssetSource
import com.unboundstudio.app.assets.AssetStoreClient
import com.unboundstudio.app.assets.CatalogAsset
import com.unboundstudio.app.assets.CuratedMarketplaceCatalog
import com.unboundstudio.app.assets.ImportStatus
import com.unboundstudio.app.assets.ResourceCategory
import com.unboundstudio.app.assets.ResourceDimensions
import com.unboundstudio.app.assets.ResourceManifestEntry
import com.unboundstudio.app.assets.ResourceSubtype
import com.unboundstudio.app.bridge.BridgeGateway
import com.unboundstudio.app.bridge.GodotBridgeClient
import com.unboundstudio.app.projects.DesignDocument
import com.unboundstudio.app.projects.GameCameraPreset
import com.unboundstudio.app.projects.GameSheet
import com.unboundstudio.app.projects.ProjectCheckpoint
import com.unboundstudio.app.projects.ProjectJournal
import com.unboundstudio.app.projects.ProjectRepository
import com.unboundstudio.app.projects.StudioProject
import java.io.File
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicLong
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject

class StudioViewModel(
    private val cliente: BridgeGateway,
    private val puenteListo: () -> Boolean,
    private val settingsStore: LlmSettingsRepository? = null,
    private val llmClient: LlmProviderClient = LlmProviderClient(),
    private val projectStore: ProjectRepository? = null,
    private val assetCacheStore: AssetCacheRepository? = null,
    private val assetStoreClient: AssetStoreClient = AssetStoreClient(),
) : ViewModel() {

    private val _uiState = MutableStateFlow(StudioUiState())
    val uiState: StateFlow<StudioUiState> = _uiState.asStateFlow()
    private val chatIdCounter = AtomicLong(0L)
    private var agentJob: Job? = null
    private var lastLiveRefreshMs = 0L
    private var resumeCheckDone = false
    private val llmSaveMutex = Mutex()
    private val pendingLlmSaves = AtomicInteger(0)
    private val llmProviderDrafts = mutableMapOf<LlmProviderType, Pair<String, String>>()

    private var audioPreviewPlayer: MediaPlayer? = null

    init {
        observarConfigLlm()
        observarProyectos()
        observarAssetsCacheados()
        esperarArranqueYConectar()
    }

    override fun onCleared() {
        detenerAudioLocal()
        super.onCleared()
    }

    private fun observarAssetsCacheados() {
        val cache = assetCacheStore ?: return
        viewModelScope.launch {
            cache.cachedAssetsFlow.collect { cached ->
                _uiState.update { cur ->
                    val cachedById = cached.associateBy { it.id }
                    val refreshedResults = cur.assetResults.map { item ->
                        cachedById[item.id]?.let { c ->
                            item.copy(
                                isCached = c.isCached,
                                isFavorite = c.isFavorite,
                                godotEntryPath = c.godotEntryPath,
                                godotPbrMaps = c.godotPbrMaps,
                                cachedSizeBytes = c.cachedSizeBytes,
                                localPreviewPath = c.localPreviewPath.ifBlank { item.localPreviewPath },
                                previewSource = if (c.localPreviewPath.isNotBlank()) c.previewSource else item.previewSource,
                            )
                        } ?: item
                    }
                    cur.copy(cachedAssets = cached, assetResults = refreshedResults)
                }
            }
        }
        viewModelScope.launch {
            cache.licenseRecordsFlow.collect { licenses ->
                _uiState.update { it.copy(assetLicenses = licenses) }
            }
        }
        viewModelScope.launch {
            cache.manifestFlow.collect { manifest ->
                _uiState.update { it.copy(assetManifest = manifest) }
            }
        }
    }

    private fun observarProyectos() {
        val store = projectStore ?: return
        viewModelScope.launch {
            store.projectsFlow.collect { list ->
                _uiState.update { cur ->
                    val candidate = if (!resumeCheckDone) {
                        val activeId = cur.activeProjectId ?: store.activeProjectIdFlow.value
                        list.firstOrNull { it.id == activeId }?.takeIf {
                            it.journal.wasInterrupted ||
                                it.journal.pendingPrompt.isNotBlank() ||
                                it.checkpoints.isNotEmpty()
                        }
                    } else {
                        cur.resumePromptProject
                    }
                    if (!resumeCheckDone && list.isNotEmpty()) {
                        resumeCheckDone = true
                    }
                    cur.copy(
                        projects = list,
                        resumePromptProject = candidate,
                    )
                }
            }
        }
        viewModelScope.launch {
            store.activeProjectIdFlow.collect { activeId ->
                _uiState.update { it.copy(activeProjectId = activeId) }
            }
        }
    }

    private fun observarConfigLlm() {
        val store = settingsStore ?: return
        viewModelScope.launch {
            store.configFlow.collect { cfg ->
                if (pendingLlmSaves.get() == 0 && cfg != _uiState.value.llmConfig) {
                    _uiState.update { it.copy(llmConfig = cfg) }
                }
            }
        }
    }

    private fun esperarArranqueYConectar() {
        viewModelScope.launch {
            while (!puenteListo()) {
                delay(200)
            }
            val resp = withContext(Dispatchers.IO) { cliente.ping("estudio") }
            if (resp.ok) {
                val ev = resp.evidencia
                _uiState.update {
                    it.copy(
                        motorConectado = true,
                        estadoMotor = "Godot ${ev?.optString("motor", "4.8")} · ${"%.1f".format(resp.latenciaMs)} ms",
                        versionMotor = ev?.optString("motor", "4.8-stable") ?: "4.8-stable",
                        versionPuente = ev?.optString("version_puente", "1.0.1") ?: "1.0.1",
                        latenciaMs = resp.latenciaMs,
                    )
                }
                registrarLog("ping", true, "Conectado a Godot ${ev?.optString("motor", "4.8")}", resp.latenciaMs)
                refrescarArbolEscena()
            } else {
                _uiState.update {
                    it.copy(
                        motorConectado = false,
                        estadoMotor = "Error de puente: ${resp.error}",
                    )
                }
                registrarLog("ping", false, resp.error ?: "Error de conexión", resp.latenciaMs)
            }
        }
    }

    fun selectTab(tab: StudioTab) {
        _uiState.update { it.copy(activeTab = tab, immersiveMode = false) }
        if (tab == StudioTab.ESTUDIO && _uiState.value.motorConectado) {
            refrescarArbolEscena()
        }
    }

    /**
     * Cambia el estado del panel sin reiniciar ni alterar el viewport vivo de Godot.
     */
    fun setPanelState(panelState: StudioPanelState) {
        _uiState.update { it.copy(panelState = panelState) }
    }

    fun stepPanelUp() {
        val next = when (_uiState.value.panelState) {
            StudioPanelState.OCULTO -> StudioPanelState.COMPACTO
            StudioPanelState.COMPACTO -> StudioPanelState.EXPANDIDO
            StudioPanelState.EXPANDIDO -> StudioPanelState.EXPANDIDO
        }
        setPanelState(next)
    }

    fun stepPanelDown() {
        val next = when (_uiState.value.panelState) {
            StudioPanelState.EXPANDIDO -> StudioPanelState.COMPACTO
            StudioPanelState.COMPACTO -> StudioPanelState.OCULTO
            StudioPanelState.OCULTO -> StudioPanelState.OCULTO
        }
        setPanelState(next)
    }

    fun selectWorkspaceSubTab(subTab: WorkspaceSubTab) {
        _uiState.update {
            it.copy(
                workspaceSubTab = subTab,
                panelState = StudioPanelState.EXPANDIDO,
            )
        }
        if (subTab == WorkspaceSubTab.ESCENA && _uiState.value.motorConectado) {
            refrescarArbolEscena()
        }
    }

    fun toggleAdvancedDirectTools() {
        _uiState.update { it.copy(showAdvancedDirectTools = !it.showAdvancedDirectTools) }
    }

    fun enfocarCamaraEstudio(ruta: String? = null) {
        if (!_uiState.value.motorConectado) return
        val cleanRuta = ruta?.trim()?.takeIf { it.isNotEmpty() }
        if (cleanRuta != null) {
            _uiState.update { it.copy(focusedNodePath = cleanRuta) }
        }
        viewModelScope.launch {
            val args = JSONObject()
                .put("accion", "focus")
                .put("source", "user")
            if (cleanRuta != null) args.put("ruta", cleanRuta)
            withContext(Dispatchers.IO) { cliente.llamar("studio_camera_control", args) }
        }
    }

    fun enfocarObjetoSeleccionado() {
        val target = _uiState.value.selectedNode?.ruta
            ?: _uiState.value.focusedNodePath
            ?: "/root/VertilSandbox"
        enfocarCamaraEstudio(target)
    }

    fun restablecerEncuadreEstudio() {
        if (!_uiState.value.motorConectado) return
        val target = _uiState.value.selectedNode?.ruta ?: _uiState.value.focusedNodePath
        _uiState.update { it.copy(cameraPreset = "perspective") }
        viewModelScope.launch {
            val args = JSONObject()
                .put("accion", "reset_framing")
                .put("source", "user")
            if (!target.isNullOrBlank()) args.put("ruta", target)
            withContext(Dispatchers.IO) { cliente.llamar("studio_camera_control", args) }
        }
    }

    fun volverVistaReferencia() {
        if (!_uiState.value.motorConectado) return
        _uiState.update { it.copy(cameraPreset = "perspective", studioGridVisible = true) }
        viewModelScope.launch {
            val args = JSONObject()
                .put("accion", "reference_view")
                .put("source", "user")
            withContext(Dispatchers.IO) { cliente.llamar("studio_camera_control", args) }
        }
    }

    fun recentrarObjetoEstudio() {
        if (!_uiState.value.motorConectado) return
        val target = _uiState.value.selectedNode?.ruta ?: _uiState.value.focusedNodePath
        viewModelScope.launch {
            val args = JSONObject()
                .put("accion", "recenter")
                .put("source", "user")
            if (!target.isNullOrBlank()) args.put("ruta", target)
            withContext(Dispatchers.IO) { cliente.llamar("studio_camera_control", args) }
        }
    }

    fun ciclarVistaCamara() {
        if (!_uiState.value.motorConectado) return
        val orden = listOf("perspective", "top", "front", "side")
        val actual = _uiState.value.cameraPreset
        val siguiente = orden[(orden.indexOf(actual) + 1) % orden.size]
        cambiarVistaCamara(siguiente)
    }

    fun cambiarVistaCamara(preset: String) {
        if (!_uiState.value.motorConectado) return
        _uiState.update { it.copy(cameraPreset = preset) }
        viewModelScope.launch {
            withContext(Dispatchers.IO) {
                cliente.llamar(
                    "studio_camera_control",
                    JSONObject().put("accion", "preset").put("vista", preset).put("source", "user"),
                )
            }
        }
    }

    fun alternarGrillaEstudio() {
        if (!_uiState.value.motorConectado) return
        val next = !_uiState.value.studioGridVisible
        _uiState.update { it.copy(studioGridVisible = next) }
        viewModelScope.launch {
            withContext(Dispatchers.IO) {
                cliente.llamar(
                    "studio_camera_control",
                    JSONObject().put("accion", "toggle_grid").put("visible", next),
                )
            }
        }
    }

    fun alternarModoCamara() {
        if (!_uiState.value.motorConectado) return
        val next = if (_uiState.value.cameraMode == "studio") "game" else "studio"
        _uiState.update { it.copy(cameraMode = next) }
        viewModelScope.launch {
            withContext(Dispatchers.IO) {
                cliente.llamar(
                    "studio_camera_control",
                    JSONObject().put("accion", "camera_mode").put("modo", next),
                )
            }
        }
    }

    /**
     * Activa o desactiva el modo inmersivo conservando la escena activa y el estado del panel.
     */
    fun setImmersiveMode(enabled: Boolean) {
        _uiState.update { it.copy(immersiveMode = enabled) }
    }

    fun updatePromptInput(prompt: String) {
        _uiState.update { it.copy(promptInput = prompt) }
    }

    fun selectLlmProvider(provider: LlmProviderType) {
        val prev = _uiState.value.llmConfig
        if (prev.provider == provider) return
        llmProviderDrafts[prev.provider] = prev.model to prev.baseUrl
        val savedDraft = llmProviderDrafts[provider]
        val nextModel = savedDraft?.first?.ifBlank { provider.defaultModel } ?: provider.defaultModel
        val nextBaseUrl = savedDraft?.second?.ifBlank { provider.defaultEndpoint } ?: provider.defaultEndpoint
        persistLlmConfig(
            prev.copy(
                provider = provider,
                model = nextModel,
                baseUrl = nextBaseUrl,
            ),
        )
    }

    fun updateLlmConfig(
        apiKey: String? = null,
        model: String? = null,
        baseUrl: String? = null,
        maxSteps: Int? = null,
        toolScope: AgentToolScope? = null,
        responseLanguage: String? = null,
        planBeforeBuild: Boolean? = null,
        userCountry: String? = null,
    ) {
        val prev = _uiState.value.llmConfig
        persistLlmConfig(
            prev.copy(
                apiKey = apiKey ?: prev.apiKey,
                model = model ?: prev.model,
                baseUrl = baseUrl ?: prev.baseUrl,
                maxSteps = maxSteps?.coerceIn(50, 500) ?: prev.maxSteps,
                toolScope = toolScope ?: prev.toolScope,
                responseLanguage = responseLanguage ?: prev.responseLanguage,
                planBeforeBuild = planBeforeBuild ?: prev.planBeforeBuild,
                userCountry = userCountry ?: prev.userCountry,
            ),
        )
    }

    private fun persistLlmConfig(next: LlmConfig) {
        llmProviderDrafts[next.provider] = next.model to next.baseUrl
        _uiState.update { it.copy(llmConfig = next, connectionTestResult = null) }
        val store = settingsStore ?: return
        pendingLlmSaves.incrementAndGet()
        viewModelScope.launch(Dispatchers.IO) {
            try {
                llmSaveMutex.withLock {
                    store.save(next)
                }
            } finally {
                pendingLlmSaves.decrementAndGet()
            }
        }
    }

    fun togglePlanBeforeBuild() {
        val next = !_uiState.value.llmConfig.planBeforeBuild
        updateLlmConfig(planBeforeBuild = next)
    }

    fun abrirDialogoFichaNuevoProyecto() {
        _uiState.update {
            it.copy(
                showProjectSheetDialog = true,
                editingProjectForSheet = null,
            )
        }
    }

    fun abrirDialogoEditarFicha(project: StudioProject) {
        _uiState.update {
            it.copy(
                showProjectSheetDialog = true,
                editingProjectForSheet = project,
            )
        }
    }

    fun cerrarDialogoFicha() {
        _uiState.update {
            it.copy(
                showProjectSheetDialog = false,
                editingProjectForSheet = null,
            )
        }
    }

    fun crearProyectoDesdeFicha(sheet: GameSheet, initialPrompt: String? = null) {
        val store = projectStore ?: return
        viewModelScope.launch {
            val created = withContext(Dispatchers.IO) {
                store.createProject(sheet)
            }
            _uiState.update {
                it.copy(
                    showProjectSheetDialog = false,
                    editingProjectForSheet = null,
                    activeTab = StudioTab.ESTUDIO,
                    resumePromptProject = null,
                    lastPromptStatus = "Proyecto activo: ${created.sheet.nombre}",
                )
            }
            aplicarFichaEnMotor(created.sheet, applyCameraPreset = false)
            val cleanPrompt = initialPrompt?.trim().orEmpty()
            if (cleanPrompt.isNotEmpty()) {
                _uiState.update {
                    it.copy(
                        promptInput = cleanPrompt,
                        panelState = StudioPanelState.EXPANDIDO,
                        workspaceSubTab = WorkspaceSubTab.PROMPT,
                    )
                }
                if (_uiState.value.llmConfig.isConfigured && _uiState.value.motorConectado) {
                    if (_uiState.value.llmConfig.planBeforeBuild) {
                        solicitarPlanAgente(cleanPrompt, created)
                    } else {
                        ejecutarAgenteIa(cleanPrompt, created.sheet, created.designDoc)
                    }
                }
            }
        }
    }

    fun actualizarFichaProyecto(projectId: String, sheet: GameSheet) {
        val store = projectStore ?: return
        val existing = _uiState.value.projects.firstOrNull { it.id == projectId } ?: return
        viewModelScope.launch {
            val updated = existing.copy(sheet = sheet)
            withContext(Dispatchers.IO) { store.updateProject(updated) }
            _uiState.update {
                it.copy(
                    showProjectSheetDialog = false,
                    editingProjectForSheet = null,
                    lastPromptStatus = "Ficha actualizada: ${sheet.nombre}",
                )
            }
            if (_uiState.value.activeProjectId == projectId) {
                aplicarFichaEnMotor(sheet, applyCameraPreset = existing.sheet.camara != sheet.camara)
            }
        }
    }

    fun abrirProyecto(projectId: String) {
        val store = projectStore ?: return
        val proj = _uiState.value.projects.firstOrNull { it.id == projectId } ?: return
        viewModelScope.launch {
            withContext(Dispatchers.IO) { store.setActiveProject(projectId) }
            _uiState.update {
                it.copy(
                    activeProjectId = projectId,
                    activeTab = StudioTab.ESTUDIO,
                    resumePromptProject = null,
                    pendingPlan = proj.journal.approvedPlan?.let { _ -> null },
                    lastPromptStatus = "Abierto: ${proj.sheet.nombre}",
                )
            }
            aplicarFichaEnMotor(proj.sheet, applyCameraPreset = false)
            val scenePath = proj.latestScenePath
            if (!scenePath.isNullOrBlank() && _uiState.value.motorConectado) {
                val resp = withContext(Dispatchers.IO) {
                    cliente.llamar("sandbox_restore", JSONObject().put("ruta", scenePath))
                }
                registrarLog(
                    "sandbox_restore",
                    resp.ok,
                    if (resp.ok) "Escena restaurada (${proj.sheet.nombre})" else (resp.error ?: "No se pudo restaurar"),
                    resp.latenciaMs,
                )
                refrescarArbolEscena()
            }
        }
    }

    fun continuarProyectoInterrumpido() {
        val proj = _uiState.value.resumePromptProject ?: return
        _uiState.update { it.copy(resumePromptProject = null) }
        abrirProyecto(proj.id)
        val pending = proj.journal.pendingPrompt.trim()
        if (pending.isNotEmpty() && proj.journal.wasInterrupted) {
            _uiState.update {
                it.copy(
                    promptInput = pending,
                    panelState = StudioPanelState.EXPANDIDO,
                    workspaceSubTab = WorkspaceSubTab.PROMPT,
                    lastPromptStatus = "Sesión restaurada para \"${proj.sheet.nombre}\"",
                )
            }
        }
    }

    fun descartarBannerReanudacion() {
        val proj = _uiState.value.resumePromptProject
        _uiState.update { it.copy(resumePromptProject = null) }
        if (proj != null && proj.journal.wasInterrupted && projectStore != null) {
            viewModelScope.launch(Dispatchers.IO) {
                projectStore.updateJournal(proj.id, proj.journal.copy(wasInterrupted = false))
            }
        }
    }

    fun duplicarProyecto(projectId: String) {
        val store = projectStore ?: return
        val proj = _uiState.value.projects.firstOrNull { it.id == projectId } ?: return
        viewModelScope.launch(Dispatchers.IO) {
            store.duplicateProject(projectId, "${proj.sheet.nombre} (copia)")
        }
    }

    fun renombrarProyecto(projectId: String, nuevoNombre: String) {
        val store = projectStore ?: return
        viewModelScope.launch(Dispatchers.IO) {
            store.renameProject(projectId, nuevoNombre)
        }
    }

    fun eliminarProyecto(projectId: String) {
        val store = projectStore ?: return
        viewModelScope.launch(Dispatchers.IO) {
            store.deleteProject(projectId)
        }
    }

    fun crearPuntoDeControl(label: String? = null, phaseLabel: String = "Estudio") {
        val store = projectStore ?: return
        if (!_uiState.value.motorConectado) return
        viewModelScope.launch {
            val active = _uiState.value.activeProject ?: withContext(Dispatchers.IO) {
                store.createProject(
                    GameSheet(
                        nombre = "Proyecto Estudio",
                        calidad = com.unboundstudio.app.projects.GameQuality.fromId(_uiState.value.qualityProfile),
                        pais = _uiState.value.llmConfig.userCountry,
                    ),
                )
            }
            val cpId = "cp_${System.currentTimeMillis()}"
            val scenePath = "res://unbound/projects/${active.id}/$cpId.tscn"
            val sandboxExists = _uiState.value.sceneNodes.any { it.ruta == "/root/VertilSandbox" || it.nombre == "VertilSandbox" }
            val targetNode = if (sandboxExists) "/root/VertilSandbox" else ""
            val saveResp = withContext(Dispatchers.IO) {
                val args = JSONObject().put("ruta", scenePath)
                if (targetNode.isNotEmpty()) args.put("nodo", targetNode)
                cliente.llamar("resource_save", args)
            }
            registrarLog(
                "resource_save",
                saveResp.ok,
                if (saveResp.ok) "Punto de control guardado: $scenePath" else (saveResp.error ?: "Error al guardar"),
                saveResp.latenciaMs,
            )
            if (saveResp.ok) {
                val cp = ProjectCheckpoint(
                    id = cpId,
                    label = label?.takeIf { it.isNotBlank() } ?: "Punto #${active.checkpoints.size + 1}",
                    phaseLabel = phaseLabel,
                    stepCount = _uiState.value.agentCurrentStep,
                    createdAtMs = System.currentTimeMillis(),
                    scenePath = scenePath,
                    designDoc = active.designDoc,
                    approvedPlanSummary = active.designDoc?.vision?.take(120),
                )
                withContext(Dispatchers.IO) {
                    store.addCheckpoint(active.id, cp, active.designDoc)
                }
                _uiState.update { it.copy(lastPromptStatus = "Punto guardado: ${cp.label}") }
            }
        }
    }

    fun restaurarPuntoDeControl(projectId: String, checkpointId: String) {
        val proj = _uiState.value.projects.firstOrNull { it.id == projectId } ?: return
        val cp = proj.checkpoints.firstOrNull { it.id == checkpointId } ?: return
        if (!_uiState.value.motorConectado) return
        viewModelScope.launch {
            withContext(Dispatchers.IO) { projectStore?.setActiveProject(projectId) }
            val resp = withContext(Dispatchers.IO) {
                cliente.llamar("sandbox_restore", JSONObject().put("ruta", cp.scenePath))
            }
            registrarLog(
                "sandbox_restore",
                resp.ok,
                if (resp.ok) "Restaurado ${cp.label}" else (resp.error ?: "Error al restaurar"),
                resp.latenciaMs,
            )
            if (resp.ok) {
                _uiState.update {
                    it.copy(
                        activeTab = StudioTab.ESTUDIO,
                        lastPromptStatus = "Restaurado: ${cp.label}",
                    )
                }
                refrescarArbolEscena()
            }
        }
    }

    private fun aplicarFichaEnMotor(sheet: GameSheet, applyCameraPreset: Boolean = false) {
        if (!_uiState.value.motorConectado) return
        _uiState.update { it.copy(qualityProfile = sheet.calidad.bridgeProfile) }
        viewModelScope.launch(Dispatchers.IO) {
            cliente.llamar(
                "quality_profile_configure",
                JSONObject()
                    .put("profile", sheet.calidad.bridgeProfile)
                    .put("adaptive_enabled", _uiState.value.adaptiveFps)
                    .put("target_fps", _uiState.value.targetFps),
            )
            if (applyCameraPreset) {
                val camAction = when (sheet.camara) {
                    GameCameraPreset.TOP_DOWN -> "top"
                    GameCameraPreset.FIXED -> "front"
                    else -> "perspective"
                }
                cliente.llamar(
                    "studio_camera_control",
                    JSONObject()
                        .put("accion", "preset")
                        .put("vista", camAction)
                        .put("source", "ai"),
                )
            }
        }
    }

    fun probarConexionLlm() {
        if (_uiState.value.testingLlmConnection) return
        val cfg = _uiState.value.llmConfig
        viewModelScope.launch {
            _uiState.update { it.copy(testingLlmConnection = true, connectionTestResult = null) }
            val result = withContext(Dispatchers.IO) {
                llmClient.testConnection(cfg)
            }
            _uiState.update {
                it.copy(
                    testingLlmConnection = false,
                    connectionTestResult = result,
                )
            }
            registrarLog(
                herramienta = "byok_${cfg.provider.id}",
                ok = result.ok,
                resumen = result.message,
                latenciaMs = result.latencyMs,
            )
        }
    }

    fun detenerAgenteIa() {
        agentJob?.cancel()
        agentJob = null
    }

    fun solicitarPlanAgente(promptOverride: String? = null, projectOverride: StudioProject? = null) {
        val raw = (promptOverride ?: _uiState.value.promptInput).trim()
        if (raw.isEmpty() || _uiState.value.isGeneratingPlan || _uiState.value.agentRunning) return
        val cfg = _uiState.value.llmConfig
        if (!cfg.isConfigured) {
            _uiState.update {
                it.copy(
                    lastPromptStatus = "Configura tu API Key BYOK en IA y Motor para generar un plan.",
                    agentStatusText = "Sin API Key BYOK configurada",
                )
            }
            return
        }

        val activeProj = projectOverride ?: _uiState.value.activeProject
        _uiState.update {
            it.copy(
                promptInput = "",
                isGeneratingPlan = true,
                panelState = StudioPanelState.EXPANDIDO,
                workspaceSubTab = WorkspaceSubTab.PROMPT,
                agentActionLabel = "Diseñando plan del juego…",
                agentStatusText = "Generando documento de diseño…",
                lastPromptStatus = "Proponiendo plan de diseño…",
            )
        }
        appendAgentMessage(title = "Prompt", body = raw, isUser = true)

        viewModelScope.launch {
            val proj = activeProj ?: projectStore?.let { store ->
                withContext(Dispatchers.IO) {
                    store.createProject(
                        GameSheet(
                            nombre = raw.take(28).ifBlank { "Proyecto IA" },
                            pais = cfg.userCountry,
                        ),
                    )
                }
            }
            if (proj != null && projectStore != null) {
                withContext(Dispatchers.IO) {
                    projectStore.updateJournal(
                        proj.id,
                        proj.journal.copy(
                            currentPhase = "Planificación",
                            pendingPrompt = raw,
                            wasInterrupted = true,
                        ),
                    )
                }
            }
            val orchestrator = AgentOrchestrator(bridge = cliente, llmClient = llmClient)
            val result = orchestrator.proposeDesignPlan(
                prompt = raw,
                config = cfg,
                sheet = proj?.sheet,
            )
            result.onSuccess { doc ->
                _uiState.update {
                    it.copy(
                        isGeneratingPlan = false,
                        agentActionLabel = null,
                        agentStatusText = "Plan listo · Revisa y aprueba para construir",
                        lastPromptStatus = "Plan propuesto listo para aprobación",
                        pendingPlan = PendingPlanState(
                            prompt = raw,
                            designDoc = doc,
                            projectId = proj?.id,
                        ),
                    )
                }
                appendAgentMessage(
                    title = "Propuesta de diseño",
                    body = doc.resumenLegible(),
                )
            }.onFailure { err ->
                _uiState.update {
                    it.copy(
                        isGeneratingPlan = false,
                        agentActionLabel = null,
                        agentStatusText = "Error generando plan: ${err.message}",
                        lastPromptStatus = err.message ?: "Error al proponer plan",
                    )
                }
                appendAgentMessage(
                    title = "Error de planificación",
                    body = err.message ?: "No se pudo generar el plan.",
                    isError = true,
                )
            }
        }
    }

    fun reajustarPlan(feedback: String) {
        val pending = _uiState.value.pendingPlan ?: return
        val cleanFeedback = feedback.trim()
        if (cleanFeedback.isEmpty() || _uiState.value.isGeneratingPlan) return
        val cfg = _uiState.value.llmConfig
        val proj = _uiState.value.projects.firstOrNull { it.id == pending.projectId } ?: _uiState.value.activeProject

        _uiState.update {
            it.copy(
                isGeneratingPlan = true,
                pendingPlan = pending.copy(isAdjusting = true),
                agentStatusText = "Ajustando plan según tu comentario…",
            )
        }
        appendAgentMessage(title = "Ajuste pedido", body = cleanFeedback, isUser = true)

        viewModelScope.launch {
            val orchestrator = AgentOrchestrator(bridge = cliente, llmClient = llmClient)
            val res = orchestrator.proposeDesignPlan(
                prompt = pending.prompt,
                config = cfg,
                sheet = proj?.sheet,
                feedback = cleanFeedback,
                previousDoc = pending.designDoc,
            )
            res.onSuccess { doc ->
                _uiState.update {
                    it.copy(
                        isGeneratingPlan = false,
                        agentStatusText = "Plan actualizado · Aprueba para construir",
                        pendingPlan = pending.copy(designDoc = doc, isAdjusting = false),
                    )
                }
                appendAgentMessage(title = "Plan ajustado", body = doc.resumenLegible())
            }.onFailure { err ->
                _uiState.update {
                    it.copy(
                        isGeneratingPlan = false,
                        pendingPlan = pending.copy(isAdjusting = false),
                        agentStatusText = "Error ajustando plan: ${err.message}",
                    )
                }
            }
        }
    }

    fun aprobarPlanYConstruir() {
        val pending = _uiState.value.pendingPlan ?: return
        val proj = _uiState.value.projects.firstOrNull { it.id == pending.projectId } ?: _uiState.value.activeProject
        _uiState.update { it.copy(pendingPlan = null) }
        if (proj != null && projectStore != null) {
            viewModelScope.launch(Dispatchers.IO) {
                projectStore.updateJournal(
                    proj.id,
                    proj.journal.copy(
                        currentPhase = "Construcción aprobada",
                        pendingPrompt = pending.prompt,
                        approvedPlan = pending.designDoc,
                        wasInterrupted = true,
                    ),
                )
            }
        }
        ejecutarAgenteIa(
            promptOverride = pending.prompt,
            sheetOverride = proj?.sheet,
            approvedDesign = pending.designDoc,
        )
    }

    fun cancelarPlanPendiente() {
        val pending = _uiState.value.pendingPlan
        _uiState.update {
            it.copy(
                pendingPlan = null,
                agentStatusText = "Plan descartado",
                lastPromptStatus = "Plan descartado por el usuario",
            )
        }
        val projId = pending?.projectId ?: _uiState.value.activeProjectId
        val proj = _uiState.value.projects.firstOrNull { it.id == projId }
        if (proj != null && projectStore != null) {
            viewModelScope.launch(Dispatchers.IO) {
                projectStore.updateJournal(proj.id, proj.journal.copy(wasInterrupted = false, pendingPrompt = ""))
            }
        }
    }

    fun ejecutarAgenteIa(
        promptOverride: String? = null,
        sheetOverride: GameSheet? = null,
        approvedDesign: DesignDocument? = null,
    ) {
        val raw = (promptOverride ?: _uiState.value.promptInput).trim()
        if (raw.isEmpty() || !_uiState.value.motorConectado || _uiState.value.agentRunning) return

        val cfg = _uiState.value.llmConfig
        if (!cfg.isConfigured) {
            _uiState.update {
                it.copy(
                    lastPromptStatus = "Configura tu API Key BYOK en Ajustes para usar el Agente IA.",
                    agentStatusText = "Sin API Key BYOK configurada",
                )
            }
            return
        }

        val activeProj = _uiState.value.activeProject
        val effectiveSheet = sheetOverride ?: activeProj?.sheet
        val effectiveDesign = approvedDesign ?: activeProj?.designDoc

        if (activeProj != null && projectStore != null) {
            viewModelScope.launch(Dispatchers.IO) {
                projectStore.updateJournal(
                    activeProj.id,
                    activeProj.journal.copy(
                        currentPhase = "Construyendo",
                        pendingPrompt = raw,
                        approvedPlan = effectiveDesign ?: activeProj.journal.approvedPlan,
                        wasInterrupted = true,
                    ),
                )
            }
        }

        agentJob?.cancel()
        lastLiveRefreshMs = 0L
        _uiState.update {
            it.copy(
                promptInput = "",
                ocupado = true,
                agentRunning = true,
                agentCurrentStep = 0,
                agentMaxSteps = cfg.normalizedMaxSteps(),
                agentActiveTool = null,
                agentActionLabel = "Planificando escena 3D…",
                agentStepHistory = emptyList(),
                agentStatusText = "Iniciando ${cfg.provider.displayName} (${cfg.model})…",
                lastPromptStatus = "Agente IA construyendo en vivo…",
            )
        }
        if (approvedDesign == null) {
            appendAgentMessage(title = "Prompt", body = raw, isUser = true)
        }

        val activeAssetIds = activeProj?.assetIds.orEmpty().toSet()
        val attachedAssets = _uiState.value.cachedAssets.filter { it.id in activeAssetIds }
        val agentBridge = createAssetAwareGateway()
        val orchestrator = AgentOrchestrator(bridge = agentBridge, llmClient = llmClient)
        agentJob = viewModelScope.launch {
            orchestrator.run(raw, cfg, effectiveSheet, effectiveDesign, attachedAssets).collect { event ->
                when (event) {
                    is AgentEvent.Started -> {
                        _uiState.update {
                            it.copy(
                                agentMaxSteps = event.maxSteps,
                                agentActionLabel = "Analizando escena (${event.toolCount} herramientas)…",
                                agentStatusText = "${event.provider.displayName} · ${event.toolCount} herramientas listas",
                            )
                        }
                    }
                    is AgentEvent.PlanProposed -> Unit
                    is AgentEvent.Thinking -> {
                        _uiState.update {
                            it.copy(
                                agentCurrentStep = event.step,
                                agentMaxSteps = event.maxSteps,
                                agentActionLabel = "Planificando paso ${event.step}…",
                                agentStatusText = "Paso ${event.step}/${event.maxSteps} · Planificando…",
                            )
                        }
                    }
                    is AgentEvent.AssistantThought -> {
                        appendAgentMessage(
                            title = "Paso ${event.step} · Director IA",
                            body = event.text,
                        )
                    }
                    is AgentEvent.ToolExecuting -> {
                        val actionLabel = describirAccionHerramienta(event.toolName)
                        _uiState.update {
                            it.copy(
                                agentActiveTool = event.toolName,
                                agentActionLabel = actionLabel,
                                agentStatusText = "Paso ${event.step} · $actionLabel",
                            )
                        }
                    }
                    is AgentEvent.ToolCompleted -> {
                        registrarLog(
                            herramienta = event.toolName,
                            ok = event.ok,
                            resumen = event.summary,
                            latenciaMs = event.latencyMs,
                        )
                        val stepBadge = if (event.ok) {
                            "✓ ${describirAccionHerramienta(event.toolName)}"
                        } else {
                            "✕ ${event.toolName}: ${event.summary.take(48)}"
                        }
                        _uiState.update {
                            it.copy(
                                agentStepHistory = (listOf(stepBadge) + it.agentStepHistory).take(10),
                            )
                        }
                        if (event.ok && esMutacionVisual(event.toolName)) {
                            val now = System.currentTimeMillis()
                            if (now - lastLiveRefreshMs > 350L) {
                                lastLiveRefreshMs = now
                                refrescarArbolEscena()
                            }
                        }
                    }
                    is AgentEvent.Completed -> {
                        _uiState.update {
                            it.copy(
                                ocupado = false,
                                agentRunning = false,
                                agentActiveTool = null,
                                agentActionLabel = null,
                                agentStatusText = "Completado en ${event.stepsUsed} pasos (${event.toolCallsExecuted} ops)",
                                lastPromptStatus = event.finalMessage.take(120),
                            )
                        }
                        appendAgentMessage(
                            title = "Resumen (${event.stepsUsed} pasos)",
                            body = event.finalMessage,
                        )
                        refrescarArbolEscena()
                        if (_uiState.value.activeProjectId != null) {
                            crearPuntoDeControl(
                                label = "Construcción (${event.stepsUsed} pasos)",
                                phaseLabel = "Verificado",
                            )
                        }
                    }
                    is AgentEvent.Failed -> {
                        _uiState.update {
                            it.copy(
                                ocupado = false,
                                agentRunning = false,
                                agentActiveTool = null,
                                agentActionLabel = null,
                                agentStatusText = "Error: ${event.error}",
                                lastPromptStatus = event.error,
                            )
                        }
                        appendAgentMessage(
                            title = "Error del Agente",
                            body = event.error,
                            isError = true,
                        )
                    }
                    is AgentEvent.Cancelled -> {
                        _uiState.update {
                            it.copy(
                                ocupado = false,
                                agentRunning = false,
                                agentActiveTool = null,
                                agentActionLabel = null,
                                agentStatusText = "Detenido en paso ${event.stepsUsed}",
                                lastPromptStatus = "Agente detenido por el usuario",
                            )
                        }
                        appendAgentMessage(
                            title = "Detenido",
                            body = "Orquestador detenido en el paso ${event.stepsUsed}.",
                        )
                    }
                }
            }
        }
    }

    private fun appendAgentMessage(title: String, body: String, isUser: Boolean = false, isError: Boolean = false) {
        val entry = AgentChatEntry(
            id = chatIdCounter.incrementAndGet(),
            title = title,
            body = body,
            isUser = isUser,
            isError = isError,
        )
        _uiState.update {
            it.copy(agentMessages = (listOf(entry) + it.agentMessages).take(30))
        }
    }

    /**
     * Traduce la instrucción del estudio a llamadas reales al puente Godot 4.8.
     * Si el usuario configuró una clave BYOK, propone plan (si está activado) o ejecuta el orquestador.
     */
    fun enviarPromptEstudio() {
        val raw = _uiState.value.promptInput.trim()
        if (raw.isEmpty() || !_uiState.value.motorConectado || _uiState.value.ocupado || _uiState.value.isGeneratingPlan) return

        val lower = raw.lowercase()
        if (lower == "stop" || lower == "detener") {
            _uiState.update { it.copy(promptInput = "", lastPromptStatus = "Deteniendo escena activa…") }
            detenerEscenaActiva()
            return
        }

        // Soporte directo de comando "<herramienta> {json}" sobre las 73 herramientas (incluye tienda CC0)
        val spaceIdx = raw.indexOf(' ')
        if (spaceIdx > 0) {
            val maybeTool = raw.substring(0, spaceIdx).trim()
            val maybeJson = raw.substring(spaceIdx + 1).trim()
            if (maybeTool.matches(Regex("[a-z0-9_]+")) && maybeJson.startsWith("{")) {
                val parsed = runCatching { JSONObject(maybeJson) }.getOrNull()
                if (parsed != null) {
                    _uiState.update { it.copy(promptInput = "", lastPromptStatus = "Ejecutando $maybeTool en Godot…") }
                    val gateway = createAssetAwareGateway()
                    ejecutarBloque(maybeTool) { gateway.llamar(maybeTool, parsed) }
                    return
                }
            }
        }

        // Modo Fase 4/5: si hay API Key BYOK configurada, proponer plan previo (si está activado) o construir directo
        if (_uiState.value.llmConfig.isConfigured) {
            if (_uiState.value.llmConfig.planBeforeBuild) {
                solicitarPlanAgente(raw)
            } else {
                ejecutarAgenteIa(raw)
            }
            return
        }

        when {
            lower.contains("mundo") || lower.contains("streaming") || lower.contains("bioma") -> {
                _uiState.update { it.copy(promptInput = "", lastPromptStatus = "Generando mundo streaming en Godot…") }
                construirMundoStreamingFase3()
                return
            }
            lower.contains("fx") || lower.contains("particula") || lower.contains("luz") || lower.contains("sombra") -> {
                _uiState.update { it.copy(promptInput = "", lastPromptStatus = "Aplicando escena 3D + FX en Godot…") }
                construirShowcasePresentacionFase2()
                return
            }
            lower.contains("runner") -> {
                _uiState.update { it.copy(promptInput = "", lastPromptStatus = "Ejecutando endless runner en Godot…") }
                ejecutarEscenaGuardada("res://generado/endless_runner.tscn")
                return
            }
        }

        // Creación directa de nodo real visible en /root/VertilSandbox (malla BoxMesh + PBR + posición)
        viewModelScope.launch {
            _uiState.update { it.copy(ocupado = true, promptInput = "") }
            val resultados = withContext(Dispatchers.IO) {
                val rRoot = cliente.llamar(
                    "node_create",
                    JSONObject().put("padre", "/root").put("clase", "Node3D").put("nombre", "VertilSandbox"),
                )
                val safeTag = raw.replace(Regex("[^A-Za-z0-9_]"), "_").take(18).ifEmpty { "Elemento" }
                val nodeName = "Prop_${safeTag}_${System.currentTimeMillis() % 1000}"
                val nodePath = "/root/VertilSandbox/$nodeName"
                val rProp = cliente.llamar(
                    "node_create",
                    JSONObject()
                        .put("padre", "/root/VertilSandbox")
                        .put("clase", "MeshInstance3D")
                        .put("nombre", nodeName),
                )
                val rMesh = cliente.llamar(
                    "node_set_property",
                    JSONObject()
                        .put("ruta", nodePath)
                        .put("propiedad", "mesh")
                        .put(
                            "valor",
                            JSONObject()
                                .put("\$type", "BoxMesh")
                                .put("size", vec3(1.6, 1.8, 1.6)),
                        ),
                )
                val offset = ((_uiState.value.sceneNodes.size % 5) - 2) * 2.4
                val rPos = cliente.llamar(
                    "node_set_property",
                    JSONObject()
                        .put("ruta", nodePath)
                        .put("propiedad", "position")
                        .put("valor", vec3(offset, 0.9, 0.0)),
                )
                val rMat = cliente.llamar(
                    "material_assign_mesh",
                    JSONObject()
                        .put("nodo", nodePath)
                        .put("albedo_color", colorJson(0.95, 0.50, 0.08, 1.0))
                        .put("metallic", 0.25)
                        .put("roughness", 0.38),
                )
                listOf(rRoot, rProp, rMesh, rPos, rMat)
            }
            val ultimoOk = resultados.drop(1).all { it.ok }
            val totalMs = resultados.sumOf { it.latenciaMs }
            _uiState.update {
                it.copy(
                    ocupado = false,
                    lastPromptStatus = if (ultimoOk) "Construido en viewport: \"$raw\"" else "Error aplicando cambio en Godot",
                )
            }
            registrarLog(
                "prompt_estudio",
                ultimoOk,
                "Motor real actualizado para \"$raw\" (${"%.1f".format(totalMs)} ms)",
                totalMs,
            )
            refrescarArbolEscena()
        }
    }

    fun updateCustomTool(toolName: String, argsJson: String) {
        _uiState.update { it.copy(customToolName = toolName, customArgsJson = argsJson) }
    }

    fun ejecutarHerramientaPersonalizada() {
        val tool = _uiState.value.customToolName.trim()
        val rawArgs = _uiState.value.customArgsJson.trim().ifEmpty { "{}" }
        if (tool.isEmpty()) return
        ejecutarBloque(tool) {
            val args = runCatching { JSONObject(rawArgs) }.getOrNull()
                ?: return@ejecutarBloque GodotBridgeClient.Respuesta(
                    ok = false,
                    error = "JSON de argumentos inválido",
                    evidencia = null,
                    hashEstado = null,
                    latenciaMs = 0.0,
                    json = "",
                )
            cliente.llamar(tool, args)
        }
    }

    fun pingMotor() = ejecutarBloque("ping") { cliente.ping("manual") }

    fun medirLatenciaX10() {
        if (_uiState.value.ocupado) return
        viewModelScope.launch {
            _uiState.update { it.copy(ocupado = true) }
            val tiempos = withContext(Dispatchers.IO) {
                buildList {
                    repeat(10) { add(cliente.ping("t$it").latenciaMs) }
                }.sorted()
            }
            val media = tiempos.average()
            _uiState.update { it.copy(ocupado = false, latenciaMs = media) }
            registrarLog(
                "ping x10",
                true,
                "Media %.2f ms · mín %.2f · máx %.2f".format(media, tiempos.first(), tiempos.last()),
                media,
            )
        }
    }

    fun consultarListaNegra() = ejecutarBloque("list_allowed_apis") { cliente.llamar("list_allowed_apis") }

    fun buscarCharacterBody() = ejecutarBloque("classdb_list") {
        cliente.llamar("classdb_list", JSONObject().put("filtro", "CharacterBody"))
    }

    fun probarCrearYBorrarNodo() {
        if (_uiState.value.ocupado) return
        viewModelScope.launch {
            _uiState.update { it.copy(ocupado = true) }
            val (crear, borrar) = withContext(Dispatchers.IO) {
                val c = cliente.llamar(
                    "node_create",
                    JSONObject().put("padre", "/root").put("clase", "Label").put("nombre", "NodoPruebaVR"),
                )
                val b = cliente.llamar(
                    "node_delete",
                    JSONObject().put("ruta", "/root/NodoPruebaVR"),
                )
                c to b
            }
            _uiState.update { it.copy(ocupado = false) }
            registrarLog(
                "node_create+delete",
                crear.ok && borrar.ok,
                "crear=${crear.ok} · borrar=${borrar.ok}",
                crear.latenciaMs + borrar.latenciaMs,
            )
            refrescarArbolEscena()
        }
    }

    fun consultarErroresMotor() = ejecutarBloque("game_errors") { cliente.llamar("game_errors") }

    fun construirMundoStreamingFase3() {
        if (_uiState.value.ocupado) return
        viewModelScope.launch {
            _uiState.update { it.copy(ocupado = true, activeTab = StudioTab.ESTUDIO) }
            val resultados = withContext(Dispatchers.IO) {
                cliente.llamar("node_delete", JSONObject().put("ruta", "/root/VertilSandbox"))
                val rRoot = cliente.llamar(
                    "node_create",
                    JSONObject().put("padre", "/root").put("clase", "Node3D").put("nombre", "VertilSandbox"),
                )
                val rEnv = cliente.llamar(
                    "environment_setup",
                    JSONObject()
                        .put("padre", "/root/VertilSandbox")
                        .put("nombre", "SkyEnv")
                        .put("background_mode", "sky")
                        .put("glow_enabled", true)
                        .put("fog_enabled", true)
                        .put("fog_density", 0.0045),
                )
                val rLight = cliente.llamar(
                    "light_setup_shadows",
                    JSONObject()
                        .put("padre", "/root/VertilSandbox")
                        .put("nombre", "SunLight")
                        .put("tipo", "directional")
                        .put("shadows", true)
                        .put("energy", 1.35)
                        .put("rotation_deg", vec3(-38.0, 34.0, 0.0)),
                )
                val rSeed = cliente.llamar(
                    "procedural_seed_set",
                    JSONObject()
                        .put("padre", "/root/VertilSandbox")
                        .put("nombre", "WorldStream")
                        .put("seed", 202612)
                        .put("frequency", 0.024)
                        .put("height_amplitude", 6.2),
                )
                val rBiomePradera = cliente.llamar(
                    "biome_define",
                    JSONObject()
                        .put("streamer", "/root/VertilSandbox/WorldStream")
                        .put("id", "pradera")
                        .put("min_height", -12.0)
                        .put("max_height", 3.6)
                        .put("ground_color", colorJson(0.21, 0.42, 0.18)),
                )
                val rBiomeColina = cliente.llamar(
                    "biome_define",
                    JSONObject()
                        .put("streamer", "/root/VertilSandbox/WorldStream")
                        .put("id", "colina")
                        .put("min_height", 3.6)
                        .put("max_height", 7.2)
                        .put("ground_color", colorJson(0.32, 0.38, 0.23)),
                )
                val rBiomeCumbre = cliente.llamar(
                    "biome_define",
                    JSONObject()
                        .put("streamer", "/root/VertilSandbox/WorldStream")
                        .put("id", "cumbre")
                        .put("min_height", 7.2)
                        .put("max_height", 28.0)
                        .put("ground_color", colorJson(0.42, 0.40, 0.36)),
                )
                val rStream = cliente.llamar(
                    "chunk_stream_configure",
                    JSONObject()
                        .put("streamer", "/root/VertilSandbox/WorldStream")
                        .put("chunk_size", 28.0)
                        .put("active_radius", 1)
                        .put("step_now", true),
                )
                val rTrees = cliente.llamar(
                    "multimesh_populate",
                    JSONObject()
                        .put("padre", "/root/VertilSandbox")
                        .put("nombre", "ForestTrees")
                        .put("streamer", "/root/VertilSandbox/WorldStream")
                        .put("shape", "tree")
                        .put("count", 34)
                        .put("min_scale", 0.85)
                        .put("max_scale", 1.45)
                        .put("area_size", JSONObject().put("\$type", "Vector2").put("x", 76.0).put("y", 76.0))
                        .put("use_colors", true)
                        .put("seed", 202612),
                )
                val rPines = cliente.llamar(
                    "multimesh_populate",
                    JSONObject()
                        .put("padre", "/root/VertilSandbox")
                        .put("nombre", "AlpinePines")
                        .put("streamer", "/root/VertilSandbox/WorldStream")
                        .put("shape", "pine")
                        .put("count", 24)
                        .put("min_scale", 0.9)
                        .put("max_scale", 1.55)
                        .put("area_size", JSONObject().put("\$type", "Vector2").put("x", 78.0).put("y", 78.0))
                        .put("seed", 202614),
                )
                val rRocks = cliente.llamar(
                    "multimesh_populate",
                    JSONObject()
                        .put("padre", "/root/VertilSandbox")
                        .put("nombre", "WildRocks")
                        .put("streamer", "/root/VertilSandbox/WorldStream")
                        .put("shape", "rock")
                        .put("count", 22)
                        .put("min_scale", 0.65)
                        .put("max_scale", 1.65)
                        .put("area_size", JSONObject().put("\$type", "Vector2").put("x", 70.0).put("y", 70.0))
                        .put("seed", 202615),
                )
                val rBushes = cliente.llamar(
                    "multimesh_populate",
                    JSONObject()
                        .put("padre", "/root/VertilSandbox")
                        .put("nombre", "WoodlandBushes")
                        .put("streamer", "/root/VertilSandbox/WorldStream")
                        .put("shape", "bush")
                        .put("count", 28)
                        .put("min_scale", 0.75)
                        .put("max_scale", 1.35)
                        .put("area_size", JSONObject().put("\$type", "Vector2").put("x", 64.0).put("y", 64.0))
                        .put("seed", 202616),
                )
                val rGrass = cliente.llamar(
                    "multimesh_populate",
                    JSONObject()
                        .put("padre", "/root/VertilSandbox")
                        .put("nombre", "MeadowGrass")
                        .put("streamer", "/root/VertilSandbox/WorldStream")
                        .put("shape", "grass")
                        .put("count", 240)
                        .put("min_scale", 0.75)
                        .put("max_scale", 1.35)
                        .put("lod_end", 48.0)
                        .put("area_size", JSONObject().put("\$type", "Vector2").put("x", 56.0).put("y", 56.0))
                        .put("use_colors", true)
                        .put("seed", 202613),
                )
                val rFocus = cliente.llamar(
                    "studio_camera_control",
                    JSONObject()
                        .put("accion", "focus")
                        .put("ruta", "/root/VertilSandbox")
                        .put("source", "ai"),
                )
                listOf(
                    rRoot, rEnv, rLight, rSeed, rBiomePradera, rBiomeColina, rBiomeCumbre,
                    rStream, rTrees, rPines, rRocks, rBushes, rGrass, rFocus,
                )
            }
            val todoOk = resultados.all { it.ok }
            val totalMs = resultados.sumOf { it.latenciaMs }
            _uiState.update {
                it.copy(
                    ocupado = false,
                    lastPromptStatus = "Mundo Streaming 3D (${resultados.count { r -> r.ok }}/${resultados.size} pasos en Godot)",
                )
            }
            registrarLog(
                "Fase 3 World Blueprint",
                todoOk,
                "${resultados.size} pasos (${resultados.count { it.ok }}/${resultados.size} ok) · terreno + árboles + pinos + rocas + pasto + cielo",
                totalMs,
            )
            refrescarArbolEscena()
        }
    }

    fun construirShowcasePresentacionFase2() {
        if (_uiState.value.ocupado) return
        viewModelScope.launch {
            _uiState.update { it.copy(ocupado = true, activeTab = StudioTab.ESTUDIO) }
            val resultados = withContext(Dispatchers.IO) {
                cliente.llamar("node_delete", JSONObject().put("ruta", "/root/VertilSandbox"))
                val rRoot = cliente.llamar(
                    "node_create",
                    JSONObject().put("padre", "/root").put("clase", "Node3D").put("nombre", "VertilSandbox"),
                )
                val rEnv = cliente.llamar(
                    "environment_setup",
                    JSONObject()
                        .put("padre", "/root/VertilSandbox")
                        .put("nombre", "WorldEnv")
                        .put("background_mode", "sky")
                        .put("glow_enabled", true),
                )
                val rLight = cliente.llamar(
                    "light_setup_shadows",
                    JSONObject()
                        .put("padre", "/root/VertilSandbox")
                        .put("nombre", "ForgeLight")
                        .put("tipo", "directional")
                        .put("shadows", true)
                        .put("rotation_deg", vec3(-40.0, 35.0, 0.0)),
                )
                val rBox = cliente.llamar(
                    "node_create",
                    JSONObject().put("padre", "/root/VertilSandbox").put("clase", "MeshInstance3D").put("nombre", "ForgeCore"),
                )
                val rMesh = cliente.llamar(
                    "node_set_property",
                    JSONObject()
                        .put("ruta", "/root/VertilSandbox/ForgeCore")
                        .put("propiedad", "scale")
                        .put("valor", vec3(1.6, 1.6, 1.6)),
                )
                val rParticles = cliente.llamar(
                    "particles_emit_setup",
                    JSONObject()
                        .put("padre", "/root/VertilSandbox/ForgeCore")
                        .put("nombre", "ForgeSparks")
                        .put("mode", "3d_cpu")
                        .put("amount", 24)
                        .put("emitting", true)
                        .put("color", colorJson(1.0, 0.5, 0.1)),
                )
                val rCam = cliente.llamar(
                    "camera_rig_attach",
                    JSONObject()
                        .put("padre", "/root/VertilSandbox")
                        .put("nombre", "HeroCam")
                        .put(
                            "config",
                            JSONObject()
                                .put("mode", "3d_orbital")
                                .put("target", "/root/VertilSandbox/ForgeCore")
                                .put("distance", 6.0),
                        ),
                )
                listOf(rRoot, rEnv, rLight, rBox, rMesh, rParticles, rCam)
            }
            val todoOk = resultados.all { it.ok }
            _uiState.update {
                it.copy(
                    ocupado = false,
                    lastPromptStatus = "Escena 3D + FX (${resultados.count { r -> r.ok }}/7 pasos en Godot)",
                )
            }
            registrarLog(
                "Fase 2 Visual Blueprint",
                todoOk,
                "Entorno + luz sombras + partículas + cámara orbital (${resultados.count { it.ok }}/7 ok)",
                resultados.sumOf { it.latenciaMs },
            )
            refrescarArbolEscena()
        }
    }

    fun ejecutarEscenaGuardada(escenaPath: String) {
        if (_uiState.value.ocupado) return
        viewModelScope.launch {
            _uiState.update { it.copy(ocupado = true) }
            val resp = withContext(Dispatchers.IO) {
                if (_uiState.value.activeGameScene != null) {
                    cliente.llamar("game_stop")
                }
                cliente.llamar("game_run", JSONObject().put("escena", escenaPath))
            }
            _uiState.update {
                it.copy(
                    ocupado = false,
                    activeGameScene = if (resp.ok) escenaPath else null,
                    activeTab = if (resp.ok) StudioTab.ESTUDIO else it.activeTab,
                    lastPromptStatus = if (resp.ok) "Corriendo $escenaPath" else resp.error,
                )
            }
            registrarLog(
                "game_run",
                resp.ok,
                if (resp.ok) "Ejecutando $escenaPath" else (resp.error ?: "Error al ejecutar"),
                resp.latenciaMs,
            )
            refrescarArbolEscena()
        }
    }

    fun detenerEscenaActiva() {
        if (_uiState.value.ocupado) return
        viewModelScope.launch {
            _uiState.update { it.copy(ocupado = true) }
            val resp = withContext(Dispatchers.IO) { cliente.llamar("game_stop") }
            _uiState.update {
                it.copy(
                    ocupado = false,
                    activeGameScene = null,
                    lastPromptStatus = if (resp.ok) "Escena detenida" else resp.error,
                )
            }
            registrarLog("game_stop", resp.ok, if (resp.ok) "Escena detenida" else (resp.error ?: "?"), resp.latenciaMs)
            refrescarArbolEscena()
        }
    }

    fun refrescarArbolEscena() {
        viewModelScope.launch {
            val resp = withContext(Dispatchers.IO) {
                cliente.llamar("scene_tree_walk", JSONObject().put("ruta", "/root"))
            }
            if (resp.ok && resp.evidencia != null) {
                val parsed = mutableListOf<SceneNodeItem>()
                aplanarArbol(resp.evidencia, 0, parsed)
                _uiState.update { it.copy(sceneNodes = parsed) }
            }
        }
    }

    fun seleccionarNodoParaInspector(ruta: String) {
        viewModelScope.launch {
            _uiState.update { it.copy(ocupado = true) }
            val snapshot = withContext(Dispatchers.IO) {
                val posResp = cliente.llamar("node_get_property", JSONObject().put("ruta", ruta).put("propiedad", "position"))
                val rotResp = cliente.llamar("node_get_property", JSONObject().put("ruta", ruta).put("propiedad", "rotation_degrees"))
                val visResp = cliente.llamar("node_get_property", JSONObject().put("ruta", ruta).put("propiedad", "visible"))
                val posObj = posResp.evidencia?.optJSONObject("valor")
                val rotObj = rotResp.evidencia?.optJSONObject("valor")
                val is3D = posObj?.optString("\$type", "") == "Vector3"
                NodePropertySnapshot(
                    ruta = ruta,
                    posX = posObj?.optDouble("x", 0.0)?.toFloat() ?: 0f,
                    posY = posObj?.optDouble("y", 0.0)?.toFloat() ?: 0f,
                    posZ = posObj?.optDouble("z", 0.0)?.toFloat() ?: 0f,
                    rotY = rotObj?.optDouble("y", 0.0)?.toFloat() ?: 0f,
                    visible = visResp.evidencia?.optBoolean("valor", true) ?: true,
                    is3D = is3D,
                )
            }
            _uiState.update {
                it.copy(
                    ocupado = false,
                    selectedNode = snapshot,
                    focusedNodePath = snapshot.ruta,
                    panelState = StudioPanelState.EXPANDIDO,
                    workspaceSubTab = WorkspaceSubTab.INSPECTOR,
                )
            }
        }
    }

    fun aplicarTransformacionNodo(x: Float, y: Float, z: Float, rotY: Float, visible: Boolean) {
        val current = _uiState.value.selectedNode ?: return
        viewModelScope.launch {
            _uiState.update { it.copy(ocupado = true) }
            val (rPos, rRot, rVis) = withContext(Dispatchers.IO) {
                val rp = if (current.is3D) {
                    cliente.llamar(
                        "node_set_property",
                        JSONObject()
                            .put("ruta", current.ruta)
                            .put("propiedad", "position")
                            .put("valor", vec3(x.toDouble(), y.toDouble(), z.toDouble())),
                    )
                } else {
                    null
                }
                val rr = if (current.is3D) {
                    cliente.llamar(
                        "node_set_property",
                        JSONObject()
                            .put("ruta", current.ruta)
                            .put("propiedad", "rotation_degrees")
                            .put("valor", vec3(0.0, rotY.toDouble(), 0.0)),
                    )
                } else {
                    null
                }
                val rv = cliente.llamar(
                    "node_set_property",
                    JSONObject()
                        .put("ruta", current.ruta)
                        .put("propiedad", "visible")
                        .put("valor", visible),
                )
                Triple(rp, rr, rv)
            }
            val okAll = (rPos?.ok ?: true) && (rRot?.ok ?: true) && rVis.ok
            _uiState.update {
                it.copy(
                    ocupado = false,
                    selectedNode = current.copy(posX = x, posY = y, posZ = z, rotY = rotY, visible = visible),
                )
            }
            registrarLog("node_set_property", okAll, "Transform aplicado en ${current.ruta}", rVis.latenciaMs)
        }
    }

    fun aplicarCalidad(profile: String, adaptive: Boolean, targetFps: Int) {
        _uiState.update { it.copy(qualityProfile = profile, adaptiveFps = adaptive, targetFps = targetFps) }
        ejecutarBloque("quality_profile_configure") {
            cliente.llamar(
                "quality_profile_configure",
                JSONObject()
                    .put("profile", profile)
                    .put("adaptive_enabled", adaptive)
                    .put("target_fps", targetFps),
            )
        }
    }

    fun aplicarAudio(music: Float, sfx: Float, ui: Float, musicMuted: Boolean, sfxMuted: Boolean) {
        _uiState.update {
            it.copy(
                musicVolume = music,
                sfxVolume = sfx,
                uiVolume = ui,
                musicMuted = musicMuted,
                sfxMuted = sfxMuted,
            )
        }
        ejecutarBloque("audio_buses_setup") {
            cliente.llamar(
                "audio_buses_setup",
                JSONObject()
                    .put("ensure_defaults", true)
                    .put(
                        "volumes",
                        JSONObject()
                            .put("Music", music.toDouble())
                            .put("SFX", sfx.toDouble())
                            .put("UI", ui.toDouble()),
                    )
                    .put(
                        "muted",
                        JSONObject()
                            .put("Music", musicMuted)
                            .put("SFX", sfxMuted),
                    ),
            )
        }
    }

    private fun ejecutarBloque(titulo: String, block: () -> GodotBridgeClient.Respuesta) {
        if (_uiState.value.ocupado) return
        viewModelScope.launch {
            _uiState.update { it.copy(ocupado = true) }
            val resp = withContext(Dispatchers.IO) { block() }
            _uiState.update { it.copy(ocupado = false) }
            val resumen = if (resp.ok) {
                resp.evidencia?.toString()?.take(140) ?: "ok"
            } else {
                resp.error ?: "Error desconocido"
            }
            registrarLog(titulo, resp.ok, resumen, resp.latenciaMs)
        }
    }

    private fun registrarLog(herramienta: String, ok: Boolean, resumen: String, latenciaMs: Double) {
        _uiState.update {
            val next = (listOf(ToolLogEntry(herramienta, ok, resumen, latenciaMs)) + it.logs).take(40)
            it.copy(logs = next)
        }
    }

    private fun aplanarArbol(
        nodo: JSONObject,
        prof: Int,
        out: MutableList<SceneNodeItem>,
        parentPath: String = "",
    ) {
        val nombre = nodo.optString("nombre", "?")
        val clase = nodo.optString("clase", "Node")
        val rawRuta = nodo.optString("ruta", "").trim()
        val ruta = if (rawRuta.isNotEmpty()) {
            rawRuta
        } else if (parentPath.isEmpty()) {
            "/$nombre"
        } else {
            "$parentPath/$nombre"
        }
        out.add(SceneNodeItem(nombre = nombre, clase = clase, ruta = ruta, profundidad = prof))
        val hijos: JSONArray? = nodo.optJSONArray("hijos")
        if (hijos != null) {
            for (i in 0 until hijos.length()) {
                val hijo = hijos.optJSONObject(i)
                if (hijo != null) aplanarArbol(hijo, prof + 1, out, ruta)
            }
        }
    }

    private fun describirAccionHerramienta(toolName: String): String = when (toolName) {
        "scene_tree_walk" -> "Inspeccionando escena"
        "node_create" -> "Creando nodo 3D"
        "node_set_property" -> "Ajustando geometría/transform"
        "node_delete" -> "Limpiando nodo"
        "material_create_pbr" -> "Creando material PBR"
        "material_assign_mesh" -> "Aplicando material"
        "shader_create", "shader_set_param" -> "Compilando shader"
        "environment_setup" -> "Configurando cielo y atmósfera"
        "light_setup_shadows" -> "Iluminando con sombras"
        "particles_emit_setup" -> "Añadiendo partículas"
        "animation_add_clip", "animation_play_control" -> "Animando escena"
        "multimesh_populate" -> "Poblando instancias 3D"
        "chunk_stream_configure", "biome_define", "procedural_seed_set" -> "Generando terreno"
        "script_write", "script_compile", "script_attach" -> "Escribiendo lógica GDScript"
        "camera_rig_attach", "studio_camera_control" -> "Encuadrando cámara"
        "touch_controls_attach", "ui_template_build" -> "Construyendo HUD/controles"
        "game_run" -> "Ejecutando escena en vivo"
        "game_errors", "test_run_design_checks" -> "Verificando sin errores"
        "resource_save" -> "Guardando escena"
        "asset_search", "asset_info" -> "Buscando assets CC0"
        "asset_resolve" -> "Descargando asset CC0"
        "asset_classify_and_inspect" -> "Clasificando e inspeccionando recurso"
        "asset_import_universal", "asset_import_gltf" -> "Importando modelo/escena 3D"
        "asset_import_heightmap" -> "Construyendo terreno desde heightmap"
        "asset_preview_material_or_shader" -> "Previsualizando material/shader"
        "asset_apply_pbr_maps" -> "Aplicando texturas PBR"
        "asset_apply_hdri" -> "Configurando cielo HDRI"
        "asset_import_audio" -> "Cargando audio en AudioService"
        "asset_import_font" -> "Cargando tipografía dinámica"
        "asset_export_resource" -> "Exportando recurso"
        "asset_validate_budget" -> "Validando presupuesto móvil"
        "asset_register_license" -> "Registrando licencia CC0"
        "store_cache_list" -> "Consultando caché y manifiesto"
        else -> toolName
    }

    private fun esMutacionVisual(toolName: String): Boolean = toolName in setOf(
        "node_create",
        "node_delete",
        "node_reparent",
        "node_set_property",
        "material_assign_mesh",
        "environment_setup",
        "light_setup_shadows",
        "particles_emit_setup",
        "animation_add_clip",
        "animation_play_control",
        "multimesh_populate",
        "chunk_stream_configure",
        "camera_rig_attach",
        "asset_import_gltf",
        "asset_import_universal",
        "asset_import_heightmap",
        "asset_preview_material_or_shader",
        "asset_apply_pbr_maps",
        "asset_apply_hdri",
        "game_run",
        "game_stop",
    )

    // --- Sistema Universal de Assets & Marketplace Visual (Fase 5 Bloque B+) ---

    fun setAssetSource(source: AssetSource) {
        _uiState.update { it.copy(assetSource = source, assetStoreError = null) }
        if (source != AssetSource.COLLECTION && _uiState.value.assetResults.none { it.source == source }) {
            buscarAssets()
        }
    }

    fun setAssetKind(kind: AssetKind) {
        _uiState.update { it.copy(assetKind = kind, assetStoreError = null) }
        if (_uiState.value.assetSource != AssetSource.COLLECTION) {
            buscarAssets()
        }
    }

    fun updateAssetQuery(query: String) {
        _uiState.update { it.copy(assetQuery = query) }
    }

    fun toggleAssetLodOnly() {
        _uiState.update { it.copy(assetLodOnly = !it.assetLodOnly) }
        if (_uiState.value.assetSource == AssetSource.POLY_HAVEN) {
            buscarAssets()
        }
    }

    fun abrirDetalleAsset(asset: CatalogAsset) {
        _uiState.update { it.copy(selectedAssetForDetail = asset, exportStatus = null) }
    }

    fun cerrarDetalleAsset() {
        detenerAudioLocal()
        _uiState.update { it.copy(selectedAssetForDetail = null, exportStatus = null) }
    }

    fun seleccionarNodoDestinoParaAsset(nodePath: String?) {
        _uiState.update { it.copy(selectedTargetNodeForAsset = nodePath) }
    }

    private fun createAssetAwareGateway(): AgentAssetBridgeGateway =
        AgentAssetBridgeGateway(
            delegate = cliente,
            storeClient = assetStoreClient,
            cacheStore = assetCacheStore,
            activeProjectIdProvider = { _uiState.value.activeProjectId },
            onAssetResolved = { resolved ->
                val proj = _uiState.value.activeProject
                if (proj != null && projectStore != null && resolved.id !in proj.assetIds) {
                    viewModelScope.launch(Dispatchers.IO) {
                        projectStore.updateProject(proj.copy(assetIds = proj.assetIds + resolved.id))
                    }
                }
            },
        )

    fun buscarAssets(forceRefresh: Boolean = false) {
        val state = _uiState.value
        if (state.assetSource == AssetSource.COLLECTION || state.assetSearching) return
        val source = state.assetSource
        val kind = state.assetKind
        val query = state.assetQuery
        val lodOnly = state.assetLodOnly
        val preferredRes = if (state.qualityProfile == "high") "2k" else "1k"

        _uiState.update {
            it.copy(
                assetSearching = true,
                assetStoreError = null,
                assetStoreStatus = "Buscando en ${source.label}…",
            )
        }

        viewModelScope.launch {
            val result = withContext(Dispatchers.IO) {
                when (source) {
                    AssetSource.POLY_HAVEN -> assetStoreClient.searchPolyHaven(
                        query = query,
                        kind = kind,
                        lodOnly = lodOnly,
                        limit = 24,
                        forceRefresh = forceRefresh,
                    )
                    AssetSource.AMBIENT_CG -> assetStoreClient.searchAmbientCg(
                        query = query,
                        kind = kind,
                        preferredResolution = preferredRes.uppercase(),
                        limit = 24,
                    )
                    AssetSource.VERTIL_CURATED -> {
                        val cache = assetCacheStore
                        val previewDir = cache?.previewDirectory()
                        val raw = CuratedMarketplaceCatalog.search(query = query, kind = kind)
                        val enriched = if (previewDir != null && cache != null) {
                            raw.map { item ->
                                val outPng = File(previewDir, "${item.safeFolderName()}.png")
                                val cachedFile = cache.resolveGodotPathToFile(item.godotEntryPath)
                                val (renderedFile, previewSrc) = AssetPreviewRenderer.ensurePreviewPng(item, cachedFile, outPng)
                                if (renderedFile != null) {
                                    item.copy(localPreviewPath = renderedFile.absolutePath, previewSource = previewSrc)
                                } else {
                                    item
                                }
                            }
                        } else {
                            raw
                        }
                        Result.success(enriched)
                    }
                    AssetSource.COLLECTION -> Result.success(state.cachedAssets)
                }
            }
            result.onSuccess { items ->
                val cachedById = _uiState.value.cachedAssets.associateBy { it.id }
                val merged = items.map { item ->
                    cachedById[item.id]?.let { c ->
                        item.copy(
                            isCached = c.isCached,
                            isFavorite = c.isFavorite,
                            godotEntryPath = c.godotEntryPath,
                            godotPbrMaps = c.godotPbrMaps,
                            cachedSizeBytes = c.cachedSizeBytes,
                            localPreviewPath = c.localPreviewPath.ifBlank { item.localPreviewPath },
                            previewSource = if (c.localPreviewPath.isNotBlank()) c.previewSource else item.previewSource,
                        )
                    } ?: item
                }
                _uiState.update {
                    it.copy(
                        assetSearching = false,
                        assetResults = merged,
                        assetStoreError = null,
                        assetStoreStatus = if (merged.isEmpty()) {
                            "Sin resultados en ${source.label} para \"$query\"."
                        } else {
                            "${merged.size} recursos en ${source.label}"
                        },
                    )
                }
            }.onFailure { err ->
                _uiState.update {
                    it.copy(
                        assetSearching = false,
                        assetStoreError = err.message ?: "Error consultando ${source.label}",
                        assetStoreStatus = null,
                    )
                }
            }
        }
    }

    fun descargarAsset(
        asset: CatalogAsset,
        attachToActiveProject: Boolean = false,
        importIntoScene: Boolean = false,
        targetNodePath: String? = null,
        previewStageOnly: Boolean = false,
    ) {
        if (_uiState.value.assetDownloadingIds.contains(asset.id)) return
        if (!AssetLicensePolicy.isAllowed(asset.license)) {
            _uiState.update { it.copy(assetStoreError = "Licencia no permitida: ${asset.license}") }
            return
        }
        val cache = assetCacheStore
        val preferredRes = if (_uiState.value.qualityProfile == "high") "2k" else "1k"

        _uiState.update {
            it.copy(
                assetDownloadingIds = it.assetDownloadingIds + asset.id,
                assetStoreError = null,
                assetStoreStatus = "Preparando ${asset.title} (${asset.license})…",
            )
        }

        viewModelScope.launch {
            val resolvedResult = withContext(Dispatchers.IO) {
                runCatching {
                    val alreadyCached = _uiState.value.cachedAssets.firstOrNull {
                        it.id == asset.id && it.isCached && (it.godotEntryPath.isNotBlank() || it.godotPbrMaps.isNotEmpty())
                    }
                    val savedAsset = if (alreadyCached != null) {
                        alreadyCached
                    } else if (asset.source == AssetSource.VERTIL_CURATED) {
                        val destDir = cache?.assetDirectoryFor(asset)
                            ?: error("Almacenamiento de caché no disponible")
                        CuratedMarketplaceCatalog.materializeCuratedAsset(asset, destDir, cache.previewDirectory())
                    } else {
                        val files = when {
                            asset.downloadFiles.isNotEmpty() -> asset.downloadFiles
                            asset.source == AssetSource.POLY_HAVEN ->
                                assetStoreClient.resolvePolyHavenFiles(asset, preferredRes).getOrThrow()
                            else -> error("No hay URL de descarga para ${asset.title}")
                        }
                        val destDir = cache?.assetDirectoryFor(asset)
                            ?: error("Almacenamiento de caché no disponible")
                        val bundle = assetStoreClient.downloadAssetFiles(asset, destDir, files).getOrThrow()
                        asset.copy(
                            downloadFiles = files,
                            godotEntryPath = bundle.primaryGodotPath,
                            godotPbrMaps = bundle.pbrMaps,
                            isCached = true,
                            cachedSizeBytes = bundle.totalBytes,
                        )
                    }

                    val targetProjId = if (attachToActiveProject) _uiState.value.activeProjectId else null
                    cache?.saveCachedAsset(savedAsset, targetProjId)
                    if (attachToActiveProject && targetProjId != null && projectStore != null) {
                        val proj = _uiState.value.projects.firstOrNull { it.id == targetProjId }
                        if (proj != null && savedAsset.id !in proj.assetIds) {
                            projectStore.updateProject(proj.copy(assetIds = proj.assetIds + savedAsset.id))
                        }
                    }

                    if (_uiState.value.motorConectado) {
                        cliente.llamar(
                            "asset_register_license",
                            JSONObject()
                                .put("id", savedAsset.id)
                                .put("title", savedAsset.title)
                                .put("source", savedAsset.source.id)
                                .put("author", savedAsset.author)
                                .put("license", savedAsset.license)
                                .put("url", savedAsset.sourceUrl)
                                .put("godot_path", savedAsset.godotEntryPath),
                        )
                        if (savedAsset.godotEntryPath.isNotBlank()) {
                            val inspectResp = cliente.llamar(
                                "asset_classify_and_inspect",
                                JSONObject().put("ruta", savedAsset.godotEntryPath),
                            )
                            if (inspectResp.ok && inspectResp.evidencia != null && cache != null) {
                                actualizarManifiestoConEvidencia(savedAsset.id, inspectResp.evidencia, ImportStatus.DOWNLOADED)
                            }
                        }
                    }
                    cache?.cachedAssetsFlow?.value?.firstOrNull { it.id == savedAsset.id } ?: savedAsset
                }
            }

            resolvedResult.onSuccess { savedAsset ->
                _uiState.update { cur ->
                    cur.copy(
                        assetDownloadingIds = cur.assetDownloadingIds - asset.id,
                        selectedAssetForDetail = if (cur.selectedAssetForDetail?.id == savedAsset.id) savedAsset else cur.selectedAssetForDetail,
                        assetStoreStatus = buildString {
                            append("${savedAsset.title} listo en caché")
                            if (attachToActiveProject && cur.activeProject != null) {
                                append(" y añadido a ${cur.activeProject?.sheet?.nombre}")
                            }
                        },
                    )
                }
                if (importIntoScene && _uiState.value.motorConectado) {
                    importarAssetEnEscena(savedAsset, targetNodePath = targetNodePath, previewStageOnly = previewStageOnly)
                }
            }.onFailure { err ->
                _uiState.update {
                    it.copy(
                        assetDownloadingIds = it.assetDownloadingIds - asset.id,
                        assetStoreError = err.message ?: "No se pudo descargar ${asset.title}",
                    )
                }
            }
        }
    }

    fun adjuntarAssetAProyecto(asset: CatalogAsset) {
        val activeProj = _uiState.value.activeProject
        if (activeProj == null) {
            descargarAsset(asset, attachToActiveProject = true, importIntoScene = false)
            return
        }
        if (asset.isCached) {
            viewModelScope.launch(Dispatchers.IO) {
                assetCacheStore?.attachToProject(asset.id, activeProj.id)
                if (asset.id !in activeProj.assetIds) {
                    projectStore?.updateProject(activeProj.copy(assetIds = activeProj.assetIds + asset.id))
                }
            }
            _uiState.update {
                it.copy(assetStoreStatus = "${asset.title} vinculado a ${activeProj.sheet.nombre}")
            }
        } else {
            descargarAsset(asset, attachToActiveProject = true, importIntoScene = false)
        }
    }

    fun importarAssetEnEscena(
        asset: CatalogAsset,
        targetNodePath: String? = null,
        previewStageOnly: Boolean = false,
    ) {
        if (!_uiState.value.motorConectado) {
            _uiState.update { it.copy(assetStoreError = "Conecta el motor Godot primero para usar este recurso.") }
            return
        }
        if (!asset.isCached || (asset.godotEntryPath.isBlank() && asset.godotPbrMaps.isEmpty() && asset.shaderCode.isBlank())) {
            descargarAsset(
                asset = asset,
                attachToActiveProject = true,
                importIntoScene = true,
                targetNodePath = targetNodePath,
                previewStageOnly = previewStageOnly,
            )
            return
        }

        val maxTex = if (_uiState.value.qualityProfile == "high") 2048 else 1024
        val effectiveTarget = targetNodePath ?: _uiState.value.selectedTargetNodeForAsset
            ?: _uiState.value.selectedNode?.takeIf { it.is3D }?.ruta
        val ext = asset.godotEntryPath.substringAfterLast('.', "").lowercase()

        viewModelScope.launch {
            var switchesToViewport = true
            val resp = withContext(Dispatchers.IO) {
                val ensureSandbox = _uiState.value.sceneNodes.any { it.ruta == "/root/VertilSandbox" || it.nombre == "VertilSandbox" }
                if (!ensureSandbox) {
                    cliente.llamar(
                        "node_create",
                        JSONObject().put("padre", "/root").put("clase", "Node3D").put("nombre", "VertilSandbox"),
                    )
                }
                when (asset.resourceCategory) {
                    ResourceCategory.GEOMETRY_MODEL -> {
                        if (ext == "obj" || ext == "fbx") {
                            cliente.llamar(
                                "asset_import_universal",
                                JSONObject()
                                    .put("ruta", asset.godotEntryPath)
                                    .put("padre", "/root/VertilSandbox")
                                    .put("nombre", asset.slug.take(24))
                                    .put("role", if (asset.resourceSubtype == ResourceSubtype.TERRAIN_MESH) "terrain" else "prop")
                                    .put("budget_triangles", 25000),
                            )
                        } else {
                            cliente.llamar(
                                "asset_import_gltf",
                                JSONObject()
                                    .put("ruta", asset.godotEntryPath)
                                    .put("padre", "/root/VertilSandbox")
                                    .put("nombre", asset.slug.take(24))
                                    .put("budget_triangles", 25000),
                            )
                        }
                    }
                    ResourceCategory.ENVIRONMENT -> {
                        cliente.llamar(
                            "asset_apply_hdri",
                            JSONObject()
                                .put("ruta", asset.godotEntryPath)
                                .put("padre", "/root/VertilSandbox")
                                .put("nombre", "WorldEnv_${asset.slug.take(16)}")
                                .put("max_texture_size", maxTex),
                        )
                    }
                    ResourceCategory.MATERIAL_TEXTURE -> {
                        if (!previewStageOnly && !effectiveTarget.isNullOrBlank()) {
                            val mapsArgs = JSONObject()
                                .put("nodo", effectiveTarget)
                                .put("max_texture_size", maxTex)
                            populatePbrMapsJson(mapsArgs, asset)
                            cliente.llamar("asset_apply_pbr_maps", mapsArgs)
                        } else {
                            val stageArgs = JSONObject()
                                .put("padre", "/root/VertilSandbox")
                                .put("nombre", "VertilMaterialStage")
                                .put("max_texture_size", maxTex)
                            populatePbrMapsJson(stageArgs, asset)
                            cliente.llamar("asset_preview_material_or_shader", stageArgs)
                        }
                    }
                    ResourceCategory.SHADER -> {
                        val shaderArgs = JSONObject()
                            .put("padre", "/root/VertilSandbox")
                            .put("nombre", if (asset.resourceSubtype == ResourceSubtype.SHADER_ENVIRONMENT) "ShaderSky_${asset.slug.take(14)}" else "VertilMaterialStage")
                        if (asset.godotEntryPath.isNotBlank()) shaderArgs.put("shader_path", asset.godotEntryPath)
                        if (asset.shaderCode.isNotBlank()) shaderArgs.put("shader_code", asset.shaderCode)
                        if (!previewStageOnly && !effectiveTarget.isNullOrBlank()) {
                            shaderArgs.put("target_node", effectiveTarget)
                        }
                        if (asset.shaderUniforms.isNotEmpty()) {
                            val uObj = JSONObject()
                            asset.shaderUniforms.forEach { (k, v) ->
                                v.toDoubleOrNull()?.let { uObj.put(k, it) } ?: uObj.put(k, v)
                            }
                            shaderArgs.put("uniforms", uObj)
                        }
                        cliente.llamar("asset_preview_material_or_shader", shaderArgs)
                    }
                    ResourceCategory.TERRAIN -> {
                        if (ext in setOf("png", "jpg", "jpeg", "hdr", "exr")) {
                            cliente.llamar(
                                "asset_import_heightmap",
                                JSONObject()
                                    .put("ruta", asset.godotEntryPath)
                                    .put("padre", "/root/VertilSandbox")
                                    .put("nombre", "Terrain_${asset.slug.take(16)}")
                                    .put("subdivisions", 48)
                                    .put("size_xz", 44.0)
                                    .put("height_scale", 12.0)
                                    .put("sea_level", 0.35),
                            )
                        } else {
                            cliente.llamar(
                                "asset_import_universal",
                                JSONObject()
                                    .put("ruta", asset.godotEntryPath)
                                    .put("padre", "/root/VertilSandbox")
                                    .put("nombre", "Terrain_${asset.slug.take(16)}")
                                    .put("role", "terrain")
                                    .put("budget_triangles", 40000),
                            )
                        }
                    }
                    ResourceCategory.ANIMATION -> {
                        cliente.llamar(
                            "asset_import_universal",
                            JSONObject()
                                .put("ruta", asset.godotEntryPath)
                                .put("padre", "/root/VertilSandbox")
                                .put("nombre", asset.slug.take(22))
                                .put("role", "character")
                                .put("autoplay_animations", true)
                                .put("budget_triangles", 30000),
                        )
                    }
                    ResourceCategory.AUDIO_OTHER -> {
                        when (asset.resourceSubtype) {
                            ResourceSubtype.AUDIO_STREAM -> {
                                switchesToViewport = false
                                cliente.llamar(
                                    "asset_import_audio",
                                    JSONObject()
                                        .put("ruta", asset.godotEntryPath)
                                        .put("padre", "/root/VertilSandbox")
                                        .put("nombre", "Audio_${asset.slug.take(16)}")
                                        .put("dimension", "global")
                                        .put("bus", "SFX")
                                        .put("autoplay_now", true),
                                )
                            }
                            ResourceSubtype.FONT_DYNAMIC -> {
                                switchesToViewport = !effectiveTarget.isNullOrBlank()
                                cliente.llamar(
                                    "asset_import_font",
                                    JSONObject()
                                        .put("ruta", asset.godotEntryPath)
                                        .put("target_node", effectiveTarget.orEmpty()),
                                )
                            }
                            ResourceSubtype.SCRIPT_GD -> {
                                switchesToViewport = false
                                cliente.llamar("script_compile", JSONObject().put("ruta", asset.godotEntryPath))
                            }
                            else -> {
                                cliente.llamar(
                                    "asset_import_universal",
                                    JSONObject()
                                        .put("ruta", asset.godotEntryPath)
                                        .put("padre", "/root/VertilSandbox")
                                        .put("nombre", asset.slug.take(22)),
                                )
                            }
                        }
                    }
                }
            }

            registrarLog(
                herramienta = "asset_import_${asset.kind.id}",
                ok = resp.ok,
                resumen = if (resp.ok) "Aplicado ${asset.title} en Godot (${asset.resourceCategory.label})" else (resp.error ?: "Error importando recurso"),
                latenciaMs = resp.latenciaMs,
            )

            if (resp.ok) {
                if (resp.evidencia != null) {
                    viewModelScope.launch(Dispatchers.IO) {
                        actualizarManifiestoConEvidencia(asset.id, resp.evidencia, ImportStatus.IMPORTED_IN_ENGINE)
                    }
                }
                val importedNodePath = resp.evidencia?.optString("nodo", "")?.trim()?.takeIf { it.isNotBlank() }
                _uiState.update {
                    it.copy(
                        activeTab = if (switchesToViewport) StudioTab.ESTUDIO else it.activeTab,
                        focusedNodePath = importedNodePath ?: it.focusedNodePath,
                        selectedTargetNodeForAsset = importedNodePath ?: it.selectedTargetNodeForAsset,
                        assetStoreStatus = if (asset.resourceSubtype == ResourceSubtype.AUDIO_STREAM) {
                            "Audio '${asset.title}' cargado en AudioService (bus SFX)"
                        } else if (!previewStageOnly && !effectiveTarget.isNullOrBlank() && asset.resourceCategory in setOf(ResourceCategory.MATERIAL_TEXTURE, ResourceCategory.SHADER)) {
                            "Aplicado '${asset.title}' sobre $effectiveTarget"
                        } else {
                            "Importado ${asset.title} en el Viewport 3D"
                        },
                        lastPromptStatus = "Recurso aplicado: ${asset.title}",
                    )
                }
                if (switchesToViewport) {
                    enfocarCamaraEstudio(importedNodePath ?: "/root/VertilSandbox")
                    refrescarArbolEscena()
                }
            } else {
                _uiState.update {
                    it.copy(assetStoreError = resp.error ?: "No se pudo usar ${asset.title} en Godot")
                }
            }
        }
    }

    fun importarArchivoLocal(fileName: String, bytes: ByteArray, roleHint: String = "") {
        val cache = assetCacheStore ?: run {
            _uiState.update { it.copy(assetStoreError = "Almacenamiento de caché no disponible") }
            return
        }
        if (bytes.isEmpty()) {
            _uiState.update { it.copy(assetStoreError = "El archivo seleccionado está vacío.") }
            return
        }
        viewModelScope.launch {
            _uiState.update { it.copy(assetStoreStatus = "Clasificando e importando $fileName…", assetStoreError = null) }
            val imported = withContext(Dispatchers.IO) {
                val saved = cache.importLocalAssetBytes(
                    fileName = fileName,
                    bytes = bytes,
                    roleHint = roleHint,
                    attachedProjectId = _uiState.value.activeProjectId,
                )
                if (_uiState.value.motorConectado && saved.godotEntryPath.isNotBlank()) {
                    val inspectResp = cliente.llamar("asset_classify_and_inspect", JSONObject().put("ruta", saved.godotEntryPath))
                    if (inspectResp.ok && inspectResp.evidencia != null) {
                        actualizarManifiestoConEvidencia(saved.id, inspectResp.evidencia, ImportStatus.DOWNLOADED)
                    }
                }
                cache.cachedAssetsFlow.value.firstOrNull { it.id == saved.id } ?: saved
            }
            val isPhysical3dModel = imported.resourceCategory == ResourceCategory.GEOMETRY_MODEL ||
                imported.resourceCategory == ResourceCategory.ANIMATION
            if (isPhysical3dModel && _uiState.value.motorConectado && imported.godotEntryPath.isNotBlank()) {
                _uiState.update {
                    it.copy(
                        assetSource = AssetSource.COLLECTION,
                        selectedAssetForDetail = null,
                        assetStoreStatus = "Geometría 3D detectada: incorporando ${imported.title} al Viewport 3D…",
                    )
                }
                importarAssetEnEscena(imported)
            } else {
                _uiState.update {
                    it.copy(
                        assetSource = AssetSource.COLLECTION,
                        selectedAssetForDetail = imported,
                        assetStoreStatus = "${imported.title} clasificado como ${imported.resourceCategory.label} (${imported.resolution})",
                    )
                }
            }
        }
    }

    fun exportarAsset(asset: CatalogAsset, formato: String) {
        if (!_uiState.value.motorConectado) {
            _uiState.update { it.copy(exportStatus = "Conecta el motor Godot para exportar recursos a disco.") }
            return
        }
        val cleanFmt = formato.lowercase()
        val exportPath = "user://unbound/exports/${asset.slug.take(24)}_${System.currentTimeMillis() % 10000}.$cleanFmt"
        viewModelScope.launch {
            _uiState.update { it.copy(exportStatus = "Exportando a .$cleanFmt…") }
            val resp = withContext(Dispatchers.IO) {
                val targetNode = _uiState.value.sceneNodes.firstOrNull {
                    it.ruta.contains(asset.slug.take(14), ignoreCase = true)
                }?.ruta ?: "/root/VertilSandbox"
                cliente.llamar(
                    "asset_export_resource",
                    JSONObject()
                        .put("formato", cleanFmt)
                        .put("nodo", targetNode)
                        .put("ruta_salida", exportPath),
                )
            }
            registrarLog(
                herramienta = "asset_export_resource",
                ok = resp.ok,
                resumen = if (resp.ok) "Exportado $cleanFmt -> $exportPath" else (resp.error ?: "Error exportando"),
                latenciaMs = resp.latenciaMs,
            )
            val msg = if (resp.ok) {
                val warns = resp.evidencia?.optJSONArray("warnings")?.let { arr ->
                    (0 until arr.length()).mapNotNull { arr.optString(it).takeIf(String::isNotBlank) }
                }.orEmpty()
                buildString {
                    append("Exportado: $exportPath")
                    if (warns.isNotEmpty()) append(" · Aviso: ${warns.first()}")
                }
            } else {
                resp.error ?: "No se pudo exportar como .$cleanFmt"
            }
            _uiState.update { it.copy(exportStatus = msg, assetStoreStatus = msg) }
        }
    }

    fun previsualizarAudioLocal(asset: CatalogAsset) {
        if (_uiState.value.audioPreviewPlayingId == asset.id) {
            detenerAudioLocal()
            return
        }
        detenerAudioLocal()
        val cache = assetCacheStore
        viewModelScope.launch {
            val audioFile = withContext(Dispatchers.IO) {
                val cached = _uiState.value.cachedAssets.firstOrNull { it.id == asset.id } ?: asset
                val existingFile = cache?.resolveGodotPathToFile(cached.godotEntryPath)
                if (existingFile != null) {
                    existingFile
                } else if (asset.source == AssetSource.VERTIL_CURATED && cache != null) {
                    val destDir = cache.assetDirectoryFor(asset)
                    val saved = CuratedMarketplaceCatalog.materializeCuratedAsset(asset, destDir, cache.previewDirectory())
                    cache.saveCachedAsset(saved, _uiState.value.activeProjectId)
                    cache.resolveGodotPathToFile(saved.godotEntryPath)
                } else {
                    null
                }
            }
            if (audioFile == null || !audioFile.exists()) {
                _uiState.update { it.copy(assetStoreError = "Descarga primero el audio para previsualizarlo.") }
                return@launch
            }
            runCatching {
                val player = MediaPlayer().apply {
                    setDataSource(audioFile.absolutePath)
                    setOnCompletionListener {
                        _uiState.update { cur -> cur.copy(audioPreviewPlayingId = null) }
                        detenerAudioLocal()
                    }
                    prepare()
                    start()
                }
                audioPreviewPlayer = player
                _uiState.update { it.copy(audioPreviewPlayingId = asset.id) }
            }.onFailure { err ->
                _uiState.update {
                    it.copy(
                        audioPreviewPlayingId = null,
                        assetStoreStatus = "Archivo listo (${audioFile.name}); reproducción en dispositivo omitida: ${err.message}",
                    )
                }
            }
        }
    }

    fun detenerAudioLocal() {
        runCatching {
            audioPreviewPlayer?.stop()
            audioPreviewPlayer?.release()
        }
        audioPreviewPlayer = null
        _uiState.update { it.copy(audioPreviewPlayingId = null) }
    }

    private fun populatePbrMapsJson(target: JSONObject, asset: CatalogAsset) {
        asset.godotPbrMaps["albedo"]?.let { target.put("albedo_path", it) }
        asset.godotPbrMaps["normal"]?.let { target.put("normal_path", it) }
        asset.godotPbrMaps["roughness"]?.let { target.put("roughness_path", it) }
        asset.godotPbrMaps["metallic"]?.let { target.put("metallic_path", it) }
        asset.godotPbrMaps["ao"]?.let { target.put("ao_path", it) }
        if (!target.has("albedo_path") && asset.godotEntryPath.isNotBlank()) {
            target.put("albedo_path", asset.godotEntryPath)
        }
    }

    private suspend fun actualizarManifiestoConEvidencia(
        assetId: String,
        ev: JSONObject,
        status: ImportStatus,
    ) {
        val cache = assetCacheStore ?: return
        val existing = cache.manifestFlow.value.firstOrNull { it.id == assetId } ?: return
        val dimsObj = ev.optJSONObject("dimensions")
        val dims = if (dimsObj != null) {
            ResourceDimensions(
                widthMeters = dimsObj.optDouble("width_m", existing.dimensions.widthMeters.toDouble()).toFloat(),
                heightMeters = dimsObj.optDouble("height_m", existing.dimensions.heightMeters.toDouble()).toFloat(),
                depthMeters = dimsObj.optDouble("depth_m", existing.dimensions.depthMeters.toDouble()).toFloat(),
                minY = dimsObj.optDouble("min_y", existing.dimensions.minY.toDouble()).toFloat(),
                pixelWidth = dimsObj.optInt("pixel_width", existing.dimensions.pixelWidth),
                pixelHeight = dimsObj.optInt("pixel_height", existing.dimensions.pixelHeight),
            )
        } else {
            existing.dimensions
        }
        val mats = ev.optJSONArray("associated_materials")?.let { arr ->
            (0 until arr.length()).mapNotNull { arr.optString(it).takeIf(String::isNotBlank) }
        } ?: existing.associatedMaterials
        val updated = existing.copy(
            dimensions = dims,
            associatedMaterials = mats,
            importStatus = status,
            importSupported = ev.optBoolean("import_supported", existing.importSupported),
            compatibilityNote = ev.optString("note", existing.compatibilityNote),
            updatedAtMs = System.currentTimeMillis(),
        )
        cache.updateManifestEntry(updated)
    }

    fun alternarFavoritoAsset(assetId: String) {
        val cache = assetCacheStore ?: return
        viewModelScope.launch(Dispatchers.IO) {
            cache.toggleFavorite(assetId)
        }
    }

    fun eliminarAssetCache(assetId: String) {
        val cache = assetCacheStore ?: return
        viewModelScope.launch(Dispatchers.IO) {
            cache.removeCachedAsset(assetId)
        }
    }

    private fun vec3(x: Double, y: Double, z: Double): JSONObject =
        JSONObject().put("\$type", "Vector3").put("x", x).put("y", y).put("z", z)

    private fun colorJson(r: Double, g: Double, b: Double, a: Double = 1.0): JSONObject =
        JSONObject().put("\$type", "Color").put("r", r).put("g", g).put("b", b).put("a", a)
}

class StudioViewModelFactory(
    private val cliente: BridgeGateway,
    private val puenteListo: () -> Boolean,
    private val settingsStore: LlmSettingsRepository? = null,
    private val llmClient: LlmProviderClient = LlmProviderClient(),
    private val projectStore: ProjectRepository? = null,
    private val assetCacheStore: AssetCacheRepository? = null,
    private val assetStoreClient: AssetStoreClient = AssetStoreClient(),
) : ViewModelProvider.Factory {
    @Suppress("UNCHECKED_CAST")
    override fun <T : ViewModel> create(modelClass: Class<T>): T {
        return StudioViewModel(
            cliente = cliente,
            puenteListo = puenteListo,
            settingsStore = settingsStore,
            llmClient = llmClient,
            projectStore = projectStore,
            assetCacheStore = assetCacheStore,
            assetStoreClient = assetStoreClient,
        ) as T
    }
}
