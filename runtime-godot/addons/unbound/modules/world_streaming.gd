class_name UnboundWorldStreaming
extends Node
## WorldStreaming (Fase 3 Opt-In) — Streaming de chunks 3D, biomas, semilla
## procedural determinista (FastNoiseLite) y presupuestos de densidad móvil.
## Cero supuestos de género y sin dependencias obligatorias.

signal chunk_loaded(coord: Vector2i, chunk_node: Node3D)
signal chunk_unloaded(coord: Vector2i)

var chunk_size: float = 32.0
var active_radius: int = 1
var max_chunks_per_step: int = 4
var target_node_path: NodePath = NodePath("")
var auto_step: bool = false
var create_ground_mesh: bool = true
var ground_subdivisions: int = 12

var world_seed: int = 1337
var noise_frequency: float = 0.025
var height_amplitude: float = 4.0

var _noise: FastNoiseLite = FastNoiseLite.new()
var _biomes: Dictionary = {}
var _biome_order: Array[String] = []
var _density_rules: Dictionary = {}
var _spawn_totals: Dictionary = {}  # categoría -> instancias vivas (respeta total_cap)
var _loaded_chunks: Dictionary = {}  # Vector2i -> Node3D
var _last_center: Vector2i = Vector2i(999999, 999999)
var _last_focus: Vector3 = Vector3.ZERO
var _has_focus: bool = false
var _pending_coords: Array[Vector2i] = []


func _ready() -> void:
        _sync_noise()


func _process(_delta: float) -> void:
        if not auto_step or target_node_path.is_empty():
                return
        var target := get_node_or_null(target_node_path) as Node3D
        if target != null:
                update_focus(target.global_position)


func _sync_noise() -> void:
        _noise.seed = world_seed
        _noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
        _noise.frequency = noise_frequency


func set_seed(seed_value: Variant, frequency: float = 0.025, amplitude: float = 4.0) -> Dictionary:
        if seed_value is int or seed_value is float:
                world_seed = int(seed_value)
        else:
                world_seed = int(String(seed_value).hash())
        noise_frequency = clampf(frequency, 0.0005, 1.0)
        height_amplitude = clampf(amplitude, 0.0, 512.0)
        _sync_noise()
        # Regenerar los chunks ya cargados para que el terreno refleje la nueva semilla.
        var chunks_regenerados := 0
        if not _loaded_chunks.is_empty() and _has_focus:
                chunks_regenerados = _loaded_chunks.size()
                _regenerar_chunks()
        return {
                "seed": world_seed,
                "frequency": noise_frequency,
                "height_amplitude": height_amplitude,
                "chunks_regenerados": chunks_regenerados,
        }


func sample_height(world_x: float, world_z: float) -> float:
        return _noise.get_noise_2d(world_x, world_z) * height_amplitude


func sample_normal(world_x: float, world_z: float) -> Vector3:
        var eps := 0.35
        var h_l := sample_height(world_x - eps, world_z)
        var h_r := sample_height(world_x + eps, world_z)
        var h_d := sample_height(world_x, world_z - eps)
        var h_u := sample_height(world_x, world_z + eps)
        var tangent_x := Vector3(eps * 2.0, h_r - h_l, 0.0)
        var tangent_z := Vector3(0.0, h_u - h_d, eps * 2.0)
        return tangent_z.cross(tangent_x).normalized()


func configure_streaming(cfg: Dictionary) -> Dictionary:
        chunk_size = clampf(float(cfg.get("chunk_size", chunk_size)), 4.0, 256.0)
        active_radius = clampi(int(cfg.get("active_radius", active_radius)), 0, 10)
        max_chunks_per_step = clampi(int(cfg.get("max_chunks_per_step", max_chunks_per_step)), 1, 32)
        create_ground_mesh = bool(cfg.get("create_ground_mesh", create_ground_mesh))
        ground_subdivisions = clampi(int(cfg.get("ground_subdivisions", ground_subdivisions)), 0, 32)
        auto_step = bool(cfg.get("auto_step", auto_step))
        if cfg.has("target"):
                target_node_path = NodePath(String(cfg.get("target", "")))

        var initial_pos := Vector3.ZERO
        if cfg.get("focus_position") is Vector3:
                initial_pos = cfg["focus_position"] as Vector3
        elif not target_node_path.is_empty():
                var target := get_node_or_null(target_node_path) as Node3D
                if target != null:
                        initial_pos = target.global_position

        if bool(cfg.get("step_now", true)):
                update_focus(initial_pos, true)

        return {
                "chunk_size": chunk_size,
                "active_radius": active_radius,
                "max_chunks_per_step": max_chunks_per_step,
                "loaded_count": _loaded_chunks.size(),
                "loaded_coords": get_loaded_coord_strings(),
        }


