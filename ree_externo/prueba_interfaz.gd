extends SceneTree
## Interfaz B5 de la app REE: barra agrupada que cabe en la ventana minima,
## accesos a herramientas por grupos sin perder ninguna, consola (registro,
## ordenes del bus, ayuda, historial, atajos), inspector comodo (transformacion
## plegable y recordada, Intro aplica, arrastre del eje, paso de la rejilla,
## escala proporcional) y biblioteca de conjuntos con miniatura y previa.

var app
var fallos := 0
var comprobaciones := 0
var con_ventana := DisplayServer.get_name() != "headless"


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


func asentar() -> void:
	await physics_frame
	await process_frame
	await process_frame


func tecla(codigo: Key, fisica: Key = KEY_NONE) -> void:
	var ev := InputEventKey.new()
	ev.keycode = codigo
	ev.physical_keycode = fisica if fisica != KEY_NONE else codigo
	ev.pressed = true
	app._unhandled_key_input(ev)
	await process_frame


func version() -> int:
	return int(app.contexto.historial().get("version", -1))


func registro() -> String:
	return "\n".join(app.consola.lineas)


func buscar(raiz: Node, filtro: Callable) -> Node:
	for n in raiz.find_children("*", "", true, false):
		if filtro.call(n): return n
	return null


func esperar_miniaturas() -> void:
	for i in 120:
		if app.miniaturas.pendientes() == 0: return
		await process_frame


