@tool
extends VBoxContainer
## Panel del editor de niveles.
##
## Paridad con la IA por construccion: cada boton es una ACCION que solo
## construye los argumentos de un comando del registro y lo ejecuta con el
## mismo servicio que usa la API. `acciones()` y `args_de()` existen para que
## las pruebas comprueben esa paridad sin pulsar la interfaz. La consola se
## genera del registro, asi que cualquier comando nuevo esta tambien aqui.

const Ids := preload("res://addons/editor_nivel/nucleo/ids.gd")
const Filtros := preload("res://addons/editor_nivel/comandos/filtros.gd")

var servicio
var servidor
var _estado: Label
var _contenido: VBoxContainer
var _lista: OptionButton
var _descripcion: Label
var _args: TextEdit
var _registro: RichTextLabel
var _elementos: ItemList
var _distancia: SpinBox
var _vector: Array[SpinBox] = []
var _etapa: OptionButton
var _zona: LineEdit
## R4: tipo de zona y de mecanismo que crean los botones de la pestana Juego.
var _tipo_zona: OptionButton
var _tipo_mecanismo: OptionButton
## Criterio de seleccionar_similares (pestaña General).
var _criterio_similares: OptionButton
## Casillas de filtros por categoria (marcada = se ve), pestaña General.
var _filtros := {}
var _forma_elegir: OptionButton
var _modo_boton: CheckButton
## Modo elementos: vive en el servicio (comando modo_elementos) para que la
## IA y la persona lo vean y lo cambien igual.
var modo_elementos: bool:
	get:
		return servicio.modo_elementos.activo
var _acciones: Dictionary = {}
var _orden_acciones: Array[String] = []
var _refrescando := false


func configurar(s, srv) -> void:
	servicio = s
	servidor = srv
	servicio.ejecutado.connect(_al_ejecutar)
	_definir_acciones()
	_construir()


# --- acciones (lo unico que hacen los botones) ------------------------------

func _accion(id: String, texto: String, comando: String, args: Callable) -> void:
	_acciones[id] = {"texto": texto, "comando": comando, "args": args}
	_orden_acciones.append(id)


