extends RefCounted
## Bloque 2 del nivel 1 en REE: edicion de vertices y caras en la aplicacion.
##
## Es el mismo modo elementos del plugin del editor: clic elige caras o
## vertices de cualquier pieza (Mayus anade), las flechas del manipulador del
## addon mueven, giran (E), escalan (R) o extruyen (bola amarilla), y los
## botones llaman a los comandos de la API (mover_vertices, extruir_caras,
## soldar_vertices, subdividir_arista, dividir_cara, asignar_material,
## fijar_etapa, configurar_colision). Nada se edita por fuera del bus: cada
## accion es un paso de deshacer con la misma validacion de volumen cerrado
## que usa la IA, y los arrastres se previsualizan sin historial.

const Estilo := preload("res://ree_externo/estilo.gd")
const Ids := preload("res://addons/editor_nivel/nucleo/ids.gd")
const Manipulador := preload("res://addons/editor_nivel/ui/manipulador.gd")

const MODOS := ["objeto", "caras", "vertices"]
const NOMBRES_MODO := {"objeto": "Objeto", "caras": "Caras", "vertices": "Vértices"}
const MANIPULACION := ["mover", "girar", "escalar"]
const ETAPAS := ["blockout", "simple", "detallada"]
const COLISIONES := ["auto", "malla", "sin_verticales"]

var _editor: WeakRef
var servicio
var manipulador
var _botones_modo := {}
var _botones_manip := {}
var _resumen: Label
var _distancia: SpinBox
var _vector: Array = []
var _materiales: OptionButton
var _lista_materiales: Array = []
var _etapa: OptionButton
var _colision: OptionButton
var _capa: SpinBox
var _colision_activa: CheckBox
## Campos de colision que el usuario ha cambiado desde la ultima
## sincronizacion: solo esos se envian, para no pisar la mascara o el modo de
## las demas piezas elegidas con los de la pieza que se muestra.
var _colision_tocada := {}
var _ayuda: Label
## Movimiento del raton pendiente durante un arrastre (se procesa el ultimo).
var _mov_pendiente: InputEventMouseMotion
var _moviendo := false
## Ultimo resultado de una accion (diagnostico y pruebas).
var ultimo := ""


func _init(editor) -> void:
	_editor = weakref(editor)


func ed():
	return _editor.get_ref()


func activo() -> bool:
	return servicio != null and servicio.modo_elementos.get("activo", false)


