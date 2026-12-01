extends SceneTree
## «Exportar nivel jugable» de REE externo: en ESTE proyecto (el del juego)
## convierte un mapa guardado por la aplicacion en un nivel que se juega sin
## REE. La app lo lanza como proceso aparte, sin shell, igual que Probar:
##
##   godot --headless --path celia-godot --script res://addons/editor_nivel/probar/empaquetar_ree.gd
##         -- --mapa=ABS.tscn --salida=ABS.(zip|exe) --formato=proyecto|ejecutable
##            --informe=ABS.json --lanzamiento=ID [--huella=HEX] [--plantilla=ABS.exe]
##
## 1. Copia el mapa a user:// (la fuente no se toca), le anade el jugador si
##    no lo trae (preparar_arranque) y lo empaqueta con exportar_nivel en modo
##    autonomo: un proyecto Godot 4.7 con jugador, autoloads y project.godot
##    reducido que arranca en el nivel.
## 2. formato=ejecutable: descomprime ese proyecto, lo importa y lo exporta
##    con la plantilla release de Windows a un .exe con el .pck dentro. Cada
##    paso es un proceso hijo con su registro; se puede cancelar.
##
## Con --huella, si las ordenes de este proyecto no coinciden con las de la
## app (otra version de addons/editor_nivel) se para antes de empaquetar: el
## nivel se jugaria con otros scripts de los que se editaron.
##
## Informe JSON reescrito entero por fase (preparando, empaquetando,
## importando, exportando, terminado o error), con el id del lanzamiento.

const Servicio := preload("res://addons/editor_nivel/nucleo/servicio.gd")
const Contexto := preload("res://addons/editor_nivel/nucleo/contexto_headless.gd")
const Registro := preload("res://addons/editor_nivel/nucleo/registro.gd")
const Autoria := preload("res://addons/editor_nivel/nucleo/autoria.gd")
const Exportar := preload("res://addons/editor_nivel/comandos/exportar.gd")

## Ruta corta: el proyecto descomprimido se importa aqui dentro y Windows no
## admite rutas de mas de 260 caracteres.
const CARPETA := "user://ree_paquete"
const CONSERVAR := 3
## Importar y exportar un nivel con el jugador real tarda minutos la primera
## vez; pasado esto se da por colgado y se corta.
const LIMITE_PASO := 1200.0

var _informe := ""
var _lanzamiento := ""
var _carpeta := ""
var _datos := {}


func _initialize() -> void:
	_empaquetar.call_deferred()


static func argumentos() -> Dictionary:
	var a := {}
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--") and "=" in arg:
			var par := arg.trim_prefix("--").split("=", true, 1)
			a[par[0]] = par[1]
	return a


func _publicar(cambios: Dictionary) -> void:
	_datos.merge(cambios, true)
	_datos["lanzamiento"] = _lanzamiento
	_datos["pid"] = OS.get_process_id()
	if _informe == "":
		return
	var temporal := _informe + ".tmp"
	var f := FileAccess.open(temporal, FileAccess.WRITE)
	if f == null:
		push_error("REE: no se puede escribir el informe %s" % _informe)
		return
	f.store_string(JSON.stringify(_datos, "  "))
	f.close()
	if FileAccess.file_exists(_informe):
		DirAccess.remove_absolute(_informe)
	DirAccess.rename_absolute(temporal, _informe)


func _fallar(fase: String, mensaje: String) -> void:
	_publicar({"estado": "error", "fase": fase, "mensaje": mensaje})
	push_error("REE: %s (%s)" % [mensaje, fase])
	await process_frame
	quit(1)


func _mensajes(r: Dictionary) -> String:
	return " · ".join(r.get("errores", []).map(func(e): return str(e.get("mensaje", e))))


