extends SceneTree
## Bloque 3: autoria de la progresion en la app REE, por la interfaz
## (formularios de la pestana Progresion, inspector, clics en el visor) y por
## la API, con deshacer y persistencia. Con --nivel1=RUTA abre una copia del
## nivel 1 con la progresion migrada, la comprueba, edita un acceso desde el
## inspector y verifica que se conserva al guardar y reabrir.

const Ids := preload("res://addons/editor_nivel/nucleo/ids.gd")

var app
var fallos := 0
var comprobaciones := 0


func _initialize() -> void:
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


func version() -> int:
	return int(app.contexto.historial().get("version", -1))


func esperar(frames := 6) -> void:
	for i in frames:
		await physics_frame
		await process_frame


func clic(pos: Vector2) -> void:
	for pulsado in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pulsado
		ev.position = pos
		ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pulsado else 0
		await app._entrada_visor(ev)
	await esperar(2)


func mirar(centro: Vector3, distancia: float) -> void:
	app._centro = centro
	app._distancia = distancia
	app._angulo = Vector2(-0.5, 0.6)
	app._camara()
	await esperar(3)


func boton_en(n: Node, texto: String) -> Button:
	var pila: Array = [n]
	while not pila.is_empty():
		var x: Node = pila.pop_back()
		if x is Button and x.text == texto:
			return x
		pila.append_array(x.get_children())
	return null


func formulario_en(n: Node, comando_form: String):
	var pila: Array = [n]
	while not pila.is_empty():
		var x: Node = pila.pop_back()
		if x.get("comando") == comando_form and x.has_method("leer"):
			return x
		pila.append_array(x.get_children())
	return null


func prog() -> Node:
	return app.contexto.raiz().get_node_or_null("Progresion")


