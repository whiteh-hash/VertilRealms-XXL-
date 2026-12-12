package com.unboundstudio.app.assets

/**
 * Resultado de clasificación universal de un archivo o recurso antes y durante la importación.
 */
data class ResourceClassification(
    val category: ResourceCategory,
    val subtype: ResourceSubtype,
    val kind: AssetKind,
    val originalFormat: String,
    val viewportBehavior: String,
    val importSupported: Boolean,
    val previewSource: PreviewSourceType,
    val compatibilityNote: String,
    val exportCompatibility: ExportCompatibility,
    val roleHint: String = "",
)

/**
 * Reglas explícitas por categoría (A–G) para interpretación, posicionamiento,
 * operaciones de IA, previsualización, exportación e incompatibilidades.
 */
data class CategoryRuleSpec(
    val category: ResourceCategory,
    val represents: String,
    val importMechanism: String,
    val viewportPlacementRule: String,
    val aiOperations: List<String>,
    val exportRule: String,
    val incompatibilities: List<String>,
)

object UniversalAssetClassifier {

    fun classify(
        fileNameOrPath: String,
        headerBytes: ByteArray? = null,
        textSample: String? = null,
        roleHint: String = "",
    ): ResourceClassification {
        val lower = fileNameOrPath.trim().lowercase()
        val ext = lower.substringAfterLast('.', "")
        val text = textSample ?: headerBytes?.takeIf { isLikelyText(it) }?.toString(Charsets.UTF_8)
        val hintLower = roleHint.trim().lowercase()

        // 1. Verificar firmas mágicas binarias primero para no confiar ciegamente en la extensión
        if (headerBytes != null && headerBytes.size >= 4) {
            if (headerBytes[0] == 0x67.toByte() && headerBytes[1] == 0x6C.toByte() &&
                headerBytes[2] == 0x54.toByte() && headerBytes[3] == 0x46.toByte()
            ) {
                return modelGltfClassification("glb", isTerrain = hintLower.contains("terrain"))
            }
            if (headerBytes.size >= 18) {
                val headStr = String(headerBytes.copyOfRange(0, minOf(24, headerBytes.size)), Charsets.US_ASCII)
                if (headStr.startsWith("Kaydara FBX Binary")) {
                    return fbxClassification()
                }
                if (headStr.startsWith("#?RADIANCE") || headStr.startsWith("#?RGBE")) {
                    return hdriClassification("hdr")
                }
            }
            if (headerBytes[0] == 0x76.toByte() && headerBytes[1] == 0x2F.toByte() &&
                headerBytes[2] == 0x31.toByte() && headerBytes[3] == 0x01.toByte()
            ) {
                return hdriClassification("exr")
            }
        }

        // 2. Clasificación por extensión + heurística de contenido / rol
        return when (ext) {
            "glb", "gltf" -> {
                val isTerrain = hintLower.contains("terrain") || lower.contains("terrain")
                modelGltfClassification(ext, isTerrain = isTerrain)
            }
            "obj" -> {
                val isTerrain = hintLower.contains("terrain") || lower.contains("terrain")
                ResourceClassification(
                    category = if (isTerrain) ResourceCategory.TERRAIN else ResourceCategory.GEOMETRY_MODEL,
                    subtype = if (isTerrain) ResourceSubtype.TERRAIN_MESH else ResourceSubtype.OBJ_MESH,
                    kind = if (isTerrain) AssetKind.TERRAIN else AssetKind.MODEL_3D,
                    originalFormat = "obj",
                    viewportBehavior = if (isTerrain) {
                        "Malla de terreno OBJ importada conservando elevación real sobre/bajo la grilla Y=0."
                    } else {
                        "Modelo 3D OBJ parseado a ArrayMesh + .mtl alineado al plano Y=0 cuando se ubica en origen."
                    },
                    importSupported = true,
                    previewSource = PreviewSourceType.ILLUSTRATIVE_BADGED,
                    compatibilityNote = "Wavefront OBJ + MTL soportado en runtime (sin esqueleto ni animaciones).",
                    exportCompatibility = ExportCompatibility(
                        supportedFormats = listOf("obj", "glb", "tscn"),
                        preservesGeometry = true,
                        preservesMaterials = true,
                        preservesTextures = true,
                        preservesSkeleton = false,
                        preservesAnimations = false,
                        requiresSidecarFiles = true,
                        warnings = listOf("OBJ no soporta Skeleton3D ni clips de animación; requiere .mtl auxiliar."),
                    ),
                    roleHint = roleHint,
                )
            }
            "fbx" -> fbxClassification()
            "tscn", "scn" -> classifySceneResource(ext, text, lower, hintLower)
            "tres" -> classifyTresResource(text, lower)
            "gdshader" -> classifyShaderSource(text)
            "hdr", "exr" -> {
                if (hintLower.contains("heightmap") || lower.contains("height")) {
                    heightmapClassification(ext)
                } else {
                    hdriClassification(ext)
                }
            }
            "png", "jpg", "jpeg", "webp" -> classifyRasterImage(ext, lower, hintLower)
            "wav", "ogg", "mp3" -> ResourceClassification(
                category = ResourceCategory.AUDIO_OTHER,
                subtype = ResourceSubtype.AUDIO_STREAM,
                kind = AssetKind.AUDIO_OTHER,
                originalFormat = ext,
                viewportBehavior = "Recurso sonoro reproducido en AudioService/AudioStreamPlayer; nunca genera geometría 3D falsa.",
                importSupported = true,
                previewSource = PreviewSourceType.AUDIO_WAVEFORM,
                compatibilityNote = when (ext) {
                    "wav" -> "WAV PCM decodificado a AudioStreamWAV en runtime."
                    "ogg" -> "Ogg Vorbis cargado vía AudioStreamOggVorbis.load_from_file()."
                    else -> "MP3 cargado vía AudioStreamMP3."
                },
                exportCompatibility = ExportCompatibility(
                    supportedFormats = listOf(ext, "tscn"),
                    requiresSidecarFiles = true,
                    warnings = listOf("El archivo de audio viaja como recurso adjunto o referenciado desde la escena .tscn."),
                ),
                roleHint = roleHint,
            )
            "ttf", "otf", "woff2" -> ResourceClassification(
                category = ResourceCategory.AUDIO_OTHER,
                subtype = ResourceSubtype.FONT_DYNAMIC,
                kind = AssetKind.AUDIO_OTHER,
                originalFormat = ext,
                viewportBehavior = "Fuente tipográfica cargada con FontFile para Label / Label3D / Theme UI.",
                importSupported = ext == "ttf" || ext == "otf",
                previewSource = PreviewSourceType.FONT_SPECIMEN,
                compatibilityNote = if (ext == "woff2") {
                    "WOFF2 requiere conversión previa o soporte nativo FontFile; prefiere TTF/OTF."
                } else {
                    "FontFile TTF/OTF compatible en runtime."
                },
                exportCompatibility = ExportCompatibility(
                    supportedFormats = listOf(ext),
                    requiresSidecarFiles = true,
                    warnings = listOf("Las fuentes se conservan como archivos auxiliares en proyectos/escenas."),
                ),
                roleHint = roleHint,
            )
            "gd" -> ResourceClassification(
                category = ResourceCategory.AUDIO_OTHER,
                subtype = ResourceSubtype.SCRIPT_GD,
                kind = AssetKind.AUDIO_OTHER,
                originalFormat = "gd",
                viewportBehavior = "Script GDScript validado contra la lista negra de seguridad antes de adjuntarse a un nodo.",
                importSupported = true,
                previewSource = PreviewSourceType.ILLUSTRATIVE_BADGED,
                compatibilityNote = "GDScript compilado en runtime (sujeto a sandbox de seguridad).",
                exportCompatibility = ExportCompatibility(
                    supportedFormats = listOf("gd", "tscn"),
                    requiresSidecarFiles = true,
                    warnings = listOf("GLB/glTF no exporta scripts GDScript; usar .tscn + .gd."),
                ),
                roleHint = roleHint,
            )
            else -> ResourceClassification(
                category = ResourceCategory.AUDIO_OTHER,
                subtype = ResourceSubtype.UNKNOWN,
                kind = AssetKind.AUDIO_OTHER,
                originalFormat = ext.ifBlank { "bin" },
                viewportBehavior = "Formato no clasificado; requiere inspección previa antes de incorporarse.",
                importSupported = false,
                previewSource = PreviewSourceType.ILLUSTRATIVE_BADGED,
                compatibilityNote = "Extensión '$ext' no soportada por el importador runtime actual.",
                exportCompatibility = ExportCompatibility(
                    supportedFormats = emptyList(),
                    warnings = listOf("Formato desconocido o no soportado en runtime."),
                ),
            )
        }
    }