func _empaquetar() -> void:
	var a := argumentos()
	_informe = str(a.get("informe", ""))
	_lanzamiento = str(a.get("lanzamiento", ""))
	if _informe == "" or not _informe.is_absolute_path() or _lanzamiento == "" or not _lanzamiento.is_valid_identifier():
		push_error("REE: faltan --informe absoluto y --lanzamiento valido.")
		quit(2)
		return
	var origen := str(a.get("mapa", ""))
	var salida := str(a.get("salida", ""))
	var formato := str(a.get("formato", "proyecto"))
	_publicar({"estado": "preparando", "mapa": origen, "salida": salida, "formato": formato, "avisos": []})
	if not formato in ["proyecto", "ejecutable"]:
		await _fallar("argumentos", "Formato desconocido %s." % formato)
		return
	if not (origen.is_absolute_path() and origen.get_extension() == "tscn" and FileAccess.file_exists(origen)):
		await _fallar("mapa", "No existe el mapa guardado %s." % origen)
		return
	var extension := "exe" if formato == "ejecutable" else "zip"
	if not salida.is_absolute_path() or salida.get_extension().to_lower() != extension:
		await _fallar("argumentos", "La salida debe ser una ruta absoluta .%s." % extension)
		return
	var plantilla := str(a.get("plantilla", ""))
	if formato == "ejecutable" and not FileAccess.file_exists(plantilla):
		await _fallar("plantilla", "No se encuentra la plantilla de exportacion %s." % plantilla)
		return

	_carpeta = CARPETA.path_join(_lanzamiento)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_carpeta))
	_podar()
	# Con el nombre del mapa: dentro del zip queda niveles/<nombre>.tscn.
	var nombre := origen.get_file().get_basename().validate_filename()
	var copia := _carpeta.path_join(nombre + ".tscn")
	var f := FileAccess.open(copia, FileAccess.WRITE)
	if f == null:
		await _fallar("copia", "No se pudo copiar el mapa a %s." % ProjectSettings.globalize_path(copia))
		return
	f.store_buffer(FileAccess.get_file_as_bytes(origen))
	f.close()

	Autoria.marcar()
	var s = Servicio.new(Contexto.new(self))
	Registro.registrar_todo(s)
	var huella := Registro.huella(s)
	if a.has("huella") and str(a.huella) != huella:
		s.contexto.liberar()
		Autoria.marcar(false)
		await _fallar("version", "El proyecto del juego tiene otra versión del editor (addons/editor_nivel) que la aplicación: el nivel se jugaría con otros scripts. Actualiza el proyecto del juego o elige el correcto en la configuración de Probar.")
		return
	var r: Dictionary = await s.ejecutar("abrir_escena", {"ruta": copia}, "empaquetar")
	if r.ok:
		r = await s.ejecutar("preparar_arranque", {}, "empaquetar")
		if r.ok:
			_datos.avisos.append_array(r.get("avisos", []))
			r = await s.ejecutar("guardar", {}, "empaquetar")
	if not r.ok:
		s.contexto.liberar()
		Autoria.marcar(false)
		await _fallar("abrir", "El juego no pudo preparar el mapa: %s" % _mensajes(r))
		return
	_publicar({"estado": "empaquetando"})
	var zip := ProjectSettings.globalize_path(_carpeta.path_join(nombre + ".zip"))
	r = await s.ejecutar("exportar_nivel", {"ruta": zip, "modo": "autonomo", "sobrescribir": true}, "empaquetar")
	s.contexto.liberar()
	s = null
	Autoria.marcar(false)
	if not r.ok:
		await _fallar("empaquetar", "No se pudo empaquetar el nivel: %s" % _mensajes(r))
		return
	var archivos: int = r.resultado.archivos
	var escena: String = r.resultado.escena

	if formato == "proyecto":
		var e := _entregar(zip, salida)
		if e != "":
			await _fallar("guardar", e)
			return
		_publicar({"estado": "terminado", "ruta": salida, "archivos": archivos, "escena": escena, "bytes": FileAccess.get_file_as_bytes(salida).size()})
		quit(0)
		return

	# --- Ejecutable -----------------------------------------------------------
	var proyecto := ProjectSettings.globalize_path(_carpeta.path_join("p"))
	var error := _descomprimir(zip, proyecto)
	if error != "":
		await _fallar("descomprimir", error)
		return
	_preparar_exportacion(proyecto, nombre, plantilla)
	var godot := OS.get_executable_path()
	_publicar({"estado": "importando"})
	var cod: int = await _paso("importar", godot, ["--headless", "--editor", "--import", "--path", proyecto])
	if cod != 0:
		await _fallar("importar", "La importación del nivel falló (código %d). Registro: %s" % [cod, _registro("importar")])
		return
	_publicar({"estado": "exportando"})
	var exe := ProjectSettings.globalize_path(_carpeta.path_join(nombre + ".exe"))
	DirAccess.remove_absolute(exe)
	cod = await _paso("exportar", godot, ["--headless", "--path", proyecto, "--export-release", "Windows Desktop", exe])
	if cod != 0 or not FileAccess.file_exists(exe):
		await _fallar("exportar", "La exportación del ejecutable falló (código %d). Registro: %s" % [cod, _registro("exportar")])
		return
	var e2 := _entregar(exe, salida)
	if e2 != "":
		await _fallar("guardar", e2)
		return
	_publicar({"estado": "terminado", "ruta": salida, "archivos": archivos, "escena": escena, "bytes": FileAccess.get_file_as_bytes(salida).size()})
	quit(0)


func _registro(paso: String) -> String:
	return ProjectSettings.globalize_path(_carpeta.path_join(paso + ".log"))


