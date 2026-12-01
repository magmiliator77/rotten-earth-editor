extends Node
## Estado de juego de un nivel hecho con REE (R4): llaves recogidas, secretos
## encontrados, ultimo checkpoint y fin de nivel.
##
## Uno por escena, creado al primer uso bajo la escena actual (no hace falta
## autoload ni tocar project.godot). Las zonas y mecanismos solo hablan con el
## a traves de estas funciones, y todo lo que pasa sale por la senal `suceso`:
## es el punto donde el registro de partida (backend) recogera los datos.
##
## Los enlaces entre emisores y destinos son ids persistentes (editor_nivel_id),
## los mismos que usa el editor: renombrar o mover un nodo no los rompe.

signal suceso(tipo: String, datos: Dictionary)
signal llave_recogida(llave: String)
signal secreto_encontrado(id: String, total: int)
signal nivel_terminado(datos: Dictionary)

const NOMBRE := "EstadoNivelREE"
const RUTA := "res://addons/editor_nivel/juego/estado_nivel.gd"
const META_ID := &"editor_nivel_id"

var llaves: Array[String] = []
var secretos: Array[String] = []
var terminado := false
var ultimo_checkpoint := ""
## Ultimo aviso para la interfaz (p. ej. "Necesitas la llave roja").
var aviso := ""


## El estado del nivel en el que esta `nodo` (lo crea si falta).
static func de(nodo: Node) -> Node:
	var arbol := nodo.get_tree()
	var raiz: Node = arbol.current_scene if arbol.current_scene != null else _escena_de(nodo)
	var e := raiz.get_node_or_null(NOMBRE)
	if e == null:
		e = load(RUTA).new()
		e.name = NOMBRE
		raiz.add_child(e)
	return e


## Sin current_scene (pruebas que montan la escena a mano): el ancestro mas
## alto bajo la raiz del arbol.
static func _escena_de(nodo: Node) -> Node:
	var n := nodo
	while n.get_parent() != null and n.get_parent() != nodo.get_tree().root:
		n = n.get_parent()
	return n


## Busca por id persistente desde la escena del nivel.
func buscar(id: String) -> Node:
	return _buscar_en(get_parent(), id)


static func _buscar_en(n: Node, id: String) -> Node:
	if id == "" or n == null:
		return null
	if n.has_meta(META_ID) and str(n.get_meta(META_ID)) == id:
		return n
	for h in n.get_children():
		var r := _buscar_en(h, id)
		if r != null:
			return r
	return null


## Activa los destinos de un emisor (zona evento, interruptor). Devuelve
## cuantos se activaron.
func activar(emisor: Node, destinos: PackedStringArray) -> int:
	var n := 0
	for id in destinos:
		var d = buscar(id)
		if d != null and d.has_method("activar"):
			if d.activar(emisor):
				n += 1
	_suceso("activar", {"emisor": _id(emisor), "destinos": Array(destinos), "activados": n})
	return n


func recoger_llave(llave: String) -> void:
	if not llave in llaves:
		llaves.append(llave)
	llave_recogida.emit(llave)
	_suceso("llave", {"llave": llave})


func tiene_llave(llave: String) -> bool:
	return llave == "" or llave in llaves


func encontrar_secreto(id: String) -> void:
	if id in secretos:
		return
	secretos.append(id)
	secreto_encontrado.emit(id, secretos.size())
	_suceso("secreto", {"id": id, "total": secretos.size()})


func checkpoint(id: String, jugador: Node, punto: Vector3) -> void:
	ultimo_checkpoint = id
	# El jugador del juego reaparece en posicion_inicial (jugador_prueba.gd::_morir).
	if "posicion_inicial" in jugador:
		jugador.set("posicion_inicial", punto)
	_suceso("checkpoint", {"id": id, "punto": [punto.x, punto.y, punto.z]})


func terminar(emisor: Node, escena_siguiente: String) -> void:
	if terminado:
		return
	terminado = true
	var datos := {"emisor": _id(emisor), "llaves": llaves.duplicate(), "secretos": secretos.size(), "escena_siguiente": escena_siguiente}
	nivel_terminado.emit(datos)
	_suceso("fin_nivel", datos)
	if escena_siguiente != "":
		cambiar_escena.call_deferred(escena_siguiente)


## Zonas de ambiente activas por Environment: {env: {base, zonas, tween}}.
var _ambientes := {}
const TRANSICION_NIEBLA := 0.6


func entrar_ambiente(zona: Node, env: Environment) -> void:
	if not _ambientes.has(env):
		_ambientes[env] = {"base": {"fog_enabled": env.fog_enabled, "fog_light_color": env.fog_light_color, "fog_density": env.fog_density}, "zonas": [], "tween": null}
	var e: Dictionary = _ambientes[env]
	e.zonas.erase(zona)
	e.zonas.append(zona)
	_aplicar_niebla(env)


func salir_ambiente(zona: Node, env: Environment) -> void:
	if not _ambientes.has(env):
		return
	_ambientes[env].zonas.erase(zona)
	_aplicar_niebla(env)


## Una sola transicion por Environment: la anterior se cancela, asi una
## entrada o salida rapida nunca deja aplicada una niebla vieja.
func _aplicar_niebla(env: Environment) -> void:
	var e: Dictionary = _ambientes[env]
	e.zonas = e.zonas.filter(func(z): return is_instance_valid(z))
	if e.tween != null:
		e.tween.kill()
	# Al ritmo de la fisica, como las puertas: mismo resultado sea cual sea
	# la frecuencia de dibujo.
	var t := create_tween().set_parallel().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	e.tween = t
	if e.zonas.is_empty():
		var base: Dictionary = e.base
		t.tween_property(env, "fog_light_color", base.fog_light_color, TRANSICION_NIEBLA)
		t.tween_property(env, "fog_density", base.fog_density, TRANSICION_NIEBLA)
		t.chain().tween_callback(func():
			env.fog_enabled = base.fog_enabled
			_ambientes.erase(env))
	else:
		var z: Node = e.zonas.back()
		env.fog_enabled = true
		t.tween_property(env, "fog_light_color", z.color_niebla, TRANSICION_NIEBLA)
		t.tween_property(env, "fog_density", z.densidad_niebla, TRANSICION_NIEBLA)


func avisar(texto: String) -> void:
	aviso = texto
	_suceso("aviso", {"texto": texto})


func cambiar_escena(ruta: String) -> void:
	_suceso("cambio_escena", {"ruta": ruta})
	if ResourceLoader.exists(ruta):
		get_tree().change_scene_to_file(ruta)
	else:
		push_warning("REE: no existe la escena destino %s" % ruta)


func _suceso(tipo: String, datos: Dictionary) -> void:
	suceso.emit(tipo, datos)
	# Registro de depuracion del juego (autoload Trucos), si existe.
	var trucos := get_tree().root.get_node_or_null("Trucos")
	if trucos != null and trucos.has_method("evento"):
		trucos.evento("ree_" + tipo, datos)


static func _id(n: Node) -> String:
	return str(n.get_meta(META_ID)) if n != null and n.has_meta(META_ID) else ""
