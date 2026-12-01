extends SceneTree
## Pincel de decoracion P1 en la app REE: pestaña Decorar, circulo sobre la
## superficie, trazo con el izquierdo (previa y UNA orden al soltar), mismo
## resultado que la API con los mismos argumentos, deshacer por trazo, el
## trazo no salta a otra planta, Ctrl borra, el derecho sigue navegando, Esc,
## foco y cambio de mapa, guardar y reabrir.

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


func boton_raton(pos: Vector2, boton: MouseButton, pulsado: bool, ctrl := false) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = boton
	ev.pressed = pulsado
	ev.position = pos
	ev.ctrl_pressed = ctrl
	var mascaras := {MOUSE_BUTTON_LEFT: MOUSE_BUTTON_MASK_LEFT, MOUSE_BUTTON_RIGHT: MOUSE_BUTTON_MASK_RIGHT}
	ev.button_mask = mascaras.get(boton, 0) if pulsado else 0
	await app._entrada_visor(ev)


func mover(pos: Vector2, desde: Vector2, mascara := 0) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = pos
	ev.relative = pos - desde
	ev.button_mask = mascara
	await app._entrada_visor(ev)


func tecla(codigo: Key) -> void:
	var ev := InputEventKey.new()
	ev.keycode = codigo
	ev.physical_keycode = codigo
	ev.pressed = true
	if not app.vuelo.tecla(ev): app._unhandled_key_input(ev)
	await process_frame


func asentar() -> void:
	await physics_frame
	await physics_frame
	await process_frame


func mirar(centro: Vector3, distancia: float, angulo := Vector2(-1.1, 0.0)) -> void:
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


## Transformaciones de todas las celdas, ordenadas: identifica el resultado.
func huella() -> PackedFloat32Array:
	var f := PackedFloat32Array()
	var celdas := []
	var pila: Array[Node] = [app.contexto.raiz()]
	while not pila.is_empty():
		var x: Node = pila.pop_back()
		if x.has_method("_es_decoracion_ree"): celdas.append(x)
		else: pila.append_array(x.get_children())
	celdas.sort_custom(func(a, b): return str(a.get_path()) < str(b.get_path()))
	for x in celdas: f.append_array(x.instancias)
	return f


func copias() -> Array:
	var l := []
	var pila: Array[Node] = [app.contexto.raiz()]
	while not pila.is_empty():
		var x: Node = pila.pop_back()
		if x.has_method("_es_decoracion_ree"):
			for i in x.numero(): l.append((x as Node3D).global_transform * x.transformacion(i).origin)
		else: pila.append_array(x.get_children())
	return l


## Arrastre con el izquierdo de a a b en pasos, soltando al final.
func trazo(a: Vector3, b: Vector3, pasos := 12, ctrl := false, soltar := true) -> void:
	await boton_raton(pantalla(a), MOUSE_BUTTON_LEFT, true, ctrl)
	var antes := pantalla(a)
	for i in range(1, pasos + 1):
		var p := pantalla(a.lerp(b, float(i) / pasos))
		await mover(p, antes, MOUSE_BUTTON_MASK_LEFT)
		antes = p
		# La previa se rehace como mucho cada 0,1 s: dejar pasar tiempo real.
		await create_timer(0.02).timeout
	if soltar:
		await boton_raton(pantalla(b), MOUSE_BUTTON_LEFT, false)
		await asentar()


