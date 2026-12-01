@tool
extends RefCounted
## Registro de una operacion (o un lote) para poder deshacerla.
##
## Los comandos aplican sus efectos al momento, porque el siguiente comando de
## un lote necesita ver el resultado del anterior (crear y luego mover el mismo
## nodo). Mientras, aqui se anota como rehacer y como deshacer cada paso.
## Al terminar, el contexto registra todo como UNA accion de UndoRedo sin
## volver a ejecutarla; si algo falla, se revierte sin dejar rastro.

const Ids := preload("res://addons/editor_nivel/nucleo/ids.gd")

## Cada elemento: [objeto, metodo, argumentos].
var hacer: Array = []
## Grupos de pasos de deshacer. Los grupos se deshacen del ultimo al primero,
## pero dentro de un grupo se respeta el orden (anadir el hijo antes de
## devolverle el propietario).
var grupos_deshacer: Array = []
var refs_hacer: Array = []
var refs_deshacer: Array = []
var cambios: Array = []


func vacia() -> bool:
	return hacer.is_empty()


## Deshacer en el orden correcto, listo para registrarse en UndoRedo.
func pasos_deshacer() -> Array:
	var pasos := []
	for i in range(grupos_deshacer.size() - 1, -1, -1):
		pasos.append_array(grupos_deshacer[i])
	return pasos


func revertir() -> void:
	for paso in pasos_deshacer():
		_llamar(paso)
	# Los nodos creados que se han revertido ya no estan en el arbol: liberarlos.
	for obj in refs_hacer:
		if obj is Node and is_instance_valid(obj) and not obj.is_inside_tree() and obj.get_parent() == null:
			obj.queue_free()
	hacer.clear()
	grupos_deshacer.clear()
	refs_hacer.clear()
	refs_deshacer.clear()
	cambios.clear()


func propiedad(obj: Object, nombre: String, valor: Variant) -> void:
	var antes: Variant = obj.get(nombre)
	obj.set(nombre, valor)
	hacer.append([obj, "set", [nombre, valor]])
	grupos_deshacer.append([[obj, "set", [nombre, antes]]])


func meta(nodo: Node, clave: StringName, valor: Variant) -> void:
	var tenia := nodo.has_meta(clave)
	var antes: Variant = nodo.get_meta(clave) if tenia else null
	nodo.set_meta(clave, valor)
	hacer.append([nodo, "set_meta", [clave, valor]])
	if tenia:
		grupos_deshacer.append([[nodo, "set_meta", [clave, antes]]])
	else:
		grupos_deshacer.append([[nodo, "remove_meta", [clave]]])


## referenciar=false cuando el nodo ya existia (reparentar): UndoRedo libera
## los objetos referenciados al descartar historial, y liberaria un nodo vivo.
func crear_nodo(padre: Node, nodo: Node, propietario: Node, referenciar := true) -> void:
	padre.add_child(nodo, true)
	var pasos := [[padre, "add_child", [nodo, true]]]
	for n in _con_descendientes(nodo):
		n.owner = propietario
		pasos.append([n, "set_owner", [propietario]])
	hacer.append_array(pasos)
	grupos_deshacer.append([[padre, "remove_child", [nodo]]])
	if referenciar:
		refs_hacer.append(nodo)


func eliminar_nodo(nodo: Node, referenciar := true) -> void:
	var padre := nodo.get_parent()
	var indice := nodo.get_index()
	# Al sacar un nodo del arbol Godot borra los propietarios que quedan fuera:
	# hay que anotarlos antes para devolverlos al deshacer.
	var propietarios := []
	for n in _con_descendientes(nodo):
		propietarios.append([n, n.owner])
	padre.remove_child(nodo)
	hacer.append([padre, "remove_child", [nodo]])
	var grupo := [[padre, "add_child", [nodo, true]], [padre, "move_child", [nodo, indice]]]
	for par in propietarios:
		if par[1] != null:
			grupo.append([par[0], "set_owner", [par[1]]])
	grupos_deshacer.append(grupo)
	if referenciar:
		refs_deshacer.append(nodo)


func mover_hijo(padre: Node, nodo: Node, indice: int) -> void:
	var antes := nodo.get_index()
	padre.move_child(nodo, indice)
	hacer.append([padre, "move_child", [nodo, indice]])
	grupos_deshacer.append([[padre, "move_child", [nodo, antes]]])


func anotar(tipo: String, nodo: Node, raiz: Node, extra: Dictionary = {}) -> void:
	var c := {"tipo": tipo, "id": Ids.leer(nodo), "ruta": Ids.ruta(nodo, raiz), "clase": nodo.get_class()}
	c.merge(extra)
	cambios.append(c)


static func _llamar(paso: Array) -> void:
	var obj: Object = paso[0]
	if is_instance_valid(obj):
		obj.callv(paso[1], paso[2])


## Los hijos derivados (malla y colision de PiezaRoca) se excluyen: si
## recibieran propietario se guardarian en el .tscn y se duplicarian al cargar.
static func _con_descendientes(nodo: Node) -> Array:
	var lista := [nodo]
	for h in nodo.get_children():
		if not h.has_meta(&"editor_nivel_derivado"):
			lista.append_array(_con_descendientes(h))
	return lista
