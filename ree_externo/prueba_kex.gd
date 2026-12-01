extends SceneTree
## Bloque KEX B1-B4 (30/11/2026): camara de vuelo con boton derecho + WASD,
## menu contextual con el clic derecho quieto, escalar con R y colocar u
## orientar el inicio del jugador y las apariciones desde el visor. Por la
## interfaz (eventos simulados en el visor) y por la API (vista,
## consultar_acciones y los comandos existentes), con deshacer y persistencia.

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


func api(nombre: String, args: Dictionary = {}) -> Dictionary:
	return await app.servicio.ejecutar(nombre, args, "api")


func boton_raton(pos: Vector2, boton: MouseButton, pulsado: bool, alt := false, mayus := false) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = boton
	ev.pressed = pulsado
	ev.position = pos
	ev.alt_pressed = alt
	ev.shift_pressed = mayus
	var mascaras := {MOUSE_BUTTON_LEFT: MOUSE_BUTTON_MASK_LEFT, MOUSE_BUTTON_RIGHT: MOUSE_BUTTON_MASK_RIGHT, MOUSE_BUTTON_MIDDLE: MOUSE_BUTTON_MASK_MIDDLE}
	ev.button_mask = mascaras.get(boton, 0) if pulsado else 0
	await app._entrada_visor(ev)


func mover(pos: Vector2, desde: Vector2, mascara := 0, mayus := false, ctrl := false) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = pos
	ev.relative = pos - desde
	ev.button_mask = mascara
	ev.shift_pressed = mayus
	ev.ctrl_pressed = ctrl
	await app._entrada_visor(ev)


## Tecla como la recibe la ventana: el vuelo la recoge en _input y, si no es
## suya, sigue a los atajos (_unhandled_key_input). Devuelve si era de vuelo.
func tecla(codigo: Key, pulsada := true) -> bool:
	var ev := InputEventKey.new()
	ev.keycode = codigo
	ev.physical_keycode = codigo
	ev.pressed = pulsada
	var consumida: bool = app.vuelo.tecla(ev)
	if not consumida and pulsada:
		app._unhandled_key_input(ev)
	await process_frame
	return consumida


func asentar() -> void:
	await physics_frame
	await physics_frame
	await process_frame


func mirar(centro: Vector3, distancia: float, angulo := Vector2(-0.6, 0.7)) -> void:
	app._vista("perspectiva")
	app._centro = centro
	app._distancia = distancia
	app._angulo = angulo
	app._camara()
	await asentar()


func pantalla(p: Vector3) -> Vector2:
	return app.camara.unproject_position(p)


func version() -> int:
	return int(app.contexto.historial().get("version", -1))


func nodo(id: String) -> Node:
	return app.servicio.indice.buscar(app.contexto.raiz(), id)


func ids_acciones(lista: Array) -> Array:
	return lista.map(func(a): return a.id)


func clic_derecho(pos: Vector2) -> void:
	app.menu_ctx.menu.hide()
	await boton_raton(pos, MOUSE_BUTTON_RIGHT, true)
	await boton_raton(pos, MOUSE_BUTTON_RIGHT, false)
	await process_frame


func elegir(id: String) -> void:
	var i: int = ids_acciones(app.menu_ctx.mostradas).find(id)
	comprobar(i >= 0, "El menu ofrece «%s»" % id)
	if i >= 0:
		app.menu_ctx.menu.hide()
		await app.menu_ctx.elegir(i)
		await asentar()


func _ejecutar() -> void:
	app = load("res://ree_externo/principal.tscn").instantiate()
	root.add_child(app)
	await process_frame
	for c in ["vista", "consultar_acciones", "crear_marcador", "crear_enemigo", "transformar_nodo", "duplicar_nodo", "lote"]:
		comprobar(not "port_completo" in app.servicio._comandos[c].requiere and app.servicio._comandos[c].requiere.is_empty(), "Comando %s disponible en la app (UI y API)" % c)
	var ruta := "user://mapas/Kex_%d.tscn" % Time.get_ticks_usec()
	await comando("nueva_escena", {"ruta": ruta, "nombre": "Kex"})
	var suelo_r: Dictionary = await comando("crear_pieza", {"forma": "caja", "nombre": "Suelo", "posicion": [0, -0.25, 0], "tamano": [40, 0.5, 40]})
	var caja_r: Dictionary = await comando("crear_pieza", {"forma": "caja", "nombre": "Bloque", "posicion": [0, 1, 0], "tamano": [2, 2, 2]})
	var caja: Node3D = nodo(caja_r.resultado.id)
	var suelo: Node3D = nodo(suelo_r.resultado.id)
	await mirar(Vector3(0, 1, 0), 14)
	var medio: Vector2 = app.visor.size * 0.5
	await _prueba_vuelo(caja, medio)
	await _prueba_menu(caja, suelo)
	await _prueba_escala(caja)
	await _prueba_colocar(ruta)
	print("PRUEBA KEX: %d comprobaciones, %d fallos" % [comprobaciones, fallos])
	root.remove_child(app)
	app.free()
	await process_frame
	quit(1 if fallos else 0)