func _ejecutar() -> void:
	app = load("res://ree_externo/principal.tscn").instantiate()
	root.add_child(app)
	await process_frame
	for c in ["pintar_decoracion", "borrar_decoracion", "consultar_decoracion"]:
		comprobar(app.servicio._comandos.has(c) and app.servicio._comandos[c].requiere.is_empty(), "Comando %s disponible en la app (UI y API)" % c)
	var ruta := "user://mapas/Pincel_%d.tscn" % Time.get_ticks_usec()
	await comando("nueva_escena", {"ruta": ruta, "nombre": "Pincel"})
	await comando("crear_pieza", {"forma": "caja", "nombre": "Suelo", "posicion": [0, -0.25, 0], "tamano": [40, 0.5, 40]})
	var tarima: Dictionary = await comando("crear_pieza", {"forma": "caja", "nombre": "Tarima", "posicion": [6, 1, 0], "tamano": [4, 2, 4]})
	var hoja: Dictionary = await comando("crear_pieza", {"forma": "caja", "nombre": "Hoja", "posicion": [0, 0.05, 15], "tamano": [0.3, 0.1, 0.3]})
	var r := await api("mostrar_herramienta", {"herramienta": "Decorar"})
	comprobar(r.ok and app._panel_der.get_tab_title(app._panel_der.current_tab) == "Decorar", "mostrar_herramienta Decorar (API) abre la pestaña")
	var p = app.pincel
	# Sin modelo no se abre el pincel de pintar.
	p.empezar(false)
	comprobar(not p.activo and p.aviso.text != "", "Sin modelo elegido, Pintar avisa y no se abre")
	await comando("seleccionar", {"nodos": [hoja.resultado.id]})
	p.usar_seleccion()
	comprobar(p.fuente.selected >= 0 and str(p.fuente.get_item_metadata(p.fuente.selected)) == hoja.resultado.id, "Usar la selección como modelo")
	p.densidad.value = 6.0
	p.radio.value = 1.0
	p.boton_pintar.pressed.emit()
	await process_frame
	comprobar(p.activo and not p.borrar_modo and p.boton_pintar.button_pressed, "Botón Pintar abre el pincel")
	await mirar(Vector3(0, 0, 0), 22)
	await mover(pantalla(Vector3(-4, 0, 3)), pantalla(Vector3(-4, 0, 2)))
	comprobar(is_instance_valid(p._circulo) and p._circulo.visible and absf(p._circulo.global_position.y) < 0.01, "El círculo sigue al cursor sobre el suelo")

	# --- Trazo: previa mientras se arrastra y una orden al soltar ---------------
	var v := version()
	await trazo(Vector3(-6, 0, 3), Vector3(-1, 0, 3), 12, false, false)
	comprobar(app.servicio.hay_previa() and copias().size() > 0 and version() == v, "Durante el trazo hay previa y aún no hay paso de deshacer")
	await boton_raton(pantalla(Vector3(-1, 0, 3)), MOUSE_BUTTON_LEFT, false)
	await asentar()
	var tras_ui := huella()
	var n_ui := copias().size()
	comprobar(not app.servicio.hay_previa() and version() == v + 1 and n_ui > 10, "Al soltar: una orden, un paso de deshacer (%d copias)" % n_ui)
	comprobar(copias().all(func(q): return absf(q.y) < 0.01), "Todas sobre el suelo")
	comprobar(p.ultima_orden.size() == 2 and p.ultima_orden[0] == "pintar_decoracion", "La UI envía pintar_decoracion")
	# La misma orden por la API da exactamente lo mismo.
	await comando("deshacer")
	comprobar(copias().is_empty(), "Deshacer quita el trazo entero")
	r = await api("pintar_decoracion", p.ultima_orden[1])
	comprobar(r.ok and huella() == tras_ui, "API con los argumentos de la UI: mismas copias byte a byte")

	# --- Modelo sin colisión (decoración importada) como superficie ----------
	var losa := MeshInstance3D.new()
	losa.name = "LosaSinColision"
	var caja := BoxMesh.new()
	caja.size = Vector3(4, 0.4, 4)
	losa.mesh = caja
	losa.position = Vector3(-6, 0.2, -10)
	losa.set_meta(Ids.META, Ids.nuevo())
	app.contexto.raiz().add_child(losa)
	losa.owner = app.contexto.raiz()
	await asentar()
	var g: Dictionary = p.golpe(pantalla(Vector3(-6, 0.4, -10)))
	comprobar(not g.is_empty() and absf(g.posicion.y - 0.4) < 0.01 and g.normal.y > 0.99, "El pincel ve la cara de arriba de un modelo sin colisión (y=%.2f)" % (g.posicion.y if not g.is_empty() else -1.0))
	await trazo(Vector3(-7, 0.4, -10), Vector3(-5, 0.4, -10), 6)
	var sobre := copias().filter(func(q): return absf(q.y - 0.4) < 0.01).size()
	comprobar(sobre > 0, "Pintar sobre el modelo sin colisión pone las copias encima (%d)" % sobre)
	await comando("deshacer")
	app.contexto.raiz().remove_child(losa)
	losa.free()

	# --- El trazo no sube a la tarima (2 m > desnivel máximo 1 m) -------------
	var n0 := copias().size()
	await trazo(Vector3(2, 0, -0.5), Vector3(10, 0, -0.5), 16)
	var en_tarima := copias().filter(func(q): return q.y > 0.5).size()
	var debajo := copias().filter(func(q): return q.x > 4.2 and q.x < 7.8 and absf(q.z) < 1.8).size()
	comprobar(copias().size() > n0 and en_tarima == 0, "Cruzar sobre la tarima no la pinta: el trazo se queda en su planta (%d nuevas)" % (copias().size() - n0))
	comprobar(debajo == 0 and copias().any(func(q): return q.x > 8.2), "El trazo se corta sobre la tarima: nada enterrado bajo ella, y sigue al otro lado")
	comprobar(p.ultima_orden[1].trazo.has(null), "La orden lleva el corte (null) donde el cursor salió de la planta")

	# --- El derecho sigue navegando; un clic derecho quieto cierra -----------
	var centro0: Vector3 = app._centro
	var a0: Vector2 = app._angulo
	var medio: Vector2 = app.visor.size * 0.5
	var n1 := copias().size()
	await boton_raton(medio, MOUSE_BUTTON_RIGHT, true)
	await mover(medio + Vector2(30, 0), medio, MOUSE_BUTTON_MASK_RIGHT)
	await boton_raton(medio + Vector2(30, 0), MOUSE_BUTTON_RIGHT, false)
	comprobar(p.activo and app._angulo != a0 and copias().size() == n1 and not app.menu_ctx.menu.visible, "Derecho + ratón mira sin pintar ni cerrar el pincel")
	await mirar(Vector3(0, 0, 0), 22)
	await boton_raton(medio, MOUSE_BUTTON_RIGHT, true)
	await boton_raton(medio, MOUSE_BUTTON_RIGHT, false)
	await process_frame
	comprobar(not p.activo and not app.menu_ctx.menu.visible, "Clic derecho quieto cierra el pincel (sin menú)")
	app._centro = centro0

	# --- Ctrl borra; Borrar no toca piezas -------------------------------------
	p.boton_pintar.pressed.emit()
	await process_frame
	var suelo: Node3D = app.contexto.raiz().get_node("Suelo")
	var forma_suelo: String = str(suelo.global_transform) + str((suelo.malla_derivada() as Mesh).get_aabb())
	var n2 := copias().size()
	v = version()
	await trazo(Vector3(-6, 0, 3), Vector3(-1, 0, 3), 8, true)
	comprobar(copias().size() < n2 and version() == v + 1 and p.ultima_orden[0] == "borrar_decoracion", "Ctrl al pulsar borra con un paso de deshacer (%d → %d)" % [n2, copias().size()])
	comprobar(str(suelo.global_transform) + str((suelo.malla_derivada() as Mesh).get_aabb()) == forma_suelo and app.contexto.raiz().get_node_or_null("Hoja") != null, "Borrar no toca piezas ni el modelo")
	await comando("deshacer")
	comprobar(copias().size() == n2, "Deshacer el borrado")

	# --- Suelta perdida y suelta fuera del visor -------------------------------
	v = version()
	var h := huella()
	await trazo(Vector3(-6, 0, -3), Vector3(-2, 0, -3), 4, false, false)
	var puntos: int = p.trazo.size()
	await mover(pantalla(Vector3(2, 0, -3)), pantalla(Vector3(-2, 0, -3)), 0)
	await mover(pantalla(Vector3(4, 0, -3)), pantalla(Vector3(2, 0, -3)), 0)
	comprobar(p.trazo.size() == puntos and version() == v, "Movimiento sin botón (suelta perdida): no sigue pintando")
	await boton_raton(pantalla(Vector3(4, 0, -6)), MOUSE_BUTTON_LEFT, true)
	comprobar(p.trazo.size() == 1 and version() == v, "La siguiente pulsación descarta el trazo abierto y empieza otro")
	p.cancelar_trazo()
	await asentar()
	comprobar(version() == v and huella() == h and not app.servicio.hay_previa(), "Nada aplicado del trazo perdido")
	await trazo(Vector3(-6, 0, -3), Vector3(-2, 0, -3), 4, false, false)
	var fuera := InputEventMouseButton.new()
	fuera.button_index = MOUSE_BUTTON_LEFT
	fuera.pressed = false
	fuera.position = Vector2(2, 2)
	var dentro: bool = app._contenedor.get_global_rect().has_point(app.get_global_mouse_position())
	app._input(fuera)
	await asentar()
	comprobar(dentro or (p.trazo.is_empty() and version() == v + 1), "Soltar fuera del visor termina el trazo con una orden")
	if not dentro: await comando("deshacer")
	else:
		# Con ventana el raton real esta en el visor y la suelta no cierra el
		# trazo: hay que descartarlo para que su previa no contamine v y h.
		p.cancelar_trazo()
		await asentar()
	v = version()
	h = huella()

	# --- Esc y foco cancelan el trazo sin cambiar nada ------------------------
	await trazo(Vector3(-6, 0, -3), Vector3(-2, 0, -3), 6, false, false)
	await tecla(KEY_ESCAPE)
	await boton_raton(pantalla(Vector3(-2, 0, -3)), MOUSE_BUTTON_LEFT, false)
	await asentar()
	comprobar(version() == v and huella() == h and p.activo and not app.servicio.hay_previa(), "Esc durante el trazo lo descarta (el pincel sigue abierto)")
	await trazo(Vector3(-6, 0, -3), Vector3(-2, 0, -3), 6, false, false)
	app._notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	await boton_raton(pantalla(Vector3(-2, 0, -3)), MOUSE_BUTTON_LEFT, false)
	await asentar()
	comprobar(version() == v and huella() == h and not app.servicio.hay_previa(), "Perder el foco descarta el trazo")
	await tecla(KEY_ESCAPE)
	comprobar(not p.activo, "Esc sin trazo cierra el pincel")

	# --- Lista de modelos, guardar y reabrir -----------------------------------
	var pintado := false
	for i in p.fuente.item_count:
		if p.fuente.get_item_text(i).begins_with("Pintado"): pintado = true
	comprobar(pintado, "La lista de modelos ofrece la decoración ya pintada")
	var total := copias().size()
	await comando("guardar")
	await comando("abrir_escena", {"ruta": ruta})
	await asentar()
	comprobar(copias().size() == total and huella() == h, "Guardar y reabrir conserva las copias (%d)" % total)
	p.boton_borrar.pressed.emit()
	await process_frame
	comprobar(p.activo and p.borrar_modo, "Botón Borrar abre el pincel en modo borrar")
	await comando("nueva_escena", {"ruta": "user://mapas/Pincel_otro_%d.tscn" % Time.get_ticks_usec(), "nombre": "Otro"})
	comprobar(not p.activo, "Cambiar de mapa cierra el pincel")
	print("PRUEBA PINCEL: %d comprobaciones, %d fallos" % [comprobaciones, fallos])
	root.remove_child(app)
	app.free()
	await process_frame
	quit(1 if fallos else 0)
