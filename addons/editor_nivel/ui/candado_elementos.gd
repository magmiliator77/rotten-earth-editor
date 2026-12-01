@tool
extends RefCounted
## Oculta el gizmo nativo de Godot mientras se editan vertices o caras.
##
## En modo elementos el gizmo de mover/girar/escalar de Godot tapaba las
## flechas REE (revision de Codex 27/11). Godot 4.7.2 no dibuja ese gizmo en
## un nodo con el candado del editor (_edit_lock_), comprobado con capturas
## del visor. Asi que, con el modo elementos activo, las piezas seleccionadas
## llevan ese candado y se quita al salir del modo o cambiar la seleccion.
##
## Es un estado de la interfaz, no de la escena: no pasa por el historial,
## y la marca ree_candado_temporal distingue este candado del que pone el
## usuario (que nunca se toca) y del de los enlaces (ree_candado, que manda:
## si una pieza se enlaza mientras esta bloqueada aqui, el candado queda para
## el enlace). Antes de guardar se quita (EditorPlugin._apply_changes) y se
## vuelve a poner en el siguiente frame.

const CANDADO := &"_edit_lock_"
const CANDADO_REE := &"ree_candado"
const MARCA := &"ree_candado_temporal"

var _puestos: Array[Node] = []
var _suspendido := false


## Deja el candado justo en `piezas` (o en ninguna si la lista esta vacia).
func sincronizar(piezas: Array) -> void:
	if _suspendido:
		piezas = []
	for n in _puestos.duplicate():
		if not is_instance_valid(n) or not n in piezas:
			_quitar(n)
	for n in piezas:
		if not is_instance_valid(n):
			continue
		# Una copia (Ctrl+D) nace con el candado y la marca de su original:
		# se adopta para que se quite como los demas.
		if n.has_meta(MARCA) and not n in _puestos:
			_puestos.append(n)
		# Tambien se repone si un enlace se quedo el candado y luego se deshizo.
		if not n.has_meta(CANDADO):
			n.set_meta(CANDADO, true)
			n.set_meta(MARCA, true)
			if not n in _puestos:
				_puestos.append(n)
			# Godot recalcula el gizmo al cambiar la seleccion o el candado
			# desde su menu; aqui se le avisa como lo haria ese menu.
			n.notify_property_list_changed()


func quitar_todos() -> void:
	for n in _puestos.duplicate():
		_quitar(n)


## Antes de guardar: ningun candado temporal entra en el .tscn. Ademas de
## los puestos, se recorren las escenas que se van a guardar: una copia hecha
## con Ctrl+D (o un hijo duplicado) lleva la marca sin estar en _puestos, y
## el barrido de cada segundo puede no haber pasado aun.
func suspender(raices: Array = []) -> void:
	_suspendido = true
	quitar_todos()
	for r in raices:
		if r is Node and is_instance_valid(r):
			limpiar_huerfanos(r)


func reanudar() -> void:
	_suspendido = false


## Red de seguridad: una marca que no esta en _puestos (p. ej. Ctrl+D sobre
## una pieza bloqueada, o un deshacer que la devolvio) se limpia.
func limpiar_huerfanos(raiz: Node) -> void:
	if raiz == null:
		return
	var pila: Array[Node] = [raiz]
	while not pila.is_empty():
		var n: Node = pila.pop_back()
		if n.has_meta(MARCA) and not n in _puestos:
			_puestos.append(n)
			_quitar(n)
		pila.append_array(n.get_children())


func puestos() -> Array:
	return _puestos.filter(func(n): return is_instance_valid(n))


func _quitar(n: Node) -> void:
	_puestos.erase(n)
	if not is_instance_valid(n):
		return
	if n.has_meta(MARCA):
		n.remove_meta(MARCA)
		# Si mientras tanto se enlazo, el candado es ya del enlace.
		if not n.has_meta(CANDADO_REE) and n.has_meta(CANDADO):
			n.remove_meta(CANDADO)
		n.notify_property_list_changed()
