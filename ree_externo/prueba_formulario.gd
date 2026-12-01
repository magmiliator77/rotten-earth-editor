extends SceneTree
## Prueba el formulario generado desde el esquema del bus, sin cargar ni
## crear logica de juego (las zonas siguen sin habilitar en la aplicacion).

const Formulario := preload("res://ree_externo/formulario.gd")

var app
var fallos := 0
var comprobaciones := 0


func _initialize() -> void:
	_ejecutar.call_deferred()


func comprobar(condicion: bool, mensaje: String) -> void:
	comprobaciones += 1
	if not condicion:
		fallos += 1
		printerr("FALLO: ", mensaje)


func _ejecutar() -> void:
	app = load("res://ree_externo/principal.tscn").instantiate()
	root.add_child(app)
	await process_frame
	await app._ejecutar("nueva_escena", {"ruta": "res://mapas/PruebaFormulario_%d.tscn" % Time.get_ticks_usec(), "nombre": "Formulario"})
	var f = Formulario.new()
	app.add_child(f)
	f.construir(app.servicio, "crear_pieza", ["forma", "nombre", "posicion", "tamano", "etapa"], {"nombre": "DesdeFormulario"})
	comprobar(f.disponible, "crear_pieza disponible en la aplicacion")
	comprobar(f.control("forma") is OptionButton, "Enumerado como desplegable")
	comprobar(f.control("posicion") is Array and f.control("posicion").size() == 3, "vector3 como tres campos")
	comprobar(f.control("nombre").text == "DesdeFormulario", "Valor inicial sustituye al defecto")
	comprobar(f.control("tamano")[0].value == 2.0, "Defecto del esquema")
	f.control("forma").select(app.servicio._comandos["crear_pieza"].args.forma.enum.find("rampa"))
	f.control("posicion")[0].value = 3.0
	var args: Dictionary = f.leer()
	comprobar(args.forma == "rampa" and args.posicion == [3.0, 0.0, 0.0] and args.nombre == "DesdeFormulario", "Lee valores con tipos del bus")
	var recibido := []
	f.enviado.connect(func(c, a): recibido.append([c, a]))
	var version: int = app.contexto.historial().version
	f._enviar()
	comprobar(recibido.size() == 1 and recibido[0][0] == "crear_pieza", "Enviar emite comando y argumentos")
	comprobar(app.contexto.historial().version == version and app.contexto.raiz().get_node_or_null("DesdeFormulario") == null, "El formulario no escribe en el mapa por si mismo")
	var r: Dictionary = await app._ejecutar(recibido[0][0], recibido[0][1])
	comprobar(r.get("ok", false), "El bus acepta lo que genera el formulario: " + str(r.get("errores", [])))
	comprobar(app.contexto.historial().version != version, "El cambio lo registra el bus")
	var pieza: Node = app.contexto.raiz().get_node_or_null("DesdeFormulario")
	comprobar(pieza != null and pieza.has_method("_es_pieza_roca"), "Se crea la pieza por el bus")
	await app._ejecutar("deshacer", {})
	comprobar(app.contexto.raiz().get_node_or_null("DesdeFormulario") == null, "Un deshacer la quita")
	f.mostrar_solo(["forma", "nombre"])
	comprobar(not f.leer().has("posicion") and f.leer().has("forma"), "Campos ocultos no se envian")
	# Zonas: portadas en el bloque A, el formulario las ofrece activas.
	var z = Formulario.new()
	app.add_child(z)
	z.construir(app.servicio, "crear_zona", ["tipo", "tamano", "danio", "intervalo", "color_niebla", "una_vez"], {"tipo": "ambiente"})
	comprobar(z.disponible and not z._boton.disabled, "crear_zona disponible en la app")
	comprobar(z.control("tipo") is OptionButton and z.control("tipo").item_count == 9, "Tipos de zona leidos del esquema")
	comprobar(z.leer().tipo == "ambiente", "Valor inicial del enumerado")
	comprobar(z.control("danio").step == 1.0 and z.leer().danio is int, "Entero con paso 1 y tipo int")
	comprobar(z.control("color_niebla") is ColorPickerButton and z.leer().color_niebla.size() == 4, "Color de niebla con selector de color")
	z.fijar({"danio": 9, "color_niebla": Color(1, 0, 0), "tipo": "danio"})
	comprobar(z.leer().danio == 9 and z.leer().tipo == "danio" and is_equal_approx(z.leer().color_niebla[0], 1.0), "fijar pone valores actuales")
	var m = Formulario.new()
	app.add_child(m)
	m.construir(app.servicio, "crear_mecanismo", ["recorrido", "duracion"], {}, "Aplicar")
	m.fijar({"recorrido": Vector3(0, 2.5, 0)})
	comprobar(m.control("recorrido") is Array and m.leer().recorrido == [0.0, 2.5, 0.0], "Recorrido como vector XYZ")
	# Lo que sigue sin portar se ve desactivado con el motivo y no se envia.
	var n = Formulario.new()
	app.add_child(n)
	n.construir(app.servicio, "jugar_escena")
	comprobar(not n.disponible and n.motivo.contains("port_completo") and n._boton.disabled, "Un comando no portado se muestra desactivado con motivo")
	var enviados := []
	n.enviado.connect(func(c, a): enviados.append(c))
	n._enviar()
	comprobar(enviados.is_empty(), "Un comando no disponible no se envia")
	comprobar(_buscar_area(app.contexto.raiz()) == null, "El formulario no crea zonas por si mismo")
	print("FORMULARIO: %d comprobaciones, %d fallos" % [comprobaciones, fallos])
	app.queue_free()
	await process_frame
	quit(0 if fallos == 0 else 1)


func _buscar_area(n: Node) -> Node:
	if n is Area3D: return n
	for h in n.get_children():
		var a := _buscar_area(h)
		if a != null: return a
	return null