# --- B1: camara de vuelo ---------------------------------------------------------

func _prueba_vuelo(caja: Node3D, medio: Vector2) -> void:
	var p0: Vector3 = app.camara.global_position
	var a0: Vector2 = app._angulo
	await boton_raton(medio, MOUSE_BUTTON_RIGHT, true)
	await mover(medio + Vector2(40, -20), medio, MOUSE_BUTTON_MASK_RIGHT)
	comprobar(app._angulo != a0, "Derecho + raton gira la vista")
	comprobar(app.camara.global_position.distance_to(p0) < 0.001, "Mirar con el derecho no mueve la camara (gira en su sitio)")
	# Sin ventana (headless) el servidor de pantalla no captura el raton.
	comprobar(app.vuelo.capturado and (Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or DisplayServer.get_name() == "headless"), "Al navegar con el derecho el raton se captura (giro sin borde) [%s]" % DisplayServer.get_name())
	# Con el raton capturado el giro llega por _input, no por el visor.
	var a_cap: Vector2 = app._angulo
	var cap := InputEventMouseMotion.new()
	cap.relative = Vector2(30, 0)
	cap.button_mask = MOUSE_BUTTON_MASK_RIGHT
	app._input(cap)
	comprobar(app._angulo != a_cap and app.camara.global_position.distance_to(p0) < 0.001, "Capturado: el movimiento relativo sigue girando la vista")
	# Avanzar: W con el derecho pulsado.
	var adelante: Vector3 = -app.camara.global_basis.z
	comprobar(await tecla(KEY_W), "W con el derecho pulsado es de vuelo (no llega a los atajos)")
	# Tras la tecla ya corrio algun frame real: se mide solo este paso.
	var p1: Vector3 = app.camara.global_position
	app.vuelo.procesar(0.5)
	var avance: Vector3 = app.camara.global_position - p1
	comprobar(absf(avance.length() - app.vuelo.velocidad * 0.5) < 0.01 and avance.normalized().dot(adelante) > 0.999, "W avanza %.2f m hacia delante" % avance.length())
	await tecla(KEY_W, false)
	comprobar(await tecla(KEY_E), "E con el derecho pulsado sube")
	var p2: Vector3 = app.camara.global_position
	app.vuelo.procesar(0.25)
	comprobar(app.camara.global_position.y > p2.y + 0.5, "E sube la camara")
	await tecla(KEY_E, false)
	comprobar(await tecla(KEY_D), "D desplaza a la derecha")
	var derecha: Vector3 = app.camara.global_basis.x
	await tecla(KEY_SHIFT)
	var p3: Vector3 = app.camara.global_position
	app.vuelo.procesar(0.25)
	var lateral: Vector3 = app.camara.global_position - p3
	comprobar(lateral.normalized().dot(derecha) > 0.999 and absf(lateral.length() - app.vuelo.velocidad * 0.25 * 3.0) < 0.01, "Mayus triplica la velocidad (%.2f m)" % lateral.length())
	# Volando con Mayus el raton sigue mirando: no desplaza la camara.
	var p_rapido: Vector3 = app.camara.global_position
	var a_rapido: Vector2 = app._angulo
	await mover(medio + Vector2(60, -20), medio + Vector2(40, -20), MOUSE_BUTTON_MASK_RIGHT, true)
	comprobar(app._angulo != a_rapido and app.camara.global_position.distance_to(p_rapido) < 0.001, "Mayus al volar acelera sin convertir el giro en desplazamiento")
	await tecla(KEY_SHIFT, false)
	await tecla(KEY_D, false)
	var v0: float = app.vuelo.velocidad
	var d0: float = app._distancia
	await boton_raton(medio, MOUSE_BUTTON_WHEEL_UP, true)
	comprobar(app.vuelo.velocidad > v0 and is_equal_approx(app._distancia, d0), "Rueda con el derecho cambia la velocidad sin acercar")
	await boton_raton(medio + Vector2(40, -20), MOUSE_BUTTON_RIGHT, false)
	comprobar(not app.menu_ctx.menu.visible, "Soltar el derecho tras navegar no abre el menu")
	comprobar(not app.vuelo.activo, "Al soltar termina el vuelo")
	comprobar(not app.vuelo.capturado and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "Al soltar el raton vuelve a estar visible")
	# Suelta con el raton capturado: llega por _input y no abre menu.
	await boton_raton(medio, MOUSE_BUTTON_RIGHT, true)
	await mover(medio + Vector2(20, 0), medio, MOUSE_BUTTON_MASK_RIGHT)
	var suelta := InputEventMouseButton.new()
	suelta.button_index = MOUSE_BUTTON_RIGHT
	suelta.pressed = false
	app._input(suelta)
	await process_frame
	comprobar(not app.vuelo.activo and not app.vuelo.capturado and not app.menu_ctx.menu.visible, "Suelta capturada: termina el vuelo, libera el raton y no abre menu")
	# Perder el foco libera el raton.
	await boton_raton(medio, MOUSE_BUTTON_RIGHT, true)
	await mover(medio + Vector2(20, 0), medio, MOUSE_BUTTON_MASK_RIGHT)
	app._notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	comprobar(not app.vuelo.activo and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "Perder el foco termina el vuelo y libera el raton")
	# Volar primero con WASD (ya navega) y despues mover el raton: tambien
	# captura en el primer giro. Con ventana, warp_mouse (al liberar antes)
	# produce un movimiento real del raton: se deja llegar antes de pulsar.
	for i in 5: await process_frame
	await boton_raton(medio, MOUSE_BUTTON_RIGHT, true)
	await tecla(KEY_W)
	comprobar(app.vuelo.navego and not app.vuelo.capturado, "WASD navega sin capturar todavia (el raton no se ha movido)")
	await mover(medio + Vector2(2, 0), medio, MOUSE_BUTTON_MASK_RIGHT)
	comprobar(app.vuelo.capturado, "Tras WASD, el primer movimiento del raton captura")
	await tecla(KEY_W, false)
	await boton_raton(medio + Vector2(2, 0), MOUSE_BUTTON_RIGHT, false)
	comprobar(not app.vuelo.capturado and not app.menu_ctx.menu.visible, "Al soltar se libera y no hay menu")
	app.vuelo.velocidad = v0
	# Teclas sin el derecho: vuelven a ser atajos y no mueven la camara.
	var p4: Vector3 = app.camara.global_position
	comprobar(not await tecla(KEY_W), "W sin el derecho no es de vuelo")
	app.vuelo.procesar(0.5)
	comprobar(app.camara.global_position.is_equal_approx(p4), "Sin el derecho WASD no mueve la camara")
	await tecla(KEY_W, false)
	# W/E/R del manipulador no cambian al volar en modo elementos.
	await comando("seleccionar", {"nodos": [Ids.leer(caja)]})
	await comando("modo_elementos", {"activo": true, "elige": "caras"})
	await tecla(KEY_E)
	comprobar(app.servicio.manipulacion.modo == "girar", "E sin el derecho sigue siendo girar en modo elementos")
	await boton_raton(medio, MOUSE_BUTTON_RIGHT, true)
	await tecla(KEY_W)
	await tecla(KEY_R)
	comprobar(app.servicio.manipulacion.modo == "girar", "Con el derecho pulsado W y R no cambian el manipulador")
	await tecla(KEY_W, false)
	await boton_raton(medio, MOUSE_BUTTON_RIGHT, false)
	comprobar(not app.menu_ctx.menu.visible, "Derecho + WASD sin mover el raton no abre el menu")
	await comando("modo_manipulador", {"modo": "mover"})
	await comando("modo_elementos", {"activo": false})
	# Clic derecho quieto, aunque sea largo: abre el menu.
	await mirar(Vector3(0, 1, 0), 14)
	await boton_raton(pantalla(Vector3(0, 1, 0)), MOUSE_BUTTON_RIGHT, true)
	for i in 30: await process_frame
	await boton_raton(pantalla(Vector3(0, 1, 0)), MOUSE_BUTTON_RIGHT, false)
	await process_frame
	comprobar(app.menu_ctx.menu.visible and not app.menu_ctx.mostradas.is_empty(), "Clic derecho mantenido sin mover abre el menu")
	app.menu_ctx.menu.hide()
	# Un temblor por debajo del umbral sigue siendo clic.
	await boton_raton(medio, MOUSE_BUTTON_RIGHT, true)
	await mover(medio + Vector2(2, 1), medio, MOUSE_BUTTON_MASK_RIGHT)
	await boton_raton(medio + Vector2(2, 1), MOUSE_BUTTON_RIGHT, false)
	await process_frame
	comprobar(app.menu_ctx.menu.visible, "Un temblor de 2 px sigue siendo clic")
	await boton_raton(medio + Vector2(-60, 30), MOUSE_BUTTON_RIGHT, true)
	await boton_raton(medio + Vector2(-60, 30), MOUSE_BUTTON_RIGHT, false)
	await process_frame
	await process_frame
	comprobar(app.menu_ctx.menu.visible, "Clic derecho con el menu abierto lo reabre en el nuevo sitio")
	app.menu_ctx.menu.hide()
	# Alt+derecho orbita y Mayus+derecho desplaza.
	var centro: Vector3 = app._centro
	var angulo: Vector2 = app._angulo
	await boton_raton(medio, MOUSE_BUTTON_RIGHT, true, true)
	await mover(medio + Vector2(30, 0), medio, MOUSE_BUTTON_MASK_RIGHT)
	comprobar(app._centro.is_equal_approx(centro) and app._angulo != angulo, "Alt+derecho orbita alrededor del centro")
	await boton_raton(medio + Vector2(30, 0), MOUSE_BUTTON_RIGHT, false)
	angulo = app._angulo
	await boton_raton(medio, MOUSE_BUTTON_RIGHT, true, false, true)
	await mover(medio + Vector2(30, 0), medio, MOUSE_BUTTON_MASK_RIGHT, true)
	comprobar(app._angulo == angulo and not app._centro.is_equal_approx(centro), "Mayus+derecho desplaza la vista")
	await boton_raton(medio + Vector2(30, 0), MOUSE_BUTTON_RIGHT, false)
	comprobar(not app.menu_ctx.menu.visible, "Orbitar o desplazar no abren el menu")
	# Planta: el derecho desplaza y W/S acercan.
	app._vista("planta")
	await asentar()
	angulo = app._angulo
	centro = app._centro
	await boton_raton(medio, MOUSE_BUTTON_RIGHT, true)
	await mover(medio + Vector2(30, 10), medio, MOUSE_BUTTON_MASK_RIGHT)
	comprobar(app._angulo == angulo and not app._centro.is_equal_approx(centro), "En planta el derecho desplaza sin girar")
	var dist: float = app._distancia
	await tecla(KEY_W)
	app.vuelo.procesar(0.5)
	comprobar(app._distancia < dist, "En planta W acerca")
	await tecla(KEY_W, false)
	await boton_raton(medio + Vector2(30, 10), MOUSE_BUTTON_RIGHT, false)
	# API: la misma camara. Con el mapa guardado, para ver que no lo ensucia.
	await comando("guardar")
	var version_guardada := version()
	var r := await api("vista", {"posicion": [10, 6, 10], "mirar": [0, 1, 0]})
	comprobar(r.ok and app._vista_actual == "perspectiva", "API vista posicion+mirar vuelve a perspectiva")
	comprobar(app.camara.global_position.distance_to(Vector3(10, 6, 10)) < 0.01, "API vista coloca la camara (%s)" % app.camara.global_position)
	var hacia := (Vector3(0, 1, 0) - Vector3(10, 6, 10)).normalized()
	comprobar((-app.camara.global_basis.z).dot(hacia) > 0.9999, "API vista mira al punto pedido")
	r = await api("vista", {"velocidad": 20})
	comprobar(r.ok and is_equal_approx(app.vuelo.velocidad, 20.0) and is_equal_approx(float(r.resultado.velocidad), 20.0), "API vista cambia la velocidad de vuelo")
	app.vuelo.velocidad = v0
	r = await api("vista", {"posicion": [1, 1, 1]})
	comprobar(not r.ok, "API vista rechaza posicion sin mirar")
	r = await api("vista", {"velocidad": 0})
	comprobar(not r.ok, "API vista rechaza velocidad 0")
	r = await api("vista")
	comprobar(r.ok and r.resultado.has("posicion") and r.resultado.has("mirar"), "API vista sin argumentos devuelve el estado")
	comprobar(not app.contexto.sin_guardar() and version() == version_guardada, "Navegar y la API vista no cambian el mapa ni el historial")
	await comando("seleccionar", {"nodos": [Ids.leer(caja)]})
	r = await api("vista", {"modo": "enfocar"})
	comprobar(r.ok and app._centro.distance_to(Vector3(0, 1, 0)) < 0.01, "API vista enfocar centra la seleccion")


