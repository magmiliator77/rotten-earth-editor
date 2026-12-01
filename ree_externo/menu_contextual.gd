extends RefCounted
## Menu del clic derecho en el visor (peticion del usuario, 30/11/2026).
##
## Un clic derecho sin navegar sobre un elemento lo selecciona y ofrece sus
## propiedades y acciones; sobre cualquier superficie ofrece ademas colocar
## alli el inicio del jugador, un enemigo o una pieza. Solo aparecen las
## acciones que aplican al tipo y al estado del elemento.
##
## El catalogo es el mismo para la persona y para la IA: consultar_acciones
## devuelve esta lista, y cada accion trae las ordenes del bus que ejecuta.
## Las interactivas (mover, escalar, orientar, enlazar) abren en la UI un modo
## con el raton; por API sus ordenes llevan el valor que falta como
## «<posicion>», «<escala>», «<giro>» o «<destino>», a sustituir por la IA.

const Estilo := preload("res://ree_externo/estilo.gd")
const JuegoUI := preload("res://ree_externo/juego_ui.gd")
const ColocarUI := preload("res://ree_externo/colocar_ui.gd")

const ID_BASE := 100
const ID_SEPARADOR := 9000

var _editor: WeakRef
var menu: PopupMenu
## Acciones mostradas ahora, en el orden de sus ids en el menu.
var mostradas := []
## Punto de la superficie donde se abrio, para «colocar aqui».
var punto: Variant = null


func _init(editor) -> void:
	_editor = weakref(editor)


func ed():
	return _editor.get_ref()


func montar() -> void:
	menu = PopupMenu.new()
	menu.name = "MenuContextual"
	menu.id_pressed.connect(func(id): elegir(id - ID_BASE))
	ed().add_child(menu)


## Catalogo de acciones para un nodo (puede ser null) y un punto del mapa.
func acciones(n: Node, p: Variant) -> Array:
	var e = ed()
	var lista := []
	var raiz: Node = e.contexto.raiz()
	if raiz == null: return lista
	if n != null and n != raiz and n is Node3D:
		var ref: String = e._referencia(n)
		var sel := ["seleccionar", {"nodos": [ref]}]
		var pieza: bool = n.has_method("_es_pieza_roca")
		var modelo: bool = not pieza and (n is MeshInstance3D or n.has_meta("origen_glb"))
		var clase: String = JuegoUI.clase(n)
		lista.append(_accion("propiedades", "Propiedades…", "", "propiedades", [sel, ["mostrar_herramienta", {"herramienta": "Propiedades"}]]))
		lista.append(_accion("mover", "Mover", "G", "mover", [["transformar_nodo", {"nodo": ref, "posicion": "<posicion>", "espacio": "global"}]], "mover"))
		if e._escalable(n):
			lista.append(_accion("escalar", "Escalar", "R", "maximizar", [["transformar_nodo", {"nodo": ref, "escala": "<escala>"}]], "escalar"))
		if ColocarUI.es_orientable(n):
			lista.append(_accion("orientar", "Orientar", "", "rehacer", [["transformar_nodo", {"nodo": ref, "rotacion_grados": [n.rotation_degrees.x, "<giro>", n.rotation_degrees.z]}]], "orientar"))
		if clase == "interruptor" or (clase == "zona" and str(n.tipo) in JuegoUI.EMISORES_ZONA):
			lista.append(_accion("enlazar", "Enlazar destino…", "", "enlaces", [["enlazar_destinos", {"emisor": ref, "destinos": ["<destino>"], "accion": "anadir"}]], "enlazar"))
		if pieza:
			lista.append(_accion("caras", "Editar caras", "1", "caja", [sel, ["modo_elementos", {"activo": true, "elige": "caras"}], ["mostrar_herramienta", {"herramienta": "Geometría"}]]))
			lista.append(_accion("vertices", "Editar vértices", "2", "caja", [sel, ["modo_elementos", {"activo": true, "elige": "vertices"}], ["mostrar_herramienta", {"herramienta": "Geometría"}]]))
			lista.append(_accion("material", "Material…", "", "material", [sel, ["mostrar_herramienta", {"herramienta": "Materiales"}]]))
		# El inicio es unico (crear_marcador lo mueve): duplicarlo no tiene sentido.
		if not ColocarUI._es_inicio(n) and (pieza or modelo or clase != "" or n is Light3D):
			lista.append(_accion("duplicar", "Duplicar al lado", "", "nuevo", [["duplicar_nodo", {"nodo": ref, "desplazamiento": _lado(n)}]]))
		lista.append(_accion("enfocar", "Enfocar", "F", "centrar", [sel, ["vista", {"modo": "enfocar"}]]))
		lista.append(_accion("eliminar", "Eliminar", "Supr", "borrar", [["eliminar_nodo", {"nodo": ref}]]))
	if p != null:
		var v: Vector3 = p
		var pos := [snappedf(v.x, 0.001), snappedf(v.y, 0.001), snappedf(v.z, 0.001)]
		var hay_inicio: bool = raiz.get_node_or_null("Puntos/Inicio") != null
		lista.append(_accion("colocar_inicio", ("Mover" if hay_inicio else "Colocar") + " inicio del jugador aquí", "", "actor", [["crear_marcador", {"tipo": "inicio", "posicion": pos}]]))
		var codigo := _codigo_enemigo()
		if codigo != "":
			lista.append(_accion("colocar_enemigo", "Colocar enemigo aquí (%s)" % codigo, "", "enemigo", [["crear_enemigo", {"codigo": codigo, "posicion": pos}]]))
		for forma in ["caja", "suelo", "muro", "rampa"]:
			lista.append(_accion("crear_" + forma, "Crear %s aquí" % forma, "", forma, [["crear_pieza", e._args_pieza(forma, v)]]))
	return lista