func _definir_acciones() -> void:
	_accion("caja_csg", "Caja CSG", "crear_csg", func(): return {"forma": "caja", "padre": _padre_seleccion()})
	_accion("cilindro_csg", "Cilindro CSG", "crear_csg", func(): return {"forma": "cilindro", "padre": _padre_seleccion()})
	_accion("asignar_ids", "Asignar IDs", "asignar_ids", func(): return {})
	# Visor -1 = el activo (el que tiene el raton o el primero visible).
	_accion("sol", "Sol desde camara", "sol_desde_camara", func(): return {"visor": -1})
	_accion("similares", "Seleccionar similares", "seleccionar_similares", func(): return {"criterio": _criterio_similares.get_item_text(_criterio_similares.selected) if _criterio_similares != null else "tipo"})
	_accion("deshacer", "Deshacer", "deshacer", func(): return {})
	_accion("rehacer", "Rehacer", "rehacer", func(): return {})
	_accion("guardar", "Guardar", "guardar", func(): return {})
	_accion("captura", "Captura", "captura", func(): return {})
	# Piezas
	_accion("pieza_caja", "Caja", "crear_pieza", func(): return {"forma": "caja", "padre": _padre_seleccion(), "posicion": _vec(), "etapa": _etapa_actual()})
	_accion("pieza_rampa", "Rampa", "crear_pieza", func(): return {"forma": "rampa", "padre": _padre_seleccion(), "posicion": _vec(), "etapa": _etapa_actual()})
	_accion("pieza_prisma", "Prisma 6", "crear_pieza", func(): return {"forma": "prisma", "lados": 6, "padre": _padre_seleccion(), "posicion": _vec(), "etapa": _etapa_actual()})
	_accion("convertir", "Convertir a pieza", "convertir_a_pieza", func(): return {"nodo": _ref_seleccion(), "etapa": _etapa_actual()})
	_accion("mover_caras_normal", "Mover caras (normal)", "mover_caras", func(): return {"nodo": _ref_pieza(), "caras": _sel("caras"), "distancia": _distancia_actual()})
	_accion("mover_caras_vector", "Mover caras (vector)", "mover_caras", func(): return {"nodo": _ref_pieza(), "caras": _sel("caras"), "desplazamiento": _vec()})
	_accion("extruir", "Extruir caras", "extruir_caras", func(): return {"nodo": _ref_pieza(), "caras": _sel("caras"), "distancia": _distancia_actual()})
	_accion("mover_vertices", "Mover vertices", "mover_vertices", func(): return {"nodo": _ref_pieza(), "vertices": _sel("vertices"), "desplazamiento": _vec()})
	_accion("soldar", "Soldar vertices", "soldar_vertices", func(): return {"nodo": _ref_pieza(), "vertices": _sel("vertices")})
	_accion("subdividir", "Subdividir arista", "subdividir_arista", func():
		var v := _sel("vertices")
		return {"nodo": _ref_pieza(), "a": v[0] if v.size() > 0 else -1, "b": v[1] if v.size() > 1 else -1})
	_accion("dividir", "Dividir cara", "dividir_cara", func():
		var v := _sel("vertices")
		var c := _sel("caras")
		return {"nodo": _ref_pieza(), "cara": c[0] if c.size() > 0 else -1, "a": v[0] if v.size() > 0 else -1, "b": v[1] if v.size() > 1 else -1})
	_accion("etapa", "Fijar etapa", "fijar_etapa", func(): return {"nodos": _refs_piezas(), "etapa": _etapa_actual()})
	_accion("quitar_seleccion", "Limpiar seleccion (Esc)", "deseleccionar_elementos", func(): return {})
	# Encaje entre piezas (R1). Sin nodos: usan la seleccion de elementos.
	_accion("encajar", "Encajar pieza (J)", "encajar_piezas", func(): return {})
	_accion("encajar_vertice", "Encajar solo vertice", "encajar_piezas", func(): return {"mover": "vertice"})
	_accion("fusionar", "Fusionar piezas (Ctrl+J)", "fusionar_piezas", func(): return {})
	_accion("alinear_suelo", "Alinear bases", "alinear_piezas", func(): return {"nodos": _refs_piezas(), "eje": "y", "modo": "min"})
	_accion("duplicar", "Duplicar", "duplicar_nodo", func(): return {"nodo": _ref_seleccion(), "desplazamiento": _vec()})
	_accion("posar", "Posar en suelo (Fin)", "posar_en_suelo", func(): return {})
	_accion("rejilla", "Ajustar a rejilla", "ajustar_a_rejilla", func(): return {"paso": _distancia_actual()})
	# Juego
	_accion("marcador_inicio", "Inicio aqui", "crear_marcador", func(): return {"tipo": "inicio", "posicion": _vec()})
	_accion("marcador_tienda", "Tienda aqui", "crear_marcador", func(): return {"tipo": "tienda", "posicion": _vec()})
	_accion("marcador_zona", "Zona aqui", "crear_marcador", func(): return {"tipo": "zona", "zona": _zona_actual(), "posicion": _vec()})
	_accion("marcador_aparicion", "Aparicion aqui", "crear_marcador", func(): return {"tipo": "aparicion", "zona": _zona_actual(), "posicion": _vec()})
	_accion("hornear", "Hornear navegacion", "hornear_navegacion", func(): return {})
	_accion("comprobar", "Comprobar nivel", "comprobar_nivel", func(): return {})
	_accion("jugar", "Jugar escena", "jugar_escena", func(): return {})
	# Zonas y mecanismos (R4). Posicion: el Vector XYZ (global), como los marcadores.
	_accion("crear_zona", "Crear zona", "crear_zona", func(): return {"tipo": _opcion(_tipo_zona, "evento"), "posicion": _vec(), "padre": _padre_seleccion()})
	# Dibujo en el visor (clic = punto, Intro = cerrar, Esc = cancelar) que al
	# cerrar crea una zona prismatica del tipo elegido; base = la Y del Vector.
	_accion("zona_contorno", "Dibujar zona (contorno)", "contorno", func(): return {"accion": "empezar", "crear": "zona", "tipo_zona": _opcion(_tipo_zona, "evento"), "base": _vec()[1], "altura": 3.0})
	_accion("crear_mecanismo", "Crear mecanismo", "crear_mecanismo", func(): return {"tipo": _opcion(_tipo_mecanismo, "puerta"), "posicion": _vec(), "padre": _padre_seleccion()})
	# De la seleccion, la zona o interruptor emite y el resto son sus destinos
	# (el orden de seleccion de Godot no esta garantizado).
	_accion("enlazar_destinos", "Enlazar seleccion (emisor -> resto)", "enlazar_destinos", func():
		var emisor := ""
		var destinos := []
		for n in servicio.contexto.seleccion():
			var ref := Ids.leer(n) if Ids.leer(n) != "" else str(servicio.contexto.raiz().get_path_to(n))
			if emisor == "" and "destinos" in n:
				emisor = ref
			else:
				destinos.append(ref)
		return {"emisor": emisor, "destinos": destinos, "accion": "anadir"})
	_accion("revisar_mecanismos", "Revisar zonas y mecanismos", "consultar_mecanismos", func(): return {})


