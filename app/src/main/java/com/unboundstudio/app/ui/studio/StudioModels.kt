package com.unboundstudio.app.ui.studio

import com.unboundstudio.app.agent.ConnectionTestResult
import com.unboundstudio.app.agent.LlmConfig
import com.unboundstudio.app.assets.AssetKind
import com.unboundstudio.app.assets.AssetLicenseRecord
import com.unboundstudio.app.assets.AssetSource
import com.unboundstudio.app.assets.CatalogAsset
import com.unboundstudio.app.projects.DesignDocument
import com.unboundstudio.app.projects.StudioProject

enum class StudioTab(val etiqueta: String) {
    ESTUDIO("Estudio"),
    INICIO("Escenas"),
    ASSETS("Assets"),
    HERRAMIENTAS("Avanzado"),
    AJUSTES("IA y Motor"),
}

enum class StudioPanelState(val etiqueta: String) {
    OCULTO("Oculto"),
    COMPACTO("Compacto"),
    EXPANDIDO("Expandido"),
}

enum class WorkspaceSubTab(val etiqueta: String) {
    PROMPT("Prompt"),
    REGISTRO("Registro"),
    ESCENA("Escena"),
    INSPECTOR("Inspector"),
}

data class SceneNodeItem(
    val nombre: String,
    val clase: String,
    val ruta: String,
    val profundidad: Int,
)

data class NodePropertySnapshot(
    val ruta: String,
    val posX: Float = 0f,
    val posY: Float = 0f,
    val posZ: Float = 0f,
    val rotY: Float = 0f,
    val visible: Boolean = true,
    val is3D: Boolean = false,
)

data class ToolLogEntry(
    val herramienta: String,
    val ok: Boolean,
    val resumen: String,
    val latenciaMs: Double,
)

data class AgentChatEntry(
    val id: Long,
    val title: String,
    val body: String,
    val isUser: Boolean = false,
    val isError: Boolean = false,
)

data class PendingPlanState(
    val prompt: String,
    val designDoc: DesignDocument,
    val projectId: String? = null,
    val isAdjusting: Boolean = false,
)

data class StudioUiState(
    val motorConectado: Boolean = false,
    val estadoMotor: String = "Arrancando motor Godot 4.8…",
    val versionMotor: String = "4.8-stable",
    val versionPuente: String = "?",
    val latenciaMs: Double? = null,
    val ocupado: Boolean = false,
    val activeTab: StudioTab = StudioTab.ESTUDIO,
    val panelState: StudioPanelState = StudioPanelState.COMPACTO,
    val workspaceSubTab: WorkspaceSubTab = WorkspaceSubTab.PROMPT,
    val immersiveMode: Boolean = false,
    val promptInput: String = "",
    val lastPromptStatus: String? = null,
    val activeGameScene: String? = null,
    val sceneNodes: List<SceneNodeItem> = emptyList(),
    val selectedNode: NodePropertySnapshot? = null,
    val focusedNodePath: String? = null,
    val logs: List<ToolLogEntry> = emptyList(),
    val customToolName: String = "ping",
    val customArgsJson: String = "{}",
    val showAdvancedDirectTools: Boolean = false,
    val studioGridVisible: Boolean = true,
    val cameraPreset: String = "perspective",
    val cameraMode: String = "studio",
    val qualityProfile: String = "medium",
    val adaptiveFps: Boolean = false,
    val targetFps: Int = 30,
    val musicVolume: Float = 0.85f,
    val sfxVolume: Float = 0.85f,
    val uiVolume: Float = 1.0f,
    val musicMuted: Boolean = false,
    val sfxMuted: Boolean = false,
    val llmConfig: LlmConfig = LlmConfig(),
    val agentRunning: Boolean = false,
    val agentCurrentStep: Int = 0,
    val agentMaxSteps: Int = 100,
    val agentActiveTool: String? = null,
    val agentActionLabel: String? = null,
    val agentStepHistory: List<String> = emptyList(),
    val agentStatusText: String? = null,
    val agentMessages: List<AgentChatEntry> = emptyList(),
    val testingLlmConnection: Boolean = false,
    val connectionTestResult: ConnectionTestResult? = null,
    val projects: List<StudioProject> = emptyList(),
    val activeProjectId: String? = null,
    val resumePromptProject: StudioProject? = null,
    val pendingPlan: PendingPlanState? = null,
    val isGeneratingPlan: Boolean = false,
    val showProjectSheetDialog: Boolean = false,
    val editingProjectForSheet: StudioProject? = null,
    val assetSource: AssetSource = AssetSource.POLY_HAVEN,
    val assetKind: AssetKind = AssetKind.ALL,
    val assetQuery: String = "",
    val assetLodOnly: Boolean = false,
    val assetResults: List<CatalogAsset> = emptyList(),
    val cachedAssets: List<CatalogAsset> = emptyList(),
    val assetManifest: List<com.unboundstudio.app.assets.ResourceManifestEntry> = emptyList(),
    val assetLicenses: List<AssetLicenseRecord> = emptyList(),
    val assetSearching: Boolean = false,
    val assetDownloadingIds: Set<String> = emptySet(),
    val assetStoreError: String? = null,
    val assetStoreStatus: String? = null,
    val selectedAssetForDetail: CatalogAsset? = null,
    val selectedTargetNodeForAsset: String? = null,
    val audioPreviewPlayingId: String? = null,
    val exportStatus: String? = null,
) {
    val activeProject: StudioProject?
        get() = projects.firstOrNull { it.id == activeProjectId }
}
