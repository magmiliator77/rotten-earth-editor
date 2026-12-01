extends RefCounted
## Bloque 3 del nivel 1 en REE: autoria de la progresion original (objetos,
## accesos con sus entradas y parametros de partida/oleadas).
##
## Los formularios se generan del esquema de los comandos del bus
## (configurar_progresion, crear_acceso, crear_objeto_progresion,
## configurar_*): la persona y la IA ven los mismos campos y cada accion es
## un paso de deshacer con la misma validacion. La lista de ids de objetos
## de un acceso se escribe separada por comas (el formulario generico no
## edita listas).
##
## Mover y borrar usan el inspector y el gizmo de siempre; el inicio y las
## apariciones de las oleadas son los marcadores de la pestana Juego.

const Formulario := preload("res://ree_externo/formulario.gd")
const Estilo := preload("res://ree_externo/estilo.gd")
const Ids := preload("res://addons/editor_nivel/nucleo/ids.gd")
const CAMPOS_PARTIDA := ["nombre_nivel", "arma_inicial", "oleadas_automaticas", "enemigos_base", "incremento", "maximo_a_la_vez", "alcance_interaccion", "distancia_minima_aparicion"]
const VALORES_BASE := {"nombre_nivel": "NIVEL", "arma_inicial": "c19", "oleadas_automaticas": true, "enemigos_base": 6, "incremento": 2.0, "maximo_a_la_vez": 12, "alcance_interaccion": 6.0, "distancia_minima_aparicion": 20.0}

var _editor: WeakRef
var servicio
var form_partida
var form_acceso
var objetos_acceso: LineEdit
var form_objeto
var lista: VBoxContainer
var resumen: Label
var problemas: VBoxContainer
## Ultima consulta (diagnostico y pruebas).
var consulta := {}


func _init(editor) -> void:
	_editor = weakref(editor)


func ed():
	return _editor.get_ref()


static func es_suyo(n: Node) -> bool:
	return n != null and (n.has_method("_es_progresion_ree") or n.has_method("_es_acceso_ree") or n.has_method("_es_entrada_acceso_ree") or n.has_method("_es_objeto_progresion_ree"))


static func titulo(n: Node) -> String:
	if n.has_method("_es_acceso_ree"): return "ACCESO  ·  ZONA %s" % n.zona
	if n.has_method("_es_entrada_acceso_ree"): return "ENTRADA DE ACCESO"
	if n.has_method("_es_objeto_progresion_ree"): return "OBJETO  ·  " + str(n.objeto).to_upper()
	if n.has_method("_es_progresion_ree"): return "PROGRESIÓN"
	return ""


func montar(pestanas: TabContainer, s) -> void:
	servicio = s
	var scroll := ScrollContainer.new()
	scroll.name = "Progresión"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	pestanas.add_child(scroll)
	pestanas.move_child(scroll, 2)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(col)
	_titulo(col, "PARTIDA Y OLEADAS")
	_nota(col, "Arma inicial, oleadas (los puntos de matar caminantes pagan los accesos) y alcance de E. El jugador empieza en el marcador Inicio (pestaña Juego) y las oleadas salen de los marcadores de aparición.")
	form_partida = Formulario.new()
	col.add_child(form_partida)
	form_partida.construir(s, "configurar_progresion", CAMPOS_PARTIDA, VALORES_BASE, "Aplicar partida")
	form_partida.enviado.connect(func(_c, args): ed()._ejecutar("configurar_progresion", args))
	col.add_child(HSeparator.new())
	_titulo(col, "NUEVO ACCESO")
	_nota(col, "Cierra una zona: se abre con E junto a cualquiera de sus entradas si se llevan sus objetos y se pagan sus puntos. Después añade entradas desde su inspector.")
	form_acceso = Formulario.new()
	col.add_child(form_acceso)
	form_acceso.construir(s, "crear_acceso", ["zona", "nombre", "coste"], {}, "Crear acceso")
	objetos_acceso = _campo_objetos(form_acceso, "")
	form_acceso.enviado.connect(func(_c, args): crear_acceso(args))
	col.add_child(HSeparator.new())
	_titulo(col, "NUEVO OBJETO")
	_nota(col, "Pieza que se recoge con E y piden los accesos. Se coloca en el suelo, en el centro de la vista.")
	form_objeto = Formulario.new()
	col.add_child(form_objeto)
	form_objeto.construir(s, "crear_objeto_progresion", ["objeto", "nombre", "zona"], {}, "Colocar objeto")
	form_objeto.enviado.connect(func(_c, args): crear_objeto(args))
	col.add_child(HSeparator.new())
	_titulo(col, "MAPA")
	resumen = Label.new()
	resumen.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	resumen.add_theme_color_override("font_color", Estilo.ACENTO)
	col.add_child(resumen)
	lista = VBoxContainer.new()
	col.add_child(lista)
	var comprobar := Button.new()
	comprobar.text = "Comprobar progresión"
	comprobar.tooltip_text = "Objetos que faltan, accesos sin entradas, zonas que no se pueden abrir y la secuencia que resuelve el mapa"
	comprobar.pressed.connect(comprobar_progresion)
	col.add_child(comprobar)
	problemas = VBoxContainer.new()
	col.add_child(problemas)
	sincronizar()