    private fun modelGltfClassification(ext: String, isTerrain: Boolean): ResourceClassification =
        ResourceClassification(
            category = if (isTerrain) ResourceCategory.TERRAIN else ResourceCategory.GEOMETRY_MODEL,
            subtype = if (isTerrain) ResourceSubtype.TERRAIN_MESH else ResourceSubtype.GLB_GLTF,
            kind = if (isTerrain) AssetKind.TERRAIN else AssetKind.MODEL_3D,
            originalFormat = ext,
            viewportBehavior = if (isTerrain) {
                "Malla de terreno 3D real: conserva su elevación respecto a Y=0 sin reubicar sobre la grilla."
            } else {
                "Modelo 3D real importado con GLTFDocument; si se coloca en origen auto-alinea min.y al nivel de referencia Y=0."
            },
            importSupported = true,
            previewSource = PreviewSourceType.ENGINE_CAPTURE,
            compatibilityNote = "GLTFDocument nativo de Godot 4.8 (mallas, PBR, Skeleton3D, Skin y AnimationPlayer).",
            exportCompatibility = ExportCompatibility(
                supportedFormats = listOf("glb", "gltf", "tscn", "obj"),
                preservesGeometry = true,
                preservesMaterials = true,
                preservesTextures = true,
                preservesSkeleton = true,
                preservesAnimations = true,
                requiresSidecarFiles = ext == "gltf",
                warnings = if (ext == "gltf") {
                    listOf("glTF separado requiere archivos auxiliares .bin y texturas; usa GLB para paquete único.")
                } else {
                    emptyList()
                },
            ),
        )

