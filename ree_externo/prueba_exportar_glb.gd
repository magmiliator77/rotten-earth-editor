extends SceneTree
## Exportar a GLB desde la app REE: la orden esta disponible para UI e IA,
## el boton de Recursos con su dialogo de guardar y alcance (todo lo visible
## o la seleccion), materiales PBR de la biblioteca (texturas de color,
## normales y emision) y decoracion en el archivo, avisos en el panel, vuelta
## como modelo con el mismo boton de importar y exportar_nivel bloqueado con
## motivo. No cambia el mapa ni el historial.

var app
var fallos := 0
var comprobaciones := 0


func _initialize() -> void:
	create_timer(300.0).timeout.connect(func():
		printerr("FALLO: prueba colgada (300 s)")
		print("PRUEBA EXPORTAR GLB: %d comprobaciones, %d fallos" % [comprobaciones, fallos + 1])
		quit(1))
	_ejecutar.call_deferred()


func comprobar(condicion: bool, mensaje: String) -> void:
	comprobaciones += 1
	if not condicion:
		fallos += 1
		printerr("FALLO: ", mensaje)
	else:
		print("  OK   ", mensaje)


func comando(nombre: String, args: Dictionary = {}) -> Dictionary:
	var r: Dictionary = await app._ejecutar(nombre, args)
	comprobar(r.get("ok", false), nombre + ": " + str(r.get("errores", [])))
	return r


func api(nombre: String, args: Dictionary = {}) -> Dictionary:
	return await app.servicio.ejecutar(nombre, args, "api")


func imagen(nombre: String, color: Color) -> String:
	var i := Image.create(16, 16, false, Image.FORMAT_RGB8)
	i.fill(color)
	var ruta := "user://origen_glb/" + nombre + ".png"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(ruta).get_base_dir())
	i.save_png(ruta)
	return ruta


func version() -> int:
	return int(app.contexto.historial().version)


## Materiales del .glb leido con GLTFDocument, por nombre de malla.
func materiales_glb(ruta: String) -> Dictionary:
	var doc := GLTFDocument.new()
	var est := GLTFState.new()
	if doc.append_from_file(ruta, est) != OK: return {}
	var escena: Node = doc.generate_scene(est)
	var l := {}
	for mi in escena.find_children("*", "MeshInstance3D", true, false):
		var m = (mi as MeshInstance3D).mesh.surface_get_material(0) if (mi as MeshInstance3D).mesh != null else null
		l[str(mi.name)] = m
	escena.free()
	return l


