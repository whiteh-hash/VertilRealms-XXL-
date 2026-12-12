extends Node
## Suite de pruebas headless de la Capa 0 del puente (PUENTE.md §2).
## Corre con: godot --headless --path <runtime> res://tests/test_runner.tscn
## Exit code: 0 si todo pasa, 1 si hay fallos. Imprime "REPORTE_TEST_JSON:" con
## el informe completo para que la CI lo guarde como artefacto.

var _fallos := 0
var _pruebas := 0
var _detalle_fallos: Array = []


func _ready() -> void:
        # Espera un frame para que los autoloads queden listos.
        await get_tree().process_frame
        await _ejecutar_suite()
        var informe := {
                "pruebas": _pruebas,
                "fallos": _fallos,
                "detalle": _detalle_fallos,
                "capa0": String(GodotBridge.CAPA0_VERSION),
        }
        print("REPORTE_TEST_JSON:" + JSON.stringify(informe))
        print("SUITE_CAPA0: %d pruebas, %d fallos" % [_pruebas, _fallos])
        get_tree().quit(1 if _fallos > 0 else 0)


func _check(nombre: String, condicion: bool, detalle := "") -> void:
        _pruebas += 1
        if condicion:
                print("  OK  ", nombre)
        else:
                _fallos += 1
                _detalle_fallos.append({ "prueba": nombre, "detalle": detalle })
                printerr("  FALLO  ", nombre, " — ", detalle)


func _llamar(herramienta: String, args: Dictionary = {}) -> Dictionary:
        var parsed = JSON.parse_string(GodotBridge.dispatch_json(herramienta, JSON.stringify(args)))
        if parsed is Dictionary:
                return parsed
        return { "ok": false, "error": "respuesta no parseable" }


func _llamar_async(herramienta: String, args: Dictionary = {}) -> Dictionary:
        var parsed = JSON.parse_string(await GodotBridge.dispatch_json_async(herramienta, JSON.stringify(args)))
        if parsed is Dictionary:
                return parsed
        return { "ok": false, "error": "respuesta no parseable" }


func _ejecutar_suite() -> void:
        print("== Suite Capa 0 (puente GodotBridge) ==")
        # Nota: varias pruebas generan errores de herramienta a propósito; el diario
        # de errores los acumula y game_errors los devuelve. Eso es el comportamiento
        # correcto, no un fallo de la suite.

        await _pruebas_contrato()
        await _pruebas_classdb()
        await _pruebas_arbol()
        await _pruebas_recursos_y_sanitizacion()
        await _pruebas_scripts()
        await _pruebas_recursos_ajustes()
        await _pruebas_partida()
        await _pruebas_hash()


func _pruebas_contrato() -> void:
        print("-- contrato de respuesta")
        var r := _llamar("ping")
        _check("ping responde ok", r.get("ok", false) == true)
        _check("contrato: claves ok/error/evidencia/hash_estado",
                r.has("ok") and r.has("error") and r.has("evidencia") and r.has("hash_estado"))
        _check("ping evidencia con version_puente", String(r.get("evidencia", {}).get("version_puente", "")) != "")
        var r_desc := _llamar("herramienta_inexistente")
        _check("herramienta desconocida responde ok=false", r_desc.get("ok", true) == false)
        var r_mal := _llamar("ping", { "eco": "x" })
        _check("ping hace eco del parámetro", String(r_mal.get("evidencia", {}).get("eco", "")) == "x")
        var r_sync := _llamar("run_headless_test", {})
        _check("run_headless_test por vía síncrona avisa de su naturaleza asíncrona",
                r_sync.get("ok", true) == false and String(r_sync.get("error", "")).contains("asíncrona"))
        var r_async := await _llamar_async("ping")
        _check("ping también disponible por vía asíncrona", r_async.get("ok", false) == true)
        _check("run_headless_test sin escena falla con error claro", (await _llamar_async("run_headless_test", {})).get("ok", true) == false)
        _check("list_allowed_apis lista la lista negra",
                _llamar("list_allowed_apis").get("evidencia", {}).get("lista_negra", []).has("OS"))


