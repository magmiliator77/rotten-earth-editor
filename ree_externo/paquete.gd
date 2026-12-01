extends Node
## «Exportar nivel jugable» (boton y API): guarda el mapa y lo convierte, en
## el proyecto del juego configurado para Probar, en un nivel que se juega
## sin REE: un .zip con un proyecto Godot 4.7 que arranca en el nivel o un
## .exe de Windows con todo dentro. REE no lleva el jugador ni las plantillas
## de exportacion: usa el Godot y el proyecto del juego de la persona.
##
## Lanza Godot con argumentos fijos (sin shell) y addons/editor_nivel/probar/
## empaquetar_ree.gd, y lee su informe JSON por fases. Un paquete a la vez;
## se puede cancelar. La huella de ordenes viaja con el encargo: si el
## proyecto del juego tiene otros addons, el juego se niega a empaquetar.

const Registro := preload("res://addons/editor_nivel/nucleo/registro.gd")
const Servicio := preload("res://addons/editor_nivel/nucleo/servicio.gd")
const ContextoHeadless := preload("res://addons/editor_nivel/nucleo/contexto_headless.gd")
const EMPAQUETAR := "res://addons/editor_nivel/probar/empaquetar_ree.gd"
const CARPETA := "user://paquete"
const CONSERVAR := 5
const FORMATOS := {"ejecutable": "exe", "proyecto": "zip"}
const SONDEO := 0.5
## Sin cambio de fase en este tiempo se avisa (no se corta: el juego tiene
## su propio limite por paso y la persona puede cancelar).
const SIN_RESPUESTA := 1500.0
const TERMINALES := ["error", "terminado", "cancelado", "fallo"]

signal cambiado(estado: Dictionary)

var _editor: WeakRef
var trabajo := {}
var _espera := 0.0
var _plantillas := {}


func _init(editor) -> void:
	_editor = weakref(editor)
	name = "ExportarJugable"


func ed():
	return _editor.get_ref()


func registrar(s) -> void:
	s.registrar("exportar_paquete", {
		"descripcion": "Guarda el mapa y lo exporta como nivel jugable sin REE, usando el Godot y el proyecto del juego configurados para Probar. formato=ejecutable: un .exe de Windows x64 con el juego y el nivel dentro (necesita las plantillas de exportacion de esa version de Godot). formato=proyecto: un .zip con un proyecto Godot 4.7 que arranca en el nivel. No espera: consulta estado_paquete (preparando, empaquetando, importando, exportando, terminado, error o cancelado). Tarda minutos; uno a la vez.",
		"args": {
			"ruta": {"tipo": "texto", "requerido": true, "descripcion": "Ruta absoluta de salida, .exe o .zip segun formato."},
			"formato": {"tipo": "texto", "enum": FORMATOS.keys(), "defecto": "ejecutable"},
			"sobrescribir": {"tipo": "booleano", "defecto": false},
		},
		"en_lote": false,
	}, _exportar)
	s.registrar("estado_paquete", {
		"descripcion": "Estado del ultimo exportar_paquete: estado, fase, mensaje, ruta, tamano y registro.",
	}, func(_a, _tx): return estado())
	s.registrar("cancelar_paquete", {
		"descripcion": "Cancela el exportar_paquete en curso. No deja archivos a medias en la salida.",
		"en_lote": false,
	}, _cancelar)


func en_curso() -> bool:
	return not trabajo.is_empty() and not trabajo.estado in TERMINALES


func estado() -> Dictionary:
	if trabajo.is_empty():
		return {"estado": "ninguno", "mensaje": "No se ha exportado ningún nivel jugable."}
	var e := {}
	for k in ["lanzamiento", "estado", "fase", "mensaje", "ruta", "formato", "avisos", "bytes", "registro", "informe"]:
		if trabajo.has(k): e[k] = trabajo[k]
	return e


## Carpeta de plantillas de la version del Godot configurado, o "" con el
## motivo en _plantillas.motivo. Se mira donde las instala Godot: junto al
## ejecutable (instalacion autocontenida, como la de Steam) o en el perfil.
func plantilla(godot: String) -> String:
	if _plantillas.get("godot") == godot:
		return _plantillas.ruta
	var salida := []
	OS.execute(godot, ["--version"], salida)
	var partes := (str(salida[0]) if not salida.is_empty() else "").strip_edges().split(".")
	var version := []
	for p in partes:
		version.append(p)
		if not p.is_valid_int(): break
	var numero := ".".join(version)
	var candidatas := [godot.get_base_dir().path_join("editor_data/export_templates").path_join(numero),
		OS.get_environment("APPDATA").path_join("Godot/export_templates").path_join(numero)]
	var ruta := ""
	for c in candidatas:
		if FileAccess.file_exists(c.path_join("windows_release_x86_64.exe")):
			ruta = c.path_join("windows_release_x86_64.exe")
			break
	_plantillas = {"godot": godot, "ruta": ruta, "motivo": "" if ruta != "" else "Faltan las plantillas de exportación de Godot %s (windows_release_x86_64.exe). Instálalas desde el editor de Godot (Editor > Administrar plantillas de exportación) o exporta como proyecto .zip. Buscadas en: %s" % [numero, " y ".join(candidatas)]}
	return ruta


