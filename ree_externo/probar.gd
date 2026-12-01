extends Node
## «Probar en el juego» (boton, F5 y API): guarda el mapa y lo abre en el
## proyecto del juego con el jugador real, en un proceso aparte. La app no
## ejecuta el juego: lanza Godot con argumentos fijos (sin shell) y lee el
## informe JSON que escribe addons/editor_nivel/probar/lanzador_ree.gd.
##
## Cada lanzamiento tiene id, informe y registro propios en
## user://probar/<id>/; un informe con otro id es de una partida anterior y se
## ignora. Solo hay una partida a la vez: la siguiente exige cerrar la abierta.

const CONFIG := "user://ree_juego.json"
const CARPETA := "user://probar"
const LANZADOR := "res://addons/editor_nivel/probar/lanzador_ree.gd"
const GODOT_STEAM := "C:/Program Files (x86)/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe"
const CONSERVAR := 5
## Sin informe en este tiempo la partida se da por bloqueada (no se mata:
## puede estar importando el proyecto por primera vez).
const SIN_RESPUESTA := 90.0
const SONDEO := 0.25

signal cambiado(estado: Dictionary)

var _editor: WeakRef
var godot := ""
var proyecto := ""
var partida := {}
var _espera := 0.0


func _init(editor) -> void:
	_editor = weakref(editor)
	name = "ProbarEnJuego"


func ed():
	return _editor.get_ref()


func registrar(s) -> void:
	_cargar_config()
	s.registrar("configurar_juego", {
		"descripcion": "Fija el ejecutable de Godot y la carpeta del proyecto del juego (la que tiene project.godot) para probar_en_juego. Se valida y se recuerda en este perfil. Sin argumentos devuelve lo detectado.",
		"args": {
			"godot": {"tipo": "texto", "descripcion": "Ruta absoluta de godot*.exe (4.7.2)."},
			"proyecto": {"tipo": "texto", "descripcion": "Carpeta absoluta del proyecto del juego (celia-godot)."},
		},
		"en_lote": false,
	}, _configurar)
	s.registrar("probar_en_juego", {
		"descripcion": "Guarda el mapa abierto y lo abre en el juego con el jugador real, en otra ventana. No espera: consulta el resultado con estado_partida (preparando, jugando con jugador confirmado, terminado, error o cerrado). Solo una partida a la vez.",
		"args": {
			"ventana": {"tipo": "booleano", "defecto": true, "descripcion": "false: sin ventana (pruebas automaticas)."},
			"salir_tras": {"tipo": "entero", "defecto": 0, "descripcion": "Frames de fisica antes de cerrar el juego solo; 0 = lo cierra la persona."},
		},
		"en_lote": false,
	}, _probar)
	s.registrar("estado_partida", {
		"descripcion": "Estado de la ultima partida de probar_en_juego: estado, mensaje, avisos del mapa, informe del juego y ruta del registro.",
	}, func(_a, _tx): return estado())
	s.registrar("cerrar_partida", {
		"descripcion": "Cierra la partida abierta por probar_en_juego.",
		"en_lote": false,
	}, _cerrar)


# --- Configuracion -----------------------------------------------------------

func _cargar_config() -> void:
	var datos: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG)) if FileAccess.file_exists(CONFIG) else null
	if datos is Dictionary:
		if validar_godot(str(datos.get("godot", ""))) == "": godot = normalizar(str(datos.godot))
		if validar_proyecto(str(datos.get("proyecto", ""))) == "": proyecto = normalizar(str(datos.proyecto))
	if godot == "":
		for c in _candidatos_godot():
			if validar_godot(c) == "":
				godot = normalizar(c)
				break
	if proyecto == "":
		for c in _candidatos_proyecto():
			if validar_proyecto(c) == "":
				proyecto = normalizar(c)
				break


func _candidatos_godot() -> Array:
	var lista := []
	# Ejecutado con el editor de Godot (no exportado): ese mismo motor.
	if not OS.has_feature("template"):
		lista.append(OS.get_executable_path())
	lista.append(GODOT_STEAM)
	return lista


func _candidatos_proyecto() -> Array:
	var lista := []
	var origen := "res://origen_ree.json"
	if FileAccess.file_exists(origen):
		var datos: Variant = JSON.parse_string(FileAccess.get_file_as_string(origen))
		if datos is Dictionary and datos.has("fuente"):
			lista.append(str(datos.fuente).path_join("celia-godot"))
	# El ZIP de entrega vive dentro del repositorio: subir desde el exe.
	var dir := OS.get_executable_path().get_base_dir()
	for i in 6:
		lista.append(dir.path_join("celia-godot"))
		lista.append(dir)
		var arriba := dir.get_base_dir()
		if arriba == dir: break
		dir = arriba
	return lista


static func normalizar(ruta: String) -> String:
	return ruta.strip_edges().replace("\\", "/").trim_suffix("/")