func montar(pestanas: TabContainer, s) -> void:
	servicio = s
	manipulador = Manipulador.new(s)
	var scroll := ScrollContainer.new()
	scroll.name = "Geometría"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	pestanas.add_child(scroll)
	pestanas.move_child(scroll, 1)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(col)
	_titulo(col, "EDITAR")
	_nota(col, "Objeto: clic elige piezas. Caras o Vértices: clic elige elementos de cualquier pieza; Mayús+clic añade.")
	var fila := HBoxContainer.new()
	col.add_child(fila)
	var grupo := ButtonGroup.new()
	for m in MODOS:
		var b := Button.new()
		b.text = NOMBRES_MODO[m]
		b.toggle_mode = true
		b.button_group = grupo
		b.button_pressed = m == "objeto"
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.tooltip_text = {"objeto": "Elegir y mover piezas enteras", "caras": "Clic en el visor elige caras · 1", "vertices": "Clic en el visor elige vértices · 2"}[m]
		b.pressed.connect(func(): cambiar_modo(m))
		fila.add_child(b)
		_botones_modo[m] = b
	var fila_m := HBoxContainer.new()
	col.add_child(fila_m)
	var grupo_m := ButtonGroup.new()
	for m in MANIPULACION:
		var b := Button.new()
		b.text = {"mover": "Mover  W", "girar": "Girar  E", "escalar": "Escalar  R"}[m]
		b.toggle_mode = true
		b.button_group = grupo_m
		b.button_pressed = m == "mover"
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func(): _accion("modo_manipulador", {"modo": m}))
		fila_m.add_child(b)
		_botones_manip[m] = b
	_resumen = Label.new()
	_resumen.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_resumen.add_theme_color_override("font_color", Estilo.ACENTO)
	col.add_child(_resumen)
	_ayuda = _nota(col, "")
	col.add_child(HSeparator.new())
	_titulo(col, "VALORES")
	var fd := HBoxContainer.new()
	col.add_child(fd)
	var ld := Label.new()
	ld.text = "Distancia m"
	ld.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fd.add_child(ld)
	_distancia = _spin(1.0)
	fd.add_child(_distancia)
	var fv := HBoxContainer.new()
	col.add_child(fv)
	var lv := Label.new()
	lv.text = "Vector m"
	fv.add_child(lv)
	for i in 3:
		var sp := _spin(0.0)
		sp.tooltip_text = ["X", "Y", "Z"][i]
		_vector.append(sp)
		fv.add_child(sp)
	col.add_child(HSeparator.new())
	_titulo(col, "OPERACIONES")
	var rejilla := GridContainer.new()
	rejilla.columns = 2
	col.add_child(rejilla)
	_boton(rejilla, "Extruir caras", func(): _por_pieza("extruir_caras", func(id, e): return {"nodo": id, "caras": e.caras, "distancia": _distancia.value} if not e.caras.is_empty() else null), "Extruye las caras elegidas la distancia indicada (o arrastra la bola amarilla)")
	_boton(rejilla, "Mover por normal", func(): _por_pieza("mover_caras", func(id, e): return {"nodo": id, "caras": e.caras, "distancia": _distancia.value} if not e.caras.is_empty() else null), "Desplaza las caras elegidas a lo largo de su normal")
	_boton(rejilla, "Mover por vector", _mover_vector, "Desplaza vértices o caras elegidos con el vector (global)")
	_boton(rejilla, "Soldar vértices", func(): _por_pieza("soldar_vertices", func(id, e): return {"nodo": id, "vertices": e.vertices} if e.vertices.size() >= 2 else null), "Une los vértices elegidos en su centro")
	_boton(rejilla, "Cortar arista", func(): _por_pieza("subdividir_arista", func(id, e): return {"nodo": id, "a": e.vertices[0], "b": e.vertices[1]} if e.vertices.size() == 2 else null), "Inserta un vértice en el centro de la arista entre los dos vértices elegidos")
	_boton(rejilla, "Dividir cara", func(): _por_pieza("dividir_cara", func(id, e): return {"nodo": id, "cara": e.caras[0], "a": e.vertices[0], "b": e.vertices[1]} if e.caras.size() == 1 and e.vertices.size() == 2 else null), "Corta la cara elegida entre los dos vértices elegidos (Mayús+clic en modo Vértices tras elegir la cara)")
	_boton(rejilla, "Limpiar selección", func(): _accion("deseleccionar_elementos", {}), "Esc")
	col.add_child(HSeparator.new())
	_titulo(col, "MATERIAL")
	_nota(col, "Materiales del mapa. Se aplica a las caras elegidas, o a la pieza entera si no hay caras.")
	_materiales = OptionButton.new()
	_materiales.fit_to_longest_item = false
	col.add_child(_materiales)
	_boton(col, "Aplicar material", _aplicar_material, "Reutiliza el material del mapa (texturas incluidas)")
	col.add_child(HSeparator.new())
	_titulo(col, "PIEZA")
	var fe := HBoxContainer.new()
	col.add_child(fe)
	var le := Label.new()
	le.text = "Etapa"
	le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fe.add_child(le)
	_etapa = OptionButton.new()
	for e in ETAPAS: _etapa.add_item(e)
	fe.add_child(_etapa)
	_boton(col, "Fijar etapa", func():
		var ids := piezas_objetivo()
		if not ids.is_empty(): _accion("fijar_etapa", {"nodos": ids, "etapa": ETAPAS[_etapa.selected]}), "Etapa de acabado de las piezas elegidas")
	var fc := HBoxContainer.new()
	col.add_child(fc)
	_colision_activa = CheckBox.new()
	_colision_activa.text = "Colisión"
	_colision_activa.button_pressed = true
	fc.add_child(_colision_activa)
	_colision = OptionButton.new()
	for c in COLISIONES: _colision.add_item(c)
	_colision.tooltip_text = "auto: convexa si se puede · malla: todas las caras · sin_verticales: suelos y enlaces del nivel 1"
	fc.add_child(_colision)
	var fk := HBoxContainer.new()
	col.add_child(fk)
	var lk := Label.new()
	lk.text = "Capa (máscara)"
	lk.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fk.add_child(lk)
	_capa = SpinBox.new()
	_capa.min_value = 1
	# Las 32 capas de fisica: un double representa exacto hasta 2^53, asi que
	# la mascara pasa por el SpinBox sin redondeo.
	_capa.max_value = 4294967295.0
	_capa.step = 1
	_capa.rounded = true
	_capa.custom_minimum_size.x = 120
	_capa.value = 5
	_capa.tooltip_text = "5 = capas 1 y 3 (paredes y suelos del nivel 1) · 4 = solo capa 3 (techos y formaciones)"
	fk.add_child(_capa)
	_colision_activa.toggled.connect(func(_v): _colision_tocada["activa"] = true)
	_colision.item_selected.connect(func(_i): _colision_tocada["modo"] = true)
	_capa.value_changed.connect(func(_v): _colision_tocada["capa"] = true)
	_boton(col, "Aplicar colisión", aplicar_colision, "Modo y capa de colisión de las piezas elegidas (solo los campos cambiados)")
	sincronizar()