func _exportar(a: Dictionary, _tx) -> Dictionary:
	var e = ed()
	var probar = e.probar
	if e.contexto.raiz() == null:
		return _err("sin_escena", "Crea o abre un mapa antes de exportarlo.")
	if en_curso():
		return _err("paquete_en_curso", "Ya se está exportando un nivel jugable (%s). Espera o cancélalo." % trabajo.estado)
	if not probar.configurado():
		return _err("sin_configurar", "Configura primero el Godot y el proyecto del juego (botón de ajustes junto a Probar): el nivel jugable se construye con ellos.")
	for problema in [probar.validar_godot(probar.godot), probar.validar_proyecto(probar.proyecto)]:
		if problema != "":
			return _err("sin_configurar", problema)
	var formato := str(a.formato)
	var ruta := str(a.ruta).replace("\\", "/")
	var extension: String = FORMATOS[formato]
	if not ruta.is_absolute_path() or ruta.begins_with("res://") or ruta.begins_with("user://") or ruta.get_extension().to_lower() != extension or ruta.get_file().get_basename() == "":
		return _err("valor_invalido", "La salida debe ser una ruta absoluta del disco acabada en .%s." % extension)
	var proyecto_juego: String = probar.proyecto.replace("\\", "/").simplify_path()
	if ruta.simplify_path().to_lower().begins_with(proyecto_juego.to_lower() + "/"):
		return _err("valor_invalido", "No guardes el nivel dentro del proyecto del juego: se empaquetaría a sí mismo o pisaría una fuente.")
	if FileAccess.file_exists(ruta) and not bool(a.sobrescribir):
		return _err("ya_existe", "Ya existe %s. Usa sobrescribir=true." % ruta)
	var exe_plantilla := ""
	if formato == "ejecutable":
		exe_plantilla = plantilla(probar.godot)
		if exe_plantilla == "":
			return _err("sin_plantillas", _plantillas.motivo)
	var s = e.servicio
	if s.hay_previa():
		s.cancelar_previa()
		s.previa_descartada.emit()
	# Se exporta lo guardado, como en Probar.
	var guardado := false
	if e.contexto.sin_guardar():
		var g: Dictionary = e.contexto.guardar()
		if g.has("error"):
			return g
		guardado = true
	var mapa := ProjectSettings.globalize_path(e.contexto.ruta_escena())
	# Corto a proposito: el proyecto temporal del juego cuelga de esta carpeta
	# y Windows corta las rutas de mas de 260 caracteres al importar.
	var id := "k%x%02x" % [int(Time.get_unix_time_from_system()), randi() % 0x100]
	var carpeta := CARPETA.path_join(id)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(carpeta))
	_podar(id)
	var informe := ProjectSettings.globalize_path(carpeta.path_join("informe.json"))
	var registro := ProjectSettings.globalize_path(carpeta.path_join("paquete.log"))
	var args := PackedStringArray(["--headless", "--path", probar.proyecto, "--log-file", registro, "--script", EMPAQUETAR, "--",
		"--mapa=" + mapa, "--salida=" + ruta, "--formato=" + formato, "--informe=" + informe, "--lanzamiento=" + id,
		"--huella=" + huella_nucleo()])
	if exe_plantilla != "": args.append("--plantilla=" + exe_plantilla)
	var pid := OS.create_process(probar.godot, args, false)
	trabajo = {"lanzamiento": id, "pid": pid, "mapa": mapa, "ruta": ruta, "formato": formato, "informe": informe, "registro": registro, "estado": "lanzando", "fase": "", "mensaje": "Abriendo el proyecto del juego…", "avisos": [], "datos": {}, "desde": Time.get_ticks_msec(), "cambio": Time.get_ticks_msec()}
	if pid <= 0:
		trabajo.estado = "error"
		trabajo.mensaje = "No se pudo lanzar %s." % probar.godot
		cambiado.emit(estado())
		return _err("lanzar", trabajo.mensaje)
	_espera = 0.0
	cambiado.emit(estado())
	return {"lanzamiento": id, "pid": pid, "ruta": ruta, "formato": formato, "guardado_antes": guardado, "informe": informe, "registro": registro}