func _pruebas_classdb() -> void:
        print("-- classdb_list / classdb_describe")
        var r := _llamar("classdb_list")
        _check("classdb_list devuelve clases", int(r.get("evidencia", {}).get("total", 0)) > 100)
        var r_filtro := _llamar("classdb_list", { "filtro": "CharacterBody" })
        var clases: Array = r_filtro.get("evidencia", {}).get("clases", [])
        _check("classdb_list con filtro encuentra CharacterBody3D", clases.has("CharacterBody3D"))
        var r_vacio := _llamar("classdb_list", { "filtro": "ZZZSinMatcheoZZZ" })
        _check("classdb_list vacía solo si el filtro no matchea", int(r_vacio.get("evidencia", {}).get("total", -1)) == 0)
        var r_desc := _llamar("classdb_describe", { "clase": "Node3D" })
        var props: Array = r_desc.get("evidencia", {}).get("propiedades", [])
        var metodos: Array = r_desc.get("evidencia", {}).get("metodos", [])
        var senales: Array = r_desc.get("evidencia", {}).get("senales", [])
        _check("classdb_describe Node3D trae propiedades", props.any(func(p): return p.get("nombre") == "position"))
        _check("classdb_describe Node3D trae métodos", metodos.any(func(m): return m.get("nombre") == "rotate"))
        _check("classdb_describe Node3D trae señales", senales.size() > 0)
        _check("classdb_describe clase inexistente falla",
                _llamar("classdb_describe", { "clase": "NoExiste123" }).get("ok", true) == false)


