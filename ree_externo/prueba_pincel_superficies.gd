extends SceneTree
## Pincel en paredes y techos y por material en la app REE: selector de
## orientacion, normal tomada del primer golpe, copias en el plano de la pared
## y orientadas por ella, corte al doblar la esquina hacia el suelo, la orden
## de la UI (proyeccion, normal_trazo, materiales) da lo mismo por la API,
## borrar en el plano, casillas de materiales que se conservan al sincronizar
## y mascara incluir/excluir. Un paso de deshacer por trazo.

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


## [[posicion global, eje Y global]]
func copias_t() -> Array:
	var l := []
	var pila: Array[Node] = [app.contexto.raiz()]
	while not pila.is_empty():
		var x: Node = pila.pop_back()
		if x.has_method("_es_decoracion_ree"):
			for i in x.numero():
				var t: Transform3D = (x as Node3D).global_transform * x.transformacion(i)
				l.append([t.origin, t.basis.y.normalized()])
		else: pila.append_array(x.get_children())
	return l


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
	comprobar(app.servicio._comandos.has("consultar_materiales_superficie") and app.servicio._comandos["consultar_materiales_superficie"].requiere.is_empty(), "consultar_materiales_superficie disponible en la app (UI y API)")
	var ruta := "user://mapas/PincelSuperficie_%d.tscn" % Time.get_ticks_usec()
	await comando("nueva_escena", {"ruta": ruta, "nombre": "PincelSuperficie"})
	var suelo: Dictionary = await comando("crear_pieza", {"forma": "caja", "nombre": "Suelo", "posicion": [0, -0.25, 0], "tamano": [30, 0.5, 20]})
	var pared: Dictionary = await comando("crear_pieza", {"forma": "caja", "nombre": "Pared", "posicion": [10, 3, 0], "tamano": [0.5, 6, 8]})
	var hoja: Dictionary = await comando("crear_pieza", {"forma": "caja", "nombre": "Hoja", "posicion": [-12, 0.05, 8], "tamano": [0.3, 0.1, 0.3]})
	await comando("asignar_material", {"nodo": suelo.resultado.id, "material": {"nuevo": "StandardMaterial3D", "propiedades": {"resource_name": "Hierba"}}})
	await comando("asignar_material", {"nodo": pared.resultado.id, "material": {"nuevo": "StandardMaterial3D", "propiedades": {"resource_name": "Roca"}}})
	await api("mostrar_herramienta", {"herramienta": "Decorar"})
	var p = app.pincel
	await comando("seleccionar", {"nodos": [hoja.resultado.id]})
	p.usar_seleccion()
	p.densidad.value = 6.0
	p.radio.value = 0.8
	p.salto.value = 0.5
	var nombres: Array = p.materiales.map(func(m): return m.nombre)
	comprobar(nombres.has("Hierba") and nombres.has("Roca"), "Casillas con los materiales del mapa: %s" % str(nombres))
	# Otro material distinto que tambien se llama Roca: casillas distinguibles.
	var losa: Dictionary = await comando("crear_pieza", {"forma": "caja", "nombre": "LosaRoca", "posicion": [-12, 0.1, -8], "tamano": [1, 0.2, 1]})
	await comando("asignar_material", {"nodo": losa.resultado.id, "material": {"nuevo": "StandardMaterial3D", "propiedades": {"resource_name": "Roca"}}})
	var rocas: Array = p.materiales.filter(func(m): return m.nombre == "Roca").map(func(m): return m.casilla.text)
	comprobar(rocas.size() == 2 and rocas[0] != rocas[1] and rocas.any(func(t): return "Pared, ranura 1" in t) and rocas.any(func(t): return "LosaRoca, ranura 1" in t), "Dos materiales «Roca» distintos se distinguen por su origen: %s" % str(rocas))
	comprobar(p.materiales.filter(func(m): return m.nombre == "Hierba")[0].casilla.text.begins_with("Hierba  ("), "Un nombre único se muestra sin origen")
	comprobar(p.orientacion.selected == 0 and not p._en_superficie(), "Orientación por defecto: suelo")
	p.orientacion.select(1)
	p.boton_pintar.pressed.emit()
	await process_frame
	await mirar(Vector3(9.75, 2, 0), 12, Vector2(-0.15, -PI / 2))

	# --- Trazo en la pared ------------------------------------------------------------
	var v := version()
	await trazo(Vector3(9.75, 2, -2.5), Vector3(9.75, 2, 2.5), 14)
	var l := copias_t()
	comprobar(version() == v + 1 and l.size() > 10, "Trazo en la pared: un paso de deshacer (%d copias)" % l.size())
	comprobar(l.all(func(x): return absf(x[0].x - 9.75) < 0.01), "Todas en el plano de la pared")
	comprobar(l.all(func(x): return (x[1] as Vector3).dot(Vector3(-1, 0, 0)) > 0.99), "Orientadas por la pared")
	var o: Dictionary = p.ultima_orden[1]
	var na: Array = o.get("normal_trazo", [0, 0, 0])
	comprobar(o.get("proyeccion") == "superficie" and Vector3(na[0], na[1], na[2]).is_equal_approx(Vector3(-1, 0, 0)), "La orden lleva proyeccion superficie y la normal del primer golpe")
	var h := huella()
	await comando("deshacer")
	comprobar(copias().is_empty(), "Deshacer quita el trazo de la pared")
	var r := await api("pintar_decoracion", o)
	comprobar(r.ok and huella() == h, "API con los argumentos de la UI: mismas copias byte a byte")

	# --- Borrar en el plano -------------------------------------------------------------
	var en_pared := copias().size()
	p.cancelar()
	p.boton_borrar.pressed.emit()
	await process_frame
	await trazo(Vector3(9.75, 2, -3), Vector3(9.75, 2, 3), 14)
	o = p.ultima_orden[1]
	comprobar(p.ultima_orden[0] == "borrar_decoracion" and o.get("proyeccion") == "superficie" and copias().size() < en_pared, "Borrar en la pared usa el mismo plano (%d -> %d)" % [en_pared, copias().size()])
	await comando("deshacer")
	await comando("deshacer")
	comprobar(copias().is_empty(), "Mapa limpio")

	# --- Esquina: bajar de la pared al suelo corta el trazo -----------------------------
	p.cancelar()
	p.boton_pintar.pressed.emit()
	await process_frame
	await mirar(Vector3(8, 1, 0), 10, Vector2(-0.6, -PI / 2))
	await trazo(Vector3(9.75, 2.5, 0), Vector3(7.0, 0, 0), 20)
	o = p.ultima_orden[1]
	l = copias_t()
	comprobar(o.trazo.has(null), "Al doblar hacia el suelo el trazo se corta (null en el trazo)")
	comprobar(l.size() > 0 and l.all(func(x): return absf(x[0].x - 9.75) < 0.01), "Solo hay copias en la pared, ninguna en el suelo (%d)" % l.size())
	await comando("deshacer")

	# --- Mascara por material --------------------------------------------------------------
	await mirar(Vector3(9.75, 2, 0), 12, Vector2(-0.15, -PI / 2))
	comprobar(p.marcar_material("Hierba"), "Marcar Hierba")
	await trazo(Vector3(9.75, 2, -2), Vector3(9.75, 2, 2), 12)
	o = p.ultima_orden[1]
	comprobar(o.get("materiales", []).size() == 1 and o.get("materiales_modo") == "incluir" and copias().is_empty(), "Pared de Roca con «solo Hierba»: no pinta y la orden lleva la máscara")
	if not copias().is_empty(): await comando("deshacer")
	p.materiales_modo.select(1)
	await trazo(Vector3(9.75, 2, -2), Vector3(9.75, 2, 2), 12)
	o = p.ultima_orden[1]
	comprobar(o.get("materiales_modo") == "excluir" and copias().size() > 5, "Con «nunca sobre Hierba» sí pinta la pared (%d)" % copias().size())
	await comando("deshacer")
	# Las casillas marcadas sobreviven a sincronizar (cada orden la rehace).
	app._actualizar()
	var marcado: Array = p.materiales.filter(func(m): return m.nombre == "Hierba" and m.casilla.button_pressed)
	comprobar(marcado.size() == 1, "La casilla marcada se conserva tras sincronizar")
	# Suelo con «solo Hierba»: vuelve a suelo y pinta en planta.
	p.materiales_modo.select(0)
	p.orientacion.select(0)
	await mirar(Vector3(0, 0, 0), 20)
	await trazo(Vector3(-4, 0, 3), Vector3(4, 0, 3), 12)
	o = p.ultima_orden[1]
	comprobar(not o.has("proyeccion") and copias().size() > 5 and copias().all(func(q): return absf(q.y) < 0.01), "Orientación suelo + solo Hierba: pinta el suelo como siempre (%d)" % copias().size())
	await comando("deshacer")
	await comando("nueva_escena", {"ruta": "user://mapas/PincelSuperficie_otro_%d.tscn" % Time.get_ticks_usec(), "nombre": "Otro"})
	await process_frame
	comprobar(p.materiales.is_empty(), "Otro mapa vacío: sin casillas de materiales")
	print("PRUEBA PINCEL SUPERFICIES: %d comprobaciones, %d fallos" % [comprobaciones, fallos])
	root.remove_child(app)
	app.free()
	await process_frame
	quit(1 if fallos else 0)
