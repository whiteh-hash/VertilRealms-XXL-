package com.unboundstudio.app.projects

import android.content.Context
import java.io.File
import java.util.UUID
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import org.json.JSONArray
import org.json.JSONObject

interface ProjectRepository {
    val projectsFlow: StateFlow<List<StudioProject>>
    val activeProjectIdFlow: StateFlow<String?>

    suspend fun createProject(sheet: GameSheet, initialDesignDoc: DesignDocument? = null): StudioProject
    suspend fun updateProject(project: StudioProject)
    suspend fun setActiveProject(projectId: String?)
    suspend fun duplicateProject(projectId: String, newName: String): StudioProject?
    suspend fun renameProject(projectId: String, newName: String): StudioProject?
    suspend fun deleteProject(projectId: String)
    suspend fun addCheckpoint(projectId: String, checkpoint: ProjectCheckpoint, designDoc: DesignDocument? = null)
    suspend fun updateJournal(projectId: String, journal: ProjectJournal)
}

class FileProjectStore(context: Context) : ProjectRepository {

    private val rootDir = File(context.filesDir, "vertil_projects").apply { mkdirs() }
    private val manifestFile = File(rootDir, "projects.json")
    private val mutex = Mutex()

    private val _projectsFlow = MutableStateFlow<List<StudioProject>>(emptyList())
    override val projectsFlow: StateFlow<List<StudioProject>> = _projectsFlow.asStateFlow()

    private val _activeProjectIdFlow = MutableStateFlow<String?>(null)
    override val activeProjectIdFlow: StateFlow<String?> = _activeProjectIdFlow.asStateFlow()

    init {
        loadFromDisk()
    }

    private fun loadFromDisk() {
        if (!manifestFile.exists()) return
        runCatching {
            val root = JSONObject(manifestFile.readText())
            val activeId = root.optString("active_project_id", "").takeIf { it.isNotBlank() && it != "null" }
            val arr = root.optJSONArray("projects")
            val loaded = buildList {
                if (arr != null) {
                    for (i in 0 until arr.length()) {
                        StudioProject.fromJson(arr.optJSONObject(i))?.let { add(it) }
                    }
                }
            }.sortedByDescending { it.updatedAtMs }
            _projectsFlow.value = loaded
            _activeProjectIdFlow.value = activeId?.takeIf { id -> loaded.any { it.id == id } }
                ?: loaded.firstOrNull()?.id
        }
    }

    private fun persistLocked() {
        val root = JSONObject()
            .put("version", 1)
            .put("active_project_id", _activeProjectIdFlow.value ?: JSONObject.NULL)
            .put(
                "projects",
                JSONArray().apply {
                    _projectsFlow.value.forEach { put(it.toJson()) }
                },
            )
        val tmp = File(rootDir, "projects.json.tmp")
        tmp.writeText(root.toString())
        if (!tmp.renameTo(manifestFile)) {
            manifestFile.writeText(root.toString())
            tmp.delete()
        }
    }

    override suspend fun createProject(sheet: GameSheet, initialDesignDoc: DesignDocument?): StudioProject {
        return mutex.withLock {
            val now = System.currentTimeMillis()
            val id = "proj_${UUID.randomUUID().toString().take(8)}"
            val project = StudioProject(
                id = id,
                sheet = sheet,
                designDoc = initialDesignDoc,
                checkpoints = emptyList(),
                journal = ProjectJournal(
                    currentPhase = "Ficha creada",
                    approvedPlan = initialDesignDoc,
                    wasInterrupted = false,
                    updatedAtMs = now,
                ),
                createdAtMs = now,
                updatedAtMs = now,
            )
            _projectsFlow.value = listOf(project) + _projectsFlow.value
            _activeProjectIdFlow.value = project.id
            persistLocked()
            project
        }
    }

    override suspend fun updateProject(project: StudioProject) {
        mutex.withLock {
            val updated = project.copy(updatedAtMs = System.currentTimeMillis())
            _projectsFlow.value = _projectsFlow.value
                .map { if (it.id == updated.id) updated else it }
                .sortedByDescending { it.updatedAtMs }
            persistLocked()
        }
    }

    override suspend fun setActiveProject(projectId: String?) {
        mutex.withLock {
            _activeProjectIdFlow.value = projectId?.takeIf { id -> _projectsFlow.value.any { it.id == id } }
            persistLocked()
        }
    }

    override suspend fun duplicateProject(projectId: String, newName: String): StudioProject? {
        return mutex.withLock {
            val source = _projectsFlow.value.firstOrNull { it.id == projectId } ?: return@withLock null
            val now = System.currentTimeMillis()
            val copy = source.copy(
                id = "proj_${UUID.randomUUID().toString().take(8)}",
                sheet = source.sheet.copy(nombre = newName.trim().ifEmpty { "${source.sheet.nombre} (copia)" }),
                createdAtMs = now,
                updatedAtMs = now,
            )
            _projectsFlow.value = listOf(copy) + _projectsFlow.value
            _activeProjectIdFlow.value = copy.id
            persistLocked()
            copy
        }
    }

    override suspend fun renameProject(projectId: String, newName: String): StudioProject? {
        val clean = newName.trim()
        if (clean.isEmpty()) return null
        return mutex.withLock {
            var renamed: StudioProject? = null
            val now = System.currentTimeMillis()
            _projectsFlow.value = _projectsFlow.value.map { proj ->
                if (proj.id == projectId) {
                    proj.copy(
                        sheet = proj.sheet.copy(nombre = clean),
                        updatedAtMs = now,
                    ).also { renamed = it }
                } else {
                    proj
                }
            }.sortedByDescending { it.updatedAtMs }
            persistLocked()
            renamed
        }
    }

    override suspend fun deleteProject(projectId: String) {
        mutex.withLock {
            _projectsFlow.value = _projectsFlow.value.filterNot { it.id == projectId }
            if (_activeProjectIdFlow.value == projectId) {
                _activeProjectIdFlow.value = _projectsFlow.value.firstOrNull()?.id
            }
            persistLocked()
        }
    }

    override suspend fun addCheckpoint(
        projectId: String,
        checkpoint: ProjectCheckpoint,
        designDoc: DesignDocument?,
    ) {
        mutex.withLock {
            val now = System.currentTimeMillis()
            _projectsFlow.value = _projectsFlow.value.map { proj ->
                if (proj.id == projectId) {
                    val nextCps = (listOf(checkpoint) + proj.checkpoints.filterNot { it.id == checkpoint.id }).take(20)
                    proj.copy(
                        designDoc = designDoc ?: proj.designDoc,
                        checkpoints = nextCps,
                        journal = proj.journal.copy(
                            currentPhase = checkpoint.phaseLabel,
                            lastScenePath = checkpoint.scenePath,
                            wasInterrupted = false,
                            updatedAtMs = now,
                        ),
                        updatedAtMs = now,
                    )
                } else {
                    proj
                }
            }.sortedByDescending { it.updatedAtMs }
            persistLocked()
        }
    }

    override suspend fun updateJournal(projectId: String, journal: ProjectJournal) {
        mutex.withLock {
            val now = System.currentTimeMillis()
            _projectsFlow.value = _projectsFlow.value.map { proj ->
                if (proj.id == projectId) {
                    proj.copy(
                        designDoc = journal.approvedPlan ?: proj.designDoc,
                        journal = journal.copy(updatedAtMs = now),
                        updatedAtMs = now,
                    )
                } else {
                    proj
                }
            }.sortedByDescending { it.updatedAtMs }
            persistLocked()
        }
    }
}