func validar_godot(ruta: String) -> String:
	ruta = normalizar(ruta)
	if ruta == "" or not ruta.is_absolute_path():
		return "Indica la ruta absoluta del ejecutable de Godot."
	if not FileAccess.file_exists(ruta):
		return "No existe %s." % ruta
	# Solo se lanza un motor Godot: nada de scripts ni otros programas.
	if not ruta.get_file().to_lower().begins_with("godot") or (OS.get_name() == "Windows" and ruta.get_extension().to_lower() != "exe"):
		return "%s no parece el ejecutable de Godot (godot*.exe)." % ruta.get_file()
	return ""


func validar_proyecto(ruta: String) -> String:
	ruta = normalizar(ruta)
	if ruta == "" or not ruta.is_absolute_path():
		return "Indica la carpeta absoluta del proyecto del juego."
	if not FileAccess.file_exists(ruta.path_join("project.godot")):
		return "%s no tiene project.godot." % ruta
	if ruta.simplify_path() == normalizar(ProjectSettings.globalize_path("res://")).simplify_path():
		return "Esa carpeta es la del propio editor, no la del juego."
	for parte in ["addons/editor_nivel/probar/lanzador_ree.gd", "escenas/JugadorPrueba.tscn"]:
		if not FileAccess.file_exists(ruta.path_join(parte)):
			return "%s no es el proyecto del juego: falta %s." % [ruta, parte]
	return ""


func configurado() -> bool:
	return godot != "" and proyecto != ""


func _configurar(a: Dictionary, _tx) -> Dictionary:
	var nuevo_godot := normalizar(str(a.get("godot", godot)))
	var nuevo_proyecto := normalizar(str(a.get("proyecto", proyecto)))
	var problemas := []
	if a.has("godot") or nuevo_godot != "":
		var e := validar_godot(nuevo_godot)
		if e != "": problemas.append(e)
	if a.has("proyecto") or nuevo_proyecto != "":
		var e := validar_proyecto(nuevo_proyecto)
		if e != "": problemas.append(e)
	if not problemas.is_empty():
		return {"error": {"codigo": "valor_invalido", "mensaje": " ".join(problemas)}}
	godot = nuevo_godot
	proyecto = nuevo_proyecto
	if a.has("godot") or a.has("proyecto"):
		var f := FileAccess.open(CONFIG, FileAccess.WRITE)
		if f == null:
			return {"error": {"codigo": "guardar", "mensaje": "No se pudo guardar %s." % ProjectSettings.globalize_path(CONFIG)}}
		f.store_string(JSON.stringify({"godot": godot, "proyecto": proyecto}, "  "))
		f.close()
	return {"godot": godot, "proyecto": proyecto, "configurado": configurado()}


# --- Lanzamiento -------------------------------------------------------------

func abierta() -> bool:
	return int(partida.get("pid", 0)) > 0 and OS.is_process_running(int(partida.pid))


func _probar(a: Dictionary, _tx) -> Dictionary:
	var e = ed()
	var contexto = e.contexto
	if contexto.raiz() == null:
		return {"error": {"codigo": "sin_escena", "mensaje": "Crea o abre un mapa antes de probarlo."}}
	if abierta():
		return {"error": {"codigo": "partida_abierta", "mensaje": "Ya hay una partida abierta (proceso %d). Ciérrala o usa cerrar_partida." % partida.pid}}
	if not configurado():
		var falta := []
		if godot == "": falta.append("el ejecutable de Godot")
		if proyecto == "": falta.append("el proyecto del juego")
		return {"error": {"codigo": "sin_configurar", "mensaje": "Falta %s: usa configurar_juego." % " y ".join(falta)}}
	# El problema puede aparecer despues (carpeta movida o borrada).
	for problema in [validar_godot(godot), validar_proyecto(proyecto)]:
		if problema != "":
			return {"error": {"codigo": "sin_configurar", "mensaje": problema}}
	if int(a.salir_tras) < 0 or int(a.salir_tras) > 36000:
		return {"error": {"codigo": "valor_invalido", "mensaje": "salir_tras debe estar entre 0 y 36000 frames."}}
	# Un arrastre a medias (vista previa del servicio) no se guarda ni se
	# juega: se descarta antes, igual que hace el servicio con un comando que
	# escribe. Probar no escribe en el historial pero si persiste el mapa.
	var s = e.servicio
	if s.hay_previa():
		s.cancelar_previa()
		s.previa_descartada.emit()
	# Se juega lo guardado: lo que vea la persona es lo que hay en el archivo.
	var guardado := false
	if contexto.sin_guardar():
		var g: Dictionary = contexto.guardar()
		if g.has("error"):
			return g
		guardado = true
	var mapa := ProjectSettings.globalize_path(contexto.ruta_escena())
	var id := "p%s_%04x" % [Time.get_datetime_string_from_system(false).replace("-", "").replace(":", "").replace("T", "_"), randi() % 0x10000]
	var carpeta := CARPETA.path_join(id)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(carpeta))
	_podar(id)
	var informe := ProjectSettings.globalize_path(carpeta.path_join("informe.json"))
	var registro := ProjectSettings.globalize_path(carpeta.path_join("juego.log"))
	var args := PackedStringArray()
	if not a.ventana: args.append("--headless")
	args.append_array(["--path", proyecto, "--log-file", registro, "--script", LANZADOR, "--",
		"--mapa=" + mapa, "--informe=" + informe, "--lanzamiento=" + id])
	if int(a.salir_tras) > 0: args.append("--salir-tras=%d" % int(a.salir_tras))
	var pid := OS.create_process(godot, args, false)
	partida = {"lanzamiento": id, "pid": pid, "mapa": mapa, "informe": informe, "registro": registro, "estado": "lanzando", "mensaje": "Abriendo el juego…", "avisos": [], "datos": {}, "desde": Time.get_ticks_msec()}
	if pid <= 0:
		partida.estado = "error"
		partida.mensaje = "No se pudo lanzar %s." % godot
		partida.pid = 0
		cambiado.emit(estado())
		return {"error": {"codigo": "lanzar", "mensaje": partida.mensaje}}
	_espera = 0.0
	cambiado.emit(estado())
	return {"lanzamiento": id, "pid": pid, "mapa": mapa, "guardado_antes": guardado, "informe": informe, "registro": registro}