# --- B2: menu contextual -------------------------------------------------------

func _prueba_menu(caja: Node3D, suelo: Node3D) -> void:
	await mirar(Vector3(0, 1, 0), 14)
	await comando("seleccionar", {"nodos": []})
	var sobre_caja := pantalla(Vector3(0, 1.2, 0))
	await clic_derecho(sobre_caja)
	comprobar(app.seleccion == caja, "Clic derecho sobre una pieza la selecciona")
	var ids := ids_acciones(app.menu_ctx.mostradas)
	for id in ["propiedades", "mover", "escalar", "caras", "vertices", "material", "duplicar", "enfocar", "eliminar", "colocar_inicio", "colocar_enemigo", "crear_caja"]:
		comprobar(id in ids, "Menu de pieza incluye %s" % id)
	for id in ["orientar", "enlazar"]:
		comprobar(not id in ids, "Menu de pieza no ofrece %s" % id)
	comprobar(app.menu_ctx.menu.item_count == app.menu_ctx.mostradas.size() + 2, "El menu tiene una entrada por accion mas titulo y separador «Aquí»")
	# Paridad: la API devuelve el mismo catalogo.
	var punto: Vector3 = app.menu_ctx.punto
	var r := await api("consultar_acciones", {"nodo": Ids.leer(caja), "posicion": [punto.x, punto.y, punto.z]})
	comprobar(r.ok and ids_acciones(r.resultado.acciones) == ids, "consultar_acciones devuelve las mismas acciones que el menu")
	var escalar: Dictionary = r.resultado.acciones[ids.find("escalar")]
	comprobar(escalar.get("interactiva") == "escalar" and escalar.ordenes[0].comando == "transformar_nodo" and escalar.ordenes[0].args.escala == "<escala>", "Accion interactiva por API: orden con el valor a rellenar")
	comprobar(absf(punto.y - 2.0) < 0.01, "El punto «aquí» es la cara superior de la pieza (y=%.2f)" % punto.y)
	r = await api("consultar_acciones", {})
	comprobar(not r.ok, "consultar_acciones sin nodo ni posicion es un error")
	# Duplicar al lado: un paso de deshacer y la copia queda elegida.
	var total: int = app.contexto.raiz().get_child_count()
	var v := version()
	await elegir("duplicar")
	comprobar(app.contexto.raiz().get_child_count() == total + 1 and app.seleccion != caja, "Duplicar al lado crea y selecciona la copia")
	comprobar(app.seleccion != null and app.seleccion.global_position.distance_to(caja.global_position + Vector3(2, 0, 0)) < 0.01, "La copia queda al lado (ancho en X)")
	await comando("deshacer")
	comprobar(app.contexto.raiz().get_child_count() == total and version() >= v, "Deshacer quita la copia de una vez")
	# Eliminar desde el menu y deshacer.
	await comando("seleccionar", {"nodos": [Ids.leer(caja)]})
	await clic_derecho(sobre_caja)
	await elegir("eliminar")
	comprobar(not is_instance_valid(caja) or not caja.is_inside_tree(), "Eliminar desde el menu")
	await comando("deshacer")
	caja = app.contexto.raiz().get_node_or_null("Bloque")
	comprobar(caja != null, "Deshacer recupera la pieza eliminada")
	# Sobre el suelo vacio: colocar el inicio aqui.
	var sitio := pantalla(Vector3(4, 0, 3))
	await clic_derecho(sitio)
	comprobar(app.seleccion == suelo, "Clic derecho sobre el suelo elige el suelo")
	var etiqueta: String = app.menu_ctx.mostradas[ids_acciones(app.menu_ctx.mostradas).find("colocar_inicio")].etiqueta
	comprobar(etiqueta.begins_with("Colocar"), "Sin inicio el menu dice «Colocar inicio…»")
	await elegir("colocar_inicio")
	var inicio: Node3D = app.contexto.raiz().get_node_or_null("Puntos/Inicio")
	comprobar(inicio != null and inicio.global_position.distance_to(Vector3(4, 0, 3)) < 0.3, "Inicio colocado donde se hizo clic derecho")
	await clic_derecho(sitio)
	etiqueta = app.menu_ctx.mostradas[ids_acciones(app.menu_ctx.mostradas).find("colocar_inicio")].etiqueta
	comprobar(etiqueta.begins_with("Mover"), "Con inicio el menu dice «Mover inicio…»")
	app.menu_ctx.menu.hide()
	await elegir("colocar_enemigo")
	var enemigo: Node = app.seleccion
	comprobar(enemigo != null and enemigo.has_method("_es_aparicion_ree") and str(enemigo.codigo) == app.menu_ctx._codigo_enemigo(), "Colocar enemigo aquí crea y selecciona la aparicion")
	# Acciones segun tipo: aparicion e inicio se orientan y no se escalan.
	r = await api("consultar_acciones", {"nodo": Ids.leer(enemigo)})
	var de_enemigo := ids_acciones(r.resultado.acciones)
	comprobar("orientar" in de_enemigo and not "escalar" in de_enemigo and not "colocar_inicio" in de_enemigo, "Aparicion: orientar sin escalar; sin punto no hay «aquí»")
	r = await api("consultar_acciones", {"nodo": Ids.leer(inicio)})
	var de_inicio := ids_acciones(r.resultado.acciones)
	comprobar("orientar" in de_inicio and not "duplicar" in de_inicio and not "escalar" in de_inicio, "Inicio: orientar, sin duplicar ni escalar")
	# Enlazar solo en emisores.
	var ev: Dictionary = await comando("crear_zona", {"tipo": "evento", "posicion": [8, 0, 8], "tamano": [2, 2, 2]})
	var muerte: Dictionary = await comando("crear_zona", {"tipo": "muerte", "posicion": [-8, 0, -8], "tamano": [2, 2, 2]})
	r = await api("consultar_acciones", {"nodo": ev.resultado.id})
	comprobar("enlazar" in ids_acciones(r.resultado.acciones) and not "escalar" in ids_acciones(r.resultado.acciones), "Zona de evento: enlazar, sin escalar")
	r = await api("consultar_acciones", {"nodo": muerte.resultado.id})
	comprobar(not "enlazar" in ids_acciones(r.resultado.acciones), "Zona de muerte: sin enlazar")
	# Crear pieza aqui apoyada en la superficie.
	await mirar(Vector3(0, 1, 0), 14)
	await clic_derecho(pantalla(Vector3(-4, 0, 4)))
	await elegir("crear_muro")
	var muro: Node3D = app.seleccion
	comprobar(muro != null and muro.has_method("_es_pieza_roca") and absf(muro.global_position.y - 1.5) < 0.01, "Crear muro aquí lo apoya en el suelo (y=%.2f)" % (muro.global_position.y if muro != null else -1.0))
	# Interactiva desde el menu.
	await comando("seleccionar", {"nodos": [Ids.leer(caja)]})
	await clic_derecho(pantalla(Vector3(0, 1.2, 0)))
	await elegir("escalar")
	comprobar(not app._escala.is_empty(), "«Escalar» del menu empieza a escalar con el raton")
	app._cancelar_escala()
	await comando("deshacer")  # muro
	await comando("deshacer")  # zona de muerte
	await comando("deshacer")  # zona de evento
	await comando("deshacer")  # enemigo
	await comando("deshacer")  # inicio
	comprobar(app.contexto.raiz().get_node_or_null("Puntos/Inicio") == null, "Todo lo colocado desde el menu se deshace paso a paso")


