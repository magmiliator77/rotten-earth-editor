@tool
extends RefCounted
## Indice id -> nodo, para no recorrer el arbol entero en cada referencia.
##
## Con las 233 piezas del nivel 1 cada comando resolvia sus referencias con
## una busqueda recursiva. El indice guarda referencias debiles y valida cada
## acierto (el nodo sigue vivo, en la escena y con ese id); ante un fallo se
## reconstruye una vez. Asi no hace falta enterarse de cada cambio del arbol,
## incluidos los que hace la persona con las herramientas nativas de Godot.
##
## Ctrl+D en el editor copia los metadatos, y con ellos el id: el indice
## detecta los duplicados para que asignar_ids los repare.

const Ids := preload("res://addons/editor_nivel/nucleo/ids.gd")

var _raiz_ref: WeakRef = null
var _mapa: Dictionary = {}  # id -> WeakRef
var duplicados: Dictionary = {}  # id -> numero de nodos que lo comparten
var reconstrucciones := 0


func buscar(raiz: Node, id: String) -> Node:
	if raiz == null or id == "":
		return null
	if _raiz_ref == null or _raiz_ref.get_ref() != raiz:
		reconstruir(raiz)
	var n := _valido(raiz, id)
	if n != null:
		return n
	reconstruir(raiz)
	return _valido(raiz, id)


func _valido(raiz: Node, id: String) -> Node:
	var ref: WeakRef = _mapa.get(id)
	if ref == null:
		return null
	var n: Node = ref.get_ref()
	if n == null or not is_instance_valid(n) or Ids.leer(n) != id:
		return null
	if n != raiz and not raiz.is_ancestor_of(n):
		return null
	return n


func reconstruir(raiz: Node) -> void:
	reconstrucciones += 1
	_raiz_ref = weakref(raiz)
	_mapa.clear()
	duplicados.clear()
	_recorrer(raiz)


func _recorrer(n: Node) -> void:
	var id := Ids.leer(n)
	if id != "":
		if _mapa.has(id):
			duplicados[id] = duplicados.get(id, 1) + 1
		else:
			_mapa[id] = weakref(n)
	for h in n.get_children():
		_recorrer(h)


## Igual que Ids.resolver, pero con el indice.
func resolver(raiz: Node, ref: Variant) -> Node:
	if raiz == null or ref == null:
		return null
	if ref is Dictionary:
		if ref.has("id") and str(ref.id) != "":
			return buscar(raiz, str(ref.id))
		if ref.has("ruta"):
			return _dentro(raiz, Ids.resolver_ruta(raiz, str(ref.ruta)))
		if ref.has("nodo"):
			return buscar(raiz, str(ref.nodo))
		return null
	var texto := str(ref)
	var n := buscar(raiz, texto)
	if n != null:
		return n
	return _dentro(raiz, Ids.resolver_ruta(raiz, texto))


## Una ruta como "../.." no debe salir de la escena editada.
static func _dentro(raiz: Node, n: Node) -> Node:
	if n == null or (n != raiz and not raiz.is_ancestor_of(n)):
		return null
	return n
