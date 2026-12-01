@tool
extends Node3D
## Progresion REE (bloque 3 del nivel 1): la partida del mapa hecho con REE,
## con la misma conducta que pruebas/nivel_1/nivel.gd + progresion.gd, pero
## leida de nodos editables en vez de constantes del codigo:
##
## - Objetos/* (ObjetoProgresionREE): se recogen con E a menos de
##   `alcance_interaccion` m y con linea de vista (mascara 1).
## - Accesos/* (AccesoREE): cada uno cierra una zona con sus entradas; se
##   abre con E junto a una entrada si se llevan sus objetos y se pagan sus
##   puntos. Abrir rehornea la navegacion.
## - Oleadas: scripts/oleadas.gd con este nodo como generador. Los puntos de
##   matar caminantes son la moneda de los accesos. Los enemigos salen de los
##   marcadores Apariciones/* con los filtros del original.
##
## El jugador lo coloca ArranqueREE en Puntos/Inicio; aqui solo se le da el
## arma inicial. En autoria (editor de Godot o app REE) no hace nada.
##
## Los scripts del juego (oleadas, precalentar, enemigos) se cargan por ruta
## al jugar: la app REE no los lleva y este archivo tiene que poder cargarse
## alli para editarlo.

const Autoria := preload("res://addons/editor_nivel/nucleo/autoria.gd")
const Estado := preload("res://addons/editor_nivel/juego/estado_nivel.gd")

@export var nombre_nivel := "NIVEL 1"
## Arma que recibe el jugador al empezar (vacio = desarmado).
@export var arma_inicial := "c19"
@export var oleadas_automaticas := true
@export_range(1, 50, 1) var enemigos_base := 6
@export_range(0.0, 10.0, 0.5) var incremento := 2.0
@export_range(1, 40, 1) var maximo_a_la_vez := 12
@export var alcance_interaccion := 6.0
## Las apariciones mas cerca del jugador que esto no se usan.
@export var distancia_minima_aparicion := 20.0

const OLEADAS := "res://scripts/oleadas.gd"
const PRECALENTAR := "res://scripts/precalentar_combate.gd"
const ENEMIGO := "res://escenas/enemigos/ZombiCivil.tscn"
const FUENTE := "res://fuentes/BarlowCondensed-SemiBold.ttf"

var escena: Node3D
var jugador: CharacterBody3D
var navegacion: NavigationRegion3D
var oleadas: Node
## La navegacion esta al dia (como nivel.lista del original).
var lista := false
var preparando_combate := false
var inventario: Dictionary = {}
var abiertas: Dictionary = {}
## [{id, nombre, nodo}] y [{zona, nodo, acceso}], como el original.
var piezas: Array[Dictionary] = []
var puertas: Array[Dictionary] = []
var accesos: Dictionary = {}
var aviso := ""
var _horneando := false
var _pendiente := false
var _ayuda: Label


func _es_progresion_ree() -> bool:
	return true


func objetos_nodo() -> Node:
	return get_node_or_null("Objetos")


func accesos_nodo() -> Node:
	return get_node_or_null("Accesos")


func _enter_tree() -> void:
	if Autoria.activa():
		return
	# Como nivel.gd::_enter_tree: el mapa de navegacion con la celda de la
	# malla del nivel, o Godot descarta la region.
	var e := Estado._escena_de(self)
	var nav := e.get_node_or_null("Navegacion") as NavigationRegion3D if e != null else null
	if nav != null and nav.navigation_mesh != null:
		var mapa := get_world_3d().navigation_map
		NavigationServer3D.map_set_cell_size(mapa, nav.navigation_mesh.cell_size)
		NavigationServer3D.map_set_cell_height(mapa, nav.navigation_mesh.cell_height)
		NavigationServer3D.map_set_merge_rasterizer_cell_scale(mapa, 0.01)


func _ready() -> void:
	if Autoria.activa():
		return
	_arrancar.call_deferred()


