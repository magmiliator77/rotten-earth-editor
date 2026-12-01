@tool
extends RefCounted
## Contexto dentro del editor de Godot: los comandos actuan sobre la escena
## viva (la que esta editando la persona), con el UndoRedo del editor. Asi
## Ctrl+Z deshace tambien lo que hizo la IA, y deshacer desde la API deshace
## lo que hizo la persona con el panel.

var plugin: EditorPlugin


func _init(p: EditorPlugin) -> void:
	plugin = p


func modo() -> String:
	return "editor"


func capacidades() -> Dictionary:
	# Un editor lanzado con --headless no pinta: se declara para que la IA no
	# espere capturas que saldrian vacias.
	var pinta := DisplayServer.get_name() != "headless"
	return {"render": pinta, "seleccion_editor": true, "editor_abierto": true, "jugar": pinta}


func raiz() -> Node:
	return EditorInterface.get_edited_scene_root()


func ruta_escena() -> String:
	var r := raiz()
	return r.scene_file_path if r != null else ""


func sin_guardar() -> bool:
	var ruta := ruta_escena()
	return ruta != "" and ruta in EditorInterface.get_unsaved_scenes()


func motivo_solo_lectura() -> String:
	if raiz() == null:
		return "No hay escena abierta en el editor. Usa abrir_escena o nueva_escena."
	return ""


func abrir_escena(ruta: String) -> Dictionary:
	if not ResourceLoader.exists(ruta):
		return {"error": {"codigo": "no_existe", "mensaje": "No existe %s" % ruta}}
	EditorInterface.open_scene_from_path(ruta)
	if ruta_escena() != ruta:
		return {"error": {"codigo": "no_abierta", "mensaje": "El editor no abrio %s." % ruta}}
	return {"ruta": ruta}


func nueva_escena(ruta: String, raiz_nueva: Node) -> Dictionary:
	var abiertas := Array(EditorInterface.get_open_scenes()).map(func(p): return str(p).simplify_path().to_lower())
	if ruta.simplify_path().to_lower() in abiertas:
		raiz_nueva.free()
		return {"error": {"codigo": "solo_lectura", "mensaje": "El destino ya esta abierto en el editor: %s" % ruta}}
	var paquete := PackedScene.new()
	var err := paquete.pack(raiz_nueva)
	raiz_nueva.free()
	if err != OK:
		return {"error": {"codigo": "empaquetar", "mensaje": error_string(err)}}
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(ruta.get_base_dir()))
	err = ResourceSaver.save(paquete, ruta)
	if err != OK:
		return {"error": {"codigo": "guardar", "mensaje": error_string(err)}}
	EditorInterface.get_resource_filesystem().update_file(ruta)
	return abrir_escena(ruta)


func guardar() -> Dictionary:
	if raiz() == null:
		return {"error": {"codigo": "sin_escena", "mensaje": "No hay escena abierta."}}
	var err := EditorInterface.save_scene()
	if err != OK:
		return {"error": {"codigo": "guardar", "mensaje": error_string(err)}}
	return {"ruta": ruta_escena()}


func seleccion() -> Array:
	return EditorInterface.get_selection().get_selected_nodes()


func fijar_seleccion(nodos: Array) -> void:
	var sel := EditorInterface.get_selection()
	sel.clear()
	for n in nodos:
		sel.add_node(n)
	if nodos.size() == 1:
		EditorInterface.edit_node(nodos[0])


func _gestor() -> EditorUndoRedoManager:
	return plugin.get_undo_redo()


func registrar_accion(nombre: String, tx) -> void:
	var ur := _gestor()
	# Contexto = raiz de la escena: la accion va al historial de ESA escena,
	# el mismo que usa Ctrl+Z en el editor.
	ur.create_action(nombre, UndoRedo.MERGE_DISABLE, raiz())
	for paso in tx.hacer:
		ur.callv("add_do_method", [paso[0], StringName(paso[1])] + paso[2])
	for paso in tx.pasos_deshacer():
		ur.callv("add_undo_method", [paso[0], StringName(paso[1])] + paso[2])
	for r in tx.refs_hacer:
		ur.add_do_reference(r)
	for r in tx.refs_deshacer:
		ur.add_undo_reference(r)
	ur.commit_action(false)