func define_biome(biome_id: String, cfg: Dictionary) -> Dictionary:
        var bid := biome_id.strip_edges()
        if bid == "":
                return { "ok": false, "error": "id de bioma vacío" }
        var ground_col := Color(0.20, 0.38, 0.18, 1.0)
        if cfg.get("ground_color") is Color:
                ground_col = cfg["ground_color"] as Color
        var entry := {
                "id": bid,
                "min_height": float(cfg.get("min_height", -100.0)),
                "max_height": float(cfg.get("max_height", 100.0)),
                "ground_color": ground_col,
                "roughness": clampf(float(cfg.get("roughness", 0.88)), 0.0, 1.0),
                "metallic": clampf(float(cfg.get("metallic", 0.0)), 0.0, 1.0),
                "density_multiplier": clampf(float(cfg.get("density_multiplier", 1.0)), 0.0, 4.0),
                "tags": cfg.get("tags", []) if cfg.get("tags", []) is Array else [],
        }
        _biomes[bid] = entry
        if not _biome_order.has(bid):
                _biome_order.append(bid)
        _rebuild_loaded_chunks()
        return {
                "ok": true,
                "biome_id": bid,
                "total_biomes": _biomes.size(),
                "min_height": entry["min_height"],
                "max_height": entry["max_height"],
        }


func sample_biome_for_height(h: float) -> Dictionary:
        for bid in _biome_order:
                var b: Dictionary = _biomes[bid]
                if h >= float(b["min_height"]) and h <= float(b["max_height"]):
                        return b
        if not _biome_order.is_empty():
                return _biomes[_biome_order[0]] as Dictionary
        return {}


func define_entity_density(category: String, cfg: Dictionary) -> Dictionary:
        var cat := category.strip_edges()
        if cat == "":
                return { "ok": false, "error": "categoría de densidad vacía" }
        var per_chunk := clampi(int(cfg.get("per_chunk_max", 24)), 0, 512)
        var total_cap := clampi(int(cfg.get("total_cap", 256)), 0, 4096)
        var min_spacing := maxf(0.25, float(cfg.get("min_spacing", 2.0)))
        var lod_end := maxf(8.0, float(cfg.get("lod_end", 60.0)))
        var min_scale := clampf(float(cfg.get("min_scale", 0.8)), 0.05, 20.0)
        var max_scale := maxf(min_scale, clampf(float(cfg.get("max_scale", 1.2)), 0.05, 25.0))
        var rule := {
                "category": cat,
                "per_chunk_max": per_chunk,
                "total_cap": total_cap,
                "min_spacing": min_spacing,
                "lod_end": lod_end,
                "min_scale": min_scale,
                "max_scale": max_scale,
                "y_offset": clampf(float(cfg.get("y_offset", 0.0)), -50.0, 50.0),
                "random_rotation": bool(cfg.get("random_rotation", true)),
                "mesh": String(cfg.get("mesh", "")).strip_edges(),
        }
        var col_v: Variant = cfg.get("color", null)
        if col_v is Color:
                rule["color"] = col_v
        elif col_v is String and String(col_v).strip_edges() != "":
                rule["color"] = Color.from_string(String(col_v).strip_edges(), Color.WHITE)
        _density_rules[cat] = rule
        return {
                "ok": true,
                "rule": rule,
                "categories": _density_rules.keys(),
        }


func get_density_rule(category: String) -> Dictionary:
        return (_density_rules.get(category, {}) as Dictionary)


func world_to_chunk(world_pos: Vector3) -> Vector2i:
        return Vector2i(int(floor(world_pos.x / chunk_size)), int(floor(world_pos.z / chunk_size)))