func _arrancar() -> void:
	escena = Estado._escena_de(self) as Node3D
	for i in 600:
		jugador = get_tree().get_first_node_in_group("jugador") as CharacterBody3D
		if jugador != null and jugador.is_node_ready():
			break
		await get_tree().process_frame
	if jugador == null:
		push_error("ProgresionREE: no aparecio el jugador (falta ArranqueREE o Puntos/Inicio).")
		return
	if arma_inicial != "" and jugador.has_method("coger_arma"):
		jugador.coger_arma(arma_inicial)
	navegacion = escena.get_node_or_null("Navegacion") as NavigationRegion3D
	if navegacion == null or navegacion.navigation_mesh == null:
		push_error("ProgresionREE: el mapa no tiene Navegacion horneada.")
		return
	navegacion.navigation_mesh = navegacion.navigation_mesh.duplicate(true)
	# Region sincrona: con iteraciones asincronas (por defecto en 4.7) el mapa
	# puede subir de iteracion antes de integrar la malla nueva, y una ruta
	# consultada justo despues de abrir o cerrar atraviesa los cierres.
	NavigationServer3D.region_set_use_async_iterations(navegacion.get_rid(), false)
	_montar_hud()
	oleadas = load(OLEADAS).new()
	oleadas.name = "Oleadas"
	oleadas.generador = NodePath("..")
	oleadas.automatico = false
	oleadas.enemigos_base = enemigos_base
	oleadas.incremento = incremento
	oleadas.maximo_a_la_vez = maximo_a_la_vez
	add_child(oleadas)
	_recoger_nodos()
	var inicio := escena.get_node_or_null("Puntos/Inicio") as Node3D
	var punto := inicio.global_position if inicio != null else jugador.global_position
	for intento in 240:
		await get_tree().physics_frame
		await get_tree().process_frame
		var mapa := navegacion.get_navigation_map()
		if NavigationServer3D.map_get_iteration_id(mapa) > 0 and NavigationServer3D.map_get_closest_point_owner(mapa, punto).is_valid():
			lista = true
			await actualizar_navegacion()
			lista = false
			preparando_combate = true
			jugador.set_physics_process(false)
			if ResourceLoader.exists(PRECALENTAR):
				await load(PRECALENTAR).preparar(escena)
			jugador.set_physics_process(true)
			lista = true
			preparando_combate = false
			Estado.de(self)._suceso("progresion_lista", {"objetos": piezas.size(), "accesos": accesos.size()})
			if oleadas_automaticas and "--inspeccion" not in OS.get_cmdline_user_args():
				oleadas.automatico = true
				oleadas.empezar_oleada()
			return
	push_error("ProgresionREE: no se sincronizo la navegacion del nivel")


func _recoger_nodos() -> void:
	piezas.clear()
	puertas.clear()
	accesos.clear()
	var o := objetos_nodo()
	if o != null:
		for n in o.get_children():
			if n.has_method("_es_objeto_progresion_ree"):
				piezas.append({"id": str(n.objeto), "nombre": str(n.nombre), "nodo": n})
	var a := accesos_nodo()
	if a != null:
		for n in a.get_children():
			if not n.has_method("_es_acceso_ree"):
				continue
			accesos[str(n.zona)] = n
			for e in n.entradas():
				puertas.append({"zona": str(n.zona), "nodo": e, "acceso": n})


func _montar_hud() -> void:
	var interfaz := CanvasLayer.new()
	interfaz.name = "HudProgresion"
	add_child(interfaz)
	_ayuda = Label.new()
	if ResourceLoader.exists(FUENTE):
		_ayuda.add_theme_font_override("font", load(FUENTE))
	_ayuda.add_theme_font_size_override("font_size", 22)
	_ayuda.add_theme_color_override("font_outline_color", Color.BLACK)
	_ayuda.add_theme_constant_override("outline_size", 5)
	interfaz.add_child(_ayuda)


func _process(_delta: float) -> void:
	if _ayuda == null or jugador == null:
		return
	_ayuda.position = Vector2(20, get_viewport().get_visible_rect().size.y - 78)
	var texto_ayuda := nombre_nivel + " · " + zona_cercana() + "\n"
	texto_ayuda += "E interactuar · Encuentra piezas o gana puntos matando caminantes" if lista else "Actualizando caminos..."
	texto_ayuda += "\n" + texto()
	_ayuda.text = "Preparando combate..." if preparando_combate else texto_ayuda


## Marcador Puntos/Zxx mas cercano al jugador (el original usaba la
## metadata de zonas; los marcadores son lo que el autor edita en REE).
func zona_cercana() -> String:
	var puntos := escena.get_node_or_null("Puntos") if escena != null else null
	var mejor := ""
	var distancia := INF
	if puntos != null:
		for p in puntos.get_children():
			if p is Node3D and str(p.name).begins_with("Z"):
				var d: float = (p as Node3D).global_position.distance_to(jugador.global_position)
				if d < distancia:
					distancia = d
					mejor = str(p.name)
	return mejor


