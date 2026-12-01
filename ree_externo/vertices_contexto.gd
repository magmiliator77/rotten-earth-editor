extends RefCounted
## Puntos elegibles por pantalla, seleccion rectangular y menu de topologia.
## Todas las ediciones pasan por los comandos existentes del addon.
const Ids := preload("res://addons/editor_nivel/nucleo/ids.gd")
var _editor: WeakRef
var menu: PopupMenu
var _acciones := []
var _rectangulo := false
var _desde := Vector2.ZERO
var _hasta := Vector2.ZERO
var _sumar := false
func _init(editor):
	_editor = weakref(editor)
	menu = PopupMenu.new()
	menu.name = "MenuVertices"
	editor.add_child(menu)
	menu.id_pressed.connect(func(i): ejecutar(i))
func ed(): return _editor.get_ref()
func activo() -> bool:
	return ed().geometria.activo() and ed().servicio.modo_elementos.get("elige","")=="vertices"
func puntos(todos := false) -> Array:
	var e = ed()
	var piezas: Array = e.geometria._piezas(e.contexto.raiz(),[]) if todos else e.contexto.seleccion()
	var lista := []
	for p in piezas:
		if not p.has_method("_es_pieza_roca") or p.datos == null: continue
		for i in p.datos.vertices.size():
			var global: Vector3 = p.global_transform*p.datos.vertices[i]
			if e.camara.is_position_behind(global): continue
			var px: Vector2 = e.camara.unproject_position(global)
			if not Rect2(Vector2.ZERO,Vector2(e.visor.size)).has_point(px): continue
			lista.append({"pieza":p,"id":p.datos.ids_vertices[i],"px":px,"global":global,"profundidad":e.camara.global_position.distance_to(global)})
	return lista
func bajo(pos: Vector2, preferir_nuevo := false) -> Dictionary:
	var mejor := {}
	var seleccion: Dictionary = ed().geometria.elegidos()
	for p in puntos(activo()):
		var d: float = p.px.distance_to(pos)
		if d>9: continue
		var id: String = Ids.leer(p.pieza)
		var elegido: bool = seleccion.has(id) and p.id in seleccion[id].vertices
		var cambiar: bool = mejor.is_empty() or d<mejor.get("d",INF)-1 or (absf(d-mejor.get("d",INF))<=1 and p.profundidad<mejor.get("profundidad",INF))
		if preferir_nuevo and not mejor.is_empty() and absf(d-mejor.d)<=1 and absf(p.profundidad-mejor.profundidad)<0.05 and elegido != mejor.elegido:
			cambiar = not elegido
		if cambiar:
			mejor = p.duplicate()
			mejor.d = d
			mejor.elegido = elegido
	return mejor
func dibujar(c: Control):
	var e = ed()
	if e.contexto == null or e.geometria == null: return
	var seleccion: Dictionary = e.geometria.elegidos() if activo() else {}
	var k: Vector2 = c.size/Vector2(e.visor.size)
	var piezas: Array = e.contexto.seleccion().duplicate()
	for id in seleccion:
		var p: Node = e.servicio.indice.resolver(e.contexto.raiz(),id)
		if p != null and not p in piezas: piezas.append(p)
	for p in piezas:
		if not p.has_method("_es_pieza_roca") or p.datos == null: continue
		for i in p.datos.caras.size():
			var pts: PackedVector3Array = p.datos.posiciones_cara(i)
			for j in pts.size():
				var a: Vector3 = p.global_transform*pts[j]
				var b: Vector3 = p.global_transform*pts[(j+1)%pts.size()]
				if e.camara.is_position_behind(a) or e.camara.is_position_behind(b): continue
				c.draw_line(e.camara.unproject_position(a)*k,e.camara.unproject_position(b)*k,Color(1,0.75,0.3,0.7),1,true)
	for p in puntos(activo()):
		var seleccionado: bool = p.pieza in e.contexto.seleccion() or seleccion.has(Ids.leer(p.pieza))
		if not seleccionado and p.px.distance_to(e.visor.get_mouse_position())>16: continue
		var id: String = Ids.leer(p.pieza)
		var elegido: bool = seleccion.has(id) and p.id in seleccion[id].vertices
		var local: Vector2 = p.px*k
		c.draw_circle(local,5.5 if elegido else 4.5,Color(0,0,0,0.9))
		c.draw_circle(local,4 if elegido else 3,Color("ffcb63") if elegido else Color("e8edf2"))
	if _rectangulo:
		var r := Rect2(_desde*k,(_hasta-_desde)*k).abs()
		c.draw_rect(r,Color(0.3,0.7,1,0.12))
		c.draw_rect(r,Color(0.4,0.8,1),false,1)