func _titulo(padre: Node, texto: String) -> void:
	ed()._titulo(padre, texto)


func _nota(padre: Node, texto: String) -> Label:
	var l := Label.new()
	l.text = texto
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_color_override("font_color", Estilo.APAGADO)
	padre.add_child(l)
	return l


func _boton(padre: Node, texto: String, accion: Callable, ayuda: String) -> Button:
	var b := Button.new()
	b.text = texto
	b.tooltip_text = ayuda
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(accion)
	padre.add_child(b)
	return b


func _spin(valor: float) -> SpinBox:
	var sp := SpinBox.new()
	sp.min_value = -10000
	sp.max_value = 10000
	sp.step = 0.05
	sp.value = valor
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return sp


func _accion(nombre: String, args: Dictionary) -> Dictionary:
	var r: Dictionary = await ed()._ejecutar(nombre, args)
	ultimo = "%s: %s" % [nombre, "ok" if r.get("ok", false) else r.get("errores", r)]
	return r


## Seleccion de elementos por pieza, solo de piezas que siguen en el mapa.
func elegidos() -> Dictionary:
	var salida := {}
	var raiz: Node = servicio.contexto.raiz()
	if raiz == null:
		return salida
	for id in servicio.subseleccion:
		var p: Node = servicio.indice.buscar(raiz, id)
		if p == null or not p.has_method("_es_pieza_roca"):
			continue
		var e: Dictionary = servicio.subseleccion[id]
		salida[id] = {"caras": Array(e.get("caras", [])), "vertices": Array(e.get("vertices", []))}
	return salida


## Piezas sobre las que actuan etapa, colision y material sin caras: las que
## tienen elementos elegidos y, si no hay, las seleccionadas como objeto.
func piezas_objetivo() -> Array:
	var ids := elegidos().keys()
	if ids.is_empty():
		for n in servicio.contexto.seleccion():
			if n.has_method("_es_pieza_roca"):
				ids.append(Ids.leer(n))
	if ids.is_empty():
		ed().estado.text = "Elige una pieza o elementos de una pieza."
	return ids