    private fun fbxClassification(): ResourceClassification = ResourceClassification(
        category = ResourceCategory.GEOMETRY_MODEL,
        subtype = ResourceSubtype.FBX_MODEL,
        kind = AssetKind.MODEL_3D,
        originalFormat = "fbx",
        viewportBehavior = "Requiere FBXDocument compilado en runtime (ufbx); si no está presente, rechaza con diagnóstico claro o sugiere convertir a GLB.",
        importSupported = false, // Se verifica dinámicamente con ClassDB.class_exists("FBXDocument") en Godot
        previewSource = PreviewSourceType.ILLUSTRATIVE_BADGED,
        compatibilityNote = "FBX en runtime depende de que FBXDocument esté habilitado en Godot Android AAR; verificado en tiempo de ejecución.",
        exportCompatibility = ExportCompatibility(
            supportedFormats = listOf("glb", "tscn"),
            preservesGeometry = true,
            preservesMaterials = true,
            preservesTextures = true,
            preservesSkeleton = true,
            preservesAnimations = true,
            warnings = listOf("Godot no exporta a FBX en runtime; convierte/exporta a GLB o TSCN."),
        ),
    )

    private fun classifySceneResource(
        ext: String,
        text: String?,
        lower: String,
        hintLower: String,
    ): ResourceClassification {
        val body = text.orEmpty()
        val hasSkeletonOrAnim = body.contains("Skeleton3D") || body.contains("AnimationPlayer") || body.contains("AnimationTree")
        val isTerrain = hintLower.contains("terrain") || lower.contains("terrain") || body.contains("UnboundWorldStreaming")
        return when {
            isTerrain -> ResourceClassification(
                category = ResourceCategory.TERRAIN,
                subtype = if (body.contains("UnboundWorldStreaming")) ResourceSubtype.TERRAIN_CHUNKS else ResourceSubtype.TERRAIN_MESH,
                kind = AssetKind.TERRAIN,
                originalFormat = ext,
                viewportBehavior = "Terreno o mundo compuesto en escena nativa Godot conservando alturas reales sobre y bajo Y=0.",
                importSupported = ext == "tscn",
                previewSource = PreviewSourceType.ENGINE_CAPTURE,
                compatibilityNote = "Escena nativa Godot (.tscn) con soporte completo de nodos y recursos.",
                exportCompatibility = ExportCompatibility(
                    supportedFormats = listOf("tscn", "glb"),
                    preservesGeometry = true,
                    preservesMaterials = true,
                    preservesTextures = true,
                    preservesSkeleton = hasSkeletonOrAnim,
                    preservesAnimations = hasSkeletonOrAnim,
                    warnings = listOf("Exportar a GLB omite scripts GDScript y nodos de streaming procedural."),
                ),
            )
            hasSkeletonOrAnim -> ResourceClassification(
                category = ResourceCategory.ANIMATION,
                subtype = if (body.contains("AnimationTree")) ResourceSubtype.ANIMATION_TREE else ResourceSubtype.ANIMATION_PLAYER,
                kind = AssetKind.ANIMATION,
                originalFormat = ext,
                viewportBehavior = "Escena con Rig (Skeleton3D) y/o AnimationPlayer; habilita controles de reproducción de clips en el viewport.",
                importSupported = ext == "tscn",
                previewSource = PreviewSourceType.ENGINE_CAPTURE,
                compatibilityNote = "Rig/Animación nativo Godot 4.8.",
                exportCompatibility = ExportCompatibility(
                    supportedFormats = listOf("glb", "tscn"),
                    preservesGeometry = true,
                    preservesMaterials = true,
                    preservesTextures = true,
                    preservesSkeleton = true,
                    preservesAnimations = true,
                    warnings = listOf("AnimationTree debe hornearse o guardarse en .tscn; GLB exporta Skeleton3D + AnimationPlayer."),
                ),
            )
            else -> ResourceClassification(
                category = ResourceCategory.GEOMETRY_MODEL,
                subtype = ResourceSubtype.COMPOSITE_SCENE,
                kind = AssetKind.MODEL_3D,
                originalFormat = ext,
                viewportBehavior = "Escena compuesta nativa (.tscn) instanciable como subárbol real en /root/VertilSandbox.",
                importSupported = ext == "tscn",
                previewSource = PreviewSourceType.ENGINE_CAPTURE,
                compatibilityNote = if (ext == "scn") "Escena binaria .scn depende de compatibilidad de versión de motor." else "PackedScene .tscn nativa Godot 4.8.",
                exportCompatibility = ExportCompatibility(
                    supportedFormats = listOf("tscn", "glb"),
                    preservesGeometry = true,
                    preservesMaterials = true,
                    preservesTextures = true,
                    preservesSkeleton = true,
                    preservesAnimations = true,
                ),
            )
        }
    }

