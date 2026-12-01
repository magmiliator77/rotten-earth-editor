@tool
extends HBoxContainer
## Barra REE en la cabecera del visor 3D (hito R2). Cada control ejecuta un
## comando del registro, como el panel: la IA hace lo mismo por la API y la
## barra se sincroniza con lo que haga la IA (senal ejecutado).

const Ids := preload("res://addons/editor_nivel/nucleo/ids.gd")

var servicio
var _modos: Array[Button] = []
var _rejilla: CheckBox
var _paso: SpinBox
var _altura: SpinBox
var _dibujar: Button
var _menu_vista: MenuButton
var _menu_piezas: MenuButton
var _aviso: Button
var _menu_biblioteca: MenuButton
var _dialogo_prefab: ConfirmationDialog
var _nombre_prefab: LineEdit
## [texto, comando, args] de las entradas actuales del menu Biblioteca (se
## rehace cada vez que se abre, desde listar_biblioteca).
var entradas_biblioteca: Array = []

## [texto, comando, args (Callable)] de cada entrada de menu, por menu.
var entradas_vista: Array = []
var entradas_piezas: Array = []


func configurar(s) -> void:
	servicio = s
	name = "BarraREE"
	var grupo := ButtonGroup.new()
	for m in [["Objeto", ""], ["Vertices", "vertices"], ["Caras", "caras"]]:
		var b := Button.new()
		b.text = m[0]
		b.toggle_mode = true
		b.button_group = grupo
		b.flat = true
		b.tooltip_text = "Rotten Earth Editor - modo %s (comando modo_elementos)" % m[0].to_lower()
		var elige: String = m[1]
		b.pressed.connect(func(): _ejecutar("modo_elementos", {"activo": elige != "", "elige": elige if elige != "" else "caras"}))
		add_child(b)
		_modos.append(b)
	_modos[0].button_pressed = true
	add_child(VSeparator.new())
	_dibujar = Button.new()
	_dibujar.text = "Dibujar"
	_dibujar.toggle_mode = true
	_dibujar.flat = true
	_dibujar.tooltip_text = "Contorno: clic = punto en el plano de la base, Intro o clic en el primero = cerrar, Esc = cancelar"
	_dibujar.toggled.connect(func(v): _ejecutar("contorno", {"accion": "empezar", "altura": _altura.value} if v else {"accion": "cancelar"}))
	add_child(_dibujar)
	_altura = _spin(3.0, 0.1, 100.0, "Altura de la pieza dibujada")
	add_child(_altura)
	add_child(VSeparator.new())
	_rejilla = CheckBox.new()
	_rejilla.text = "Rejilla"
	_rejilla.button_pressed = servicio.rejilla.activa
	_rejilla.toggled.connect(func(v): _ejecutar("rejilla", {"activa": v}))
	add_child(_rejilla)
	_paso = _spin(servicio.rejilla.paso, 0.05, 50.0, "Paso de rejilla (m)")
	_paso.value_changed.connect(func(v): _ejecutar("rejilla", {"paso": v}))
	add_child(_paso)
	add_child(VSeparator.new())
	entradas_vista = [
		["Planta (7)", "vista", func(): return {"modo": "planta"}],
		["Frente (1)", "vista", func(): return {"modo": "frente"}],
		["Lateral (3)", "vista", func(): return {"modo": "lateral"}],
		["Perspectiva (5)", "vista", func(): return {"modo": "perspectiva"}],
		["Enfocar seleccion (F)", "vista", func(): return {"modo": "enfocar"}],
		["Alambre si/no", "vista", func(): return {"alambre": not _alambre_activo()}],
		["Ocultar seleccion", "ocultar_nodos", func(): return {}],
		["Aislar seleccion", "aislar_nodos", func(): return {}],
		["Mostrar todo", "mostrar_todo", func(): return {}],
	]
	_menu_vista = _menu("Vista", entradas_vista)
	entradas_piezas = [
		["Encajar pieza (J)", "encajar_piezas", func(): return {}],
		["Unir vertices (U)", "enlazar_vertices", func(): return {}],
		["Desenlazar vertices", "desenlazar_vertices", func(): return {}],
		["Fusionar piezas (Ctrl+J)", "fusionar_piezas", func(): return {}],
		["Posar en suelo (Fin)", "posar_en_suelo", func(): return {}],
		["Alinear bases", "alinear_piezas", func(): return {"eje": "y", "modo": "min"}],
		["Ajustar a rejilla", "ajustar_a_rejilla", func(): return {"paso": _paso.value}],
		["Limpiar seleccion (Esc)", "deseleccionar_elementos", func(): return {}],
	]
	_menu_piezas = _menu("Piezas", entradas_piezas)
	_menu_biblioteca = MenuButton.new()
	_menu_biblioteca.text = "Biblio."
	_menu_biblioteca.flat = true
	_menu_biblioteca.tooltip_text = "Formas base, prefabs y materiales (como el Model Picker de Turok)"
	_menu_biblioteca.about_to_popup.connect(_rehacer_biblioteca)
	_menu_biblioteca.get_popup().id_pressed.connect(func(i):
		var e: Array = entradas_biblioteca[i]
		if e[1] == "_dialogo_prefab":
			_pedir_nombre_prefab()
		else:
			_ejecutar(e[1], e[2]))
	add_child(_menu_biblioteca)
	_dialogo_prefab = ConfirmationDialog.new()
	_dialogo_prefab.title = "Guardar seleccion como prefab"
	_nombre_prefab = LineEdit.new()
	_nombre_prefab.placeholder_text = "Nombre del prefab"
	_dialogo_prefab.add_child(_nombre_prefab)
	_dialogo_prefab.confirmed.connect(func(): _ejecutar("guardar_prefab", {"nombre": _nombre_prefab.text.strip_edges()}))
	add_child(_dialogo_prefab)
	# Aviso de enlaces separados por una edicion nativa: visible al momento y
	# con la reparacion a un clic.
	_aviso = Button.new()
	_aviso.flat = true
	_aviso.visible = false
	_aviso.add_theme_color_override("font_color", Color(1, 0.45, 0.2))
	_aviso.pressed.connect(func(): _ejecutar("reparar_enlaces", {"accion": "juntar"}))
	add_child(_aviso)
	servicio.ejecutado.connect(_al_ejecutar)
	servicio.estado_escena_reiniciado.connect(func(): _dibujar.set_pressed_no_signal(false))