func update_focus(world_pos: Vector3, flush_all: bool = false) -> Dictionary:
        _last_focus = world_pos
        _has_focus = true
        var center := world_to_chunk(world_pos)
        var desired: Dictionary = {}
        for dx in range(-active_radius, active_radius + 1):
                for dz in range(-active_radius, active_radius + 1):
                        var c := Vector2i(center.x + dx, center.y + dz)
                        desired[c] = true

        var unloaded_now: Array = []
        var current_keys: Array = _loaded_chunks.keys()
        for raw_k in current_keys:
                var kc := raw_k as Vector2i
                if not desired.has(kc):
                        var cnode := _loaded_chunks[kc] as Node3D
                        _loaded_chunks.erase(kc)
                        if cnode != null and is_instance_valid(cnode):
                                _descartar_contadores_densidad(cnode)
                                if cnode.get_parent() == self:
                                        remove_child(cnode)
                                cnode.free()
                        chunk_unloaded.emit(kc)
                        unloaded_now.append("%d,%d" % [kc.x, kc.y])

        if center != _last_center or _pending_coords.is_empty():
                _pending_coords.clear()
                for raw_d in desired.keys():
                        var dc := raw_d as Vector2i
                        if not _loaded_chunks.has(dc):
                                _pending_coords.append(dc)
                _last_center = center

        var budget := _pending_coords.size() if flush_all else mini(max_chunks_per_step, _pending_coords.size())
        var loaded_now: Array = []
        for _i in range(budget):
                if _pending_coords.is_empty():
                        break
                var coord: Vector2i = _pending_coords.pop_front()
                if _loaded_chunks.has(coord):
                        continue
                var created := _create_chunk_node(coord)
                _loaded_chunks[coord] = created
                chunk_loaded.emit(coord, created)
                loaded_now.append("%d,%d" % [coord.x, coord.y])

        return {
                "center_chunk": "%d,%d" % [center.x, center.y],
                "loaded_now": loaded_now,
                "unloaded_now": unloaded_now,
                "total_loaded": _loaded_chunks.size(),
        }


func _rebuild_loaded_chunks() -> void:
        if _loaded_chunks.is_empty():
                return
        var coords: Array = _loaded_chunks.keys()
        for raw_k in coords:
                var coord := raw_k as Vector2i
                var old_node := _loaded_chunks[coord] as Node3D
                if old_node != null and is_instance_valid(old_node):
                        if old_node.get_parent() == self:
                                remove_child(old_node)
                        old_node.free()
                _loaded_chunks[coord] = _create_chunk_node(coord)