func entrada(evento: InputEvent) -> bool:
	var e = ed()
	if e.geometria.manipulador.arrastrando(): return false
	if _rectangulo:
		if evento is InputEventMouseMotion:
			_hasta = evento.position
			e._overlay.queue_redraw()
			return true
		if evento is InputEventMouseButton and not evento.pressed and evento.button_index==MOUSE_BUTTON_LEFT:
			_rectangulo = false
			var rect := Rect2(_desde,_hasta-_desde).abs()
			if not _sumar: await e._ejecutar("deseleccionar_elementos",{})
			if rect.size.length()>4:
				var grupos := {}
				for p in puntos(true):
					if not rect.has_point(p.px): continue
					var id: String = Ids.leer(p.pieza)
					if not grupos.has(id): grupos[id] = []
					grupos[id].append(p.id)
				for id in grupos: await e._ejecutar("seleccionar_elementos",{"nodo":id,"vertices":grupos[id],"anadir":true})
			e._overlay.queue_redraw()
			return true
		if evento is InputEventMouseButton and evento.pressed and evento.button_index==MOUSE_BUTTON_RIGHT:
			_rectangulo = false
			e._overlay.queue_redraw()
			return true
		return true
	if not (evento is InputEventMouseButton and evento.pressed and evento.button_index==MOUSE_BUTTON_LEFT): return false
	if not activo() and e.geometria.activo(): return false
	if activo() and not evento.shift_pressed:
		var obj: Dictionary = e.geometria.manipulador.objetivo(true)
		if not obj.is_empty():
			var asas: Dictionary = e.geometria.manipulador.asas(obj,e.camara,e.visor.size.y)
			if e.geometria.manipulador.asa_en(asas,evento.position)!="": return false
	var p := bajo(evento.position,evento.shift_pressed or evento.ctrl_pressed)
	if not p.is_empty():
		if not activo(): await e.geometria.cambiar_modo("vertices")
		await e._ejecutar("seleccionar_elementos",{"nodo":Ids.leer(p.pieza),"vertices":[p.id],"anadir":evento.shift_pressed or evento.ctrl_pressed})
		return true
	if activo():
		_rectangulo = true
		_desde = evento.position
		_hasta = _desde
		_sumar = evento.shift_pressed or evento.ctrl_pressed
		return true
	return false
func acciones() -> Array:
	var seleccion: Dictionary = ed().geometria.elegidos()
	var vertices := []
	for id in seleccion:
		for v in seleccion[id].vertices: vertices.append([id,v])
	var lista := []
	if seleccion.size()==1 and vertices.size()>=2:
		lista.append(["Unir vértices (soldar)","soldar_vertices",{"nodo":vertices[0][0],"vertices":vertices.map(func(v): return v[1])}])
		if vertices.size()==2: lista.append(["Cortar arista (añadir punto)","subdividir_arista",{"nodo":vertices[0][0],"a":vertices[0][1],"b":vertices[1][1]}])
		var caras: Array = seleccion.values()[0].caras
		if vertices.size()==2 and caras.size()==1: lista.append(["Dividir cara entre vértices","dividir_cara",{"nodo":vertices[0][0],"cara":caras[0],"a":vertices[0][1],"b":vertices[1][1]}])
	elif seleccion.size()==2 and vertices.size()==2:
		lista.append(["Unir vértices entre piezas","enlazar_vertices",{}])
	if vertices.size()>0: lista.append(["Desenlazar vértices","desenlazar_vertices",{}])
	lista.append(["Limpiar selección","deseleccionar_elementos",{}])
	return lista
func puede_menu() -> bool:
	return activo() and not ed().geometria.elegidos().is_empty()
func abrir(pos: Vector2):
	_acciones = acciones()
	menu.clear()
	for i in _acciones.size(): menu.add_item(_acciones[i][0],i)
	await ed().get_tree().process_frame
	menu.popup(Rect2i(Vector2i(ed()._contenedor.get_screen_position()+pos),Vector2i.ZERO))
func ejecutar(i: int):
	if i<0 or i>=_acciones.size(): return
	await ed()._ejecutar(_acciones[i][1],_acciones[i][2])