## Entradas del menu Biblioteca a partir de listar_biblioteca: elegir una forma
## o un prefab empieza una insercion (el siguiente clic en el visor la coloca);
## un material se aplica a las caras seleccionadas.
func _rehacer_biblioteca() -> void:
	var r: Dictionary = await servicio.ejecutar("listar_biblioteca", {}, "ui")
	var popup := _menu_biblioteca.get_popup()
	popup.clear()
	entradas_biblioteca = []
	if not r.ok:
		return
	for f in r.resultado.formas:
		entradas_biblioteca.append(["Forma: " + f, "insercion", {"accion": "empezar", "tipo": "forma", "nombre": f}])
	for p in r.resultado.prefabs:
		entradas_biblioteca.append(["Prefab: " + p.nombre, "insercion", {"accion": "empezar", "tipo": "prefab", "nombre": p.nombre}])
	for m in r.resultado.materiales:
		entradas_biblioteca.append(["Material a caras: " + m.nombre, "aplicar_material", {"material": m.nombre}])
	entradas_biblioteca.append(["Guardar seleccion como prefab...", "_dialogo_prefab", {}])
	for i in entradas_biblioteca.size():
		popup.add_item(entradas_biblioteca[i][0], i)
		popup.set_item_tooltip(i, "Comando: " + entradas_biblioteca[i][1])


func _pedir_nombre_prefab() -> void:
	_nombre_prefab.text = ""
	_dialogo_prefab.popup_centered(Vector2i(320, 90))
	_nombre_prefab.grab_focus()


func mostrar_aviso_enlaces(texto: String) -> void:
	_aviso.visible = texto != ""
	_aviso.text = "! " + texto + " (Reparar)" if texto != "" else ""
	_aviso.tooltip_text = "Un cambio hecho fuera de REE (Inspector, gizmo de un nodo padre...) ha separado vertices enlazados. Clic: reparar_enlaces juntar."


func _spin(valor: float, minimo: float, maximo: float, ayuda: String) -> SpinBox:
	var sp := SpinBox.new()
	sp.min_value = minimo
	sp.max_value = maximo
	sp.step = 0.05
	sp.value = valor
	sp.custom_minimum_size = Vector2(0, 0)
	sp.tooltip_text = ayuda
	return sp


func _menu(texto: String, entradas: Array) -> MenuButton:
	var m := MenuButton.new()
	m.text = texto
	m.flat = true
	var popup := m.get_popup()
	for i in entradas.size():
		popup.add_item(entradas[i][0], i)
		popup.set_item_tooltip(i, "Comando: " + entradas[i][1])
	popup.id_pressed.connect(func(i): _ejecutar(entradas[i][1], entradas[i][2].call()))
	add_child(m)
	return m


func _alambre_activo() -> bool:
	var ei: Object = Engine.get_singleton(&"EditorInterface")
	return ei != null and ei.get_editor_viewport_3d(0).debug_draw == Viewport.DEBUG_DRAW_WIREFRAME


func _ejecutar(nombre: String, args: Dictionary) -> void:
	await servicio.ejecutar(nombre, args, "ui")


func _al_ejecutar(_origen: String, nombre: String, _a: Dictionary, _r: Dictionary) -> void:
	match nombre:
		"modo_elementos":
			var i := 0
			if servicio.modo_elementos.activo:
				i = 1 if servicio.modo_elementos.elige == "vertices" else 2
			_modos[i].set_pressed_no_signal(true)
		"rejilla":
			_rejilla.set_pressed_no_signal(servicio.rejilla.activa)
			_paso.set_value_no_signal(servicio.rejilla.paso)
		"contorno":
			_dibujar.set_pressed_no_signal(servicio.contorno.get("activo", false))
