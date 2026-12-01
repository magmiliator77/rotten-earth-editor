extends SceneTree
## Pincel con varios modelos (mezcla) en la app REE: anadir y quitar modelos,
## proporcion y pendiente por modelo, un paso de deshacer por trazo, la orden
## de la UI con fuentes da lo mismo por la API, y la mezcla se limpia cuando
## un modelo desaparece o se cambia de mapa.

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


func copias_de(recurso: String) -> Array:
	var l := []
	var pila: Array[Node] = [app.contexto.raiz()]
	while not pila.is_empty():
		var x: Node = pila.pop_back()
		if x.has_method("_es_decoracion_ree"):
			if str(x.get_parent().name) == recurso:
				for i in x.numero(): l.append(x.transformacion(i).origin)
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
	var ruta := "user://mapas/PincelMulti_%d.tscn" % Time.get_ticks_usec()
	await comando("nueva_escena", {"ruta": ruta, "nombre": "PincelMulti"})
	await comando("crear_pieza", {"forma": "caja", "nombre": "Suelo", "posicion": [0, -0.25, 0], "tamano": [40, 0.5, 40]})
	var hoja: Dictionary = await comando("crear_pieza", {"forma": "caja", "nombre": "Hoja", "posicion": [0, 0.05, 15], "tamano": [0.3, 0.1, 0.3]})
	var piedra: Dictionary = await comando("crear_pieza", {"forma": "caja", "nombre": "Piedra", "posicion": [3, 0.2, 15], "tamano": [0.4, 0.4, 0.4]})
	await api("mostrar_herramienta", {"herramienta": "Decorar"})
	var p = app.pincel
	comprobar(p.mezcla.is_empty() and not p._mezcla_nota.visible, "Sin mezcla al empezar")
	# Anadir los dos modelos a la mezcla con la UI.
	await comando("seleccionar", {"nodos": [hoja.resultado.id]})
	p.usar_seleccion()
	var f1: Dictionary = p.anadir_mezcla()
	await comando("seleccionar", {"nodos": [piedra.resultado.id]})
	p.usar_seleccion()
	var f2: Dictionary = p.anadir_mezcla()
	comprobar(p.mezcla.size() == 2 and f1.ref == hoja.resultado.id and f2.ref == piedra.resultado.id and p._mezcla_nota.visible, "Dos modelos en la mezcla")
	p.anadir_mezcla()
	comprobar(p.mezcla.size() == 2 and "ya está" in p.aviso.text, "El mismo modelo no se repite en la mezcla")
	f1.peso.value = 3.0
	f2.peso.value = 1.0
	f2.alinear.value = 1.0
	p.densidad.value = 6.0
	p.radio.value = 2.0
	p.boton_pintar.pressed.emit()
	await process_frame
	await mirar(Vector3(0, 0, 0), 26)
	var v := version()
	await trazo(Vector3(-8, 0, 0), Vector3(8, 0, 0), 16)
	var n_h := copias_de("Hoja").size()
	var n_p := copias_de("Piedra").size()
	comprobar(version() == v + 1 and n_h > 0 and n_p > 0, "Un trazo con mezcla: un paso de deshacer y las dos fuentes (%d hojas, %d piedras)" % [n_h, n_p])
	var orden: Dictionary = p.ultima_orden[1]
	comprobar(not orden.has("fuente") and orden.fuentes.size() == 2 and orden.fuentes[0].peso == 3.0 and orden.fuentes[1].alinear_normal == 1.0, "La UI envía fuentes con peso y pendiente por modelo")
	var fraccion := float(n_h) / float(n_h + n_p)
	comprobar(fraccion > 0.6 and fraccion < 0.9, "Proporción 3:1 aproximada (%.2f hojas)" % fraccion)
	var h := huella()
	await comando("deshacer")
	comprobar(copias().is_empty(), "Deshacer quita el trazo de la mezcla entero")
	var r := await api("pintar_decoracion", orden)
	comprobar(r.ok and huella() == h, "API con los argumentos de la UI: mismas copias byte a byte")
	await comando("deshacer")
	comprobar(p.fuente.selected >= 0 and str(p.fuente.get_item_metadata(p.fuente.selected)) == piedra.resultado.id, "El modelo elegido con la selección sigue elegido tras deshacer")
	# Quitar de la mezcla vuelve al modelo unico.
	p.quitar_mezcla(hoja.resultado.id)
	p.quitar_mezcla(piedra.resultado.id)
	await process_frame
	comprobar(p.mezcla.is_empty() and not p._mezcla_nota.visible, "Quitar los modelos vacía la mezcla")
	await trazo(Vector3(-8, 0, 0), Vector3(8, 0, 0), 16)
	orden = p.ultima_orden[1]
	comprobar(orden.has("fuente") and not orden.has("fuentes") and copias_de("Hoja").is_empty() and copias_de("Piedra").size() > 0, "Sin mezcla se pinta el modelo elegido (orden con fuente)")
	await comando("deshacer")
	# Un modelo de la mezcla que se borra sale de ella.
	p.anadir_mezcla(hoja.resultado.id)
	p.anadir_mezcla(piedra.resultado.id)
	await comando("eliminar_nodo", {"nodo": hoja.resultado.id})
	await process_frame
	comprobar(p.mezcla.size() == 1 and p.mezcla[0].ref == piedra.resultado.id, "Borrar un modelo lo quita de la mezcla (%s)" % str(p.mezcla.map(func(m): return m.ref)))
	await comando("nueva_escena", {"ruta": "user://mapas/PincelMulti_otro_%d.tscn" % Time.get_ticks_usec(), "nombre": "Otro"})
	await process_frame
	comprobar(p.mezcla.is_empty(), "Otro mapa: mezcla vacía")
	print("PRUEBA PINCEL MULTI: %d comprobaciones, %d fallos" % [comprobaciones, fallos])
	root.remove_child(app)
	app.free()
	await process_frame
	quit(1 if fallos else 0)