func _pruebas_arbol() -> void:
        print("-- scene_tree_walk / node_create / set-get / call / connect / reparent / delete")
        var r_walk := _llamar("scene_tree_walk")
        _check("scene_tree_walk desde la raíz", String(r_walk.get("evidencia", {}).get("nombre", "")) == "root")
        _check("scene_tree_walk ve el autoload GodotBridge",
                String(JSON.stringify(r_walk.get("evidencia", {}))).contains("GodotBridge"))
        _check("scene_tree_walk ruta inexistente falla",
                _llamar("scene_tree_walk", { "ruta": "/root/NoExiste123" }).get("ok", true) == false)

        var r_crear := _llamar("node_create", { "padre": "/root", "clase": "Node3D", "nombre": "PruebaArbol" })
        _check("node_create Node3D", r_crear.get("ok", false) == true and String(r_crear.get("evidencia", {}).get("ruta", "")) != "")
        _check("node_create clase inexistente falla",
                _llamar("node_create", { "padre": "/root", "clase": "NoExiste", "nombre": "X" }).get("ok", true) == false)
        _check("node_create clase no instanciable falla",
                _llamar("node_create", { "padre": "/root", "clase": "Object", "nombre": "X" }).get("ok", true) == false)

        var r_set := _llamar("node_set_property", {
                "ruta": "/root/PruebaArbol", "propiedad": "position",
                "valor": { "$type": "Vector3", "x": 1.5, "y": 2.0, "z": -3.0 },
        })
        _check("node_set_property position con Vector3 JSON", r_set.get("ok", false) == true)
        var r_get := _llamar("node_get_property", { "ruta": "/root/PruebaArbol", "propiedad": "position" })
        var pos: Dictionary = r_get.get("evidencia", {}).get("valor", {})
        _check("node_get_property devuelve el valor puesto",
                pos.get("x", 0.0) == 1.5 and pos.get("z", 0.0) == -3.0)
        _check("node_set_property con propiedad inexistente falla",
                _llamar("node_set_property", { "ruta": "/root/PruebaArbol", "propiedad": "no_existe", "valor": 1 }).get("ok", true) == false)
        _check("node_get_property con propiedad inexistente falla",
                _llamar("node_get_property", { "ruta": "/root/PruebaArbol", "propiedad": "no_existe" }).get("ok", true) == false)

        var r_rot := _llamar("node_call_method", {
                "ruta": "/root/PruebaArbol", "metodo": "rotate",
                "args": [1.0, { "$type": "Vector3", "x": 0.0, "y": 1.0, "z": 0.0 }],
        })
        _check("node_call_method rotate", r_rot.get("ok", false) == true)
        _check("node_call_method método inexistente falla",
                _llamar("node_call_method", { "ruta": "/root/PruebaArbol", "metodo": "no_existe" }).get("ok", true) == false)

        var r_btn := _llamar("node_create", { "padre": "/root", "clase": "Button", "nombre": "BotonPrueba" })
        var r_lbl := _llamar("node_create", { "padre": "/root", "clase": "Label", "nombre": "EtiquetaPrueba" })
        _check("creación de Button y Label para señales", r_btn.get("ok", false) and r_lbl.get("ok", false))
        var r_con := _llamar("node_connect_signal", {
                "emisor": "/root/BotonPrueba", "senal": "pressed",
                "receptor": "/root/EtiquetaPrueba", "metodo": "set_text",
        })
        _check("node_connect_signal Button.pressed → Label.set_text", r_con.get("ok", false) == true)
        var r_con_tilde := _llamar("node_connect_signal", {
                "emisor": "/root/BotonPrueba", "señal": "pressed",
                "receptor": "/root/EtiquetaPrueba", "metodo": "show",
        })
        _check("node_connect_signal tolera parámetro legacy 'señal'", r_con_tilde.get("ok", false) == true)
        var r_list_sig := _llamar("node_disconnect_signal", {
                "emisor": "/root/BotonPrueba", "senal": "pressed", "listar": true,
        })
        _check("node_disconnect_signal listar=true lista conexiones activas",
                r_list_sig.get("ok", false) == true
                and (r_list_sig.get("evidencia", {}).get("conexiones", []) as Array).size() >= 2)
        var r_discon := _llamar("node_disconnect_signal", {
                "emisor": "/root/BotonPrueba", "senal": "pressed",
                "receptor": "/root/EtiquetaPrueba", "metodo": "set_text",
        })
        _check("node_disconnect_signal desconecta señal activa", r_discon.get("ok", false) == true)
        _check("node_disconnect_signal repetido falla con error claro",
                _llamar("node_disconnect_signal", {
                        "emisor": "/root/BotonPrueba", "senal": "pressed",
                        "receptor": "/root/EtiquetaPrueba", "metodo": "set_text",
                }).get("ok", true) == false)
        _check("node_connect_signal con señal inexistente falla",
                _llamar("node_connect_signal", {
                        "emisor": "/root/BotonPrueba", "senal": "no_existe",
                        "receptor": "/root/EtiquetaPrueba", "metodo": "set_text",
                }).get("ok", true) == false)

        var r_dup := _llamar("node_duplicate", {
                "ruta": "/root/PruebaArbol", "nuevo_padre": "/root", "nuevo_nombre": "PruebaArbolCopia",
        })
        _check("node_duplicate duplica nodo en el árbol",
                r_dup.get("ok", false) == true
                and String(r_dup.get("evidencia", {}).get("ruta", "")) == "/root/PruebaArbolCopia")
        _llamar("node_delete", { "ruta": "/root/PruebaArbolCopia" })

        var r_inst := _llamar("scene_instantiate", {
                "ruta_escena": "res://tests/data/escena_minima.tscn",
                "padre": "/root",
                "nombre": "InstanciaMinimaPrueba",
                "position": [1, 2, 3],
        })
        _check("scene_instantiate instancia subescena .tscn",
                r_inst.get("ok", false) == true
                and String(r_inst.get("evidencia", {}).get("ruta", "")) == "/root/InstanciaMinimaPrueba")
        _llamar("node_delete", { "ruta": "/root/InstanciaMinimaPrueba" })

        var r_grp_add := _llamar("node_group_manage", {
                "accion": "add", "ruta": "/root/PruebaArbol", "grupo": "enemigos_test",
        })
        var r_grp_list := _llamar("node_group_manage", {
                "accion": "list", "ruta": "/root/PruebaArbol",
        })
        var r_grp_find := _llamar("node_group_manage", {
                "accion": "find", "grupo": "enemigos_test",
        })
        var r_grp_rm := _llamar("node_group_manage", {
                "accion": "remove", "ruta": "/root/PruebaArbol", "grupo": "enemigos_test",
        })
        _check("node_group_manage add/list/find/remove",
                r_grp_add.get("ok", false) == true
                and (r_grp_list.get("evidencia", {}).get("grupos", []) as Array).has("enemigos_test")
                and int(r_grp_find.get("evidencia", {}).get("total", 0)) >= 1
                and r_grp_rm.get("ok", false) == true)

        var r_hijo := _llamar("node_create", { "padre": "/root/PruebaArbol", "clase": "Node", "nombre": "HijoMovil" })
        var r_cont := _llamar("node_create", { "padre": "/root", "clase": "Node", "nombre": "OtroContenedor" })
        var r_rep := _llamar("node_reparent", { "ruta": "/root/PruebaArbol/HijoMovil", "nuevo_padre": "/root/OtroContenedor" })
        _check("node_reparent mueve el hijo", r_rep.get("ok", false) == true
                and r_cont.get("ok", false) and r_hijo.get("ok", false))
        var r_rep_ciclo := _llamar("node_reparent", { "ruta": "/root/OtroContenedor", "nuevo_padre": "/root/OtroContenedor/HijoMovil" })
        _check("node_reparent cíclico rechazado", r_rep_ciclo.get("ok", true) == false)

        var r_del := _llamar("node_delete", { "ruta": "/root/PruebaArbol" })
        _check("node_delete elimina el nodo", r_del.get("ok", false) == true)
        _check("node_delete verificado: el nodo ya no existe",
                _llamar("node_get_property", { "ruta": "/root/PruebaArbol", "propiedad": "name" }).get("ok", true) == false)

        # Limpieza del resto de nodos de prueba.
        _llamar("node_delete", { "ruta": "/root/OtroContenedor" })
        _llamar("node_delete", { "ruta": "/root/BotonPrueba" })
        _llamar("node_delete", { "ruta": "/root/EtiquetaPrueba" })