func _unhandled_key_input(evento: InputEvent) -> void:
	if Autoria.activa() or jugador == null:
		return
	if evento is InputEventKey and evento.pressed and not evento.echo and evento.keycode == KEY_E:
		interactuar()


# --- reglas (las del original) ----------------------------------------------

func faltantes(zona: String) -> Array[String]:
	var lista_faltan: Array[String] = []
	for id in accesos[zona].objetos:
		if not inventario.has(id):
			# Un requisito cuyo objeto se borro o nunca existio sigue bloqueando:
			# si no, la puerta se abriria gratis y el juego contradiria a
			# «Comprobar progresion», que la marca como inalcanzable.
			var nombre := String(id)
			for p in piezas:
				if p.id == id:
					nombre = String(p.nombre)
					break
			lista_faltan.append(nombre)
	return lista_faltan


func abrir(zona: String) -> bool:
	if abiertas.has(zona):
		return true
	if not accesos.has(zona):
		return false
	var faltan := faltantes(zona)
	if not faltan.is_empty():
		aviso = "Falta: " + ", ".join(faltan)
		return false
	var a: Node = accesos[zona]
	var coste := int(a.coste)
	if coste > 0 and not oleadas.gastar_puntos(coste):
		aviso = "Necesitas %d puntos de caminantes" % coste
		return false
	abiertas[zona] = true
	a.abrir()
	aviso = String(a.nombre) + ": abierto"
	Estado.de(self)._suceso("acceso_abierto", {"zona": zona, "coste": coste, "objetos": Array(a.objetos)})
	actualizar_navegacion()
	return true


func recoger(id: String) -> bool:
	if inventario.has(id):
		return false
	for p in piezas:
		if p.id == id:
			inventario[id] = true
			p.nodo.recoger()
			aviso = "Recogido: " + String(p.nombre)
			Estado.de(self)._suceso("objeto_recogido", {"objeto": id})
			return true
	return false


func cercano() -> Dictionary:
	var pos: Vector3 = jugador.position
	var mejor: Dictionary = {}
	var distancia := alcance_interaccion
	for p in piezas:
		if inventario.has(p.id):
			continue
		var d: float = pos.distance_to(p.nodo.punto_interaccion())
		if d < distancia and visible_desde_jugador(p.nodo.punto_interaccion()):
			distancia = d
			mejor = {"tipo": "pieza", "id": p.id, "texto": "E · Recoger " + String(p.nombre)}
	for puerta in puertas:
		if abiertas.has(puerta.zona):
			continue
		# El original medía al punto del recorrido, 2 m bajo el centro del bloque.
		var d: float = pos.distance_to(puerta.nodo.global_position - Vector3.UP * 2)
		if d < distancia:
			distancia = d
			var a: Node = puerta.acceso
			var t := String(a.nombre)
			var faltan := faltantes(puerta.zona)
			t += " · %d puntos" % int(a.coste) if int(a.coste) > 0 else " · " + (", ".join(faltan) if not faltan.is_empty() else "Piezas completas")
			mejor = {"tipo": "puerta", "id": puerta.zona, "texto": "E · " + t}
	return mejor


func visible_desde_jugador(destino: Vector3) -> bool:
	return get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(jugador.position + Vector3.UP * 2.3, destino, 1)).is_empty()


func interactuar() -> void:
	var objetivo := cercano()
	if objetivo.is_empty():
		return
	if objetivo.tipo == "pieza":
		recoger(objetivo.id)
	else:
		abrir(objetivo.id)


func texto() -> String:
	var objetivo := cercano()
	var puntos := int(oleadas.puntos) if oleadas != null else 0
	return (String(objetivo.texto) if not objetivo.is_empty() else aviso) + " · Puntos: %d · Piezas: %d/%d" % [puntos, inventario.size(), piezas.size()]