    private fun classifyTresResource(text: String?, lower: String): ResourceClassification {
        val body = text.orEmpty()
        return when {
            body.contains("ShaderMaterial") -> ResourceClassification(
                category = ResourceCategory.SHADER,
                subtype = ResourceSubtype.SHADER_SURFACE,
                kind = AssetKind.SHADER,
                originalFormat = "tres",
                viewportBehavior = "ShaderMaterial con uniforms listos para previsualizar en esfera de muestra o aplicar al nodo seleccionado.",
                importSupported = true,
                previewSource = PreviewSourceType.SHADER_SPHERE_RENDER,
                compatibilityNote = "ShaderMaterial nativo .tres compatible con MeshInstance3D / GeometryInstance3D.",
                exportCompatibility = ExportCompatibility(
                    supportedFormats = listOf("tres", "tscn"),
                    preservesMaterials = true,
                    requiresSidecarFiles = true,
                    warnings = listOf("Requiere conservar el .gdshader referenciado; GLB no soporta ShaderMaterial personalizado."),
                ),
            )
            body.contains("StandardMaterial3D") -> ResourceClassification(
                category = ResourceCategory.MATERIAL_TEXTURE,
                subtype = ResourceSubtype.PBR_MATERIAL,
                kind = AssetKind.PBR_MATERIAL,
                originalFormat = "tres",
                viewportBehavior = "Material PBR StandardMaterial3D aplicable a mallas seleccionadas o escenario de esfera PBR.",
                importSupported = true,
                previewSource = PreviewSourceType.SHADER_SPHERE_RENDER,
                compatibilityNote = "StandardMaterial3D nativo .tres.",
                exportCompatibility = ExportCompatibility(
                    supportedFormats = listOf("tres", "tscn", "glb"),
                    preservesMaterials = true,
                    preservesTextures = true,
                    requiresSidecarFiles = true,
                ),
            )
            body.contains("Environment") || body.contains("Sky") -> ResourceClassification(
                category = ResourceCategory.ENVIRONMENT,
                subtype = ResourceSubtype.ENV_WORLD_ENVIRONMENT,
                kind = AssetKind.HDRI_SKY,
                originalFormat = "tres",
                viewportBehavior = "Recurso ambiental aplicado a WorldEnvironment sin generar geometría.",
                importSupported = true,
                previewSource = PreviewSourceType.HDRI_TONEMAPPED,
                compatibilityNote = "Environment / Sky nativo Godot 4.8.",
                exportCompatibility = ExportCompatibility(
                    supportedFormats = listOf("tres", "tscn"),
                    warnings = listOf("GLB no incluye WorldEnvironment completo; usa .tscn/.tres."),
                ),
            )
            body.contains("AnimationLibrary") || body.contains("Animation") -> ResourceClassification(
                category = ResourceCategory.ANIMATION,
                subtype = if (body.contains("AnimationLibrary")) ResourceSubtype.ANIMATION_LIBRARY else ResourceSubtype.ANIMATION_CLIP,
                kind = AssetKind.ANIMATION,
                originalFormat = "tres",
                viewportBehavior = "Clip/Biblioteca de animación aplicable a AnimationPlayer de un rig compatible.",
                importSupported = true,
                previewSource = PreviewSourceType.ILLUSTRATIVE_BADGED,
                compatibilityNote = "Animation / AnimationLibrary .tres nativo.",
                exportCompatibility = ExportCompatibility(
                    supportedFormats = listOf("tres", "tscn", "glb"),
                    preservesAnimations = true,
                ),
            )
            else -> ResourceClassification(
                category = ResourceCategory.AUDIO_OTHER,
                subtype = if (lower.contains("theme")) ResourceSubtype.UI_RESOURCE else ResourceSubtype.UNKNOWN,
                kind = AssetKind.AUDIO_OTHER,
                originalFormat = "tres",
                viewportBehavior = "Recurso genérico Godot (.tres).",
                importSupported = true,
                previewSource = PreviewSourceType.ILLUSTRATIVE_BADGED,
                compatibilityNote = "Recurso Godot .tres.",
                exportCompatibility = ExportCompatibility(supportedFormats = listOf("tres", "tscn")),
            )
        }
    }