func _pruebas_scripts() -> void:
        print("-- script_write (análisis estático §7.3) / script_compile / script_attach")
        var fuente_ok := "extends Node\n\nvar contador := 0\n\nfunc sumar(c: int) -> int:\n\tcontador += c\n\treturn contador\n"
        var r_w := _llamar("script_write", { "ruta": "res://generado/test_valido.gd", "fuente": fuente_ok })
        _check("script_write válido", r_w.get("ok", false) == true)
        var ev_w: Dictionary = r_w.get("evidencia", {})
        _check("script_write deja el archivo re-legible", String(ev_w.get("ruta_fisica", "")) != "")

        var r_os := _llamar("script_write", {
                "ruta": "res://generado/test_malo_os.gd",
                "fuente": "extends Node\n\nfunc correr():\n\tvar s = OS.execute(\"ls\", [])\n",
        })
        _check("script_write rechaza OS.execute con línea", r_os.get("ok", true) == false
                and String(JSON.stringify(r_os.get("evidencia", {}))).contains("OS"))
        var errores_os: Array = r_os.get("evidencia", {}).get("errores", [])
        if errores_os.size() > 0:
                _check("script_write reporta línea real del primer error", int(errores_os[0].get("linea", 0)) == 4,
                        "linea=%s" % str(errores_os[0].get("linea", "?")))
        else:
                _check("script_write reporta línea real del primer error", false, "sin errores en evidencia")

        var r_red := _llamar("script_write", {
                "ruta": "res://generado/test_malo_red.gd",
                "fuente": "extends Node\n\nfunc pedir():\n\tvar h = HTTPRequest.new()\n",
        })
        _check("script_write rechaza HTTPRequest (red vive en Kotlin)", r_red.get("ok", true) == false)

        var r_sint := _llamar("script_write", {
                "ruta": "res://generado/test_sintaxis_gorda.gd",
                "fuente": FileAccess.get_file_as_string("res://tests/data/malo_sintaxis.gd"),
        })
        _check("script_write acepta escribir (el rechazo de sintaxis es de script_compile)", r_sint.get("ok", false) == true)
        var r_comp_malo := _llamar("script_compile", { "ruta": "res://tests/data/malo_sintaxis.gd" })
        _check("script_compile rechaza sintaxis rota", r_comp_malo.get("ok", true) == false)
        var r_comp := _llamar("script_compile", { "ruta": "res://generado/test_valido.gd" })
        _check("script_compile compila el script válido", r_comp.get("ok", false) == true
                and String(r_comp.get("evidencia", {}).get("clase_base", "")) == "Node")

        var r_rec := _llamar("script_write", { "ruta": "res://generado/test_cargador_malo.gd",
                "fuente": FileAccess.get_file_as_string("res://tests/data/cargador_malo.gd") })
        _check("análisis recursivo §7.3: cargador de Thread indirecto rechazado", r_rec.get("ok", true) == false)
        var r_rec_ok := _llamar("script_write", { "ruta": "res://generado/test_cargador_valido.gd",
                "fuente": FileAccess.get_file_as_string("res://tests/data/cargador_valido.gd") })
        _check("análisis recursivo §7.3: cargador de script limpio aceptado", r_rec_ok.get("ok", false) == true)

        var r_nodo := _llamar("node_create", { "padre": "/root", "clase": "Node", "nombre": "NodoConScript" })
        var r_att := _llamar("script_attach", { "nodo": "/root/NodoConScript", "ruta_script": "res://tests/data/valido_marca.gd" })
        _check("script_attach adjunta el script", r_att.get("ok", false) == true and r_nodo.get("ok", false) == true)
        var r_marca := _llamar("node_get_property", { "ruta": "/root/NodoConScript", "propiedad": "marca" })
        _check("la propiedad del script adjunto es visible (marca=adjuntado)",
                String(r_marca.get("evidencia", {}).get("valor", "")) == "adjuntado")
        _check("script_write fuera del proyecto rechazado",
                _llamar("script_write", { "ruta": "/etc/passwd", "fuente": "extends Node" }).get("ok", true) == false)

        var r_sread := _llamar("script_read", { "ruta": "res://generado/test_valido.gd" })
        _check("script_read lee script del proyecto",
                r_sread.get("ok", false) == true
                and String(r_sread.get("evidencia", {}).get("fuente", "")).contains("func sumar"))
        var r_flist := _llamar("project_file_list", { "ruta": "res://generado", "extension": "gd" })
        _check("project_file_list lista scripts .gd en res://generado",
                r_flist.get("ok", false) == true
                and (r_flist.get("evidencia", {}).get("archivos", []) as Array).has("res://generado/test_valido.gd"))
        var r_sdet := _llamar("script_detach", { "nodo": "/root/NodoConScript" })
        _check("script_detach quita el script adjunto del nodo", r_sdet.get("ok", false) == true)

        _llamar("node_delete", { "ruta": "/root/NodoConScript" })

        # Errores claros en script_attach: clase incompatible, sintaxis rota y target Resource.
        var r_incomp := _llamar("script_write", {
                "ruta": "res://generado/test_char_only.gd",
                "fuente": "extends CharacterBody3D\nfunc _ready():\n\tpass\n",
        })
        _check("script_write CharacterBody3D válido", r_incomp.get("ok", false) == true)
        var r_node_plain := _llamar("node_create", { "padre": "/root", "clase": "Node3D", "nombre": "Nodo3DIncompatible" })
        var r_att_incomp := _llamar("script_attach", { "nodo": "/root/Nodo3DIncompatible", "ruta_script": "res://generado/test_char_only.gd" })
        _check("script_attach detecta clase incompatible antes de set_script",
                r_att_incomp.get("ok", true) == false and String(r_att_incomp.get("error", "")).contains("CharacterBody3D"))
        var r_att_bad_syntax := _llamar("script_attach", { "nodo": "/root/Nodo3DIncompatible", "ruta_script": "res://tests/data/malo_sintaxis.gd" })
        _check("script_attach rechaza script con sintaxis rota con mensaje claro",
                r_att_bad_syntax.get("ok", true) == false and String(r_att_bad_syntax.get("error", "")).contains("compila"))
        _llamar("node_delete", { "ruta": "/root/Nodo3DIncompatible" })
        _llamar("resource_create", { "clase": "StandardMaterial3D", "nombre": "MatSinScript" })
        var r_att_res := _llamar("script_attach", { "nodo": "MatSinScript", "ruta_script": "res://tests/data/valido_marca.gd" })
        _check("script_attach rechaza Resource en caché con mensaje claro",
                r_att_res.get("ok", true) == false and String(r_att_res.get("error", "")).contains("Resource"))