# --- B3: escalar con R ------------------------------------------------------------

func _prueba_escala(caja: Node3D) -> void:
	caja = app.contexto.raiz().get_node_or_null("Bloque")
	await mirar(Vector3(0, 1, 0), 14)
	await comando("seleccionar", {"nodos": [Ids.leer(caja)]})
	comprobar("R: escalar" in app.estado.text, "Al seleccionar una pieza el estado muestra el atajo R (%s)" % app.estado.text)
	var textos: Array = app.propiedades.find_children("*", "Button", true, false).map(func(b): return b.text)
	comprobar("Escalar en el visor   R" in textos, "El inspector muestra «Escalar en el visor   R»")
	var v := version()
	await tecla(KEY_R)
	comprobar(not app._escala.is_empty(), "R en modo objeto empieza a escalar la pieza")
	var c: Vector2 = app._escala.centro_px
	var d0: float = app._escala.d0
	await mover(c + Vector2(d0 * 2.0, 0), c)
	comprobar(caja.scale.is_equal_approx(Vector3(2, 2, 2)), "Alejar el doble escala x2 en la previa (%s)" % caja.scale)
	comprobar("TAMAÑO 4.00 × 4.00 × 4.00" in app._seleccion_etiqueta.text, "La banda muestra el tamano en metros (%s)" % app._seleccion_etiqueta.text)
	await boton_raton(c + Vector2(d0 * 2.0, 0), MOUSE_BUTTON_LEFT, true)
	await boton_raton(c + Vector2(d0 * 2.0, 0), MOUSE_BUTTON_LEFT, false)
	comprobar(app._escala.is_empty() and caja.scale.is_equal_approx(Vector3(2, 2, 2)) and version() == v + 1, "Clic confirma la escala en un paso")
	await comando("deshacer")
	comprobar(caja.scale.is_equal_approx(Vector3.ONE), "Deshacer devuelve la escala original")
	# Solo un eje y rejilla.
	await tecla(KEY_R)
	await tecla(KEY_X)
	c = app._escala.centro_px
	d0 = app._escala.d0
	await mover(c + Vector2(d0 * 1.6, 0), c)
	comprobar(is_equal_approx(caja.scale.y, 1.0) and is_equal_approx(caja.scale.z, 1.0) and caja.scale.x > 1.0, "X restringe la escala a un eje (%s)" % caja.scale)
	comprobar(is_equal_approx(fmod(caja.scale.x * 2.0, app._paso), 0.0) or is_equal_approx(fmod(caja.scale.x * 2.0, app._paso), app._paso), "Con rejilla el tamano es multiplo del paso (%.3f m)" % (caja.scale.x * 2.0))
	await tecla(KEY_ESCAPE)
	comprobar(app._escala.is_empty() and caja.scale.is_equal_approx(Vector3.ONE), "Esc cancela sin cambios")
	await tecla(KEY_R)
	await boton_raton(app.visor.size * 0.5, MOUSE_BUTTON_RIGHT, true)
	comprobar(app._escala.is_empty() and caja.scale.is_equal_approx(Vector3.ONE), "El derecho cancela el escalado")
	await boton_raton(app.visor.size * 0.5, MOUSE_BUTTON_RIGHT, false)
	comprobar(not app.menu_ctx.menu.visible, "Cancelar con el derecho no abre el menu")
	# Zonas: no se escalan con R.
	var z: Dictionary = await comando("crear_zona", {"tipo": "muerte", "posicion": [6, 0, -6], "tamano": [2, 2, 2]})
	await comando("seleccionar", {"nodos": [z.resultado.id]})
	await tecla(KEY_R)
	comprobar(app._escala.is_empty() and "propiedades" in app.estado.text, "R en una zona explica que su tamano esta en propiedades")
	await comando("deshacer")
	# Modo elementos: R sigue siendo el escalado de caras.
	await comando("seleccionar", {"nodos": [Ids.leer(caja)]})
	await comando("modo_elementos", {"activo": true, "elige": "caras"})
	await tecla(KEY_R)
	comprobar(app._escala.is_empty() and app.servicio.manipulacion.modo == "escalar", "En modo elementos R es el manipulador de caras")
	await comando("modo_manipulador", {"modo": "mover"})
	await comando("modo_elementos", {"activo": false})


