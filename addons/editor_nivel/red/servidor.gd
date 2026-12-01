@tool
extends RefCounted
## Servidor local de la API: JSON por lineas sobre TCP, solo en 127.0.0.1.
##
## Peticion:  {"token": "...", "id": 1, "comando": "crear_csg", "args": {...}}
## Respuesta: {"id": 1, "ok": true, "resultado": {...}, "cambios": [...], ...}
##
## Se atiende un comando cada vez y en el hilo principal: el arbol de escena
## y el UndoRedo de Godot no se pueden tocar desde otros hilos. Por eso el
## dueño llama a sondear() en cada frame.

const Bloqueo := preload("res://addons/editor_nivel/nucleo/bloqueo.gd")

var servicio
var modo: String
var puerto := 0
var token := ""
var _tcp := TCPServer.new()
var _clientes: Array = []  # [{peer, buffer}]
var _cola: Array = []      # [{cliente, peticion}]
var _atendiendo := false
var conectados := 0


func _init(s, nombre_modo: String) -> void:
	servicio = s
	modo = nombre_modo


func iniciar(puerto_preferido: int) -> Error:
	var err := _tcp.listen(puerto_preferido, "127.0.0.1")
	if err != OK:
		# Ocupado (otro editor abierto): el sistema elige uno libre y el puente
		# lo encuentra en el archivo de conexion.
		err = _tcp.listen(0, "127.0.0.1")
	if err != OK:
		return err
	puerto = _tcp.get_local_port()
	token = Crypto.new().generate_random_bytes(16).hex_encode()
	Bloqueo.escribir_json("conexion_%s.json" % modo, {
		"modo": modo,
		"puerto": puerto,
		"token": token,
		"pid": OS.get_process_id(),
		"proyecto": ProjectSettings.globalize_path("res://"),
		"version_api": servicio.VERSION_API,
	})
	return OK


func detener() -> void:
	for c in _clientes:
		c.peer.disconnect_from_host()
	_clientes.clear()
	_tcp.stop()
	var actual := Bloqueo.leer_json("conexion_%s.json" % modo)
	if int(actual.get("pid", 0)) == OS.get_process_id():
		Bloqueo.borrar("conexion_%s.json" % modo)


func sondear() -> void:
	while _tcp.is_connection_available():
		var peer := _tcp.take_connection()
		peer.set_no_delay(true)
		_clientes.append({"peer": peer, "buffer": PackedByteArray()})
	var vivos := []
	for c in _clientes:
		var peer: StreamPeerTCP = c.peer
		peer.poll()
		if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			continue
		vivos.append(c)
		var disponibles := peer.get_available_bytes()
		if disponibles > 0:
			var datos: Array = peer.get_data(disponibles)
			if datos[0] == OK:
				c.buffer.append_array(datos[1])
				_extraer_lineas(c)
	_clientes = vivos
	conectados = _clientes.size()
	if not _atendiendo and not _cola.is_empty():
		_atender_siguiente()


func _extraer_lineas(c: Dictionary) -> void:
	while true:
		var fin: int = c.buffer.find(10)
		if fin < 0:
			return
		var linea: String = c.buffer.slice(0, fin).get_string_from_utf8()
		c.buffer = c.buffer.slice(fin + 1)
		if linea.strip_edges() != "":
			_cola.append({"cliente": c, "linea": linea})


func _atender_siguiente() -> void:
	_atendiendo = true
	var item: Dictionary = _cola.pop_front()
	var respuesta: Dictionary
	var peticion: Variant = JSON.parse_string(item.linea)
	if not (peticion is Dictionary):
		respuesta = {"ok": false, "errores": [{"codigo": "json_invalido", "mensaje": "La peticion no es un objeto JSON."}]}
	elif str(peticion.get("token", "")) != token:
		respuesta = {"ok": false, "errores": [{"codigo": "token_invalido", "mensaje": "Token ausente o incorrecto (ver conexion_%s.json)." % modo}]}
	else:
		var args: Variant = peticion.get("args", {})
		respuesta = await servicio.ejecutar(str(peticion.get("comando", "")), args if args is Dictionary else {}, "api")
	if peticion is Dictionary and peticion.has("id"):
		respuesta["id"] = peticion.id
	var peer: StreamPeerTCP = item.cliente.peer
	if peer.get_status() == StreamPeerTCP.STATUS_CONNECTED:
		var valores := preload("res://addons/editor_nivel/nucleo/valores.gd")
		peer.put_data((JSON.stringify(valores.a_json(respuesta)) + "\n").to_utf8_buffer())
	_atendiendo = false