## Huella del nucleo tal como lo registra el addon, en un servicio aparte:
## la app sustituye algunas ordenes (vista) y su servicio no es comparable
## con el del proyecto del juego.
func huella_nucleo() -> String:
	var limpio = Servicio.new(ContextoHeadless.new(get_tree()))
	Registro.registrar_todo(limpio)
	var h := Registro.huella(limpio)
	limpio.contexto.liberar()
	return h


func _cancelar(_a: Dictionary, _tx) -> Dictionary:
	if not en_curso():
		return _err("sin_paquete", "No hay ninguna exportación en curso.")
	# El juego corta su paso actual al ver el archivo; si no responde, se
	# cierra el proceso. La salida solo se escribe al final por renombrado.
	if _carpeta_juego() != "":
		var g := FileAccess.open(_carpeta_juego().path_join("cancelar"), FileAccess.WRITE)
		if g != null: g.close()
	var hijo := int(trabajo.datos.get("pid_paso", 0))
	if hijo > 0 and OS.is_process_running(hijo): OS.kill(hijo)
	if OS.is_process_running(int(trabajo.pid)): OS.kill(int(trabajo.pid))
	_fijar("cancelado", "Exportación cancelada.")
	return estado()


## Cerrar REE no debe dejar un Godot exportando minutos sin nadie que vea
## el resultado: se cancela igual que con el boton.
func _exit_tree() -> void:
	if en_curso():
		_cancelar({}, null)


## Carpeta de trabajo del juego (user:// del proyecto del juego), segun su
## informe; "" si aun no la ha dicho.
func _carpeta_juego() -> String:
	var r := str(trabajo.datos.get("registro", ""))
	return r.get_base_dir() if r != "" else ""


func _process(delta: float) -> void:
	if not en_curso():
		return
	_espera += delta
	if _espera < SONDEO:
		return
	_espera = 0.0
	sondear()


func sondear() -> void:
	var datos: Variant = null
	if FileAccess.file_exists(trabajo.informe):
		datos = JSON.parse_string(FileAccess.get_file_as_string(trabajo.informe))
	if datos is Dictionary and str(datos.get("lanzamiento", "")) == trabajo.lanzamiento:
		if str(datos.get("estado", "")) != str(trabajo.datos.get("estado", "")):
			trabajo.cambio = Time.get_ticks_msec()
		trabajo.datos = datos
		trabajo.avisos = datos.get("avisos", [])
	var info: Dictionary = trabajo.datos
	var vivo := OS.is_process_running(int(trabajo.pid))
	var fases := {"preparando": "Preparando el mapa con el jugador…", "empaquetando": "Reuniendo el nivel y sus dependencias…", "importando": "Importando el nivel (puede tardar unos minutos)…", "exportando": "Creando el ejecutable…"}
	match str(info.get("estado", "")):
		"error":
			_fijar("error", "No se pudo exportar el nivel jugable: %s" % str(info.get("mensaje", "error desconocido")), str(info.get("fase", "")))
		"terminado":
			var mb := float(info.get("bytes", 0)) / 1048576.0
			trabajo.bytes = int(info.get("bytes", 0))
			_fijar("terminado", "Nivel jugable guardado en %s (%.1f MB)." % [trabajo.ruta, mb] + (" Avisos: " + " · ".join(trabajo.avisos) if not trabajo.avisos.is_empty() else ""))
		var fase:
			if not vivo:
				_fijar("fallo", "El proyecto del juego se cerró sin terminar. Registro: %s" % trabajo.registro)
			elif Time.get_ticks_msec() - int(trabajo.cambio) > SIN_RESPUESTA * 1000.0:
				_fijar("sin_respuesta", "Sigue en «%s» tras %d min; puedes esperar o cancelar. Registro: %s" % [fase, int(SIN_RESPUESTA / 60), trabajo.registro])
			else:
				_fijar(fase if fase != "" else "lanzando", fases.get(fase, "Abriendo el proyecto del juego…"))


func _fijar(nuevo: String, mensaje: String, fase := "") -> void:
	if trabajo.estado == nuevo and trabajo.mensaje == mensaje:
		return
	trabajo.estado = nuevo
	trabajo.mensaje = mensaje
	if fase != "": trabajo.fase = fase
	cambiado.emit(estado())


func _err(codigo: String, mensaje: String) -> Dictionary:
	return {"error": {"codigo": codigo, "mensaje": mensaje}}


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