func _pruebas_recursos_y_sanitizacion() -> void:
        print("-- resource_create / sanitización Godot 3→4 / coerción node_set_property")
        var r_rc := _llamar("resource_create", {
                "clase": "StandardMaterial3D",
                "nombre": "MatPBRTest",
                "propiedades": { "albedo_color": "#ff4400", "roughness": "0.25", "shading_mode": "SHADING_MODE_UNSHADED" },
        })
        _check("resource_create StandardMaterial3D ok", r_rc.get("ok", false) == true
                and String(r_rc.get("evidencia", {}).get("clase", "")) == "StandardMaterial3D"
                and bool(r_rc.get("evidencia", {}).get("en_cache", false)) == true)

        var r_nc_mat := _llamar("node_create", { "padre": "/root", "clase": "ShaderMaterial", "nombre": "MatShaderFallback" })
        _check("node_create con Resource (ShaderMaterial) guarda en caché sin fallar",
                r_nc_mat.get("ok", false) == true and String(r_nc_mat.get("evidencia", {}).get("kind", "")) == "resource")

        var r_nc_sh := _llamar("node_create", { "padre": "/root", "clase": "Shader", "nombre": "ShaderFallback" })
        _check("node_create con Shader guarda en caché sin fallar",
                r_nc_sh.get("ok", false) == true and String(r_nc_sh.get("evidencia", {}).get("clase", "")) == "Shader")

        # Sanitización de clases heredadas de Godot 3
        var r_g3_spatial := _llamar("node_create", { "padre": "/root", "clase": "Spatial", "nombre": "NodoSpatialLegacy" })
        _check("Godot 3 Spatial -> Node3D sanitizado",
                r_g3_spatial.get("ok", false) == true and String(r_g3_spatial.get("evidencia", {}).get("clase", "")) == "Node3D")
        var r_g3_unshaded := _llamar("resource_create", { "clase": "UnshadedMaterial3D", "nombre": "MatUnshadedLegacy" })
        _check("Godot 3 UnshadedMaterial3D -> StandardMaterial3D unshaded",
                r_g3_unshaded.get("ok", false) == true and String(r_g3_unshaded.get("evidencia", {}).get("clase", "")) == "StandardMaterial3D")
        var r_g3_spmat := _llamar("node_create", { "padre": "/root", "clase": "SpatialMaterial", "nombre": "MatSpatialLegacy" })
        _check("Godot 3 SpatialMaterial -> StandardMaterial3D",
                r_g3_spmat.get("ok", false) == true and String(r_g3_spmat.get("evidencia", {}).get("clase", "")) == "StandardMaterial3D")
        var r_g3_std := _llamar("node_create", { "padre": "/root", "clase": "StandardMaterial", "nombre": "MatStdLegacy" })
        _check("Godot 3 StandardMaterial -> StandardMaterial3D",
                r_g3_std.get("ok", false) == true and String(r_g3_std.get("evidencia", {}).get("clase", "")) == "StandardMaterial3D")

        # Coerción estricta y tolerancia de verify en node_set_property
        var r_mi := _llamar("node_create", { "padre": "/root", "clase": "MeshInstance3D", "nombre": "MeshCoercionTest" })
        _check("crea MeshInstance3D", r_mi.get("ok", false) == true)
        var r_mesh := _llamar("node_set_property", {
                "ruta": "/root/MeshCoercionTest", "propiedad": "mesh",
                "valor": { "$type": "BoxMesh", "size": [2, "3.5", 4] },
        })
        _check("node_set_property mesh con BoxMesh + array/string coerción", r_mesh.get("ok", false) == true)
        var r_mat_assign := _llamar("node_set_property", {
                "ruta": "/root/MeshCoercionTest", "propiedad": "material_override",
                "valor": "res_mem://MatPBRTest",
        })
        _check("node_set_property material_override desde _resource_cache", r_mat_assign.get("ok", false) == true)
        var r_rot_deg := _llamar("node_set_property", {
                "ruta": "/root/MeshCoercionTest", "propiedad": "rotation_degrees",
                "valor": { "x": "180", "y": 45, "z": 0 },
        })
        _check("node_set_property rotation_degrees con strings/sin $type y equivalencia Euler", r_rot_deg.get("ok", false) == true)
        var r_scale_clamp := _llamar("node_set_property", {
                "ruta": "/root/MeshCoercionTest", "propiedad": "scale",
                "valor": [0, 0, 0],
        })
        _check("node_set_property scale=0 tolera clamping sin error fatal", r_scale_clamp.get("ok", false) == true)
        var r_mat_edit := _llamar("node_set_property", {
                "ruta": "MatPBRTest", "propiedad": "roughness", "valor": "0.6",
        })
        _check("node_set_property sobre Resource en caché (roughness string->float)", r_mat_edit.get("ok", false) == true)

        var r_rm_list := _llamar("resource_manage", { "accion": "list" })
        var r_rm_insp := _llamar("resource_manage", { "accion": "inspect", "id": "res_mem://MatPBRTest" })
        var r_rm_del := _llamar("resource_manage", { "accion": "delete", "id": "MatUnshadedLegacy" })
        _check("resource_manage list/inspect/delete sobre caché",
                r_rm_list.get("ok", false) == true
                and int(r_rm_list.get("evidencia", {}).get("total", 0)) >= 1
                and r_rm_insp.get("ok", false) == true
                and String(r_rm_insp.get("evidencia", {}).get("clase", "")) == "StandardMaterial3D"
                and r_rm_del.get("ok", false) == true)

        _llamar("node_delete", { "ruta": "/root/MeshCoercionTest" })
        _llamar("node_delete", { "ruta": "/root/NodoSpatialLegacy" })