    private fun classifyShaderSource(text: String?): ResourceClassification {
        val body = text.orEmpty()
        val stMatch = Regex("""shader_type\s+([a-zA-Z0-9_]+)""").find(body)
        val st = stMatch?.groupValues?.getOrNull(1)?.lowercase() ?: "spatial"
        val subtype = when (st) {
            "sky" -> ResourceSubtype.SHADER_ENVIRONMENT
            "particles" -> ResourceSubtype.SHADER_PARTICLES
            "canvas_item" -> ResourceSubtype.SHADER_POSTPROCESS
            else -> ResourceSubtype.SHADER_SURFACE
        }
        return ResourceClassification(
            category = ResourceCategory.SHADER,
            subtype = subtype,
            kind = AssetKind.SHADER,
            originalFormat = "gdshader",
            viewportBehavior = when (st) {
                "sky" -> "Shader de entorno aplicado al SkyMaterial de WorldEnvironment."
                "particles" -> "Shader de partículas asignable a GPUParticles3D/CPUParticles3D (process_material)."
                "canvas_item" -> "Shader 2D / postproceso asignable a CanvasItem / ColorRect."
                else -> "Shader espacial compilado en ShaderMaterial; se previsualiza en esfera o se aplica a una superficie 3D seleccionada."
            },
            importSupported = true,
            previewSource = PreviewSourceType.SHADER_SPHERE_RENDER,
            compatibilityNote = "Shader Godot 4.8 (shader_type $st).",
            exportCompatibility = ExportCompatibility(
                supportedFormats = listOf("gdshader", "tres", "tscn"),
                preservesMaterials = true,
                requiresSidecarFiles = true,
                warnings = listOf("Los shaders GLSL de Godot (.gdshader) NO son exportables a GLB/OBJ; se preservan en .gdshader/.tres/.tscn."),
            ),
        )
    }