func _ejecutar() -> void:
	app = load("res://ree_externo/principal.tscn").instantiate()
	root.add_child(app)
	await asentar()

	# --- Barra agrupada ---------------------------------------------------------
	var barra: HBoxContainer = buscar(app, func(n): return n.name == "Barra" and n is HBoxContainer)
	comprobar(barra != null, "La barra existe")
	var grupos: Array = barra.get_children().filter(func(n): return n is VBoxContainer).map(func(n): return n.get_child(0).text)
	comprobar(grupos == ["ARCHIVO", "HISTORIAL", "AJUSTE", "VER", "JUEGO"], "Grupos de la barra en orden (%s)" % [grupos])
	var textos: Array = barra.find_children("*", "Button", true, false).map(func(b): return b.text)
	for t in ["Nuevo", "Abrir", "Guardar", "Rejilla", "Encajar", "Piezas", "Zonas", "Probar"]:
		comprobar(t in textos, "La barra conserva «%s»" % t)
	comprobar(app._boton_deshacer.get_parent().get_parent().name == "Historial" and app._boton_probar.get_parent().get_parent().name == "Juego", "Deshacer en Historial y Probar en Juego")
	var margen: Control = app.get_children().filter(func(n): return n is MarginContainer)[0]
	var ancho: float = margen.get_combined_minimum_size().x
	comprobar(ancho <= 1080.0, "La ventana cabe en el ancho mínimo de 1080 px (%.0f px)" % ancho)

	# --- Accesos de herramientas agrupados ---------------------------------------
	var nombres: Array = app._nombres_herramientas()
	for t in ["Propiedades", "Recursos", "Geometría", "Juego", "Decorar", "Luces"]:
		comprobar(t in nombres and app._botones_herramienta.has(t), "Herramienta %s en el selector y en los accesos" % t)
	comprobar(app._selector_herramienta.item_count == nombres.size(), "El selector sigue listando todas las herramientas (%d)" % nombres.size())
	var accesos: Array = app._accesos_herramienta.get_children()
	var separadores := accesos.filter(func(n): return n is VSeparator).size()
	comprobar(separadores >= 3, "Los accesos van separados por grupos (%d separadores)" % separadores)
	var orden: Array = accesos.filter(func(n): return n is Button).map(func(b): return b.accessibility_name)
	comprobar(orden.find("Geometría") < orden.find("Decorar") and orden.find("Decorar") < orden.find("Juego") and orden.find("Juego") < orden.find("Enemigos") and orden.find("Luces") < orden.find("Recursos"), "Orden de los accesos por grupos (%s)" % [orden])
	app._botones_herramienta["Recursos"].pressed.emit()
	await asentar()
	comprobar(app._panel_der.get_tab_title(app._panel_der.current_tab) == "Recursos" and app._botones_herramienta["Recursos"].button_pressed, "El acceso Recursos abre su panel y queda marcado")
	app._botones_herramienta["Propiedades"].pressed.emit()
	await asentar()

	# --- Consola -------------------------------------------------------------------
	var c = app.consola
	comprobar(c.estado == app.estado and c.estado.get_parent().get_parent() == c, "La línea de estado sigue siendo app.estado, dentro de la consola")
	comprobar(not c.cuerpo.visible, "La consola empieza plegada")
	await tecla(KEY_F12)
	comprobar(c.cuerpo.visible and c.boton.button_pressed, "F12 abre la consola")
	c.mostrar(false)
	await tecla(KEY_NONE, KEY_QUOTELEFT)
	comprobar(c.cuerpo.visible, "º (tecla bajo Esc) abre la consola")
	var ruta := "user://mapas/Interfaz_%d.tscn" % Time.get_ticks_usec()
	await comando("nueva_escena", {"ruta": ruta, "nombre": "Interfaz"})
	await asentar()
	comprobar("ui · nueva_escena ✓" in registro(), "El registro anota las órdenes de la interfaz")
	comprobar("Mapa creado" in registro(), "El registro anota los mensajes de estado")
	var v0 := version()
	var r: Dictionary = await c.ejecutar("crear_pieza {\"forma\": \"caja\", \"nombre\": \"DesdeConsola\", \"posicion\": [0, 0.5, 0]}")
	await asentar()
	comprobar(r.get("ok", false) and app.contexto.raiz().get_node_or_null("DesdeConsola") != null, "La consola ejecuta una orden del bus con argumentos JSON")
	comprobar("consola · crear_pieza ✓" in registro() and "\"id\"" in registro(), "El registro anota la orden y su resultado")
	comprobar(version() != v0, "La orden de la consola entra en el historial")
	r = await c.ejecutar("deshacer")
	await asentar()
	comprobar(r.get("ok", false) and app.contexto.raiz().get_node_or_null("DesdeConsola") == null, "Orden sin argumentos (deshacer)")
	r = await c.ejecutar("no_existe")
	comprobar(not r.get("ok", true) and "No existe la orden «no_existe»" in registro(), "Orden desconocida: aviso sin error de script")
	r = await c.ejecutar("crear_pieza {forma: caja}")
	comprobar(not r.get("ok", true) and "objeto JSON" in registro(), "JSON mal escrito: aviso")
	await c.ejecutar("crear_pieza {\"forma\": \"triangulo\"}")
	comprobar("consola · crear_pieza ✗" in registro(), "Una orden que falla queda marcada con ✗ y su motivo")
	await c.ejecutar("ayuda")
	comprobar("Órdenes disponibles" in registro() and "crear_pieza" in registro(), "ayuda lista las órdenes disponibles")
	await c.ejecutar("ayuda crear_pieza")
	comprobar("Argumentos:" in registro(), "ayuda <orden> muestra su descripción y argumentos")
	# captura necesita render: la ayuda sigue a las capacidades reales.
	var captura: Dictionary = app.servicio.describir("captura")
	await c.ejecutar("ayuda captura")
	comprobar(("No disponible aquí" in registro()) == (not captura.disponible), "ayuda captura coincide con el servicio (disponible=%s)" % captura.disponible)
	comprobar(("captura" in c.lineas.filter(func(l): return "Órdenes disponibles" in l)[0].split(": ", true, 1)[1].split(", ")) == captura.disponible, "La lista de ayuda incluye captura solo si está disponible")
	var lineas_antes: int = c.lineas.size()
	await app._ejecutar("consultar_escena", {})
	comprobar(c.lineas.size() == lineas_antes, "Las consultas de la interfaz no llenan el registro")
	c.entrada.grab_focus()
	var arriba := InputEventKey.new()
	arriba.keycode = KEY_UP
	arriba.pressed = true
	c._teclas_entrada(arriba)
	comprobar(c.entrada.text == "ayuda captura", "↑ recupera la última orden")
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	c._teclas_entrada(esc)
	comprobar(not c.cuerpo.visible and c.entrada.text == "ayuda captura" and not c.entrada.has_focus(), "Esc en la entrada cierra la consola y suelta el foco")

	# --- Inspector cómodo -----------------------------------------------------------
	var a: Dictionary = await comando("crear_pieza", {"forma": "caja", "nombre": "A", "posicion": [0, 0.5, 0]})
	var b: Dictionary = await comando("crear_pieza", {"forma": "caja", "nombre": "B", "posicion": [4, 0.5, 0]})
	await comando("seleccionar", {"nodos": [a.resultado.id]})
	var desplegar: Button = app.propiedades.get_node_or_null("DesplegarTransformacion")
	comprobar(desplegar != null and desplegar.button_pressed and app._campos_inspector.posicion[0].is_visible_in_tree(), "Pieza: transformación desplegada por defecto")
	comprobar(app.propiedades.get_children().any(func(n): return n is LineEdit), "El nombre sigue siendo un campo directo de Propiedades")
	comprobar(app.propiedades.find_children("*", "Button", true, false).any(func(x): return x.text == "Aplicar cambios"), "Se conserva «Aplicar cambios»")
	comprobar(is_equal_approx(app._campos_inspector.posicion[0].custom_arrow_step, app._paso) and is_equal_approx(app._campos_inspector.rotacion_grados[0].custom_arrow_step, 15.0), "Flechas: paso de la rejilla en posición y 15° en rotación")
	var paso_boton: OptionButton = buscar(barra, func(n): return n is OptionButton)
	paso_boton.select(2)
	paso_boton.item_selected.emit(2)
	await asentar()
	comprobar(is_equal_approx(app._paso, 1.0) and is_equal_approx(app._campos_inspector.posicion[0].custom_arrow_step, 1.0), "Cambiar el paso de la rejilla actualiza las flechas de posición")
	# El inspector se ha reconstruido: el boton anterior ya no existe.
	desplegar = app.propiedades.get_node_or_null("DesplegarTransformacion")
	desplegar.toggled.emit(false)
	desplegar.button_pressed = false
	comprobar(not app._campos_inspector.posicion[0].is_visible_in_tree(), "Plegar oculta la transformación")
	await comando("seleccionar", {"nodos": [b.resultado.id]})
	desplegar = app.propiedades.get_node_or_null("DesplegarTransformacion")
	comprobar(not desplegar.button_pressed and not app._campos_inspector.posicion[0].is_visible_in_tree(), "Otra pieza recuerda la transformación plegada")
	desplegar.button_pressed = true
	await asentar()
	comprobar(app._campos_inspector.posicion[0].is_visible_in_tree(), "Desplegar la vuelve a mostrar")
	var luz: Dictionary = await comando("crear_luz", {"tipo": "puntual", "posicion": [0, 3, 0]})
	if luz.get("ok", false): await comando("seleccionar", {"nodos": [luz.resultado.id]})
	await asentar()
	if app.seleccion is Light3D:
		desplegar = app.propiedades.get_node_or_null("DesplegarTransformacion")
		comprobar(desplegar != null and not desplegar.button_pressed, "Luz: transformación plegada por defecto")
	else:
		comprobar(false, "La luz creada se puede seleccionar")
	await comando("seleccionar", {"nodos": [b.resultado.id]})
	# Intro en un campo aplica, en un paso de deshacer.
	var v1 := version()
	var campo_x: SpinBox = app._campos_inspector.posicion[0]
	# Como al teclear: el campo tiene el foco.
	campo_x.get_line_edit().grab_focus()
	campo_x.get_line_edit().text = "6"
	campo_x.get_line_edit().text_submitted.emit("6")
	await asentar()
	var nodo_b: Node3D = app.contexto.raiz().get_node("B")
	comprobar(is_equal_approx(nodo_b.position.x, 6.0) and version() == v1 + 1, "Intro en un campo aplica la transformación en un paso (x=%.2f)" % nodo_b.position.x)
	# Arrastrar la letra del eje: 40 px = 5 pasos de flecha (1 m con paso 1 m).
	var v2 := version()
	campo_x = app._campos_inspector.posicion[0]
	var letra: Label = campo_x.get_parent().get_child(0)
	var mov := InputEventMouseMotion.new()
	mov.relative = Vector2(40, 0)
	mov.button_mask = MOUSE_BUTTON_MASK_LEFT
	letra.gui_input.emit(mov)
	comprobar(is_equal_approx(campo_x.value, 11.0) and version() == v2, "Arrastrar la letra cambia el valor sin aplicar todavía (%.2f)" % campo_x.value)
	var suelta := InputEventMouseButton.new()
	suelta.button_index = MOUSE_BUTTON_LEFT
	suelta.pressed = false
	letra.gui_input.emit(suelta)
	await asentar()
	comprobar(is_equal_approx(nodo_b.position.x, 11.0) and version() == v2 + 1, "Al soltar se aplica en un paso (x=%.2f, pasos=%d)" % [nodo_b.position.x, version() - v2])
	var v3 := version()
	letra = app._campos_inspector.posicion[0].get_parent().get_child(0)
	letra.gui_input.emit(suelta)
	await asentar()
	comprobar(version() == v3, "Un clic sin arrastre no crea un paso vacío")
	# Escala proporcional.
	var proporcional: CheckBox = app.propiedades.find_child("EscalaProporcional", true, false)
	comprobar(proporcional != null and not proporcional.button_pressed, "Casilla de escala proporcional (desactivada por defecto)")
	proporcional.button_pressed = true
	var escala: Array = app._campos_inspector.escala
	escala[0].value = 2.0
	comprobar(is_equal_approx(escala[1].value, 2.0) and is_equal_approx(escala[2].value, 2.0), "Proporcional: cambiar X escala Y y Z igual")
	escala[1].value = 3.0
	comprobar(is_equal_approx(escala[0].value, 3.0) and is_equal_approx(escala[2].value, 3.0), "Proporcional desde Y")
	proporcional.button_pressed = false
	escala[0].value = 1.0
	comprobar(is_equal_approx(escala[1].value, 3.0), "Sin proporcional cada eje va por su cuenta")
	# Teclear X=2 con proporcional e Intro: los tres a 2 en un solo paso.
	app._inspector()
	proporcional = app.propiedades.find_child("EscalaProporcional", true, false)
	proporcional.button_pressed = true
	escala = app._campos_inspector.escala
	var v4 := version()
	escala[0].get_line_edit().grab_focus()
	escala[0].get_line_edit().text = "2"
	escala[0].get_line_edit().text_submitted.emit("2")
	await asentar()
	comprobar(nodo_b.scale.is_equal_approx(Vector3.ONE * 2.0) and version() == v4 + 1, "Proporcional: teclear X=2 e Intro deja 2,2,2 en un paso (%s, %d pasos)" % [nodo_b.scale, version() - v4])
	app.propiedades.find_child("EscalaProporcional", true, false).button_pressed = false
	# Teclear y pulsar «Aplicar cambios»: el foco pasa al boton y el campo
	# aplica su texto al perderlo.
	var v5 := version()
	var campo_y: SpinBox = app._campos_inspector.posicion[1]
	campo_y.get_line_edit().grab_focus()
	campo_y.get_line_edit().text = "3"
	campo_y.get_line_edit().text_changed.emit("3")
	var boton_aplicar: Button = app.propiedades.find_children("*", "Button", true, false).filter(func(x): return x.text == "Aplicar cambios")[0]
	boton_aplicar.grab_focus()
	await process_frame
	boton_aplicar.pressed.emit()
	await asentar()
	comprobar(is_equal_approx(nodo_b.position.y, 3.0) and version() == v5 + 1, "Teclear y pulsar «Aplicar cambios» aplica lo tecleado (y=%.2f)" % nodo_b.position.y)
	app._ejecutar("seleccionar", {"nodos": []})
	await asentar()

	# --- Biblioteca con miniatura y previa ------------------------------------------
	var m = app.modelos_ui
	comprobar(m.lista.icon_mode == ItemList.ICON_MODE_TOP and m.lista.max_columns == 0, "La biblioteca es una cuadrícula con iconos")
	comprobar(m.previa_texto.text.contains("vacía"), "Biblioteca vacía: la ficha lo explica")
	await comando("seleccionar", {"nodos": [a.resultado.id]})
	m.nombre.text = "CajaB5"
	r = await m.guardar_seleccion()
	comprobar(r.get("ok", false), "Guardar la selección como conjunto")
	await esperar_miniaturas()
	var i := -1
	for k in m.lista.item_count:
		if m.lista.get_item_text(k) == "CajaB5": i = k
	comprobar(i >= 0 and m.lista.get_item_icon(i) != null, "El conjunto aparece en la cuadrícula con icono")
	var ruta_prefab: String = m.lista.get_item_metadata(i)
	var medida: Variant = app.miniaturas.medidas.get(m.clave_previa(ruta_prefab))
	# crear_pieza sin tamano hace una caja de 2 m.
	comprobar(medida is Vector3 and medida.is_equal_approx(Vector3.ONE * 2.0), "Se mide el conjunto (%s)" % [medida])
	m.lista.select(i)
	m.lista.item_selected.emit(i)
	comprobar("CajaB5" in m.previa_texto.text and "2.00 × 2.00 × 2.00 m" in m.previa_texto.text, "La ficha muestra nombre y tamaño (%s)" % m.previa_texto.text.replace("\n", " | "))
	if con_ventana:
		var icono: Texture2D = m.lista.get_item_icon(i)
		comprobar(icono is ImageTexture and icono.get_width() == app.miniaturas.TAM, "Con ventana la miniatura es una imagen dibujada (%s)" % [icono])
		comprobar(m.previa.texture == icono, "La previa grande usa la miniatura")
		var img: Image = icono.get_image()
		var centro := img.get_pixel(img.get_width() / 2, img.get_height() / 2)
		var fondo := img.get_pixel(1, 1)
		comprobar(not centro.is_equal_approx(fondo), "La miniatura muestra el modelo, no solo el fondo")
	var antes: int = app.contexto.raiz().get_child_count()
	r = await m.insertar()
	comprobar(r.get("ok", false) and app.contexto.raiz().get_child_count() == antes + 1, "Colocar el conjunto elegido en el mapa")
	var pedidas: int = app.miniaturas._cache.size()
	m._firma = ""
	m.sincronizar()
	await esperar_miniaturas()
	comprobar(app.miniaturas._cache.size() == pedidas, "Refrescar la biblioteca reutiliza las miniaturas guardadas")
	comprobar(app.miniaturas._visor.get_child_count() == 2, "No quedan modelos en el visor de miniaturas")
	comprobar(app.visor.find_children("*", "", true, false).all(func(n): return not str(n.name).begins_with("CajaB5") or n.get_parent() == app.contexto.raiz()), "La miniatura no deja nada en el visor del mapa")

	print("PRUEBA INTERFAZ: %d comprobaciones, %d fallos" % [comprobaciones, fallos])
	root.remove_child(app)
	app.free()
	await process_frame
	quit(1 if fallos else 0)