## Un comando por pieza con elementos elegidos, en un lote (un paso de
## deshacer). args_de devuelve null si esa pieza no tiene lo que pide.
func _por_pieza(nombre: String, args_de: Callable) -> Dictionary:
	var ordenes := []
	var e := elegidos()
	for id in e:
		var args: Variant = args_de.call(id, e[id])
		if args != null:
			ordenes.append({"comando": nombre, "args": args})
	if ordenes.is_empty():
		var falta := {"extruir_caras": "Elige una o más caras.", "mover_caras": "Elige una o más caras.", "soldar_vertices": "Elige dos o más vértices de la misma pieza.", "subdividir_arista": "Elige los dos vértices de la arista.", "dividir_cara": "Elige una cara y dos de sus vértices no vecinos."}
		ed().estado.text = falta.get(nombre, "Elige elementos primero.")
		return {"ok": false}
	if ordenes.size() == 1:
		return await _accion(nombre, ordenes[0].args)
	return await _accion("lote", {"comandos": ordenes})


func _mover_vector() -> Dictionary:
	var v := [_vector[0].value, _vector[1].value, _vector[2].value]
	return await _por_pieza("mover_vertices", func(id, e):
		var p: Node = servicio.indice.buscar(servicio.contexto.raiz(), id)
		var vs: Array = e.vertices.duplicate()
		for x in p.datos.vertices_de_caras(e.caras):
			if not x in vs: vs.append(x)
		return {"nodo": id, "vertices": vs, "desplazamiento": v, "espacio": "global"} if not vs.is_empty() else null)


## Materiales usados en el mapa, uno por recurso: [{nodo, ranura, nombre}].
func _recoger_materiales() -> Array:
	var lista := []
	var vistos := {}
	var raiz: Node = servicio.contexto.raiz()
	if raiz == null:
		return lista
	var pila := [raiz]
	while not pila.is_empty():
		var n: Node = pila.pop_back()
		if n.has_method("_es_pieza_roca") and n.datos != null:
			for k in n.datos.materiales.size():
				var m: Material = n.datos.materiales[k]
				if m == null or vistos.has(m.get_instance_id()):
					continue
				vistos[m.get_instance_id()] = true
				var nombre := m.resource_name if m.resource_name != "" else "%s · %d" % [n.name, k]
				lista.append({"nodo": Ids.leer(n), "ranura": k, "nombre": nombre})
		for h in n.get_children():
			if h.owner != null:
				pila.append(h)
	lista.sort_custom(func(a, b): return a.nombre < b.nombre)
	return lista


func _aplicar_material() -> Dictionary:
	if _materiales.selected < 0 or _materiales.selected >= _lista_materiales.size():
		ed().estado.text = "No hay materiales en el mapa."
		return {"ok": false}
	var origen: Dictionary = _lista_materiales[_materiales.selected]
	var copiar := {"nodo": origen.nodo, "ranura": origen.ranura}
	# Por pieza: sus caras elegidas, o la pieza entera si solo tiene vertices
	# elegidos (o ninguno y esta seleccionada como objeto).
	var e := elegidos()
	var ordenes := []
	for id in (e.keys() if not e.is_empty() else piezas_objetivo()):
		var caras: Array = e[id].caras if e.has(id) else []
		ordenes.append({"comando": "asignar_material", "args": {"nodo": id, "caras": caras, "copiar_de": copiar}})
	if ordenes.is_empty():
		return {"ok": false}
	if ordenes.size() == 1:
		return await _accion("asignar_material", ordenes[0].args)
	return await _accion("lote", {"comandos": ordenes})


## Con una pieza se envian los tres campos; con varias, solo los cambiados.
func aplicar_colision() -> Dictionary:
	var ids := piezas_objetivo()
	if ids.is_empty():
		return {"ok": false}
	var args := {"nodos": ids}
	var todos := ids.size() == 1 or _colision_tocada.is_empty()
	if ids.size() > 1 and _colision_tocada.is_empty():
		ed().estado.text = "Cambia colisión, modo o capa antes de aplicarlo a varias piezas."
		return {"ok": false}
	if todos or _colision_tocada.has("activa"): args["activa"] = _colision_activa.button_pressed
	if todos or _colision_tocada.has("modo"): args["modo"] = COLISIONES[_colision.selected]
	if todos or _colision_tocada.has("capa"): args["capa"] = int(_capa.value)
	return await _accion("configurar_colision", args)