    private fun classifyRasterImage(ext: String, lower: String, hintLower: String): ResourceClassification {
        if (hintLower.contains("heightmap") || lower.contains("heightmap") || lower.contains("_height") || lower.contains("_disp")) {
            return heightmapClassification(ext)
        }
        if (hintLower.contains("hdri") || hintLower.contains("sky") || lower.contains("skybox") || lower.contains("equirect")) {
            return hdriClassification(ext)
        }
        val subtype = when {
            hintLower.contains("normal") || lower.contains("_nor") || lower.contains("normal") -> ResourceSubtype.TEXTURE_NORMAL
            hintLower.contains("rough") || lower.contains("rough") -> ResourceSubtype.TEXTURE_ROUGHNESS
            hintLower.contains("metal") || lower.contains("metal") -> ResourceSubtype.TEXTURE_METALLIC
            hintLower.contains("ao") || lower.contains("_ao") || lower.contains("occlusion") -> ResourceSubtype.TEXTURE_AO
            else -> ResourceSubtype.TEXTURE_ALBEDO
        }
        return ResourceClassification(
            category = ResourceCategory.MATERIAL_TEXTURE,
            subtype = subtype,
            kind = AssetKind.PBR_MATERIAL,
            originalFormat = ext,
            viewportBehavior = "Textura 2D real: se previsualiza en 2D y se aplica al canal ${subtype.label} del nodo 3D o esfera de muestra PBR.",
            importSupported = true,
            previewSource = PreviewSourceType.EXTRACTED_TEXTURE,
            compatibilityNote = "Imagen $ext cargada con Image.load() en runtime.",
            exportCompatibility = ExportCompatibility(
                supportedFormats = listOf(ext, "tres", "glb", "tscn"),
                preservesMaterials = true,
                preservesTextures = true,
                requiresSidecarFiles = true,
            ),
        )
    }

    private fun heightmapClassification(ext: String): ResourceClassification = ResourceClassification(
        category = ResourceCategory.TERRAIN,
        subtype = ResourceSubtype.TERRAIN_HEIGHTMAP,
        kind = AssetKind.TERRAIN,
        originalFormat = ext,
        viewportBehavior = "Heightmap convertido en malla de terreno 3D real (ArrayMesh + colisión) que cruza Y=0 según sus alturas.",
        importSupported = true,
        previewSource = PreviewSourceType.TERRAIN_HEIGHTMAP_RENDER,
        compatibilityNote = "Heightmap $ext convertido a malla 3D desplazada y cuerpo físico StaticBody3D.",
        exportCompatibility = ExportCompatibility(
            supportedFormats = listOf("glb", "obj", "tscn"),
            preservesGeometry = true,
            preservesMaterials = true,
            requiresSidecarFiles = true,
            warnings = listOf("Exportar como GLB/OBJ convierte el heightmap en malla triangular horneada."),
        ),
    )

