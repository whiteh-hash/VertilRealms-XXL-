package com.unboundstudio.app.agent

import com.unboundstudio.app.projects.DesignDocument
import org.json.JSONObject

enum class LlmProviderType(
    val id: String,
    val displayName: String,
    val defaultEndpoint: String,
    val defaultModel: String,
    val apiKeyPlaceholder: String,
    val modelHint: String,
    val suggestedModels: List<String>,
) {
    GEMINI(
        id = "gemini",
        displayName = "Gemini",
        defaultEndpoint = "https://generativelanguage.googleapis.com/v1beta/models",
        defaultModel = "gemini-2.5-flash",
        apiKeyPlaceholder = "AIza...",
        modelHint = "Ej. gemini-2.5-flash o gemini-2.5-pro",
        suggestedModels = listOf(
            "gemini-2.5-flash",
            "gemini-2.5-pro",
            "gemini-2.0-flash",
        ),
    ),
    OPENROUTER(
        id = "openrouter",
        displayName = "OpenRouter",
        defaultEndpoint = "https://openrouter.ai/api/v1/chat/completions",
        defaultModel = "google/gemini-2.5-flash",
        apiKeyPlaceholder = "sk-or-v1-...",
        modelHint = "Formato proveedor/modelo (ej. google/gemini-2.5-flash o openrouter/auto)",
        suggestedModels = listOf(
            "google/gemini-2.5-flash",
            "openai/gpt-4o-mini",
            "anthropic/claude-3.5-sonnet",
            "deepseek/deepseek-chat-v3-0324",
            "qwen/qwen3-coder:free",
            "openrouter/auto",
        ),
    ),
    OPENAI_COMPATIBLE(
        id = "openai",
        displayName = "OpenAI-Compatible",
        defaultEndpoint = "https://api.openai.com/v1/chat/completions",
        defaultModel = "gpt-4o-mini",
        apiKeyPlaceholder = "sk-...",
        modelHint = "Ej. gpt-4o-mini, gpt-4.1-mini o modelo local",
        suggestedModels = listOf(
            "gpt-4o-mini",
            "gpt-4.1-mini",
            "gpt-4o",
        ),
    ),
    ANTHROPIC(
        id = "anthropic",
        displayName = "Anthropic",
        defaultEndpoint = "https://api.anthropic.com/v1/messages",
        defaultModel = "claude-3-5-sonnet-latest",
        apiKeyPlaceholder = "sk-ant-...",
        modelHint = "Ej. claude-3-5-sonnet-latest o claude-3-7-sonnet-latest",
        suggestedModels = listOf(
            "claude-3-5-sonnet-latest",
            "claude-3-7-sonnet-latest",
            "claude-3-5-haiku-latest",
        ),
    );

    companion object {
        fun fromId(id: String?): LlmProviderType =
            entries.firstOrNull { it.id.equals(id, ignoreCase = true) } ?: GEMINI
    }
}

enum class AgentToolScope(val id: String, val label: String) {
    AUTO("auto", "Auto (20–34)"),
    CAPA0_CORE("capa0", "Capa 0+1"),
    VISUAL_FX("visual", "Visual FX"),
    WORLD_3D("world", "Mundo 3D"),
    ALL_62("all", "Todas (90)");

    companion object {
        fun fromId(id: String?): AgentToolScope =
            entries.firstOrNull { it.id.equals(id, ignoreCase = true) } ?: AUTO
    }
}

data class LlmConfig(
    val provider: LlmProviderType = LlmProviderType.GEMINI,
    val apiKey: String = "",
    val model: String = LlmProviderType.GEMINI.defaultModel,
    val baseUrl: String = LlmProviderType.GEMINI.defaultEndpoint,
    val maxSteps: Int = 200,
    val responseLanguage: String = "es",
    val toolScope: AgentToolScope = AgentToolScope.AUTO,
    val planBeforeBuild: Boolean = false,
    val userCountry: String = "ES",
    val fallbackModels: List<String> = listOf("qwen/qwen3-coder:free", "openrouter/free"),
) {
    val isConfigured: Boolean
        get() = apiKey.isNotBlank() && model.isNotBlank() && baseUrl.isNotBlank()

    fun normalizedMaxSteps(): Int = maxSteps.coerceIn(50, 500)
}

data class ToolDefinition(
    val name: String,
    val layer: String,
    val description: String,
    val parametersSchema: JSONObject,
)

data class LlmToolCall(
    val id: String,
    val name: String,
    val arguments: JSONObject,
)

sealed class LlmMessage {
    data class User(val text: String) : LlmMessage()
    data class Assistant(
        val text: String? = null,
        val toolCalls: List<LlmToolCall> = emptyList(),
    ) : LlmMessage()

    data class ToolResult(
        val toolCallId: String,
        val toolName: String,
        val contentJson: String,
    ) : LlmMessage()
}

data class LlmTurnResponse(
    val text: String?,
    val toolCalls: List<LlmToolCall>,
    val finishReason: String? = null,
    val provider: LlmProviderType,
)

data class ConnectionTestResult(
    val ok: Boolean,
    val supportsToolCalling: Boolean,
    val latencyMs: Double,
    val message: String,
)

sealed class AgentEvent {
    data class Started(
        val prompt: String,
        val provider: LlmProviderType,
        val model: String,
        val toolCount: Int,
        val maxSteps: Int,
    ) : AgentEvent()

    data class PlanProposed(
        val designDoc: DesignDocument,
        val prompt: String,
    ) : AgentEvent()

    data class Thinking(val step: Int, val maxSteps: Int) : AgentEvent()

    data class AssistantThought(val step: Int, val text: String) : AgentEvent()

    data class ToolExecuting(
        val step: Int,
        val toolName: String,
        val argsSummary: String,
    ) : AgentEvent()

    data class ToolCompleted(
        val step: Int,
        val toolName: String,
        val ok: Boolean,
        val summary: String,
        val latencyMs: Double,
    ) : AgentEvent()

    data class Completed(
        val finalMessage: String,
        val stepsUsed: Int,
        val toolCallsExecuted: Int,
    ) : AgentEvent()

    data class Failed(
        val error: String,
        val stepsUsed: Int,
    ) : AgentEvent()

    data class Cancelled(val stepsUsed: Int) : AgentEvent()
}