## Rehorneado con las entradas cerradas: la fuente es toda la escena (la
## region de la copia se horneo desde la raiz, no desde sus hijos), con la
## misma malla y mascara que el horneado de autoria.
func actualizar_navegacion() -> void:
	if _horneando:
		_pendiente = true
		return
	_horneando = true
	lista = false
	var mapa: RID = navegacion.get_navigation_map()
	await get_tree().physics_frame
	# Malla NUEVA en cada horneado: hornear en el hilo sobre la que usa la
	# region la modifica mientras el mapa la lee (rutas que cruzan cierres y
	# «not expect to not find the most reachable polygons»).
	var nav: NavigationMesh = navegacion.navigation_mesh.duplicate()
	nav.clear()
	var fuente := NavigationMeshSourceGeometryData3D.new()
	NavigationServer3D.parse_source_geometry_data(nav, fuente, escena)
	var hecho := [false]
	NavigationServer3D.bake_from_source_geometry_data_async(nav, fuente, func(): hecho[0] = true)
	while not hecho[0]:
		await get_tree().process_frame
	navegacion.navigation_mesh = nav
	# La iteracion se lee DESPUES de poner la malla: leida antes del
	# horneado, cualquier sincronizacion durante el (la carga inicial de la
	# region, p. ej.) la superaba y se daba por integrada una malla que aun
	# no lo estaba. Con la region sincrona, la siguiente iteracion ya la lleva.
	var anterior := NavigationServer3D.map_get_iteration_id(mapa)
	NavigationServer3D.map_force_update(mapa)
	# Por tiempo, no por frames: el original esperaba 240 frames con 2 ms de
	# pausa, y sin pausa (o con frames rapidos) se agotaban antes de que el
	# mapa sincronizara, dando por buena la navegacion vieja sin cierres.
	var limite := Time.get_ticks_msec() + 30000
	while NavigationServer3D.map_get_iteration_id(mapa) <= anterior and Time.get_ticks_msec() < limite:
		await get_tree().physics_frame
		await get_tree().process_frame
	if NavigationServer3D.map_get_iteration_id(mapa) <= anterior:
		push_warning("ProgresionREE: la navegacion no se sincronizo en 30 s")
	lista = true
	_horneando = false
	if _pendiente:
		_pendiente = false
		actualizar_navegacion()


# --- generador de oleadas (bosque_blockout.gd + filtro de nivel.gd) ---------

func _salidas() -> Array:
	var a := escena.get_node_or_null("Apariciones")
	if a == null:
		return []
	return a.get_children().filter(func(n): return n is Node3D and not n.has_method("_es_aparicion_ree"))


func candidatos_aparicion() -> Array[Vector3]:
	var candidatos: Array[Vector3] = []
	if not lista:
		return candidatos
	var espacio := get_world_3d().direct_space_state
	var consulta := PhysicsShapeQueryParameters3D.new()
	var capsula := CapsuleShape3D.new()
	capsula.radius = 1
	capsula.height = 3.75
	consulta.shape = capsula
	consulta.collision_mask = 1
	var mapa := navegacion.get_navigation_map()
	for salida in _salidas():
		var pos: Vector3 = salida.global_position
		if pos.distance_to(jugador.global_position) < distancia_minima_aparicion:
			continue
		if NavigationServer3D.map_get_closest_point(mapa, pos).distance_to(pos) > 0.6:
			continue
		consulta.transform.origin = pos + Vector3.UP * 1.915
		if not espacio.intersect_shape(consulta, 1).is_empty():
			continue
		var rayo := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 2, jugador.global_position + Vector3.UP * 2, 1)
		if espacio.intersect_ray(rayo).is_empty():
			continue
		var ocupada := false
		for enemigo in get_tree().get_nodes_in_group("enemigos"):
			if int(enemigo.get("vida")) > 0 and enemigo.global_position.distance_to(pos) < 3:
				ocupada = true
		if ocupada:
			continue
		# nivel.gd: solo salidas con ruta hasta el jugador (no tras un acceso cerrado).
		var ruta := NavigationServer3D.map_get_path(mapa, pos, jugador.position, true)
		if not ruta.is_empty() and ruta[-1].distance_to(jugador.position) < 2:
			candidatos.append(pos)
	candidatos.sort_custom(func(a: Vector3, b: Vector3): return a.distance_squared_to(jugador.global_position) < b.distance_squared_to(jugador.global_position))
	return candidatos


func generar(alternativa: PackedScene = null) -> Node3D:
	var candidatos := candidatos_aparicion()
	if candidatos.is_empty():
		return null
	var e: PackedScene = alternativa if alternativa != null else load(ENEMIGO)
	var enemigo: Node3D = e.instantiate()
	enemigo.position = candidatos.slice(0, mini(3, candidatos.size())).pick_random() + Vector3.UP * 0.12
	escena.add_child(enemigo)
	enemigo.set("alertado", true)
	return enemigo