    private fun hdriClassification(ext: String): ResourceClassification = ResourceClassification(
        category = ResourceCategory.ENVIRONMENT,
        subtype = ResourceSubtype.ENV_HDRI,
        kind = AssetKind.HDRI_SKY,
        originalFormat = ext,
        viewportBehavior = "Mapa equirectangular HDRI aplicado a PanoramaSkyMaterial en WorldEnvironment con tonemap ACES; nunca crea cajas/planos 3D.",
        importSupported = true,
        previewSource = PreviewSourceType.HDRI_TONEMAPPED,
        compatibilityNote = "Entorno $ext soportado por Image.load() + PanoramaSkyMaterial.",
        exportCompatibility = ExportCompatibility(
            supportedFormats = listOf("tscn", "tres", ext),
            requiresSidecarFiles = true,
            warnings = listOf("GLB no almacena WorldEnvironment ni cielo HDRI; usa .tscn/.tres."),
        ),
    )

    private fun isLikelyText(bytes: ByteArray): Boolean {
        val sampleLen = minOf(bytes.size, 256)
        var nonPrintable = 0
        for (i in 0 until sampleLen) {
            val b = bytes[i].toInt() and 0xFF
            if (b == 0) return false
            if (b < 0x09 || (b in 0x0E..0x1F)) nonPrintable++
        }
        return nonPrintable <= sampleLen / 10
    }

