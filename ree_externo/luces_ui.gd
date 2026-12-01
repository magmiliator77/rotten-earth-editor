extends RefCounted
## Autoría de luces: formularios y selección visual sin hijos de ayuda guardados.
const Comandos := preload("res://addons/editor_nivel/comandos/luces.gd")
const Ids := preload("res://addons/editor_nivel/nucleo/ids.gd")
const Estilo := preload("res://ree_externo/estilo.gd")
var _editor: WeakRef
var tipo: OptionButton
var listado: ItemList
var filtro: LineEdit
var resumen: Label
var mostrar: CheckBox
var luces: Array[Light3D] = []

func _init(editor) -> void: _editor = weakref(editor)
func ed(): return _editor.get_ref()

func montar() -> void:
	var sc := ScrollContainer.new()
	sc.name = "Luces"
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	ed()._panel_der.add_child(sc)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(col)
	ed()._titulo(col, "ILUMINAR EL MAPA")
	_nota(col, "Coloca luces y ajusta sus valores en Propiedades. Se ven en el visor y se guardan con el mapa. El sol y la luz global se configuran en Ambiente.")
	tipo = OptionButton.new()
	for t in ["Puntual · bombilla o lámpara", "Foco · haz orientable", "Direccional · luz lejana"]: tipo.add_item(t)
	col.add_child(tipo)
	var crear := Button.new()
	crear.text = "Colocar luz"
	crear.tooltip_text = "En el centro de la vista, tres metros sobre el suelo. Después puedes moverla con las flechas."
	crear.pressed.connect(colocar)
	col.add_child(crear)
	mostrar = CheckBox.new()
	mostrar.text = "Mostrar iconos de luces en el visor"
	mostrar.button_pressed = true
	mostrar.toggled.connect(func(_v): ed()._overlay.queue_redraw())
	col.add_child(mostrar)
	_nota(col, "Haz clic en el icono de una luz o selecciónala aquí. F centra la cámara; Supr la elimina. Las sombras cuestan más rendimiento: actívalas donde aporten al mapa.")
	filtro = LineEdit.new()
	filtro.placeholder_text = "Buscar una luz…"
	filtro.text_changed.connect(func(_t): sincronizar())
	col.add_child(filtro)
	listado = ItemList.new()
	listado.custom_minimum_size.y = 180
	listado.item_selected.connect(func(i): elegir(listado.get_item_metadata(i)))
	col.add_child(listado)
	resumen = _nota(col, "")

func _nota(col: Node, t: String) -> Label:
	var l := Label.new()
	l.text = t
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_color_override("font_color", Estilo.APAGADO)
	col.add_child(l)
	return l

func colocar() -> void:
	var e = ed()
	if e.contexto.raiz() == null:
		e.estado.text = "Crea o abre un mapa antes de colocar una luz."
		return
	var p: Vector3 = e._centro
	var suelo: Dictionary = e.visor.find_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 100, p - Vector3.UP * 300, 1))
	if not suelo.is_empty(): p = suelo.position
	p += Vector3.UP * 3
	var t: String = Comandos.TIPOS[tipo.selected]
	var r: Dictionary = await e._ejecutar("crear_luz", {"tipo": t, "nombre": {"puntual": "Lampara", "foco": "Foco", "direccional": "LuzLejana"}[t], "posicion": [p.x, p.y, p.z]})
	if r.get("ok", false): await elegir(r.resultado.id)

func elegir(id: String) -> void:
	var e = ed()
	await e._ejecutar("seleccionar", {"nodos": [id]})
	if e.has_method("mostrar_herramienta"): e.mostrar_herramienta("Propiedades")
	e._enfocar()

func sincronizar() -> void:
	luces.clear()
	var r: Node = ed().contexto.raiz()
	var pila: Array[Node] = []
	if r != null: pila.append(r)
	while not pila.is_empty():
		var n: Node = pila.pop_back()
		if n is Light3D: luces.append(n)
		pila.append_array(n.get_children())
	if listado == null: return
	listado.clear()
	for n in luces:
		if filtro.text != "" and not str(n.name).to_lower().contains(filtro.text.to_lower()): continue
		var i := listado.add_item("%s · %s%s" % [n.name, Comandos.tipo(n), " (apagada)" if not n.visible else ""])
		listado.set_item_metadata(i, ed()._referencia(n))
	resumen.text = "%d luces en el mapa. %d con sombras." % [luces.size(), luces.filter(func(n): return n.shadow_enabled).size()]
	if ed()._overlay != null: ed()._overlay.queue_redraw()