func cambiar_modo(m: String) -> void:
	if manipulador.arrastrando():
		manipulador.cancelar()
	if m == "objeto":
		await _accion("modo_elementos", {"activo": false})
	else:
		await _accion("modo_elementos", {"activo": true, "elige": m})


## Refresca botones, resumen y listas tras cada comando.
func sincronizar() -> void:
	if servicio == null or _resumen == null:
		return
	var modo: String = servicio.modo_elementos.get("elige", "caras") if activo() else "objeto"
	# set_pressed_no_signal no pasa por el ButtonGroup: hay que soltar los
	# demas a mano o quedan varios pulsados tras un cambio por API o tecla.
	for k in _botones_modo:
		_botones_modo[k].set_pressed_no_signal(k == modo)
	var mm: String = servicio.manipulacion.get("modo", "mover")
	for k in _botones_manip:
		_botones_manip[k].set_pressed_no_signal(k == mm)
	var e := elegidos()
	# Las bolitas precisas las dibuja la capa 2D del visor. Evitar el resalte
	# 3D antiguo de vertices (quedaba visible al volver a modo Objeto).
	for pieza in _piezas(servicio.contexto.raiz(),[]):
		var id: String = Ids.leer(pieza)
		var caras_elegidas: Array = e[id].caras if activo() and e.has(id) else []
		if pieza.get_node_or_null("_Resalte") != null or not caras_elegidas.is_empty(): pieza.resaltar(caras_elegidas,[])
	var caras := 0
	var vs := 0
	for id in e:
		caras += e[id].caras.size()
		vs += e[id].vertices.size()
	if not activo():
		_resumen.text = "Modo objeto"
	elif e.is_empty():
		_resumen.text = "Nada elegido · clic en una pieza"
	else:
		_resumen.text = "%d caras · %d vértices · %d pieza%s" % [caras, vs, e.size(), "" if e.size() == 1 else "s"]
	_ayuda.text = "W/E/R: mover, girar, escalar · bola amarilla: extruir · Ctrl: sin rejilla · Esc: limpiar" if activo() else ""
	var antes: String = _lista_materiales[_materiales.selected].nombre if _materiales.selected >= 0 and _materiales.selected < _lista_materiales.size() else ""
	_lista_materiales = _recoger_materiales()
	_materiales.clear()
	for m in _lista_materiales:
		_materiales.add_item(m.nombre)
		if m.nombre == antes:
			_materiales.select(_materiales.item_count - 1)
	var p := _pieza_referencia()
	if p != null:
		_etapa.select(maxi(ETAPAS.find(p.datos.etapa), 0))
		_colision.select(maxi(COLISIONES.find(p.modo_colision), 0))
		_capa.set_value_no_signal(p.capa_colision)
		_colision_activa.set_pressed_no_signal(p.colision)
	_colision_tocada.clear()


func _pieza_referencia() -> Node:
	var raiz: Node = servicio.contexto.raiz()
	if raiz == null:
		return null
	for id in elegidos():
		return servicio.indice.buscar(raiz, id)
	for n in servicio.contexto.seleccion():
		if n.has_method("_es_pieza_roca"):
			return n
	return null


# --- visor ---------------------------------------------------------------

func _piezas(n: Node, lista: Array) -> Array:
	if n == null:
		return lista
	if n.has_method("_es_pieza_roca") and n.datos != null and n.is_visible_in_tree():
		lista.append(n)
	for h in n.get_children():
		if h.owner != null:
			_piezas(h, lista)
	return lista


## Elemento bajo el raton en todas las piezas: {pieza, cara, vertice, punto}.
func elegir_en(camara: Camera3D, raton: Vector2) -> Dictionary:
	var origen := camara.project_ray_origin(raton)
	var dir := camara.project_ray_normal(raton)
	var mejor := {}
	for p in _piezas(servicio.contexto.raiz(), []):
		var r: Dictionary = p.elegir(origen, dir)
		if not r.is_empty() and (mejor.is_empty() or origen.distance_to(r.punto) < origen.distance_to(mejor.punto)):
			mejor = r
			mejor["pieza"] = p
	return mejor


