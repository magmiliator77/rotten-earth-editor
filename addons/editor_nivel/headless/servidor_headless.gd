extends SceneTree
## Editor de niveles sin interfaz: el mismo servicio y la misma API que dentro
## del editor, para trabajar con el editor cerrado o desde pruebas.
##
##   godot --headless --path celia-godot --script res://addons/editor_nivel/headless/servidor_headless.gd -- [--escena res://...tscn] [--puerto 47611]
##
## Se detiene con el comando "detener_servidor" o cerrando el proceso.

const Servicio := preload("res://addons/editor_nivel/nucleo/servicio.gd")
const Contexto := preload("res://addons/editor_nivel/nucleo/contexto_headless.gd")
const Registro := preload("res://addons/editor_nivel/nucleo/registro.gd")
const Servidor := preload("res://addons/editor_nivel/red/servidor.gd")

var servicio
var servidor
var _salir := false


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var puerto := 47611
	var escena := ""
	for i in args.size():
		if args[i] == "--puerto" and i + 1 < args.size():
			puerto = int(args[i + 1])
		elif args[i] == "--escena" and i + 1 < args.size():
			escena = args[i + 1]
	servicio = Servicio.new(Contexto.new(self))
	Registro.registrar_todo(servicio)
	servicio.registrar("detener_servidor", {
		"descripcion": "Solo sin interfaz: cierra este proceso (no guarda).",
		"en_lote": false,
	}, func(_a, _tx):
		_salir = true
		return {"detenido": true})
	if escena != "":
		var r: Dictionary = servicio.contexto.abrir_escena(escena)
		if r.has("error"):
			printerr("editor_nivel: ", r.error.mensaje)
	servidor = Servidor.new(servicio, "headless")
	var err: Error = servidor.iniciar(puerto)
	if err != OK:
		printerr("editor_nivel: no se pudo abrir el servidor: ", error_string(err))
		quit(1)
		return
	print("editor_nivel headless escuchando en 127.0.0.1:%d (conexion en %s)" % [servidor.puerto, ProjectSettings.globalize_path("user://editor_nivel/conexion_headless.json")])


func _process(_delta: float) -> bool:
	if servidor != null:
		servidor.sondear()
	if _salir and not servidor._atendiendo:
		# Un frame mas para que salga la respuesta antes de cerrar.
		servidor.sondear()
		servidor.detener()
		servicio.contexto.liberar()
		return true
	return false