func inspector(padre: VBoxContainer, n: Light3D) -> void:
	ed()._titulo(padre, "LUZ · " + Comandos.tipo(n).to_upper())
	var datos := Comandos.datos(n)
	var controles := {}
	var color := ColorPickerButton.new()
	color.color = n.light_color
	color.edit_alpha = false
	color.custom_minimum_size.y = 32
	_nota(padre, "Color")
	padre.add_child(color)
	controles["color"] = color
	for k in ["energia", "alcance", "atenuacion", "angulo", "suavidad"]:
		if not datos.has(k): continue
		var textos := {"energia": "Energía", "alcance": "Alcance (m)", "atenuacion": "Caída de intensidad", "angulo": "Ángulo del foco (°)", "suavidad": "Caída en los bordes del haz"}
		_nota(padre, textos[k])
		var sp := SpinBox.new()
		sp.min_value = 0 if k == "energia" else (1 if k == "angulo" else 0.1)
		sp.max_value = {"energia": 16, "alcance": 1000, "atenuacion": 8, "angulo": 89, "suavidad": 8}[k]
		sp.step = 0.01 if k == "energia" else 0.1
		sp.value = datos[k]
		padre.add_child(sp)
		controles[k] = sp
	for k in ["activa", "sombras"]:
		var cb := CheckBox.new()
		cb.text = "Luz encendida" if k == "activa" else "Proyecta sombras"
		cb.button_pressed = datos[k]
		padre.add_child(cb)
		controles[k] = cb
	var b := Button.new()
	b.text = "Aplicar luz"
	padre.add_child(b)
	var id: String = ed()._referencia(n)
	var mostrados := {}
	for k in controles: mostrados[k] = _valor(controles[k])
	b.pressed.connect(func():
		var a := {"nodo": id}
		for k in controles:
			var valor: Variant = _valor(controles[k])
			if valor != mostrados[k]: a[k] = valor
		if a.size() == 1:
			ed().estado.text = "No hay cambios en esta luz."
			return
		ed()._ejecutar("configurar_luz", a))
	_nota(padre, "Para orientar un foco despliega Transformación y ajusta Rotación: apunta hacia su eje local −Z. Todos los cambios se deshacen en un paso.")

func _valor(c: Control) -> Variant:
	if c is ColorPickerButton: return [c.color.r, c.color.g, c.color.b]
	if c is SpinBox: return c.value
	return c.button_pressed

func dibujar(c: Control) -> void:
	if mostrar == null or not mostrar.button_pressed: return
	var e = ed()
	for n in luces:
		if not is_instance_valid(n) or e.camara.is_position_behind(n.global_position): continue
		var p: Vector2 = e.camara.unproject_position(n.global_position)
		var color := n.light_color if n.visible else Color(0.5, 0.5, 0.5)
		c.draw_circle(p, 10, Color(0, 0, 0, 0.8))
		c.draw_arc(p, 7, 0, TAU, 20, color, 2, true)
		for i in 8:
			var d := Vector2.from_angle(i * PI / 4)
			c.draw_line(p + d * 10, p + d * 14, color, 1.5, true)
		if e.seleccion == n:
			c.draw_arc(p, 17, 0, TAU, 24, Estilo.ACENTO, 2, true)
		if n is SpotLight3D or n is DirectionalLight3D:
			var hasta: Vector3 = n.global_position - n.global_basis.z * 2
			if not e.camara.is_position_behind(hasta): c.draw_line(p, e.camara.unproject_position(hasta), color, 2, true)

func golpe(camara: Camera3D, raton: Vector2) -> Dictionary:
	if mostrar == null or not mostrar.button_pressed: return {}
	var mejor := {}
	var pixel := 18.0
	for n in luces:
		if not is_instance_valid(n) or camara.is_position_behind(n.global_position): continue
		var p := camara.unproject_position(n.global_position)
		var distancia := p.distance_to(raton)
		if distancia < pixel:
			pixel = distancia
			mejor = {"nodo": n, "punto": n.global_position, "distancia": camara.global_position.distance_to(n.global_position)}
	return mejor