func _build_terrain_chunk_mesh(center_x: float, center_z: float, subdivs: int = 8) -> Dictionary:
        var half := chunk_size * 0.5
        var st := SurfaceTool.new()
        st.begin(Mesh.PRIMITIVE_TRIANGLES)

        var grid_verts: Array = []
        var grid_cols: Array = []
        var grid_norms: Array = []
        var dominant_roughness := 0.88
        var dominant_metallic := 0.0

        for iz in range(subdivs + 1):
                var row_v: Array = []
                var row_c: Array = []
                var row_n: Array = []
                var tz := float(iz) / float(subdivs)
                var lz := -half + tz * chunk_size
                var wz := center_z + lz
                for ix in range(subdivs + 1):
                        var tx := float(ix) / float(subdivs)
                        var lx := -half + tx * chunk_size
                        var wx := center_x + lx
                        var vy := sample_height(wx, wz)
                        var wn := sample_normal(wx, wz)
                        var b := sample_biome_for_height(vy)
                        var base_col := Color(0.20, 0.36, 0.22, 1.0)
                        if not b.is_empty():
                                base_col = b["ground_color"] as Color
                                dominant_roughness = float(b.get("roughness", dominant_roughness))
                                dominant_metallic = float(b.get("metallic", dominant_metallic))
                        # Variación orgánica suave por altura para lectura visual de relieve
                        var shade := clampf(0.86 + (vy / maxf(height_amplitude, 1.0)) * 0.16, 0.72, 1.12)
                        var vcol := Color(
                                clampf(base_col.r * shade, 0.0, 1.0),
                                clampf(base_col.g * shade, 0.0, 1.0),
                                clampf(base_col.b * shade, 0.0, 1.0),
                                1.0
                        )
                        row_v.append(Vector3(lx, vy, lz))
                        row_c.append(vcol)
                        row_n.append(wn)
                grid_verts.append(row_v)
                grid_cols.append(row_c)
                grid_norms.append(row_n)

        for iz in range(subdivs):
                for ix in range(subdivs):
                        var v00: Vector3 = grid_verts[iz][ix]
                        var v10: Vector3 = grid_verts[iz][ix + 1]
                        var v01: Vector3 = grid_verts[iz + 1][ix]
                        var v11: Vector3 = grid_verts[iz + 1][ix + 1]

                        var c00: Color = grid_cols[iz][ix]
                        var c10: Color = grid_cols[iz][ix + 1]
                        var c01: Color = grid_cols[iz + 1][ix]
                        var c11: Color = grid_cols[iz + 1][ix + 1]

                        var n00: Vector3 = grid_norms[iz][ix]
                        var n10: Vector3 = grid_norms[iz][ix + 1]
                        var n01: Vector3 = grid_norms[iz + 1][ix]
                        var n11: Vector3 = grid_norms[iz + 1][ix + 1]

                        st.set_normal(n00)
                        st.set_color(c00)
                        st.set_uv(Vector2(float(ix) / subdivs, float(iz) / subdivs))
                        st.add_vertex(v00)
                        st.set_normal(n10)
                        st.set_color(c10)
                        st.set_uv(Vector2(float(ix + 1) / subdivs, float(iz) / subdivs))
                        st.add_vertex(v10)
                        st.set_normal(n11)
                        st.set_color(c11)
                        st.set_uv(Vector2(float(ix + 1) / subdivs, float(iz + 1) / subdivs))
                        st.add_vertex(v11)

                        st.set_normal(n00)
                        st.set_color(c00)
                        st.set_uv(Vector2(float(ix) / subdivs, float(iz) / subdivs))
                        st.add_vertex(v00)
                        st.set_normal(n11)
                        st.set_color(c11)
                        st.set_uv(Vector2(float(ix + 1) / subdivs, float(iz + 1) / subdivs))
                        st.add_vertex(v11)
                        st.set_normal(n01)
                        st.set_color(c01)
                        st.set_uv(Vector2(float(ix) / subdivs, float(iz + 1) / subdivs))
                        st.add_vertex(v01)

        return {
                "mesh": st.commit(),
                "roughness": dominant_roughness,
                "metallic": dominant_metallic,
        }


func _create_terrain_shader_material(roughness_val: float, metallic_val: float) -> ShaderMaterial:
        var sh := Shader.new()
        sh.code = """shader_type spatial;
render_mode cull_back;

uniform float base_roughness = 0.88;
uniform float base_metallic = 0.0;

varying vec3 v_world_pos;
varying vec3 v_world_normal;

float hash21(vec2 p) {
        p = fract(p * vec2(127.1, 311.7));
        p += dot(p, p + 34.5);
        return fract(p.x * p.y);
}

float vnoise(vec2 p) {
        vec2 i = floor(p);
        vec2 f = fract(p);
        f = f * f * (3.0 - 2.0 * f);
        return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
                   mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
        v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
        v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
        float macro_n = vnoise(v_world_pos.xz * 0.14);
        float micro_n = vnoise(v_world_pos.xz * 1.45);
        float detail = mix(macro_n, micro_n, 0.42);
        vec3 base_albedo = COLOR.rgb * (0.86 + detail * 0.28);
        float slope = 1.0 - clamp(v_world_normal.y, 0.0, 1.0);
        float cliff_mask = smoothstep(0.16, 0.48, slope);
        vec3 earth_rock = mix(vec3(0.28, 0.25, 0.21), vec3(0.40, 0.37, 0.32), micro_n);
        ALBEDO = mix(base_albedo, earth_rock, cliff_mask * 0.72);
        ROUGHNESS = clamp(base_roughness + (micro_n - 0.5) * 0.10 - cliff_mask * 0.06, 0.45, 0.98);
        METALLIC = base_metallic;
        SPECULAR = 0.24;
}
"""
        var sm := ShaderMaterial.new()
        sm.shader = sh
        sm.set_shader_parameter("base_roughness", roughness_val)
        sm.set_shader_parameter("base_metallic", metallic_val)
        return sm