func _titulo(padre: Node, texto: String) -> void:
	ed()._titulo(padre, texto)


func _nota(padre: Node, texto: String) -> Label:
	var l := Label.new()
	l.text = texto
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_color_override("font_color", Estilo.APAGADO)
	l.add_theme_font_size_override("font_size", 13)
	padre.add_child(l)
	return l


## Fila «Objetos» (ids separados por comas) antes del boton del formulario.
func _campo_objetos(form: Node, valor: String) -> LineEdit:
	var fila := VBoxContainer.new()
	var l := Label.new()
	l.text = "Objetos necesarios (ids separados por comas)"
	fila.add_child(l)
	var e := LineEdit.new()
	e.text = valor
	e.placeholder_text = "fusible, valvula"
	fila.add_child(e)
	form.add_child(fila)
	form.move_child(fila, form.get_child_count() - 2)
	return e


static func ids_de(texto: String) -> Array:
	return Array(texto.split(",", false)).map(func(x): return x.strip_edges()).filter(func(x): return x != "")


## Punto del suelo bajo el centro de la vista (rayo hacia abajo).
func _suelo_centro() -> Vector3:
	var e = ed()
	var c: Vector3 = e._centro
	if e._snap:
		c.x = snappedf(c.x, e._paso)
		c.z = snappedf(c.z, e._paso)
	var g: Dictionary = e.visor.find_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(c + Vector3.UP * 60, c - Vector3.UP * 200, 1))
	return g.position if not g.is_empty() else c


func crear_acceso(args: Dictionary) -> Dictionary:
	args["objetos"] = ids_de(objetos_acceso.text)
	var r: Dictionary = await ed()._ejecutar("crear_acceso", args)
	if r.get("ok", false):
		objetos_acceso.text = ""
		await ed()._ejecutar("seleccionar", {"nodos": [r.resultado.id]})
	return r


func crear_objeto(args: Dictionary) -> Dictionary:
	var p := _suelo_centro()
	args["posicion"] = [p.x, p.y, p.z]
	var r: Dictionary = await ed()._ejecutar("crear_objeto_progresion", args)
	if r.get("ok", false):
		await ed()._ejecutar("seleccionar", {"nodos": [r.resultado.id]})
	return r


## Entrada nueva del acceso en el centro de la vista, 2 m sobre el suelo
## (como el original: punto del recorrido + 2 m).
func crear_entrada(acceso: Node) -> Dictionary:
	var p := _suelo_centro() + Vector3.UP * 2
	var r: Dictionary = await ed()._ejecutar("crear_entrada_acceso", {"acceso": Ids.leer(acceso), "posicion": [p.x, p.y, p.z], "rotacion_y_grados": rad_to_deg(ed()._angulo.y)})
	if r.get("ok", false):
		await ed()._ejecutar("seleccionar", {"nodos": [r.resultado.id]})
	return r


func progresion() -> Node:
	var r: Node = servicio.contexto.raiz() if servicio != null else null
	var p: Node = r.get_node_or_null("Progresion") if r != null else null
	return p if p != null and p.has_method("_es_progresion_ree") else null


## Refresca la lista de accesos y objetos y los valores de partida.
func sincronizar() -> void:
	if lista == null:
		return
	for h in lista.get_children():
		lista.remove_child(h)
		h.queue_free()
	var p := progresion()
	if p == null:
		resumen.text = "Sin progresión: aplica la partida o crea un acceso u objeto."
		form_partida.fijar(VALORES_BASE)
		return
	var actuales := {}
	for k in CAMPOS_PARTIDA: actuales[k] = p.get(k)
	form_partida.fijar(actuales)
	var accesos := p.get_node("Accesos").get_children().filter(func(n): return n.has_method("_es_acceso_ree"))
	var objetos := p.get_node("Objetos").get_children().filter(func(n): return n.has_method("_es_objeto_progresion_ree"))
	resumen.text = "%d accesos · %d entradas · %d objetos" % [accesos.size(), accesos.reduce(func(t, a): return t + a.entradas().size(), 0), objetos.size()]
	for a in accesos:
		var pide := ", ".join(a.objetos) if not a.objetos.is_empty() else ""
		var coste := ("%d puntos" % a.coste) if a.coste > 0 else ""
		var partes := [pide, coste].filter(func(x): return x != "")
		_fila_lista("%s · %s · %s" % [a.zona, a.nombre, " + ".join(partes) if not partes.is_empty() else "libre"], a)
	for o in objetos:
		_fila_lista("Objeto · %s (%s)%s" % [o.nombre, o.objeto, (" · zona " + o.zona) if o.zona != "" else ""], o)