func acciones() -> Array[String]:
	return _orden_acciones.duplicate()


func comando_de(id: String) -> String:
	return _acciones[id].comando


func args_de(id: String) -> Dictionary:
	return _acciones[id].args.call()


func activar(id: String) -> Dictionary:
	var a: Dictionary = _acciones[id]
	return await servicio.ejecutar(a.comando, a.args.call(), "ui")


# --- lectura del estado de la interfaz ---------------------------------------

func _vec() -> Array:
	if _vector.size() < 3:
		return [0, 0, 0]
	return [_vector[0].value, _vector[1].value, _vector[2].value]


func fijar_vector(v: Array) -> void:
	for i in 3:
		_vector[i].value = float(v[i])


func fijar_distancia(d: float) -> void:
	_distancia.value = d


func _distancia_actual() -> float:
	return _distancia.value if _distancia != null else 1.0


func _etapa_actual() -> String:
	return _etapa.get_item_text(_etapa.selected) if _etapa != null else "blockout"


func _opcion(o: OptionButton, defecto: String) -> String:
	return o.get_item_text(o.selected) if o != null and o.selected >= 0 else defecto


func _zona_actual() -> String:
	return _zona.text if _zona != null else ""


func _padre_seleccion() -> String:
	# Crear bajo el nodo seleccionado, como hace el editor al añadir hijos.
	var sel: Array = servicio.contexto.seleccion()
	if sel.size() == 1 and servicio.contexto.raiz() != null:
		var r: Node = servicio.contexto.raiz()
		if sel[0].has_method("_es_pieza_roca"):
			return "." if sel[0].get_parent() == r else str(r.get_path_to(sel[0].get_parent()))
		return "." if sel[0] == r else str(r.get_path_to(sel[0]))
	return "."


func _ref_seleccion() -> String:
	var sel: Array = servicio.contexto.seleccion()
	if sel.size() == 1:
		var id := Ids.leer(sel[0])
		return id if id != "" else str(servicio.contexto.raiz().get_path_to(sel[0]))
	return ""


func _pieza_actual() -> Node:
	var sel: Array = servicio.contexto.seleccion()
	if sel.size() == 1 and sel[0].has_method("_es_pieza_roca"):
		return sel[0]
	return null


func _ref_pieza() -> String:
	var p := _pieza_actual()
	return Ids.leer(p) if p != null else ""


func _refs_piezas() -> Array:
	var l := []
	for n in servicio.contexto.seleccion():
		if n.has_method("_es_pieza_roca"):
			l.append(Ids.leer(n))
	return l


func _sel(tipo: String) -> Array:
	var e: Dictionary = servicio.subseleccion.get(_ref_pieza(), {})
	return e.get(tipo, []).duplicate()


# --- construccion de la interfaz ---------------------------------------------