func _historial() -> UndoRedo:
	var ur := _gestor()
	return ur.get_history_undo_redo(ur.get_object_history_id(raiz()))


func deshacer() -> Dictionary:
	var h := _historial()
	if not h.has_undo():
		return {"error": {"codigo": "nada_que_deshacer", "mensaje": "No hay acciones que deshacer en esta escena."}}
	var nombre := h.get_current_action_name()
	h.undo()
	EditorInterface.mark_scene_as_unsaved()
	return {"deshecho": nombre}


func rehacer() -> Dictionary:
	var h := _historial()
	if not h.has_redo():
		return {"error": {"codigo": "nada_que_rehacer", "mensaje": "No hay acciones que rehacer en esta escena."}}
	h.redo()
	EditorInterface.mark_scene_as_unsaved()
	return {"rehecho": h.get_current_action_name()}


func historial() -> Dictionary:
	var h := _historial()
	return {"puede_deshacer": h.has_undo(), "puede_rehacer": h.has_redo(), "version": h.get_version()}


func jugar(ruta: String) -> Dictionary:
	if ruta == "":
		if raiz() == null:
			return {"error": {"codigo": "sin_escena", "mensaje": "No hay escena abierta."}}
		EditorInterface.play_current_scene()
		return {"jugando": ruta_escena()}
	if not ResourceLoader.exists(ruta):
		return {"error": {"codigo": "no_existe", "mensaje": "No existe %s" % ruta}}
	EditorInterface.play_custom_scene(ruta)
	return {"jugando": ruta}


func liberar() -> void:
	pass


## Captura del visor 3D, o desde una camara dada {posicion, mirar_a, fov}.
func captura(args: Dictionary) -> Dictionary:
	var ancho := int(args.get("ancho", 1280))
	var alto := int(args.get("alto", 720))
	var imagen: Image
	if args.has("camara") and args.camara is Dictionary:
		var cam_def: Dictionary = args.camara
		var sv := SubViewport.new()
		sv.size = Vector2i(ancho, alto)
		sv.own_world_3d = false
		sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		var cam := Camera3D.new()
		cam.fov = float(cam_def.get("fov", 70.0))
		sv.add_child(cam)
		EditorInterface.get_base_control().add_child(sv)
		sv.world_3d = raiz().get_viewport().world_3d if raiz() != null else EditorInterface.get_editor_viewport_3d(0).world_3d
		var pos := _v3(cam_def.get("posicion", [0, 5, 10]))
		cam.global_position = pos
		var objetivo := _v3(cam_def.get("mirar_a", [0, 0, 0]))
		if not pos.is_equal_approx(objetivo):
			var arriba := Vector3.UP if absf((objetivo - pos).normalized().dot(Vector3.UP)) < 0.99 else Vector3.FORWARD
			cam.look_at(objetivo, arriba)
		cam.current = true
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		imagen = sv.get_texture().get_image()
		sv.queue_free()
	else:
		var vp := EditorInterface.get_editor_viewport_3d(0)
		imagen = vp.get_texture().get_image()
		if imagen != null and (imagen.get_width() != ancho or imagen.get_height() != alto) and args.has("ancho"):
			imagen.resize(ancho, alto)
	if imagen == null:
		return {"error": {"codigo": "captura_vacia", "mensaje": "El visor no devolvio imagen."}}
	var ruta := str(args.get("ruta_salida", ""))
	if ruta == "":
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://editor_nivel/capturas"))
		ruta = "user://editor_nivel/capturas/captura_%d.png" % Time.get_ticks_msec()
	var err := imagen.save_png(ruta)
	if err != OK:
		return {"error": {"codigo": "guardar_png", "mensaje": error_string(err)}}
	return {"ruta": ProjectSettings.globalize_path(ruta), "ancho": imagen.get_width(), "alto": imagen.get_height()}


static func _v3(v: Variant) -> Vector3:
	if v is Array and v.size() >= 3:
		return Vector3(float(v[0]), float(v[1]), float(v[2]))
	return Vector3.ZERO
