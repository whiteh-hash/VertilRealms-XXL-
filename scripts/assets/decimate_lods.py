# scripts/assets/decimate_lods.py — Capa 2 de §10.3 (pipeline sin computadora propia).
# Corre en GitHub Actions con Blender headless:
#   blender --background --python decimate_lods.py -- <entrada.glb> <salida.glb> <lod0_max>
# Genera LOD0/LOD1/LOD2 por decimación y un reporte JSON de triángulos.
#
# Nota Fase 0: la convención de sufijos LOD que Godot 4.8 espera al importar
# (LOD0/LOD1/LOD2 vs _lodN) se valida en la Fase 0 antes de fijar este script.

import bpy
import json
import os
import sys

# Presupuestos móviles de referencia (§10.3: árboles 5k-15k / ~2k / ~500).
RATIOS = [("LOD0", 1.0), ("LOD1", 0.45), ("LOD2", 0.12)]


def tri_count(obj):
    if obj.type != "MESH":
        return 0
    return sum(len(p.vertices) - 2 for p in obj.data.polygons)


def main():
    argv = sys.argv[sys.argv.index("--") + 1:]
    entrada, salida, lod0_max = argv[0], argv[1], int(argv[2])

    bpy.ops.wm.read_homefile(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=entrada)

    fuentes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    report = {
        "entrada": entrada,
        "salida": salida,
        "objetivo_lod0": lod0_max,
        "lods": [],
    }

    for nombre, ratio in RATIOS:
        tris = 0
        for src in fuentes:
            copia = src.copy()
            copia.data = src.data.copy()
            bpy.context.scene.collection.objects.link(copia)
            copia.name = f"{src.name}_{nombre}"

            if ratio < 1.0:
                mod = copia.modifiers.new("dec", "DECIMATE")
                mod.ratio = ratio
                with bpy.context.temp_override(
                    object=copia, selected_editable_objects=[copia]
                ):
                    bpy.ops.object.modifier_apply(modifier="dec")
            tris += tri_count(copia)

        report["lods"].append({"nombre": nombre, "ratio": ratio, "triangulos": tris})

    report["presupuesto_ok"] = report["lods"][0]["triangulos"] <= lod0_max
    report["nota"] = "Convencion de sufijos LOD de Godot 4.8 por validar en Fase 0"

    bpy.ops.export_scene.gltf(filepath=salida, export_format="GLB")

    reporte_path = os.path.splitext(salida)[0] + ".report.json"
    with open(reporte_path, "w", encoding="utf-8") as f:
        json.dump(report, f, indent=2, ensure_ascii=False)

    print(json.dumps(report, indent=2))


main()