func _construir() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	# Todo va dentro de un ScrollContainer con altura minima pequena: el dock
	# comparte columna con el Inspector y, con 768-900 px de alto, un panel
	# alto empujaba el resto del editor fuera de la ventana.
	custom_minimum_size = Vector2(0, 0)
	var scroll := ScrollContainer.new()
	scroll.name = "Desplazamiento"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(0, 120)
	add_child(scroll)
	_contenido = VBoxContainer.new()
	_contenido.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_contenido)
	_estado = Label.new()
	_estado.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_contenido.add_child(_estado)
	var pestanas := TabContainer.new()
	pestanas.size_flags_vertical = Control.SIZE_FILL
	pestanas.custom_minimum_size = Vector2(0, 0)
	_contenido.add_child(pestanas)

	var general := VBoxContainer.new()
	general.name = "General"
	pestanas.add_child(general)
	_botones(general, ["caja_csg", "cilindro_csg", "asignar_ids", "deshacer", "rehacer", "guardar", "captura", "sol"])
	general.add_child(HSeparator.new())
	# Como «Select all matching sectors» de Turok: parte de lo seleccionado.
	var fila_sim := HBoxContainer.new()
	general.add_child(fila_sim)
	var sl := Label.new()
	sl.text = "Similares por"
	fila_sim.add_child(sl)
	_criterio_similares = OptionButton.new()
	for k in ["tipo", "material", "etapa", "tamano"]:
		_criterio_similares.add_item(k)
	_criterio_similares.tooltip_text = "tipo: mismo tipo de zona/mecanismo/llave, todas las piezas o misma prefab · material y etapa: piezas · tamano: piezas y zonas (1 cm)"
	fila_sim.add_child(_criterio_similares)
	_botones(general, ["similares"])
	general.add_child(HSeparator.new())
	# Filtros de Turok (p. 5): cada casilla es filtrar_categorias por el bus.
	var tf := Label.new()
	tf.text = "Ver (filtros por categoria)"
	general.add_child(tf)
	var flujo_f := HFlowContainer.new()
	general.add_child(flujo_f)
	for k in Filtros.CATEGORIAS:
		var cb := CheckBox.new()
		cb.text = k
		cb.button_pressed = true
		cb.tooltip_text = Filtros.DESCRIPCIONES[k]
		cb.toggled.connect(func(v): filtrar_categoria(k, v))
		_filtros[k] = cb
		flujo_f.add_child(cb)

	var pieza := VBoxContainer.new()
	pieza.name = "Pieza"
	pestanas.add_child(pieza)
	var fila_etapa := HBoxContainer.new()
	pieza.add_child(fila_etapa)
	var et := Label.new()
	et.text = "Etapa"
	fila_etapa.add_child(et)
	_etapa = OptionButton.new()
	for e in ["blockout", "simple", "detallada"]:
		_etapa.add_item(e)
	fila_etapa.add_child(_etapa)
	_botones(pieza, ["pieza_caja", "pieza_rampa", "pieza_prisma", "convertir", "etapa"])
	pieza.add_child(HSeparator.new())
	var modo := CheckButton.new()
	modo.text = "Modo elementos (clic en el visor)"
	modo.toggled.connect(func(v): servicio.ejecutar("modo_elementos", {"activo": v, "elige": "vertices" if _forma_elegir.selected == 1 else "caras"}, "ui"))
	_modo_boton = modo
	pieza.add_child(modo)
	_forma_elegir = OptionButton.new()
	_forma_elegir.add_item("Clic elige caras")
	_forma_elegir.add_item("Clic elige vertices")
	pieza.add_child(_forma_elegir)
	_elementos = ItemList.new()
	_elementos.select_mode = ItemList.SELECT_MULTI
	_elementos.custom_minimum_size = Vector2(0, 90)
	_elementos.multi_selected.connect(func(_i, _s): _elementos_elegidos())
	pieza.add_child(_elementos)
	var fila := HBoxContainer.new()
	pieza.add_child(fila)
	var dl := Label.new()
	dl.text = "Distancia"
	fila.add_child(dl)
	_distancia = _spin(1.0)
	fila.add_child(_distancia)
	var fila_v := HBoxContainer.new()
	pieza.add_child(fila_v)
	var vl := Label.new()
	vl.text = "Vector XYZ"
	fila_v.add_child(vl)
	for i in 3:
		var sp := _spin(0.0)
		_vector.append(sp)
		fila_v.add_child(sp)
	_botones(pieza, ["mover_caras_normal", "mover_caras_vector", "extruir", "mover_vertices", "soldar", "subdividir", "dividir", "quitar_seleccion"])
	var titulo_encaje := Label.new()
	titulo_encaje.text = "Entre piezas: elige un vertice, Mayus+clic en el destino de otra pieza"
	titulo_encaje.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pieza.add_child(titulo_encaje)
	_botones(pieza, ["encajar", "encajar_vertice", "fusionar", "alinear_suelo", "duplicar", "posar", "rejilla"])

	var juego := VBoxContainer.new()
	juego.name = "Juego"
	pestanas.add_child(juego)
	var fz := HBoxContainer.new()
	juego.add_child(fz)
	var zl := Label.new()
	zl.text = "Zona"
	fz.add_child(zl)
	_zona = LineEdit.new()
	_zona.text = "01"
	_zona.custom_minimum_size = Vector2(60, 0)
	fz.add_child(_zona)
	var nota := Label.new()
	nota.text = "Los marcadores usan el Vector XYZ de la pestaña Pieza (global)."
	nota.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	juego.add_child(nota)
	_botones(juego, ["marcador_inicio", "marcador_tienda", "marcador_zona", "marcador_aparicion", "hornear", "comprobar", "jugar"])
	juego.add_child(HSeparator.new())
	var tz := Label.new()
	tz.text = "Zonas y mecanismos (en el Vector XYZ)"
	juego.add_child(tz)
	_tipo_zona = OptionButton.new()
	for t in ["muerte", "danio", "checkpoint", "teletransporte", "ambiente", "secreto", "restringida", "evento", "fin_nivel"]:
		_tipo_zona.add_item(t)
	_tipo_zona.selected = 7
	juego.add_child(_tipo_zona)
	_botones(juego, ["crear_zona", "zona_contorno"])
	_tipo_mecanismo = OptionButton.new()
	for t in ["puerta", "plataforma", "interruptor", "llave"]:
		_tipo_mecanismo.add_item(t)
	juego.add_child(_tipo_mecanismo)
	_botones(juego, ["crear_mecanismo", "enlazar_destinos", "revisar_mecanismos"])
	var nota_r4 := Label.new()
	nota_r4.text = "Parametros (danio, recorrido, cerradura...) en el Inspector. Al seleccionar un emisor el visor dibuja lineas a sus destinos."
	nota_r4.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	juego.add_child(nota_r4)

	var consola := VBoxContainer.new()
	consola.name = "Consola"
	pestanas.add_child(consola)
	var titulo := Label.new()
	titulo.text = "Comandos (los mismos que la API)"
	consola.add_child(titulo)
	_lista = OptionButton.new()
	for n in servicio.nombres():
		_lista.add_item(n)
	_lista.item_selected.connect(_al_elegir)
	consola.add_child(_lista)
	_descripcion = Label.new()
	_descripcion.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	consola.add_child(_descripcion)
	_args = TextEdit.new()
	_args.custom_minimum_size = Vector2(0, 80)
	consola.add_child(_args)
	var b := Button.new()
	b.text = "Ejecutar"
	b.pressed.connect(_ejecutar_consola)
	consola.add_child(b)

	_registro = RichTextLabel.new()
	_registro.fit_content = false
	_registro.custom_minimum_size = Vector2(0, 90)
	_registro.scroll_following = true
	_registro.selection_enabled = true
	_contenido.add_child(_registro)
	_al_elegir(0)
	refrescar_estado()