func _accion(id: String, etiqueta: String, atajo: String, icono: String, ordenes: Array, interactiva := "") -> Dictionary:
	var d := {"id": id, "etiqueta": etiqueta, "atajo": atajo, "icono": icono, "ordenes": ordenes.map(func(o): return {"comando": o[0], "args": o[1]})}
	if interactiva != "": d["interactiva"] = interactiva
	return d


## Desplazamiento de «duplicar al lado»: el ancho de la caja en X, redondeado
## al paso de la rejilla.
func _lado(n: Node) -> Array:
	var e = ed()
	var local: Variant = e._caja_local(n)
	var ancho := 1.0
	if local != null:
		ancho = ((n as Node3D).global_transform * (local as AABB)).size.x
	ancho = maxf(e._paso, ceilf(ancho / e._paso) * e._paso)
	return [ancho, 0, 0]


## Enemigo elegido en la herramienta Enemigos (catalogo del juego).
func _codigo_enemigo() -> String:
	var e = ed()
	if e.entorno == null or e.entorno.enemigo == null: return ""
	var c: Dictionary = e.entorno.enemigo._controles.get("codigo", {})
	if c.is_empty(): return ""
	return str(c.valores[c.control.selected])


## Abre el menu en la posicion del visor. Si hay elemento bajo el cursor lo
## selecciona antes, como en el resto del editor.
func abrir(raton: Vector2) -> void:
	var e = ed()
	if e.contexto.raiz() == null: return
	var golpe: Dictionary = e._golpe_pieza(raton)
	var n: Node = golpe.get("nodo")
	if n == e.contexto.raiz(): n = null
	punto = e.colocar.punto_en(raton)
	if n != null and n != e.seleccion:
		await e._ejecutar("seleccionar", {"nodos": [e._referencia(n)]})
	mostradas = acciones(n, punto)
	menu.clear()
	var titulo: String = str(n.name) if n != null else "Mapa"
	# Ids de accion desde ID_BASE: los separadores no deben compartirlos.
	menu.add_separator(titulo, ID_SEPARADOR)
	var colocar := false
	for i in mostradas.size():
		var a: Dictionary = mostradas[i]
		if a.id.begins_with("colocar_") and not colocar:
			colocar = true
			menu.add_separator("Aquí", ID_SEPARADOR + 1)
		var texto: String = a.etiqueta + ("\t" + a.atajo if a.atajo != "" else "")
		menu.add_icon_item(Estilo.icono(a.icono), texto, ID_BASE + i)
		var idx := menu.get_item_index(ID_BASE + i)
		menu.set_item_icon_max_width(idx, 16)
		menu.set_item_tooltip(idx, "Atajo: " + a.atajo if a.atajo != "" else "")
	var pantalla := Vector2i(e._contenedor.get_screen_position() + raton)
	# Un clic derecho con el menu abierto lo cierra (clic fuera) en este mismo
	# frame; abrirlo a la vez hacia que Godot lo volviera a cerrar en el
	# siguiente. Se abre un frame despues.
	if menu.visible: menu.hide()
	await e.get_tree().process_frame
	menu.reset_size()
	menu.popup(Rect2i(pantalla, Vector2i.ZERO))


## Cierra el menu y olvida sus acciones (cambio de mapa).
func cerrar() -> void:
	mostradas = []
	punto = null
	if menu != null and menu.visible: menu.hide()


## Ejecuta la accion elegida. Las interactivas empiezan su modo con el raton.
func elegir(indice: int) -> void:
	if indice < 0 or indice >= mostradas.size(): return
	var e = ed()
	var a: Dictionary = mostradas[indice]
	match a.get("interactiva", ""):
		"mover": e._iniciar_movimiento()
		"escalar": e._iniciar_escala()
		"orientar": e.colocar.empezar("orientar", "", e.seleccion)
		"enlazar":
			e.juego.enlazando = e._referencia(e.seleccion)
			e.estado.text = "ENLAZAR  ·  Pulsa el destino en el visor o en la lista de elementos  ·  Esc: cancelar"
			e._inspector()
		_:
			var ultimo := {}
			for o in a.ordenes:
				ultimo = await e._ejecutar(o.comando, o.args)
				if not ultimo.get("ok", false): return
			# Lo creado o copiado queda seleccionado, igual que con los botones.
			if a.id.begins_with("crear_") or a.id == "colocar_enemigo" or a.id == "colocar_inicio" or a.id == "duplicar":
				var id := str(ultimo.get("resultado", {}).get("id", ""))
				if id != "": await e._ejecutar("seleccionar", {"nodos": [id]})