func _pruebas_recursos_ajustes() -> void:
        print("-- resource_load / resource_save / project_settings")
        var r_load := _llamar("resource_load", { "ruta": "res://tests/data/recurso_ok.tres" })
        _check("resource_load carga .tres", r_load.get("ok", false) == true
                and String(r_load.get("evidencia", {}).get("tipo", "")) == "Resource")
        _check("resource_load de inexistente falla",
                _llamar("resource_load", { "ruta": "res://no_existe.tres" }).get("ok", true) == false)

        var r_nodo := _llamar("node_create", { "padre": "/root", "clase": "Node3D", "nombre": "EscenaGuardar" })
        _llamar("node_create", { "padre": "/root/EscenaGuardar", "clase": "Label", "nombre": "Etiqueta" })
        var r_save := _llamar("resource_save", { "ruta": "res://generado/guardado_test.tscn", "nodo": "/root/EscenaGuardar" })
        _check("resource_save guarda .tscn y re-carga", r_save.get("ok", false) == true)
        var r_re_load := _llamar("resource_load", { "ruta": "res://generado/guardado_test.tscn", "tipo": "PackedScene" })
        _check("resource_load del .tscn guardado con tipo esperado", r_re_load.get("ok", false) == true)
        _llamar("node_delete", { "ruta": "/root/EscenaGuardar" })

        var r_set := _llamar("project_settings_set", { "clave": "unbound/test/valor", "valor": 42.5 })
        _check("project_settings_set roundtrip", r_set.get("ok", false) == true
                and float(r_set.get("evidencia", {}).get("valor", 0.0)) == 42.5)
        var r_get := _llamar("project_settings_get", { "clave": "unbound/test/valor" })
        _check("project_settings_get devuelve lo puesto", float(r_get.get("evidencia", {}).get("valor", 0.0)) == 42.5)
        _check("project_settings_get de clave inexistente falla",
                _llamar("project_settings_get", { "clave": "unbound/no/existe" }).get("ok", true) == false)