func _create_chunk_node(coord: Vector2i) -> Node3D:
        var chunk := Node3D.new()
        chunk.name = "Chunk_%d_%d" % [coord.x, coord.y]
        var center_x := (float(coord.x) + 0.5) * chunk_size
        var center_z := (float(coord.y) + 0.5) * chunk_size
        var h := sample_height(center_x, center_z)
        chunk.position = Vector3(center_x, 0.0, center_z)
        chunk.set_meta("chunk_coord", coord)
        chunk.set_meta("chunk_seed", hash("%d:%d:%d" % [world_seed, coord.x, coord.y]))

        var biome := sample_biome_for_height(h)
        if not biome.is_empty():
                chunk.set_meta("biome_id", String(biome["id"]))

        if create_ground_mesh:
                var mi := MeshInstance3D.new()
                mi.name = "Ground"
                var built := _build_terrain_chunk_mesh(center_x, center_z, maxi(ground_subdivisions, 4))
                mi.mesh = built["mesh"] as ArrayMesh
                mi.material_override = _create_terrain_shader_material(
                        float(built.get("roughness", 0.88)),
                        float(built.get("metallic", 0.0))
                )
                chunk.add_child(mi)

        # Decoración procedural por reglas de densidad (entity_density_define).
        if not _density_rules.is_empty():
                _spawn_densidades(chunk, center_x, center_z, biome)

        add_child(chunk)
        return chunk


func _spawn_densidades(chunk: Node3D, center_x: float, center_z: float, biome: Dictionary) -> void:
        var multiplicador := 1.0
        if not biome.is_empty():
                multiplicador = clampf(float(biome.get("density_multiplier", 1.0)), 0.0, 4.0)
        var chunk_seed: int = chunk.get_meta("chunk_seed", 0)
        var half := chunk_size * 0.5
        var contadores: Dictionary = {}
        for raw_cat in _density_rules.keys():
                var cat := String(raw_cat)
                var rule := _density_rules[raw_cat] as Dictionary
                var per_chunk := int(rule.get("per_chunk_max", 0))
                if per_chunk <= 0:
                        continue
                var total_cap := int(rule.get("total_cap", 0))
                var vivas := int(_spawn_totals.get(cat, 0))
                if total_cap > 0 and vivas >= total_cap:
                        continue
                var presupuesto := per_chunk
                if total_cap > 0:
                        presupuesto = mini(per_chunk, total_cap - vivas)
                presupuesto = int(round(float(presupuesto) * multiplicador))
                if presupuesto <= 0:
                        continue
                var mesh := _resolver_malla_decoracion(cat, rule)
                if mesh == null:
                        continue
                var rng := RandomNumberGenerator.new()
                rng.seed = hash([chunk_seed, cat])
                var min_scale := clampf(float(rule.get("min_scale", 0.8)), 0.05, 20.0)
                var max_scale := maxf(min_scale, clampf(float(rule.get("max_scale", 1.2)), 0.05, 25.0))
                var y_offset := float(rule.get("y_offset", 0.0))
                var rotar := bool(rule.get("random_rotation", true))
                var mm := MultiMesh.new()
                mm.transform_format = MultiMesh.TRANSFORM_3D
                mm.mesh = mesh
                mm.instance_count = presupuesto
                # Grilla con jitter determinista: respeta min_spacing cuando la celda lo permite.
                var celdas := ceili(sqrt(float(presupuesto)))
                var celda := chunk_size / float(maxi(celdas, 1))
                var min_spacing := float(rule.get("min_spacing", 0.0))
                var idx := 0
                for gz in range(celdas):
                        for gx in range(celdas):
                                if idx >= presupuesto:
                                        break
                                var px := -half + (float(gx) + 0.5) * celda
                                var pz := -half + (float(gz) + 0.5) * celda
                                if celda >= min_spacing and celda > 0.0:
                                        var jitter := maxf(0.0, celda - min_spacing) * 0.5
                                        px += rng.randf_range(-jitter, jitter)
                                        pz += rng.randf_range(-jitter, jitter)
                                else:
                                        px = rng.randf_range(-half, half)
                                        pz = rng.randf_range(-half, half)
                                var sc := rng.randf_range(min_scale, max_scale)
                                var yaw := rng.randf_range(0.0, TAU) if rotar else 0.0
                                var wy := sample_height(center_x + px, center_z + pz) + y_offset
                                mm.set_instance_transform(idx, Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(sc, sc, sc)), Vector3(px, wy, pz)))
                                idx += 1
                var mmi := MultiMeshInstance3D.new()
                mmi.name = "Density_%s" % _sanea_nombre_nodo(cat)
                mmi.multimesh = mm
                var lod_end := float(rule.get("lod_end", 0.0))
                if lod_end > 0.0:
                        mmi.visibility_range_end = lod_end
                        mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
                var col: Variant = rule.get("color", null)
                if col is Color and mesh.get_surface_count() > 0 and mesh.surface_get_material(0) == null:
                        var mat := StandardMaterial3D.new()
                        mat.albedo_color = col
                        mmi.material_override = mat
                chunk.add_child(mmi)
                contadores[cat] = idx
                _spawn_totals[cat] = vivas + idx
        if not contadores.is_empty():
                chunk.set_meta("density_counts", contadores)