# --- B4: colocar y orientar ---------------------------------------------------------

func _prueba_colocar(ruta: String) -> void:
	var caja: Node3D = app.contexto.raiz().get_node_or_null("Bloque")
	await mirar(Vector3(0, 0, 0), 18, Vector2(-0.9, 0.3))
	var boton_enemigo: Button = null
	var boton_inicio: Button = null
	for b in app._panel_izq.find_children("*", "Button", true, false):
		if b.text == "Enemigo": boton_enemigo = b
		if b.text == "Inicio": boton_inicio = b
	comprobar(boton_enemigo != null and boton_inicio != null and boton_enemigo.tooltip_text != "", "Panel izquierdo: botones Inicio y Enemigo con ayuda")
	# Enemigo: pulsar en A y soltar hacia +X lo orienta a 90 grados.
	boton_enemigo.pressed.emit()
	await process_frame
	comprobar(app.colocar.activo(), "Boton Enemigo abre el modo colocar")
	var a := Vector3(-3, 0, 3)
	await mover(pantalla(Vector3(0, 2, 0)), pantalla(a))
	comprobar(absf(app.colocar.modo.punto.y - 2.0) < 0.05, "El fantasma se apoya sobre la pieza (y=%.2f)" % app.colocar.modo.punto.y)
	await mover(pantalla(a), pantalla(Vector3(0, 2, 0)))
	var v := version()
	await boton_raton(pantalla(a), MOUSE_BUTTON_LEFT, true)
	await mover(pantalla(a + Vector3(3, 0, 0)), pantalla(a), MOUSE_BUTTON_MASK_LEFT)
	await boton_raton(pantalla(a + Vector3(3, 0, 0)), MOUSE_BUTTON_LEFT, false)
	await asentar()
	var enemigo: Node3D = app.seleccion
	comprobar(enemigo != null and enemigo.has_method("_es_aparicion_ree"), "Soltar crea la aparicion y la selecciona")
	if enemigo != null:
		comprobar(enemigo.global_position.distance_to(a) < 0.3, "La aparicion queda donde se pulso")
		comprobar(absf(wrapf(enemigo.global_rotation_degrees.y - 90.0, -180, 180)) < 1.0, "Arrastrar hacia +X la orienta a 90° (%.1f)" % enemigo.global_rotation_degrees.y)
		comprobar(enemigo.global_basis.z.dot(Vector3.RIGHT) > 0.99, "El frente (+Z) de la aparicion mira hacia donde se arrastro")
	comprobar(version() == v + 1 and not app.colocar.activo(), "Una sola accion de deshacer y el modo se cierra")
	# Mayus al soltar: seguir colocando.
	boton_enemigo.pressed.emit()
	await process_frame
	var b := Vector3(3, 0, 4)
	await mover(pantalla(b), pantalla(a))
	await boton_raton(pantalla(b), MOUSE_BUTTON_LEFT, true)
	await boton_raton(pantalla(b), MOUSE_BUTTON_LEFT, false, false, true)
	await asentar()
	comprobar(app.colocar.activo(), "Mayus al soltar deja el modo abierto para otro")
	await tecla(KEY_ESCAPE)
	comprobar(not app.colocar.activo(), "Esc termina de colocar")
	var enemigos: Dictionary = await comando("consultar_enemigos")
	comprobar(enemigos.resultado.enemigos.size() == 2, "Dos apariciones colocadas")
	# Inicio: clic sin arrastrar, mirando hacia donde mira la camara.
	boton_inicio.pressed.emit()
	await process_frame
	var c := Vector3(5, 0, -2)
	await mover(pantalla(c), pantalla(b))
	v = version()
	await boton_raton(pantalla(c), MOUSE_BUTTON_LEFT, true)
	await boton_raton(pantalla(c), MOUSE_BUTTON_LEFT, false)
	await asentar()
	var inicio: Node3D = app.contexto.raiz().get_node_or_null("Puntos/Inicio")
	comprobar(inicio != null and inicio.global_position.distance_to(c) < 0.3, "Clic coloca el inicio del jugador")
	comprobar(version() == v + 1, "Inicio y su giro son un solo paso de deshacer (lote)")
	var adelante: Vector3 = -app.camara.global_basis.z
	adelante.y = 0
	if inicio != null:
		comprobar((-inicio.global_basis.z).dot(adelante.normalized()) > 0.96, "Sin arrastrar, el inicio mira hacia donde mira la camara")
	await comando("deshacer")
	comprobar(app.contexto.raiz().get_node_or_null("Puntos/Inicio") == null, "Deshacer quita el inicio de una vez")
	await comando("rehacer")
	inicio = app.contexto.raiz().get_node_or_null("Puntos/Inicio")
	# Orientar uno existente: hacia -X.
	await comando("seleccionar", {"nodos": [Ids.leer(inicio)]})
	var textos: Array = app.propiedades.find_children("*", "Button", true, false).map(func(x): return x.text)
	comprobar("Orientar en el visor" in textos, "El inspector del inicio ofrece «Orientar en el visor»")
	v = version()
	app.colocar.empezar("orientar", "", inicio)
	await mover(pantalla(c + Vector3(-3, 0, 0)), pantalla(c))
	await boton_raton(pantalla(c + Vector3(-3, 0, 0)), MOUSE_BUTTON_LEFT, true)
	await boton_raton(pantalla(c + Vector3(-3, 0, 0)), MOUSE_BUTTON_LEFT, false)
	await asentar()
	comprobar((-inicio.global_basis.z).dot(Vector3.LEFT) > 0.99 and version() == v + 1, "Orientar gira el inicio hacia el raton en un paso")
	# Persistencia.
	var giro_inicio: float = inicio.global_rotation_degrees.y
	var giro_enemigo: float = enemigo.global_rotation_degrees.y if enemigo != null else 0.0
	await comando("guardar")
	await comando("abrir_escena", {"ruta": ruta})
	inicio = app.contexto.raiz().get_node_or_null("Puntos/Inicio")
	var reabierto: Array = (await comando("consultar_enemigos")).resultado.enemigos
	comprobar(inicio != null and absf(inicio.global_rotation_degrees.y - giro_inicio) < 0.1, "El giro del inicio se guarda (%.1f°)" % giro_inicio)
	comprobar(reabierto.size() == 2, "Las apariciones se guardan")
	var primera: Node3D = nodo(reabierto[0].id) if not reabierto.is_empty() else null
	var segunda: Node3D = nodo(reabierto[1].id) if reabierto.size() > 1 else null
	comprobar((primera != null and absf(primera.global_rotation_degrees.y - giro_enemigo) < 0.1) or (segunda != null and absf(segunda.global_rotation_degrees.y - giro_enemigo) < 0.1), "El giro de la aparicion se guarda (%.1f°)" % giro_enemigo)
	# Orientar y cambiar de mapa (API): el modo se cancela, no queda una
	# referencia al mapa anterior.
	app.colocar.empezar("orientar", "", inicio)
	comprobar(app.colocar.activo(), "Orientar abierto antes de cambiar de mapa")
	await clic_derecho(app.visor.size * 0.5)
	app.menu_ctx.menu.hide()
	var otro := "user://mapas/Kex_otro_%d.tscn" % Time.get_ticks_usec()
	var r := await api("nueva_escena", {"ruta": otro, "nombre": "Otro"})
	comprobar(r.ok and not app.colocar.activo() and app.menu_ctx.mostradas.is_empty(), "Cambiar de mapa cancela orientar y olvida el menu")
	await mover(app.visor.size * 0.5 + Vector2(10, 0), app.visor.size * 0.5)
	await boton_raton(app.visor.size * 0.5, MOUSE_BUTTON_LEFT, true)
	await boton_raton(app.visor.size * 0.5, MOUSE_BUTTON_LEFT, false)
	comprobar(not app.colocar.activo() and app.contexto.raiz().get_child_count() == 0, "Tras cambiar de mapa un clic no aplica nada")
	# Orientar un enemigo que se borra por API: se cancela.
	await api("abrir_escena", {"ruta": ruta})
	var lista: Array = (await comando("consultar_enemigos")).resultado.enemigos
	var objetivo: Node3D = nodo(lista[0].id)
	app.colocar.empezar("orientar", "", objetivo)
	r = await api("eliminar_nodo", {"nodo": lista[0].id})
	comprobar(r.ok and not app.colocar.activo(), "Borrar lo que se orientaba cancela el modo")
	await api("deshacer")
	app.colocar.empezar("orientar", "", nodo(lista[0].id))
	app._notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	comprobar(not app.colocar.activo(), "Perder el foco cancela colocar u orientar")