func _cerrar(_a: Dictionary, _tx) -> Dictionary:
	if not abierta():
		return {"error": {"codigo": "sin_partida", "mensaje": "No hay ninguna partida abierta."}}
	var error := OS.kill(int(partida.pid))
	if error != OK:
		return {"error": {"codigo": "cerrar", "mensaje": "No se pudo cerrar el proceso %d: %s" % [partida.pid, error_string(error)]}}
	_fijar("cerrado", "Partida cerrada desde el editor.")
	return estado()


func estado() -> Dictionary:
	var r := {"configurado": configurado(), "godot": godot, "proyecto": proyecto}
	if partida.is_empty():
		r["estado"] = "ninguna"
		return r
	for k in ["lanzamiento", "pid", "mapa", "estado", "mensaje", "avisos", "registro"]:
		r[k] = partida.get(k)
	r["abierta"] = abierta()
	r["informe"] = partida.get("datos", {})
	return r


func _fijar(nuevo: String, mensaje: String) -> void:
	if partida.get("estado") == nuevo and partida.get("mensaje") == mensaje:
		return
	partida.estado = nuevo
	partida.mensaje = mensaje
	cambiado.emit(estado())


func _process(delta: float) -> void:
	if partida.is_empty() or partida.estado in ["error", "cerrado", "terminado", "fallo"]:
		return
	_espera += delta
	if _espera < SONDEO:
		return
	_espera = 0.0
	sondear()


## Lee el informe del lanzamiento actual y el estado del proceso.
func sondear() -> void:
	var datos: Variant = null
	if FileAccess.file_exists(partida.informe):
		datos = JSON.parse_string(FileAccess.get_file_as_string(partida.informe))
	# Otro id: informe de una partida anterior (no deberia ocurrir, carpeta unica).
	if datos is Dictionary and str(datos.get("lanzamiento", "")) == partida.lanzamiento:
		partida.datos = datos
		partida.avisos = datos.get("avisos", [])
	var info: Dictionary = partida.datos
	var vivo := OS.is_process_running(int(partida.pid))
	match str(info.get("estado", "")):
		"error":
			_fijar("error", "El juego no pudo abrir el mapa: %s" % str(info.get("mensaje", "error desconocido")))
		"terminado":
			_fijar("terminado", "Prueba automática terminada.")
		"jugando":
			if vivo and info.get("jugador", false):
				_fijar("jugando", "Partida abierta con el jugador en el mapa." + (" Avisos: " + " · ".join(partida.avisos) if not partida.avisos.is_empty() else ""))
			elif not vivo:
				_fijar("cerrado", "Partida cerrada.")
		_:
			if not vivo:
				_fijar("fallo", "El juego se cerró antes de cargar el mapa. %s" % _ultimo_error())
			elif Time.get_ticks_msec() - int(partida.desde) > SIN_RESPUESTA * 1000.0:
				_fijar("sin_respuesta", "El juego no responde tras %d s; revisa su ventana o el registro %s." % [int(SIN_RESPUESTA), partida.registro])
			else:
				_fijar("preparando" if info.get("estado", "") == "preparando" else "lanzando", "Preparando el mapa en el juego…")


func _ultimo_error() -> String:
	if not FileAccess.file_exists(partida.registro):
		return "No hay registro del juego: comprueba la ruta de Godot."
	var lineas := FileAccess.get_file_as_string(partida.registro).split("\n")
	for i in range(lineas.size() - 1, -1, -1):
		var l := lineas[i].strip_edges()
		if l.begins_with("ERROR") or l.begins_with("SCRIPT ERROR") or l.contains("Parse Error"):
			return l.left(300)
	return "Registro: %s" % partida.registro


func _podar(actual: String) -> void:
	var lista := Array(DirAccess.get_directories_at(CARPETA))
	lista.sort()
	while lista.size() > CONSERVAR:
		var viejo: String = lista.pop_front()
		if viejo == actual: continue
		var ruta := CARPETA.path_join(viejo)
		for archivo in DirAccess.get_files_at(ruta):
			DirAccess.remove_absolute(ruta.path_join(archivo))
		DirAccess.remove_absolute(ruta)