func _ejecutar() -> void:
	app = load("res://ree_externo/principal.tscn").instantiate()
	root.add_child(app)
	await process_frame
	var cmd: Dictionary = app.servicio._comandos
	comprobar(cmd.has("exportar_glb") and cmd["exportar_glb"].requiere.is_empty(), "exportar_glb disponible en la app (UI y API)")
	comprobar(cmd.has("exportar_nivel") and not cmd["exportar_nivel"].requiere.is_empty(), "exportar_nivel sigue no disponible en la app")
	var m = app.modelos_ui
	comprobar(m.dialogo_exportar.file_mode == FileDialog.FILE_MODE_SAVE_FILE and m.dialogo_exportar.access == FileDialog.ACCESS_FILESYSTEM and "*.glb" in m.dialogo_exportar.filters[0], "Diálogo de guardar en el disco, filtro .glb")
	var salida := ProjectSettings.globalize_path("user://salida_glb")
	DirAccess.make_dir_recursive_absolute(salida)

	await comando("nueva_escena", {"ruta": "user://mapas/ExportarGLB_%d.tscn" % Time.get_ticks_usec(), "nombre": "ExportarGLB"})
	var rutas := {"base": imagen("base", Color(0.7, 0.6, 0.5)), "normal": imagen("normal", Color(0.5, 0.5, 1)), "emision": imagen("emision", Color(0.2, 0.05, 0))}
	for clave in rutas: await comando("importar_textura", {"archivo": rutas[clave], "nombre": clave})
	await comando("crear_material", {"nombre": "PBRGlb", "color": [1, 1, 1], "textura": "base", "textura_normal": "normal", "fuerza_normal": 1.0, "textura_emision": "emision", "color_emision": [0.2, 0.05, 0], "energia_emision": 1.5})
	var suelo: Dictionary = await comando("crear_pieza", {"forma": "caja", "nombre": "Suelo", "posicion": [0, -0.25, 0], "tamano": [16, 0.5, 16]})
	var caja: Dictionary = await comando("crear_pieza", {"forma": "caja", "nombre": "CajaPBR", "posicion": [3, 1, 3], "tamano": [2, 2, 2]})
	await comando("aplicar_material_recurso", {"nodo": caja.resultado.id, "material": "pbrglb"})
	var hoja: Dictionary = await comando("crear_pieza", {"forma": "caja", "nombre": "Hoja", "posicion": [-6, 0.05, 6], "tamano": [0.3, 0.1, 0.3]})
	await comando("pintar_decoracion", {"fuente": hoja.resultado.id, "capa": "Hojas", "trazo": [[-4, 0, -3], [4, 0, -3]], "radio": 1.0, "densidad": 4.0, "semilla": 2})
	await comando("crear_luz", {"tipo": "puntual", "posicion": [0, 3, 0]})
	await api("mostrar_herramienta", {"herramienta": "Recursos"})

	# --- Boton: todo lo visible ------------------------------------------------
	var v := version()
	var todo := salida.path_join("todo.glb")
	DirAccess.remove_absolute(todo)
	m.alcance.select(0)
	var r: Dictionary = await m.exportar_archivo(todo)
	comprobar(r.get("ok", false) and FileAccess.file_exists(todo), "Exportar GLB desde Recursos escribe el archivo: " + str(r.get("errores", "")))
	var d: Dictionary = r.get("resultado", {})
	comprobar(d.get("decoracion", 0) > 5 and d.get("mallas", 0) == 3 + d.get("decoracion", 0), "Lleva suelo, caja, hoja y cada copia de decoración (%s)" % str([d.get("mallas"), d.get("decoracion")]))
	comprobar("Exportado todo.glb" in m.aviso.text and "luces (1)" in m.aviso.text, "El panel resume y avisa de lo que no viaja: " + m.aviso.text.replace("\n", " | "))
	comprobar(version() == v, "Exportar no entra en el historial")
	var mats := materiales_glb(todo)
	var pbr = mats.get("CajaPBR")
	comprobar(pbr is BaseMaterial3D and pbr.albedo_texture != null, "Textura de color de la biblioteca en el .glb")
	comprobar(pbr is BaseMaterial3D and pbr.normal_enabled and pbr.normal_texture != null, "Mapa de normales en el .glb")
	comprobar(pbr is BaseMaterial3D and pbr.emission_enabled and pbr.emission_texture != null, "Emisión en el .glb")
	# Sin sobrescribir no pisa; el dialogo confirma y entonces si.
	r = await m.exportar_archivo(todo)
	comprobar(not r.get("ok", true) and "Ya existe" in m.aviso.text, "Sin confirmar no pisa un archivo existente")
	r = await m.exportar_archivo(todo, true)
	comprobar(r.get("ok", false), "Confirmado en el diálogo, sobrescribe")
	r = await m.exportar_archivo(salida.path_join("sin_extension"))
	comprobar(r.get("ok", false) and FileAccess.file_exists(salida.path_join("sin_extension.glb")), "Sin extensión añade .glb")

	# --- Seleccion ---------------------------------------------------------------
	await comando("seleccionar", {"nodos": []})
	m.alcance.select(1)
	m.dialogo_exportar.hide()
	var boton: Button = m.alcance.get_parent().get_child(m.alcance.get_index() + 1)
	boton.pressed.emit()
	comprobar("Selecciona algo" in m.aviso.text and not m.dialogo_exportar.visible, "Solo la selección sin nada seleccionado: lo dice sin abrir el diálogo")
	await comando("seleccionar", {"nodos": [caja.resultado.id]})
	var sel := salida.path_join("caja.glb")
	DirAccess.remove_absolute(sel)
	r = await m.exportar_archivo(sel)
	comprobar(r.get("ok", false) and r.resultado.mallas == 1 and r.resultado.decoracion == 0, "Solo la selección: 1 malla")

	# --- Vuelta con el mismo boton de importar ------------------------------------
	m.modo.select(0)
	r = await m.importar_archivo(sel)
	comprobar(r.get("ok", false) and r.resultado.resultados[0].resultado.piezas == 1, "La caja vuelve como geometría editable")
	m.modo.select(1)
	r = await m.importar_archivo(todo)
	comprobar(r.get("ok", false), "El mapa entero vuelve como decoración estática")
	await comando("deshacer")
	await comando("deshacer")

	# --- La IA obtiene lo mismo -----------------------------------------------------
	r = await api("exportar_glb", {"ruta": salida.path_join("api.glb"), "sobrescribir": true})
	comprobar(r.get("ok", false) and r.resultado.mallas == d.mallas and r.resultado.triangulos == d.triangulos, "Por la API: mismas mallas y triángulos")
	r = await api("exportar_nivel", {"ruta": salida.path_join("n.zip")})
	comprobar(not r.get("ok", true), "exportar_nivel por la API: rechazado con motivo (%s)" % str(r.get("errores", [{}])[0].get("mensaje", "")))

	print("PRUEBA EXPORTAR GLB: %d comprobaciones, %d fallos" % [comprobaciones, fallos])
	root.remove_child(app)
	app.free()
	await process_frame
	quit(1 if fallos else 0)
