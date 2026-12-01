@tool
extends RefCounted
## Archivos de coordinacion en user://editor_nivel/.
##
## - bloqueo_editor.json: escenas que tiene abiertas el editor de Godot. El
##   modo sin interfaz no escribe en ellas (unico escritor: el editor guarda
##   desde su copia en memoria y borraria cualquier cambio externo).
## - conexion_<modo>.json: puerto y token del servidor local, para el puente MCP.

const CARPETA := "user://editor_nivel"


static func ruta_archivo(nombre: String) -> String:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CARPETA))
	return CARPETA + "/" + nombre


static func escribir_json(nombre: String, datos: Dictionary) -> void:
	var f := FileAccess.open(ruta_archivo(nombre), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(datos, "\t"))
		f.close()


static func leer_json(nombre: String) -> Dictionary:
	var ruta := ruta_archivo(nombre)
	if not FileAccess.file_exists(ruta):
		return {}
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(ruta))
	return d if d is Dictionary else {}


static func borrar(nombre: String) -> void:
	var ruta := ruta_archivo(nombre)
	if FileAccess.file_exists(ruta):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(ruta))


## El editor renueva el archivo cada segundo. Se considera vivo si se
## actualizo hace menos de VIGENCIA: en Windows OS.is_process_running solo
## conoce procesos lanzados por el propio Godot, asi que no sirve para el PID.
const VIGENCIA := 5.0


static func escena_abierta_en_editor(ruta: String) -> bool:
	var d := leer_json("bloqueo_editor.json")
	if d.is_empty():
		return false
	if int(d.get("pid", 0)) == OS.get_process_id():
		return false
	if Time.get_unix_time_from_system() - float(d.get("actualizado", 0)) > VIGENCIA:
		return false
	var destino := ProjectSettings.globalize_path(ruta).simplify_path().to_lower()
	for abierta in d.get("escenas", []):
		if ProjectSettings.globalize_path(str(abierta)).simplify_path().to_lower() == destino:
			return true
	return false