func _spin(valor: float) -> SpinBox:
	var sp := SpinBox.new()
	sp.min_value = -10000
	sp.max_value = 10000
	sp.step = 0.05
	sp.value = valor
	sp.custom_minimum_size = Vector2(70, 0)
	return sp


func _botones(padre: Control, ids: Array) -> void:
	var flujo := HFlowContainer.new()
	padre.add_child(flujo)
	for id in ids:
		var b := Button.new()
		b.text = _acciones[id].texto
		b.tooltip_text = "Comando: " + _acciones[id].comando
		b.pressed.connect(func(): activar(id))
		flujo.add_child(b)


## Clic en el visor (lo llama el plugin). Pasa por el comando, como la IA.
func elegir_en_visor(pieza: Node, eleccion: Dictionary, anadir: bool) -> void:
	var args := {"nodo": Ids.leer(pieza), "anadir": anadir}
	if servicio.modo_elementos.elige == "vertices":
		args["vertices"] = [eleccion.vertice]
	else:
		args["caras"] = [eleccion.cara]
	await servicio.ejecutar("seleccionar_elementos", args, "ui")


func _elementos_elegidos() -> void:
	if _refrescando:
		return
	var p := _pieza_actual()
	if p == null:
		return
	var vs := []
	var cs := []
	for i in _elementos.get_selected_items():
		var m: Dictionary = _elementos.get_item_metadata(i)
		if m.tipo == "cara":
			cs.append(m.id)
		else:
			vs.append(m.id)
	await servicio.ejecutar("seleccionar_elementos", {"nodo": Ids.leer(p), "vertices": vs, "caras": cs}, "ui")


func _refrescar_elementos() -> void:
	if _elementos == null:
		return
	var p := _pieza_actual()
	_refrescando = true
	_elementos.clear()
	if p != null and p.datos != null:
		var e: Dictionary = servicio.subseleccion.get(Ids.leer(p), {})
		for i in p.datos.caras.size():
			var id: int = p.datos.ids_caras[i]
			var k := _elementos.add_item("Cara %d (%d v)" % [id, p.datos.caras[i].size()])
			_elementos.set_item_metadata(k, {"tipo": "cara", "id": id})
			if id in e.get("caras", []):
				_elementos.select(k, false)
		for i in p.datos.vertices.size():
			var id: int = p.datos.ids_vertices[i]
			var v: Vector3 = p.datos.vertices[i]
			var k := _elementos.add_item("Vertice %d (%.2f, %.2f, %.2f)" % [id, v.x, v.y, v.z])
			_elementos.set_item_metadata(k, {"tipo": "vertice", "id": id})
			if id in e.get("vertices", []):
				_elementos.select(k, false)
	_refrescando = false