func _ejecutar() -> void:
	app = load("res://ree_externo/principal.tscn").instantiate()
	root.add_child(app)
	await process_frame
	var ui = app.progresion_ui
	comprobar(ui != null and app._panel_der.get_node_or_null("Progresión") != null, "Pestana Progresion montada")
	for c in ["configurar_progresion", "crear_objeto_progresion", "configurar_objeto_progresion", "crear_acceso", "configurar_acceso", "crear_entrada_acceso", "configurar_entrada_acceso", "consultar_progresion"]:
		comprobar(not "port_completo" in app.servicio._comandos[c].requiere, "Comando %s disponible en la app" % c)
	await comando("nueva_escena", {"ruta": "user://mapas/Progresion_%d.tscn" % Time.get_ticks_usec(), "nombre": "Progresion"})
	await comando("crear_pieza", {"forma": "caja", "nombre": "Suelo", "posicion": [0, -0.5, 0], "tamano": [60, 1, 60]})
	await mirar(Vector3(4, 0, 0), 30)

	# Partida desde el formulario.
	var fp = ui.form_partida
	fp.control("enemigos_base").value = 8
	fp.control("arma_inicial").text = "c19"
	var v0 := version()
	fp._enviar()
	await esperar()
	comprobar(prog() != null and prog().enemigos_base == 8 and version() == v0 + 1, "Formulario de partida crea Progresion con sus valores")
	fp.control("enemigos_base").value = 0
	fp._enviar()
	await esperar()
	comprobar(prog().enemigos_base == 8 and version() == v0 + 1, "Valor fuera de rango se rechaza sin cambios")
	await comando("deshacer")
	comprobar(prog() == null, "Deshacer quita la progresion")
	await comando("rehacer")

	# Objeto en el suelo, en el centro de la vista.
	var fo = ui.form_objeto
	fo.control("objeto").text = "fusible"
	fo.control("nombre").text = "Fusible"
	fo.control("zona").text = "03"
	fo._enviar()
	await esperar()
	var obj: Node3D = app.seleccion
	comprobar(obj != null and obj.has_method("_es_objeto_progresion_ree") and obj.objeto == "fusible" and obj.zona == "03", "Formulario de objeto crea y selecciona el objeto")
	comprobar(obj != null and absf(obj.global_position.y) < 0.01 and absf(obj.global_position.x - 4) < 0.01, "El objeto queda en el suelo bajo el centro de la vista (%s)" % [obj.global_position if obj != null else null])
	await comando("seleccionar", {"nodos": []})
	await mirar(obj.global_position, 12)
	await clic(app.camara.unproject_position(obj.global_position + Vector3.UP * 1.0))
	comprobar(app.seleccion == obj, "Clic en la pieza elige el objeto (%s)" % [app.seleccion])
	comprobar(boton_en(app.propiedades, "Aplicar objeto") != null, "Inspector del objeto")

	# Acceso con objetos escritos con comas, y su entrada desde el inspector.
	var fa = ui.form_acceso
	fa.control("zona").text = "Z04"
	fa.control("nombre").text = "Compuerta del cauce"
	ui.objetos_acceso.text = "fusible, "
	fa._enviar()
	await esperar()
	var acceso: Node = app.seleccion
	comprobar(acceso != null and acceso.has_method("_es_acceso_ree") and acceso.zona == "04" and Array(acceso.objetos) == ["fusible"], "Formulario de acceso crea el acceso con sus objetos")
	var anadir := boton_en(app.propiedades, "Añadir entrada en el centro de la vista")
	comprobar(anadir != null, "El inspector del acceso ofrece añadir entradas")
	await mirar(Vector3(12, 0, 0), 30)
	if anadir != null:
		anadir.pressed.emit()
		await esperar()
	var entrada: Node3D = app.seleccion
	comprobar(entrada != null and entrada.has_method("_es_entrada_acceso_ree") and entrada.get_parent() == acceso and entrada.collision_layer == 5, "Añadir entrada crea y selecciona la entrada (capa 5)")
	comprobar(entrada != null and absf(entrada.global_position.y - 2) < 0.01, "La entrada queda 2 m sobre el suelo, como el original")
	# Tamano desde su inspector.
	var ft = formulario_en(app.propiedades, "configurar_entrada_acceso")
	comprobar(ft != null, "Inspector de la entrada con su tamano")
	if ft != null:
		ft.control("tamano")[0].value = 20
		ft._enviar()
		await esperar()
		comprobar(entrada.tamano.x == 20 and (entrada.get_node("_Forma").shape as BoxShape3D).size.x == 20, "Aplicar tamano desde el inspector")
	# Clic en el visor: la entrada (rayo de fisicas) y el objeto (caja).
	await comando("seleccionar", {"nodos": []})
	await mirar(entrada.global_position, 40)
	await clic(app.camara.unproject_position(entrada.global_position + Vector3(4, 3, 0)))
	comprobar(app.seleccion == entrada, "Clic en el bloque elige la entrada (%s)" % [app.seleccion])
	# Editar el acceso desde su inspector (coste y objetos).
	await comando("seleccionar", {"nodos": [Ids.leer(acceso)]})
	var fia = formulario_en(app.propiedades, "configurar_acceso")
	comprobar(fia != null, "Inspector del acceso")
	if fia != null:
		fia.control("coste").value = 150
		var campo: LineEdit = null
		for h in fia.get_children():
			for x in h.get_children():
				if x is LineEdit and x.placeholder_text == "fusible, valvula": campo = x
		campo.text = "fusible, engranaje_a"
		var v1 := version()
		fia._enviar()
		await esperar()
		comprobar(acceso.coste == 150 and Array(acceso.objetos) == ["fusible", "engranaje_a"] and version() == v1 + 1, "Aplicar acceso: coste y objetos en un paso")
	# Comprobar: falta engranaje_a.
	await ui.comprobar_progresion()
	comprobar(not ui.consulta.resuelta and ui.consulta.problemas.any(func(p): return p.codigo == "objeto_inexistente"), "Comprobar progresion avisa del objeto que falta")
	await comando("deshacer")
	await ui.comprobar_progresion()
	comprobar(ui.consulta.resuelta and ui.consulta.secuencia == ["Recoger fusible", "Abrir 04"], "Tras deshacer se resuelve (%s)" % [ui.consulta.secuencia])
	comprobar("1 accesos · 1 entradas · 1 objetos" in ui.resumen.text, "Resumen de la pestana: %s" % ui.resumen.text)
	comprobar(ui.lista.get_child_count() == 2, "Lista con el acceso y el objeto")
	# Persistencia.
	var ruta: String = app.contexto.ruta_escena()
	await comando("guardar")
	await comando("abrir_escena", {"ruta": ruta})
	var cons: Dictionary = await comando("consultar_progresion")
	comprobar(cons.resultado.accesos.size() == 1 and cons.resultado.accesos[0].entradas.size() == 1 and cons.resultado.accesos[0].entradas[0].tamano[0] == 20 and cons.resultado.objetos.size() == 1 and cons.resultado.campos.enemigos_base == 8, "Guardar y reabrir conserva acceso, entrada, objeto y partida")
	comprobar(not "_Forma" in FileAccess.get_file_as_string(ruta), "El mapa guardado no lleva las formas internas")

	var nivel1 := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--nivel1="):
			nivel1 = arg.substr(9)
	if nivel1 != "":
		await _nivel1(nivel1)
	print("PROGRESION REE: %d comprobaciones, %d fallos" % [comprobaciones, fallos])
	app.queue_free()
	await process_frame
	quit(0 if fallos == 0 else 1)


func _nivel1(origen: String) -> void:
	var destino := "user://mapas/Nivel1_Progresion.tscn"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://mapas"))
	comprobar(DirAccess.copy_absolute(origen, ProjectSettings.globalize_path(destino)) == OK, "Copia del nivel 1 con progresion al perfil de prueba")
	var t0 := Time.get_ticks_msec()
	await comando("abrir_escena", {"ruta": destino})
	print("  abrir nivel 1: %d ms" % (Time.get_ticks_msec() - t0))
	var ui = app.progresion_ui
	comprobar("11 accesos · 28 entradas · 9 objetos" in ui.resumen.text, "Nivel 1: %s" % ui.resumen.text)
	await ui.comprobar_progresion()
	comprobar(ui.consulta.resuelta and ui.consulta.secuencia.size() == 20, "Nivel 1: la progresion se resuelve en 20 pasos")
	var a13: Node = prog().get_node("Accesos/Acceso_13")
	await comando("seleccionar", {"nodos": [Ids.leer(a13)]})
	var fia = formulario_en(app.propiedades, "configurar_acceso")
	if fia != null:
		fia.control("coste").value = 120
		fia._enviar()
		await esperar()
	comprobar(a13.coste == 120, "Nivel 1: coste del mirador editado desde el inspector")
	await comando("guardar")
	await comando("abrir_escena", {"ruta": destino})
	comprobar(prog().get_node("Accesos/Acceso_13").coste == 120 and "11 accesos · 28 entradas · 9 objetos" in ui.resumen.text, "Nivel 1: la edicion persiste y el resto sigue igual")