func _fila_lista(texto: String, n: Node) -> void:
	var b := Button.new()
	b.text = texto
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.clip_text = true
	b.flat = true
	b.tooltip_text = "Seleccionar"
	var id := Ids.leer(n)
	b.pressed.connect(func():
		await ed()._ejecutar("seleccionar", {"nodos": [id]})
		ed()._enfocar())
	lista.add_child(b)


func comprobar_progresion() -> Dictionary:
	for h in problemas.get_children():
		problemas.remove_child(h)
		h.queue_free()
	var r: Dictionary = await ed()._ejecutar("consultar_progresion", {})
	if not r.get("ok", false):
		return r
	consulta = r.resultado
	var lineas := []
	for p in consulta.problemas:
		lineas.append("• " + str(p.mensaje))
	if consulta.get("existe", false):
		lineas.append(("Se resuelve: " if consulta.resuelta else "NO se resuelve. Avanza hasta: ") + " → ".join(consulta.secuencia))
	if lineas.is_empty():
		lineas.append("Sin progresión.")
	for t in lineas:
		var l := Label.new()
		l.text = t
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		problemas.add_child(l)
	return r


# --- inspector ---------------------------------------------------------------

func inspector(padre: VBoxContainer, n: Node) -> void:
	padre.add_child(HSeparator.new())
	var e = ed()
	var ref := Ids.leer(n)
	if n.has_method("_es_acceso_ree"):
		_titulo(padre, "ACCESO")
		var form = Formulario.new()
		padre.add_child(form)
		form.construir(servicio, "configurar_acceso", ["zona", "nombre", "coste"], {"zona": n.zona, "nombre": n.nombre, "coste": n.coste}, "Aplicar acceso")
		var campo := _campo_objetos(form, ", ".join(n.objetos))
		form.enviado.connect(func(_c, args):
			args["nodo"] = ref
			args["objetos"] = ids_de(campo.text)
			e._ejecutar("configurar_acceso", args))
		_nota(padre, "%d entradas. Se abren todas a la vez." % n.entradas().size())
		var nueva := Button.new()
		nueva.text = "Añadir entrada en el centro de la vista"
		nueva.pressed.connect(func(): crear_entrada(n))
		padre.add_child(nueva)
		for en in n.entradas():
			var b := Button.new()
			b.text = "· " + str(en.name)
			b.flat = true
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			var id_e := Ids.leer(en)
			b.pressed.connect(func(): e._ejecutar("seleccionar", {"nodos": [id_e]}))
			padre.add_child(b)
	elif n.has_method("_es_entrada_acceso_ree"):
		_titulo(padre, "ENTRADA")
		var a: Node = n.acceso()
		if a != null:
			_nota(padre, "Del acceso %s · %s. Gírala con el inspector de arriba (rotación Y) para cruzar el paso." % [a.zona, a.nombre])
		var form = Formulario.new()
		padre.add_child(form)
		form.construir(servicio, "configurar_entrada_acceso", ["tamano"], {"tamano": [n.tamano.x, n.tamano.y, n.tamano.z]}, "Aplicar tamaño")
		form.enviado.connect(func(_c, args):
			args["nodo"] = ref
			e._ejecutar("configurar_entrada_acceso", args))
		if a != null:
			var ir := Button.new()
			ir.text = "Seleccionar su acceso"
			var id_a := Ids.leer(a)
			ir.pressed.connect(func(): e._ejecutar("seleccionar", {"nodos": [id_a]}))
			padre.add_child(ir)
	elif n.has_method("_es_objeto_progresion_ree"):
		_titulo(padre, "OBJETO")
		_nota(padre, "El nodo está en el suelo; la pieza flota 1 m encima. Cambiar el id actualiza los accesos que lo piden.")
		var form = Formulario.new()
		padre.add_child(form)
		form.construir(servicio, "configurar_objeto_progresion", ["objeto", "nombre", "zona"], {"objeto": n.objeto, "nombre": n.nombre, "zona": n.zona}, "Aplicar objeto")
		form.enviado.connect(func(_c, args):
			args["nodo"] = ref
			e._ejecutar("configurar_objeto_progresion", args))
	elif n.has_method("_es_progresion_ree"):
		_nota(padre, "Parámetros en la pestaña Progresión.")
