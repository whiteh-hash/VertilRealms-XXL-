package com.unboundstudio.app.agent

import android.content.Context
import androidx.datastore.preferences.core.booleanPreferencesKey
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.intPreferencesKey
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.map

private val Context.llmSettingsDataStore by preferencesDataStore(name = "vertil_byok_llm_settings")

interface LlmSettingsRepository {
    val configFlow: Flow<LlmConfig>
    suspend fun save(config: LlmConfig)
}

class LlmSettingsStore(private val context: Context) : LlmSettingsRepository {

    private object Keys {
        val PROVIDER = stringPreferencesKey("provider")
        val API_KEY = stringPreferencesKey("api_key")
        val MODEL = stringPreferencesKey("model")
        val BASE_URL = stringPreferencesKey("base_url")
        val MAX_STEPS = intPreferencesKey("max_steps")
        val RESPONSE_LANGUAGE = stringPreferencesKey("response_language")
        val TOOL_SCOPE = stringPreferencesKey("tool_scope")
        val PLAN_BEFORE_BUILD = booleanPreferencesKey("plan_before_build")
        val USER_COUNTRY = stringPreferencesKey("user_country")
        val FALLBACK_MODELS = stringPreferencesKey("fallback_models")
    }

    override val configFlow: Flow<LlmConfig> = context.llmSettingsDataStore.data.map { prefs ->
        val provider = LlmProviderType.fromId(prefs[Keys.PROVIDER])
        LlmConfig(
            provider = provider,
            apiKey = prefs[Keys.API_KEY].orEmpty(),
            model = prefs[Keys.MODEL] ?: provider.defaultModel,
            baseUrl = prefs[Keys.BASE_URL] ?: provider.defaultEndpoint,
            maxSteps = (prefs[Keys.MAX_STEPS] ?: 200).coerceIn(50, 500),
            responseLanguage = prefs[Keys.RESPONSE_LANGUAGE] ?: "es",
            toolScope = AgentToolScope.fromId(prefs[Keys.TOOL_SCOPE]),
            planBeforeBuild = prefs[Keys.PLAN_BEFORE_BUILD] ?: true,
            userCountry = prefs[Keys.USER_COUNTRY]?.takeIf { it.isNotBlank() } ?: "ES",
            fallbackModels = (prefs[Keys.FALLBACK_MODELS] ?: "qwen/qwen3-coder:free,openrouter/free")
                .split(",").map { it.trim() }.filter { it.isNotBlank() }.distinct(),
        )
    }

    override suspend fun save(config: LlmConfig) {
        context.llmSettingsDataStore.edit { prefs ->
            prefs[Keys.PROVIDER] = config.provider.id
            prefs[Keys.API_KEY] = config.apiKey
            prefs[Keys.MODEL] = config.model
            prefs[Keys.BASE_URL] = config.baseUrl
            prefs[Keys.MAX_STEPS] = config.normalizedMaxSteps()
            prefs[Keys.RESPONSE_LANGUAGE] = config.responseLanguage
            prefs[Keys.TOOL_SCOPE] = config.toolScope.id
            prefs[Keys.PLAN_BEFORE_BUILD] = config.planBeforeBuild
            prefs[Keys.USER_COUNTRY] = config.userCountry
            prefs[Keys.FALLBACK_MODELS] = config.fallbackModels.joinToString(",")
        }
    }
}