## Proceso hijo con registro propio. Se espera sondeando para poder cortarlo
## si se pasa del limite o la app pide cancelar (archivo «cancelar»).
func _paso(paso: String, godot: String, args: Array) -> int:
	var registro := _registro(paso)
	var pid := OS.create_process(godot, PackedStringArray(["--log-file", registro] + args), false)
	if pid <= 0:
		return -1
	_publicar({"pid_paso": pid, "registro": registro})
	var inicio := Time.get_ticks_msec()
	var cancelar := ProjectSettings.globalize_path(_carpeta.path_join("cancelar"))
	while OS.is_process_running(pid):
		await create_timer(0.5).timeout
		if FileAccess.file_exists(cancelar) or Time.get_ticks_msec() - inicio > LIMITE_PASO * 1000.0:
			OS.kill(pid)
			return -2 if FileAccess.file_exists(cancelar) else -3
	return OS.get_process_exit_code(pid)


## Copia a un temporal junto a la salida y renombra: nunca deja un archivo a
## medias ni pisa el anterior si falla.
func _entregar(origen: String, salida: String) -> String:
	DirAccess.make_dir_recursive_absolute(salida.get_base_dir())
	var temporal := salida + ".tmp"
	var e := DirAccess.copy_absolute(origen, temporal)
	if e == OK:
		e = Exportar._publicar(temporal, salida)
	if e != OK:
		DirAccess.remove_absolute(temporal)
		return "No se pudo escribir %s: %s" % [salida, error_string(e)]
	return ""


func _descomprimir(zip: String, destino: String) -> String:
	var lector := ZIPReader.new()
	if lector.open(zip) != OK:
		return "No se pudo abrir el paquete %s." % zip
	for ruta in lector.get_files():
		# El zip lo ha escrito exportar_nivel, pero se valida igual: ninguna
		# entrada sale de la carpeta del proyecto.
		if ruta.begins_with("/") or ".." in ruta.split("/") or ":" in ruta:
			lector.close()
			return "Entrada no valida en el paquete: %s" % ruta
		if ruta.ends_with("/"):
			continue
		var final := destino.path_join(ruta)
		DirAccess.make_dir_recursive_absolute(final.get_base_dir())
		var f := FileAccess.open(final, FileAccess.WRITE)
		if f == null:
			lector.close()
			return "No se pudo escribir %s." % final
		f.store_buffer(lector.read_file(ruta))
		f.close()
	lector.close()
	return ""


## Nombre visible del juego y preset release de Windows con la plantilla que
## ha encontrado la app (no depende de donde busque este Godot las suyas).
func _preparar_exportacion(proyecto: String, nombre: String, plantilla: String) -> void:
	var ruta := proyecto.path_join("project.godot")
	var texto := FileAccess.get_file_as_string(ruta).replace('config/name="Nivel REE"', 'config/name="%s"' % nombre.c_escape())
	var f := FileAccess.open(ruta, FileAccess.WRITE)
	f.store_string(texto)
	f.close()
	var presets := '[preset.0]\n\nname="Windows Desktop"\nplatform="Windows Desktop"\nrunnable=true\ndedicated_server=false\ncustom_features=""\nexport_filter="all_resources"\ninclude_filter=""\nexclude_filter=""\nexport_path=""\nencryption_include_filters=""\nencryption_exclude_filters=""\nencrypt_pck=false\nencrypt_directory=false\n\n[preset.0.options]\n\ncustom_template/debug=""\ncustom_template/release="%s"\ndebug/export_console_wrapper=0\nbinary_format/embed_pck=true\ntexture_format/s3tc_bptc=true\ntexture_format/etc2_astc=false\nbinary_format/architecture="x86_64"\ncodesign/enable=false\napplication/modify_resources=false\napplication/product_name="%s"\napplication/file_description="%s"\n' % [plantilla.c_escape(), nombre.c_escape(), nombre.c_escape()]
	f = FileAccess.open(proyecto.path_join("export_presets.cfg"), FileAccess.WRITE)
	f.store_string(presets)
	f.close()


func _podar() -> void:
	var lista := Array(DirAccess.get_directories_at(CARPETA))
	lista.sort()
	while lista.size() > CONSERVAR:
		var viejo: String = lista.pop_front()
		if viejo == _lanzamiento:
			continue
		_borrar(ProjectSettings.globalize_path(CARPETA.path_join(viejo)))


static func _borrar(ruta: String) -> void:
	for d in DirAccess.get_directories_at(ruta):
		_borrar(ruta.path_join(d))
	for f in DirAccess.get_files_at(ruta):
		DirAccess.remove_absolute(ruta.path_join(f))
	DirAccess.remove_absolute(ruta)
