extends SceneTree
const Estilo := preload("res://ree_externo/estilo.gd")
var app
var total := 0
var fallos := 0

func _initialize():
	create_timer(120).timeout.connect(func(): push_error("Tiempo agotado"); quit(1))
	ejecutar.call_deferred()

func comprobar(v: bool, texto: String):
	total += 1
	if not v:
		fallos += 1
		print("FALLO: ", texto)

func cmd(n: String, a := {}) -> Dictionary:
	var r: Dictionary = await app._ejecutar(n, a)
	comprobar(r.get("ok", false), n + " " + str(r.get("errores", [])))
	return r.get("resultado", {})

func luminancia(c: Color) -> float:
	var lineal := c.srgb_to_linear()
	return .2126*lineal.r + .7152*lineal.g + .0722*lineal.b

func contraste(a: Color, b: Color) -> float:
	var x := luminancia(a)
	var y := luminancia(b)
	return (maxf(x,y)+.05)/(minf(x,y)+.05)

func ejecutar():
	root.size = Vector2i(1280,900)
	app = load("res://ree_externo/principal.tscn").instantiate()
	root.add_child(app)
	await process_frame
	await cmd("abrir_escena", {"ruta":"res://mapas/PrimerRecorrido.tscn"})
	await cmd("vista", {"posicion":[17,12,20],"mirar":[0,1,-1]})
	await cmd("seleccionar", {"nodos":["Rampa"]})
	await cmd("transformar_nodo", {"nodo":"Rampa","posicion":[4,1,1.5]})
	var mapa: Node = app.contexto.raiz()
	var ambiente: Environment = mapa.get_node("Ambiente").environment
	var ambiente_antes := ambiente.fog_enabled
	var version: int = app.contexto._deshacer.get_version()
	var seleccion: Array = app.contexto._seleccion.duplicate()
	var guardado_antes: bool = app.contexto.sin_guardar()
	comprobar(guardado_antes, "Mapa modificado antes de cambiar tema")
	var icono := Estilo.icono("guardar")
	var id_icono := icono.get_instance_id()
	app.consola.anotar("Mapa de ejemplo abierto", "info")
	app.consola.anotar("Mensaje de prueba", "error")
	app.consola.mostrar(true)
	for i in Estilo.NOMBRES.size():
		var nombre: String = Estilo.NOMBRES[i]
		# La misma señal de la opción del menú, sin reconstruir el editor.
		app._tema_menu.id_pressed.emit(i)
		await process_frame
		comprobar(Estilo.actual == nombre, "Menu cambia a " + nombre)
		comprobar(Estilo.cargar() == nombre, "Preferencia guardada " + nombre)
		comprobar(app._tema_menu.is_item_checked(i), "Radio marcado " + nombre)
		comprobar(app.contexto.raiz() == mapa and app.contexto.sin_guardar() == guardado_antes, "Tema conserva mapa y cambios pendientes")
		comprobar(app.contexto._deshacer.get_version() == version, "Tema no entra en historial")
		comprobar(app.contexto._seleccion == seleccion, "Tema conserva selección")
		comprobar(ambiente.fog_enabled == ambiente_antes, "Tema no cambia ambiente 3D")
		comprobar(icono.get_instance_id() == id_icono, "Iconos se actualizan sin sustituir sus referencias")
		comprobar(app.theme.get_color("font_color", "Label").is_equal_approx(Estilo.TEXTO), "Texto del tema")
		comprobar(app.estado.get_theme_color("font_color").is_equal_approx(Estilo.APAGADO), "Etiquetas existentes cambian de color")
		for fondo in [Estilo.FONDO,Estilo.PANEL,Estilo.color("campo"),Estilo.color("boton"),Estilo.color("seleccion")]:
			comprobar(contraste(Estilo.TEXTO,fondo) >= 4.5, "Contraste de texto " + nombre)
		comprobar(contraste(Estilo.APAGADO,Estilo.PANEL) >= 4.5, "Contraste secundario " + nombre)
		for frame in 6:
			await process_frame
		if DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			for arg in OS.get_cmdline_user_args():
				if arg.begins_with("--capturas="):
					root.get_texture().get_image().save_png(arg.trim_prefix("--capturas=").path_join("tema_" + nombre.to_lower() + ".png"))
	var r: Dictionary = await app._ejecutar("configurar_interfaz", {"tema":"NoExiste"})
	comprobar(not r.get("ok",true), "Tema inválido rechazado")
	comprobar(Estilo.actual == "Arena" and Estilo.cargar() == "Arena", "Error conserva preferencia")
	await cmd("deshacer")
	comprobar(mapa.get_node("Rampa").position.is_equal_approx(Vector3(4,1,1)), "Deshacer sigue funcionando tras cambiar los cuatro temas")
	app.contexto.liberar()
	app.queue_free()
	await process_frame
	# Nueva instancia lee el fichero de configuración del perfil.
	app = load("res://ree_externo/principal.tscn").instantiate()
	root.add_child(app)
	await process_frame
	comprobar(Estilo.actual == "Arena", "Tema restaurado al abrir otra instancia")
	await cmd("configurar_interfaz", {"tema":"Oscuro"})
	app.contexto.liberar()
	app.queue_free()
	await process_frame
	print("TEMAS REE: %d comprobaciones, %d fallos" % [total,fallos])
	quit(0 if fallos == 0 else 1)