func _sincronizar_rejilla() -> void:
	var e = ed()
	servicio.rejilla.activa = e._snap
	servicio.rejilla.paso = e._paso


## Entrada del visor en modo elementos. Devuelve true si la ha consumido.
func entrada(e: InputEvent, camara: Camera3D, alto_px: float) -> bool:
	if manipulador.arrastrando():
		return await _seguir(e, camara)
	if not activo():
		return false
	if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		# Las flechas primero (Mayus+clic nunca agarra: siempre anade).
		if not e.shift_pressed:
			var obj: Dictionary = manipulador.objetivo(true)
			if not obj.is_empty():
				var lista: Dictionary = manipulador.asas(obj, camara, alto_px)
				var asa: String = Manipulador.asa_en(lista, e.position)
				if asa != "":
					_sincronizar_rejilla()
					if manipulador.empezar(asa, lista, obj, camara.project_ray_origin(e.position), camara.project_ray_normal(e.position)):
						ultimo = "arrastre " + asa
						return true
		var golpe := elegir_en(camara, e.position)
		if golpe.is_empty():
			if not e.shift_pressed:
				await _accion("deseleccionar_elementos", {})
			return true
		var args := {"nodo": Ids.leer(golpe.pieza), "anadir": e.shift_pressed}
		if servicio.modo_elementos.get("elige", "caras") == "vertices":
			args["vertices"] = [golpe.vertice]
		else:
			args["caras"] = [golpe.cara]
		await _accion("seleccionar_elementos", args)
		return true
	return false


func _seguir(e: InputEvent, camara: Camera3D) -> bool:
	if (e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_RIGHT):
		cancelar()
		return true
	if e is InputEventMouseMotion:
		_mov_pendiente = e
		if _moviendo:
			return true
		_moviendo = true
		while _mov_pendiente != null and manipulador.arrastrando():
			var m := _mov_pendiente
			_mov_pendiente = null
			await manipulador.mover_a(manipulador.distancia(camara.project_ray_origin(m.position), camara.project_ray_normal(m.position), m.ctrl_pressed))
			ed()._overlay.queue_redraw()
		_moviendo = false
		return true
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and not e.pressed:
		while _moviendo:
			await ed().get_tree().process_frame
		if manipulador.arrastrando():
			var r: Dictionary = await manipulador.terminar()
			ultimo = manipulador.ultimo
			if not r.get("ok", false):
				ed().estado.text = " · ".join(r.get("errores", []).map(func(x): return str(x.get("mensaje", x))))
		ed()._overlay.queue_redraw()
		return true
	return true


func cancelar() -> void:
	if manipulador != null and manipulador.arrastrando():
		manipulador.cancelar()
		ultimo = "cancelado"
		if ed() != null: ed()._overlay.queue_redraw()


## Atajos del modo elementos. Devuelve true si la tecla era suya.
func tecla(e: InputEventKey) -> bool:
	if manipulador.arrastrando():
		if e.keycode == KEY_ESCAPE:
			cancelar()
			return true
		return false
	if e.ctrl_pressed or e.alt_pressed:
		return false
	if e.keycode == KEY_1:
		cambiar_modo("caras")
		return true
	if e.keycode == KEY_2:
		cambiar_modo("vertices")
		return true
	if not activo():
		return false
	match e.keycode:
		KEY_W: _accion("modo_manipulador", {"modo": "mover"})
		KEY_E: _accion("modo_manipulador", {"modo": "girar"})
		KEY_R: _accion("modo_manipulador", {"modo": "escalar"})
		KEY_ESCAPE:
			if elegidos().is_empty(): cambiar_modo("objeto")
			else: _accion("deseleccionar_elementos", {})
		_: return false
	return true


func dibujar(overlay: Control, camara: Camera3D) -> void:
	if manipulador != null and (activo() or manipulador.arrastrando()):
		manipulador.dibujar(overlay, camara, true)