func _resolver_malla_decoracion(cat: String, rule: Dictionary) -> Mesh:
        var mesh_obj: Variant = rule.get("mesh_instancia", null)
        if mesh_obj is Mesh:
                return mesh_obj as Mesh
        var shape := String(rule.get("mesh", "")).strip_edges().to_lower()
        if shape == "":
                var cat_lower := cat.to_lower()
                if cat_lower.contains("arbol") or cat_lower.contains("árbol") or cat_lower.contains("tree"):
                        shape = "cilindro"
                elif cat_lower.contains("pasto") or cat_lower.contains("grass") or cat_lower.contains("hierba"):
                        shape = "esfera"
                else:
                        shape = "caja"
        match shape:
                "caja", "box":
                        var caja := BoxMesh.new()
                        caja.size = Vector3(0.8, 1.4, 0.8)
                        return caja
                "cilindro", "cylinder":
                        var cil := CylinderMesh.new()
                        cil.top_radius = 0.25
                        cil.bottom_radius = 0.35
                        cil.height = 1.8
                        return cil
                "esfera", "sphere":
                        var esf := SphereMesh.new()
                        esf.radius = 0.5
                        esf.height = 1.0
                        return esf
        return null


func set_density_mesh(category: String, mesh: Mesh) -> bool:
        var cat := category.strip_edges()
        if cat == "" or mesh == null or not _density_rules.has(cat):
                return false
        (_density_rules[cat] as Dictionary)["mesh_instancia"] = mesh
        return true


func _sanea_nombre_nodo(cat: String) -> String:
        var salida := ""
        var prohibidos := " .:/@#%*,?|<>()[]{}"
        for ch in cat:
                salida += "_" if ch in prohibidos else ch
        salida = salida.strip_edges()
        if salida == "":
                salida = "Categoria"
        return salida


func _descartar_contadores_densidad(chunk: Node3D) -> void:
        if not chunk.has_meta("density_counts"):
                return
        var contadores: Dictionary = chunk.get_meta("density_counts") as Dictionary
        for raw_cat in contadores.keys():
                var cat := String(raw_cat)
                var restantes := int(_spawn_totals.get(cat, 0)) - int(contadores[raw_cat])
                if restantes <= 0:
                        _spawn_totals.erase(cat)
                else:
                        _spawn_totals[cat] = restantes


func _regenerar_chunks() -> void:
        clear_chunks()
        _last_center = Vector2i(999999, 999999)
        update_focus(_last_focus, true)


func get_loaded_coord_strings() -> Array[String]:
        var out: Array[String] = []
        for raw_k in _loaded_chunks.keys():
                var c := raw_k as Vector2i
                out.append("%d,%d" % [c.x, c.y])
        out.sort()
        return out


func get_chunk_node(coord: Vector2i) -> Node3D:
        return _loaded_chunks.get(coord, null) as Node3D


func clear_chunks() -> void:
        for raw_k in _loaded_chunks.keys():
                var cnode := _loaded_chunks[raw_k] as Node3D
                if cnode != null and is_instance_valid(cnode):
                        _descartar_contadores_densidad(cnode)
                        if cnode.get_parent() == self:
                                remove_child(cnode)
                        cnode.free()
        _loaded_chunks.clear()
        _pending_coords.clear()