func _al_elegir(indice: int) -> void:
	if indice < 0 or _lista == null:
		return
	var d: Dictionary = servicio.describir(_lista.get_item_text(indice))
	_descripcion.text = d.descripcion
	var ejemplo := {}
	for k in d.esquema.properties:
		var p: Dictionary = d.esquema.properties[k]
		if p.has("default"):
			ejemplo[k] = p.default
		elif k in d.esquema.get("required", []):
			ejemplo[k] = null
	_args.text = JSON.stringify(ejemplo, "  ")


func _ejecutar_consola() -> void:
	var nombre := _lista.get_item_text(_lista.selected)
	var a: Variant = JSON.parse_string(_args.text) if _args.text.strip_edges() != "" else {}
	if not (a is Dictionary):
		_registro.append_text("[color=red]Los argumentos no son un objeto JSON.[/color]\n")
		return
	await servicio.ejecutar(nombre, a, "ui")


func _al_ejecutar(origen: String, nombre: String, _a: Dictionary, r: Dictionary) -> void:
	_refrescar_elementos()
	if nombre == "modo_elementos" and _modo_boton != null:
		_modo_boton.set_pressed_no_signal(servicio.modo_elementos.activo)
		_forma_elegir.selected = 1 if servicio.modo_elementos.elige == "vertices" else 0
	if _registro == null:
		return
	var color := "green" if r.get("ok", false) else "red"
	var linea := "[color=gray][%s][/color] [color=%s]%s[/color]" % [origen, color, nombre]
	if not r.get("ok", false) and not r.get("errores", []).is_empty():
		linea += ": " + str(r.errores[0].mensaje)
	elif r.has("resultado") and r.resultado is Dictionary and r.resultado.has("id"):
		linea += " → " + str(r.resultado.get("nombre", r.resultado.id))
	elif nombre == "captura" and r.get("ok", false):
		linea += " → " + str(r.resultado.ruta)
	elif nombre == "comprobar_nivel" and r.get("ok", false):
		linea += " → " + ("correcto" if r.resultado.correcto else "; ".join(r.resultado.problemas))
	_registro.append_text(linea + "\n")


## Casilla de filtro: el mismo comando que la IA (un paso de deshacer).
func filtrar_categoria(k: String, visible: bool) -> Dictionary:
	var r: Dictionary = await servicio.ejecutar("filtrar_categorias", {"mostrar" if visible else "ocultar": [k]}, "ui")
	_refrescar_filtros()
	return r


## Las casillas siguen al estado real (deshacer, mostrar_todo, la IA). Se lee
## con la funcion estatica y no con el bus: un comando cada segundo
## descartaria la vista previa del manipulador.
func _refrescar_filtros() -> void:
	if _filtros.is_empty():
		return
	var e := Filtros.estado(servicio.contexto.raiz())
	for k in _filtros:
		_filtros[k].set_pressed_no_signal(not e[k].filtrada)
		# Sin nada que ocultar ni que recuperar (vacia o todo con el ojo
		# cerrado a mano) la casilla no haria nada.
		_filtros[k].disabled = e[k].visibles == 0 and e[k].ocultos_ree == 0
		_filtros[k].text = "%s (%d)" % [k, e[k].total]


func refrescar_estado() -> void:
	_refrescar_filtros()
	if _estado == null:
		return
	var escena: String = servicio.contexto.ruta_escena()
	var p := _pieza_actual()
	var extra := ""
	if p != null and p.datos != null:
		extra = "\nPieza %s · %s · %d v / %d caras" % [p.name, p.datos.etapa, p.datos.vertices.size(), p.datos.caras.size()]
	_estado.text = "API 127.0.0.1:%d · clientes %d\nEscena: %s%s" % [servidor.puerto, servidor.conectados, escena if escena != "" else "(ninguna)", extra]


## El plugin avisa cuando cambia la seleccion del editor.
func seleccion_cambiada() -> void:
	_refrescar_elementos()
	refrescar_estado()