    fun rulesFor(category: ResourceCategory): CategoryRuleSpec = when (category) {
        ResourceCategory.GEOMETRY_MODEL -> CategoryRuleSpec(
            category = category,
            represents = "Mallas 3D, props, arquitectura, vehículos o escenas compuestas.",
            importMechanism = "GLTFDocument (.glb/.gltf), parser runtime OBJ/MTL (.obj), PackedScene (.tscn) o FBXDocument si el binario AAR lo incluye.",
            viewportPlacementRule = "Aparece como geometría 3D real. Si se ubica en origen sin offset manual, su base (AABB min.y) se apoya limpiamente en Y=0.",
            aiOperations = listOf("Inspeccionar AABB y triángulos", "Instanciar/escalar/rotar", "Aplicar materiales PBR", "Validar presupuesto móvil"),
            exportRule = "GLB conserva mallas, PBR, texturas, Skeleton3D y animaciones; OBJ exporta solo malla + MTL básico.",
            incompatibilities = listOf("FBX sin módulo ufbx en runtime", "Mallas por encima del presupuesto móvil"),
        )
        ResourceCategory.MATERIAL_TEXTURE -> CategoryRuleSpec(
            category = category,
            represents = "Mapas de superficie (Albedo, Normal, Roughness, Metallic, AO) o materiales StandardMaterial3D.",
            importMechanism = "Image.load() -> ImageTexture -> StandardMaterial3D (o ResourceLoader para .tres).",
            viewportPlacementRule = "Nunca spawnea cajas arbitrarias permanentes; se aplica a la malla seleccionada o a la esfera de demostración temporal.",
            aiOperations = listOf("Asignar canales PBR completos", "Ajustar tiling UV, metallic y roughness", "Previsualizar en esfera"),
            exportRule = "Se embebe automáticamente en GLB junto a una malla, o se exporta como .tres/.tscn con sus texturas auxiliares.",
            incompatibilities = listOf("No se puede aplicar como textura 2D a AudioStreamPlayer o luces"),
        )
        ResourceCategory.SHADER -> CategoryRuleSpec(
            category = category,
            represents = "Programas GLSL Godot (spatial, sky, particles, canvas_item).",
            importMechanism = "Compilación dinámica en Shader.code + asignación a ShaderMaterial e inspección de uniforms.",
            viewportPlacementRule = "Solo se aplica sobre superficies compatibles (o cielo si shader_type sky / partículas si particles) y expone uniforms editables.",
            aiOperations = listOf("Compilar y validar errores de sintaxis", "Ajustar uniforms en vivo", "Aplicar a nodo compatible o esfera demo"),
            exportRule = "Solo exportable en formatos nativos (.gdshader, .tres, .tscn); GLB y OBJ no conservan shaders Godot personalizados.",
            incompatibilities = listOf("Shader spatial no aplica a SkyMaterial; shader sky no aplica a MeshInstance3D"),
        )
        ResourceCategory.TERRAIN -> CategoryRuleSpec(
            category = category,
            represents = "Heightmaps, mallas geográficas, chunks procedurales y dispersión MultiMesh.",
            importMechanism = "Image heightmap -> ArrayMesh + StaticBody3D / UnboundWorldStreaming.",
            viewportPlacementRule = "Se renderiza como superficie 3D continua respetando elevaciones positivas y negativas que cruzan Y=0; la grilla no lo recorta.",
            aiOperations = listOf("Generar malla desde heightmap", "Definir biomas y semillas", "Poblar vegetación MultiMesh"),
            exportRule = "Mallas y heightmaps horneados pueden exportarse a GLB/OBJ; chunks procedurales requieren .tscn.",
            incompatibilities = listOf("Heightmap sin textura válida o terreno por chunks en GLB sin hornear"),
        )
        ResourceCategory.ANIMATION -> CategoryRuleSpec(
            category = category,
            represents = "Skeleton3D, Skin, AnimationPlayer, AnimationLibrary, AnimationTree y clips clave.",
            importMechanism = "GLTFDocument o .tscn/.tres nativo; extracción de huesos y lista de clips.",
            viewportPlacementRule = "Mantiene jerarquía de huesos y añade barra de reproducción/pausa/velocidad para validar movimiento.",
            aiOperations = listOf("Listar clips y huesos", "Añadir clips procedurales", "Reproducir, pausar, seek"),
            exportRule = "GLB conserva Skeleton3D, Skin y AnimationPlayer; AnimationTree y curvas avanzadas requieren .tscn.",
            incompatibilities = listOf("OBJ descarta esqueletos y animaciones"),
        )
        ResourceCategory.ENVIRONMENT -> CategoryRuleSpec(
            category = category,
            represents = "HDRI equirectangulares, Sky, Skybox, WorldEnvironment e iluminación atmosférica.",
            importMechanism = "Image.load() -> PanoramaSkyMaterial / ProceduralSkyMaterial -> WorldEnvironment con ACES.",
            viewportPlacementRule = "Afecta la iluminación global IBL y el fondo del viewport sin crear mallas ni bloquear la grilla.",
            aiOperations = listOf("Asignar HDRI", "Configurar exposición, glow, niebla y luces direccionales"),
            exportRule = "Se guarda en .tres/.tscn; GLB no exporta WorldEnvironment.",
            incompatibilities = listOf("Un HDRI no debe usarse como geometría sólida"),
        )
        ResourceCategory.AUDIO_OTHER -> CategoryRuleSpec(
            category = category,
            represents = "Audio WAV/OGG/MP3, fuentes TTF/OTF, recursos UI, scripts GDScript y escenas completas.",
            importMechanism = "Loaders nativos runtime (RIFF WAV, OggVorbis, MP3, FontFile, GDScript sandbox).",
            viewportPlacementRule = "Audio usa reproductor/ondas y buses; nunca se convierte en cajas 3D. Fuentes y scripts se adjuntan a nodos compatibles.",
            aiOperations = listOf("Reproducir en buses 2D/3D", "Vincular SFX a señales", "Validar y adjuntar scripts"),
            exportRule = "Requiere conservar archivos originales/sidecar o empaquetado dentro del proyecto .tscn.",
            incompatibilities = listOf("No exportable en GLB/OBJ; scripts prohibidos si usan OS/HTTPRequest"),
        )
    }
}
