@tool
extends RefCounted
## Filtros por categoria: el «ocultar mallas / niebla / sectores / actores» de
## Turok (manual, p. 5) para todo lo que coloca REE. Ocultar una categoria es
## lo mismo que ocultar_nodos sobre sus nodos: visible=false con la marca
## ree_oculto, un paso de deshacer, se guarda (como el ojo del arbol de
## Godot), mostrar_todo lo recupera y comprobar_nivel avisa si queda algo.
##
## Cada nodo de la escena activa cae en una categoria (CATEGORIAS) o en
## ninguna. Se clasifica el nodo mas alto que tiene categoria y no se baja a
## sus hijos: la pieza de una puerta es parte del mecanismo, no de «piezas».
## Los nodos sin categoria (grupos Node3D o Node organizadores) se recorren
## por dentro y no se ocultan; las instancias de prefab sin categoria propia
## son «prefabs» enteras.

const Ids := preload("res://addons/editor_nivel/nucleo/ids.gd")
const META_OCULTO := &"ree_oculto"

const CATEGORIAS := ["piezas", "zonas", "mecanismos", "interactivos", "marcadores", "luces", "mallas", "prefabs"]
const DESCRIPCIONES := {
	"piezas": "PiezaRoca (fuera de mecanismos y prefabs)",
	"zonas": "zonas de juego (muerte, danio, checkpoint...)",
	"mecanismos": "puertas y plataformas",
	"interactivos": "interruptores y llaves",
	"marcadores": "Marker3D: inicio, tienda, zonas, apariciones",
	"luces": "Light3D",
	"mallas": "mallas y CSG que no son piezas (atrezo, importado)",
	"prefabs": "instancias de escena sin categoria propia",
}

var _servicio: WeakRef
var s: Object:
	get:
		return _servicio.get_ref()


func _init(servicio) -> void:
	_servicio = weakref(servicio)


func registrar() -> void:
	var lista := {"tipo": "lista", "defecto": [], "descripcion": "Categorias: %s." % ", ".join(CATEGORIAS)}
	s.registrar("filtrar_categorias", {
		"descripcion": "Oculta o muestra categorias enteras en la escena activa, como los filtros de Turok: %s. Es ocultar_nodos sobre sus nodos (un paso de deshacer, se guarda; mostrar_todo lo recupera). Mostrar solo recupera lo que oculto REE, no el ojo puesto a mano." % "; ".join(CATEGORIAS.map(func(k): return "%s = %s" % [k, DESCRIPCIONES[k]])),
		"args": {"ocultar": lista, "mostrar": lista.duplicate()},
		"escribe": true,
	}, _filtrar)
	s.registrar("consultar_filtros", {
		"descripcion": "Por categoria: total de nodos, visibles (su propio visible), ocultos_ree (los oculto REE: mostrar los recupera), ocultos_otros (ojo cerrado a mano: mostrar los respeta) y filtrada (no queda ninguno visible y hay alguno que REE puede recuperar). Un padre oculto no cuenta: se mira el visible de cada nodo.",
	}, _consultar)


static func categoria(n: Node) -> String:
	if n.has_method("_es_zona_ree"):
		return "zonas"
	if n.has_method("_es_mecanismo_ree"):
		return "mecanismos"
	if n.has_method("_es_interruptor_ree") or n.has_method("_es_llave_ree"):
		return "interactivos"
	if n.has_method("_es_pieza_roca"):
		return "piezas"
	if n is Marker3D:
		return "marcadores"
	if n is Light3D:
		return "luces"
	if n is GeometryInstance3D:
		return "mallas"
	return ""


## {categoria: [nodos]} de la escena activa.
static func clasificar(raiz: Node) -> Dictionary:
	var res := {}
	for k in CATEGORIAS:
		res[k] = []
	if raiz == null:
		return res
	var pila: Array = raiz.get_children()
	while not pila.is_empty():
		var n: Node = pila.pop_front()
		if n.has_meta(&"editor_nivel_derivado"):
			continue
		# Un Node organizador no tiene visible, pero sus hijos 3D si (antes
		# se saltaba entero y sus piezas no contaban; revision de Codex).
		var k := categoria(n) if n is Node3D else ""
		if k == "" and n.scene_file_path != "":
			# Una instancia: sus hijos son de la prefab, no se entra.
			k = "prefabs" if n is Node3D else ""
			if k == "":
				continue
		if k != "":
			res[k].append(n)
			continue
		for h in n.get_children():
			pila.append(h)
	return res


static func estado(raiz: Node) -> Dictionary:
	var c := clasificar(raiz)
	var res := {}
	for k in CATEGORIAS:
		var por_ree := 0
		var otros := 0
		var visibles := 0
		for n in c[k]:
			if n.visible:
				visibles += 1
			elif n.has_meta(META_OCULTO):
				por_ree += 1
			else:
				otros += 1
		# filtrada = no queda nada que ocultar y hay algo que REE puede
		# recuperar. Con B oculta a mano y A filtrada la casilla queda
		# desmarcada y marcarla recupera A (antes exigia que REE hubiera
		# ocultado todas y la casilla se volvia a marcar sola).
		res[k] = {"total": c[k].size(), "visibles": visibles, "ocultos_ree": por_ree, "ocultos_otros": otros, "filtrada": visibles == 0 and por_ree > 0}
	return res


func _consultar(_a: Dictionary, _tx) -> Dictionary:
	if s.contexto.raiz() == null:
		return _err("sin_escena", "No hay escena abierta.")
	return {"categorias": estado(s.contexto.raiz())}


func _filtrar(a: Dictionary, tx) -> Dictionary:
	var raiz: Node = s.contexto.raiz()
	if raiz == null:
		return _err("sin_escena", "No hay escena abierta.")
	var ocultar: Array = a.ocultar
	var mostrar: Array = a.mostrar
	for k in ocultar + mostrar:
		if not str(k) in CATEGORIAS:
			return _err("valor_invalido", "Categoria desconocida '%s'. Validas: %s." % [k, ", ".join(CATEGORIAS)])
	for k in ocultar:
		if k in mostrar:
			return _err("valor_invalido", "La categoria '%s' esta a la vez en ocultar y en mostrar." % k)
	if ocultar.is_empty() and mostrar.is_empty():
		return _err("sin_cambios_pedidos", "Indica categorias en ocultar o en mostrar (consultar_filtros da el estado).")
	var c := clasificar(raiz)
	var ocultos := []
	var mostrados := []
	for k in ocultar:
		for n in c[k]:
			if n.visible:
				tx.propiedad(n, "visible", false)
				tx.meta(n, META_OCULTO, true)
				ocultos.append(Ids.leer(n))
	for k in mostrar:
		for n in c[k]:
			# Solo lo que oculto REE: un ojo cerrado a mano se respeta.
			if n.has_meta(META_OCULTO):
				tx.propiedad(n, "visible", true)
				tx.meta(n, META_OCULTO, null)
				mostrados.append(Ids.leer(n))
	# El estado tras aplicar lo da consultar_filtros (la transaccion aun no
	# se ha ejecutado aqui).
	return {"ocultos": ocultos, "mostrados": mostrados}


func _err(codigo: String, mensaje: String, extra: Dictionary = {}) -> Dictionary:
	var e := {"codigo": codigo, "mensaje": mensaje}
	e.merge(extra)
	return {"error": e}