func _pruebas_partida() -> void:
        print("-- game_run / game_input / game_errors / game_capture / run_headless_test / game_stop")
        _check("game_stop sin partida falla", _llamar("game_stop").get("ok", true) == false)
        var r_run := _llamar("game_run", { "escena": "res://tests/data/escena_minima.tscn" })
        _check("game_run arranca la escena", r_run.get("ok", false) == true)
        var ruta_instancia := String(r_run.get("evidencia", {}).get("ruta_instancia", ""))
        _check("game_run con partida ya en marcha falla",
                _llamar("game_run", { "escena": "res://tests/data/escena_minima.tscn" }).get("ok", true) == false)

        var r_input := await _llamar_async("game_input", {
                "accion": "mover_izquierda",
                "params": { "presionado": true },
                "cambio_esperado": { "ruta": ruta_instancia, "propiedad": "accion_recibida", "valor": true },
        })
        _check("game_input con cambio_esperado verificado por el motor", r_input.get("ok", false) == true
                and r_input.get("evidencia", {}).get("cambio_verificado", {}).get("valor", false) == true)
        var r_input_mal := await _llamar_async("game_input", {
                "accion": "mover_izquierda",
                "cambio_esperado": { "ruta": ruta_instancia, "propiedad": "accion_recibida", "valor": false },
        })
        _check("game_input detecta cuando el estado NO cambia como se espera", r_input_mal.get("ok", true) == false)

        var r_cap := _llamar("game_capture")
        _check("game_capture en headless responde honesto (sin render)", r_cap.get("ok", true) == false
                and String(r_cap.get("error", "")).contains("headless"))

        var r_stop := _llamar("game_stop")
        _check("game_stop detiene la partida", r_stop.get("ok", false) == true)
        _check("game_stop repetido falla", _llamar("game_stop").get("ok", true) == false)

        var r_test := await _llamar_async("run_headless_test", { "escena": "res://tests/data/escena_minima.tscn", "segundos": 1.0 })
        _check("run_headless_test corre 1s sin errores", r_test.get("ok", false) == true)
        _check("run_headless_test devuelve frames y fps",
                int(r_test.get("evidencia", {}).get("frames", -1)) > 0)

        var r_err := _llamar("game_errors")
        _check("game_errors responde siempre (aunque el diario tenga entradas)",
                r_err.get("ok", false) == true and int(r_err.get("evidencia", {}).get("total", -1)) >= 0)


func _pruebas_hash() -> void:
        print("-- hash_estado cambia si y solo si la acción modificó el proyecto")
        var h1 := String(_llamar("ping").get("hash_estado", ""))
        var h2 := String(_llamar("game_errors").get("hash_estado", ""))
        _check("dos lecturas consecutivas dan el mismo hash", h1 != "" and h1 == h2)
        var r_nodo := _llamar("node_create", { "padre": "/root", "clase": "Node", "nombre": "PruebaHash" })
        var h3 := String(r_nodo.get("hash_estado", ""))
        _check("node_create cambia el hash", h3 != h1)
        var h4 := String(_llamar("ping").get("hash_estado", ""))
        _check("el hash se mantiene tras la mutación", h4 == h3)
        _llamar("node_delete", { "ruta": "/root/PruebaHash" })
