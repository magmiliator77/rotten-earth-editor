@tool
extends RefCounted
## Contexto sin interfaz: el mismo servicio, ejecutado desde un script de
## SceneTree (`godot --headless --script ...`). Sirve para lotes, pruebas
## automaticas y para que la IA trabaje con el editor cerrado.
##
## Limites reales: no hay render (sin capturas) ni seleccion del editor; la
## seleccion se simula para que los comandos se comporten igual.

const Bloqueo := preload("res://addons/editor_nivel/nucleo/bloqueo.gd")

var arbol: SceneTree
var _raiz: Node = null
var _ruta := ""
var _deshacer := UndoRedo.new()
var _seleccion: Array = []
var _sin_guardar := false


func _init(tree: SceneTree) -> void:
	arbol = tree


func modo() -> String:
	return "headless"


func capacidades() -> Dictionary:
	return {"render": false, "seleccion_editor": false, "editor_abierto": false, "jugar": false}


func raiz() -> Node:
	return _raiz


func ruta_escena() -> String:
	return _ruta


func sin_guardar() -> bool:
	return _sin_guardar


## Unico escritor: si el editor tiene abierta esta escena, aqui no se escribe.
func motivo_solo_lectura() -> String:
	if _raiz == null:
		return "No hay escena abierta. Usa abrir_escena o nueva_escena."
	if Bloqueo.escena_abierta_en_editor(_ruta):
		return "La escena %s esta abierta en el editor de Godot: modificala a traves de el (servidor del editor) o cierrala primero." % _ruta
	return ""


func abrir_escena(ruta: String) -> Dictionary:
	if not ResourceLoader.exists(ruta):
		return {"error": {"codigo": "no_existe", "mensaje": "No existe %s" % ruta}}
	var paquete := ResourceLoader.load(ruta, "", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	if paquete == null:
		return {"error": {"codigo": "no_es_escena", "mensaje": "%s no es una escena." % ruta}}
	_cerrar()
	_raiz = paquete.instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE)
	arbol.root.add_child(_raiz)
	_ruta = ruta
	_deshacer.clear_history()
	_seleccion.clear()
	_sin_guardar = false
	return {"ruta": ruta}


func nueva_escena(ruta: String, raiz_nueva: Node) -> Dictionary:
	if Bloqueo.escena_abierta_en_editor(ruta):
		raiz_nueva.free()
		return {"error": {"codigo": "solo_lectura", "mensaje": "El destino esta abierto en el editor: %s" % ruta}}
	_cerrar()
	_raiz = raiz_nueva
	arbol.root.add_child(_raiz)
	_ruta = ruta
	_deshacer.clear_history()
	_seleccion.clear()
	var e := guardar()
	if e.has("error"):
		return e
	return {"ruta": ruta}


func guardar() -> Dictionary:
	if _raiz == null:
		return {"error": {"codigo": "sin_escena", "mensaje": "No hay escena abierta."}}
	var bloqueo := motivo_solo_lectura()
	if bloqueo != "":
		return {"error": {"codigo": "solo_lectura", "mensaje": bloqueo}}
	var paquete := PackedScene.new()
	var err := paquete.pack(_raiz)
	if err != OK:
		return {"error": {"codigo": "empaquetar", "mensaje": "PackedScene.pack fallo: %s" % error_string(err)}}
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_ruta.get_base_dir()))
	# Conservar el uid si la escena ya tenia uno; si no, crearlo. Sin uid,
	# instanciar esta escena desde otra se resuelve a medias (trampa de CLAUDE.md).
	# Se lee de la cabecera: sin editor la cache de uids no esta al dia.
	var uid := uid_de_archivo(_ruta)
	err = ResourceSaver.save(paquete, _ruta)
	if err != OK:
		return {"error": {"codigo": "guardar", "mensaje": "ResourceSaver.save fallo: %s" % error_string(err)}}
	if not FileAccess.get_file_as_string(_ruta).begins_with("[gd_scene format=3 uid="):
		if uid == ResourceUID.INVALID_ID:
			uid = ResourceUID.create_id()
		ResourceSaver.set_uid(_ruta, uid)
	_sin_guardar = false
	return {"ruta": _ruta}


static func uid_de_archivo(ruta: String) -> int:
	if not FileAccess.file_exists(ruta):
		return ResourceUID.INVALID_ID
	var f := FileAccess.open(ruta, FileAccess.READ)
	var cabecera := f.get_line()
	f.close()
	var re := RegEx.create_from_string('uid="(uid://[a-z0-9]+)"')
	var m := re.search(cabecera)
	return ResourceUID.text_to_id(m.get_string(1)) if m != null else ResourceUID.INVALID_ID


func seleccion() -> Array:
	_seleccion = _seleccion.filter(func(n): return is_instance_valid(n) and n.is_inside_tree())
	return _seleccion.duplicate()


func fijar_seleccion(nodos: Array) -> void:
	_seleccion = nodos.duplicate()


func registrar_accion(nombre: String, tx) -> void:
	_deshacer.create_action(nombre)
	for paso in tx.hacer:
		_anadir(_deshacer, "add_do_method", paso)
	for paso in tx.pasos_deshacer():
		_anadir(_deshacer, "add_undo_method", paso)
	for r in tx.refs_hacer:
		_deshacer.add_do_reference(r)
	for r in tx.refs_deshacer:
		_deshacer.add_undo_reference(r)
	_deshacer.commit_action(false)
	_sin_guardar = true


static func _anadir(ur: Object, metodo: String, paso: Array) -> void:
	# El UndoRedo normal recibe un Callable (el del editor, objeto + metodo).
	ur.call(metodo, Callable(paso[0], StringName(paso[1])).bindv(paso[2]))


func deshacer() -> Dictionary:
	if not _deshacer.has_undo():
		return {"error": {"codigo": "nada_que_deshacer", "mensaje": "No hay acciones que deshacer."}}
	var nombre := _deshacer.get_current_action_name()
	_deshacer.undo()
	_sin_guardar = true
	return {"deshecho": nombre}


func rehacer() -> Dictionary:
	if not _deshacer.has_redo():
		return {"error": {"codigo": "nada_que_rehacer", "mensaje": "No hay acciones que rehacer."}}
	_deshacer.redo()
	_sin_guardar = true
	return {"rehecho": _deshacer.get_current_action_name()}


func historial() -> Dictionary:
	return {"puede_deshacer": _deshacer.has_undo(), "puede_rehacer": _deshacer.has_redo(), "version": _deshacer.get_version()}


func captura(_args: Dictionary) -> Dictionary:
	return {"error": {"codigo": "no_disponible", "mensaje": "Sin interfaz no hay render: abre el nivel en el editor para capturar."}}


func jugar(_ruta: String) -> Dictionary:
	return {"error": {"codigo": "no_disponible", "mensaje": "Sin interfaz no se puede jugar la escena."}}


## UndoRedo no es RefCounted: hay que liberarlo a mano o Godot avisa al salir
## de una instancia de ObjectDB sin liberar (limite conocido de H0).
func liberar() -> void:
	_cerrar()
	if _deshacer != null:
		_deshacer.clear_history()
		_deshacer.free()
		_deshacer = null


func _cerrar() -> void:
	if _raiz != null and is_instance_valid(_raiz):
		_raiz.get_parent().remove_child(_raiz)
		_raiz.free()
	_raiz = null
