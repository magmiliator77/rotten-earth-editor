@tool
extends RefCounted
## Bus unico de comandos del editor de niveles.
##
## Todo cambio pasa por aqui, venga de un boton del panel o de la IA por la
## API: asi no puede existir una funcion que solo tenga uno de los dos. El
## servicio no sabe si corre dentro del editor o sin interfaz; eso lo resuelve
## el contexto (ContextoEditor / ContextoHeadless).

const Transaccion := preload("res://addons/editor_nivel/nucleo/transaccion.gd")
const IndiceIds := preload("res://addons/editor_nivel/nucleo/indice_ids.gd")

const VERSION_API := "0.2.0"

## origen: "ui", "api" o "prueba". Lo escucha el panel para enseñar tambien
## lo que hace la IA.
signal ejecutado(origen: String, nombre: String, args: Dictionary, respuesta: Dictionary)

## La seleccion de elementos y el contorno pertenecen a una escena: al
## cambiar de escena (API o pestana del editor) se descartan.
signal estado_escena_reiniciado
## Una vista previa se descarto porque otro comando iba a escribir.
signal previa_descartada

const Enlaces := preload("res://addons/editor_nivel/comandos/enlaces.gd")
var contexto: Object
var indice := IndiceIds.new()
## Vertices y caras seleccionados por pieza: {id_pieza: {vertices: [], caras: []}}.
## Vive aqui y no en el contexto porque es igual dentro y fuera del editor.
var subseleccion: Dictionary = {}
## Si esta activo, el clic en el visor elige elementos de la pieza seleccionada.
var modo_elementos := {"activo": false, "elige": "caras"}
## Ultimo vertice elegido {pieza, vertice}: destino de encajar_piezas.
var elemento_activo := {}
## Rejilla REE (comando rejilla) y contorno en curso (comando contorno).
var rejilla := {"activa": true, "paso": 0.5}
## Que hacen las flechas REE en modo elementos (comando modo_manipulador).
var manipulacion := {"modo": "mover"}
var contorno := {}
## Insercion con el raton en curso (comando insercion, hito R3).
var insercion := {}
## Vista previa del manipulador: cambios aplicados sin historial.
var _tx_previa = null
## Modulos de comandos: el servicio los mantiene vivos, porque el registro
## solo guarda Callables a sus metodos (que no retienen el objeto).
var modulos: Array = []
var _comandos: Dictionary = {}
var _orden: Array[String] = []
var _ocupado := false
## Raiz (instance id) a la que pertenecen subseleccion, elemento_activo y contorno.
var _escena_estado := 0


func _init(ctx: Object) -> void:
	contexto = ctx


## Si la escena editada ya no es aquella en la que se eligieron elementos o se
## empezo un contorno, ese estado se descarta (y se limpian sus marcas en la
## escena anterior, que puede seguir abierta en otra pestana). Asi ningun
## borrador se escribe en otra escena.
func vigilar_escena() -> void:
	var r: Node = contexto.raiz()
	var id := r.get_instance_id() if r != null else 0
	if id == _escena_estado:
		return
	# Una vista previa a medias pertenece a la escena anterior: se deshace.
	cancelar_previa()
	var habia := not subseleccion.is_empty() or not elemento_activo.is_empty() or not contorno.is_empty() or not insercion.is_empty()
	if _escena_estado != 0 and is_instance_id_valid(_escena_estado):
		var vieja: Node = instance_from_id(_escena_estado)
		var previa := vieja.get_node_or_null("_ContornoREE")
		if previa != null:
			vieja.remove_child(previa)
			previa.queue_free()
		for pid in subseleccion:
			var n: Node = indice.buscar(vieja, pid)
			if n != null and n.has_method("resaltar"):
				n.resaltar([], [])
	subseleccion.clear()
	elemento_activo = {}
	contorno = {}
	insercion = {}
	_escena_estado = id
	if habia:
		estado_escena_reiniciado.emit()


## Registra un comando.
## def: {descripcion, args: {nombre: {tipo, descripcion, requerido, defecto, enum}},
##       escribe: bool, en_lote: bool (por defecto true), requiere: Array[String]
##       (capacidades del entorno necesarias, p. ej. "render")}
## manejador: func(args: Dictionary, tx) -> Dictionary. Devuelve el resultado o
## {"error": {codigo, mensaje, ...}}. Puede ser una corrutina.
func registrar(nombre: String, def: Dictionary, manejador: Callable) -> void:
	var d := def.duplicate(true)
	d["nombre"] = nombre
	d["manejador"] = manejador
	if not d.has("args"):
		d["args"] = {}
	if not d.has("escribe"):
		d["escribe"] = false
	if not d.has("en_lote"):
		d["en_lote"] = true
	if not d.has("requiere"):
		d["requiere"] = []
	if not _comandos.has(nombre):
		_orden.append(nombre)
	_comandos[nombre] = d


func existe(nombre: String) -> bool:
	return _comandos.has(nombre)


func nombres() -> Array[String]:
	return _orden.duplicate()


## Descripcion publica (sin el manejador), con el esquema JSON listo para MCP.
func describir(nombre: String) -> Dictionary:
	var d: Dictionary = _comandos[nombre]
	var disponible := true
	var falta := []
	for cap in d.requiere:
		if not contexto.capacidades().get(cap, false):
			disponible = false
			falta.append(cap)
	return {
		"nombre": nombre,
		"descripcion": d.descripcion,
		"escribe": d.escribe,
		"en_lote": d.en_lote,
		"disponible": disponible,
		"falta": falta,
		"esquema": esquema_json(d.args),
	}


func describir_todo() -> Array:
	var lista := []
	for n in _orden:
		lista.append(describir(n))
	return lista


static func esquema_json(args: Dictionary) -> Dictionary:
	var props := {}
	var requeridos := []
	for nombre in args:
		var a: Dictionary = args[nombre]
		var p := _tipo_json(str(a.get("tipo", "any")))
		if a.has("descripcion"):
			p["description"] = a.descripcion
		if a.has("enum"):
			p["enum"] = a.enum
		if a.has("defecto"):
			p["default"] = a.defecto
		props[nombre] = p
		if a.get("requerido", false):
			requeridos.append(nombre)
	var e := {"type": "object", "properties": props, "additionalProperties": false}
	if not requeridos.is_empty():
		e["required"] = requeridos
	return e


static func _tipo_json(tipo: String) -> Dictionary:
	match tipo:
		"texto": return {"type": "string"}
		"numero": return {"type": "number"}
		"entero": return {"type": "integer"}
		"booleano": return {"type": "boolean"}
		"lista": return {"type": "array"}
		"objeto": return {"type": "object"}
		"vector3": return {"type": "array", "items": {"type": "number"}, "minItems": 3, "maxItems": 3}
		# Referencia a nodo: id estable, ruta relativa a la raiz o {"id"}/{"ruta"}.
		"nodo": return {"type": ["string", "object"]}
	return {}


## Vista previa (arrastre en el visor): aplica los comandos con la misma
## logica, validacion y arrastre de enlaces que ejecutar, pero sin registrar
## historial; la vista previa anterior se revierte antes. Un fallo no deja
## nada aplicado. Confirmar = cancelar_previa() y ejecutar el mismo comando.
func previsualizar(ordenes: Array) -> Dictionary:
	cancelar_previa()
	if _ocupado:
		return _error("previsualizar", "ocupado", "Hay otro comando en curso.")
	if ordenes.is_empty():
		return {"ok": true, "comando": "previsualizar", "resultado": {}, "cambios": [], "errores": [], "avisos": []}
	_ocupado = true
	vigilar_escena()
	var tx := Transaccion.new()
	for o in ordenes:
		var d: Variant = _comandos.get(o[0])
		if d == null or not d.escribe:
			tx.revertir()
			_ocupado = false
			return _error(str(o[0]), "no_permitido", "Solo se previsualizan comandos que editan la escena.")
		var r: Variant = await _ejecutar_uno(o[0], o[1], tx)
		if not (r is Dictionary) or not r.get("ok", false):
			tx.revertir()
			_ocupado = false
			return r if r is Dictionary else _error(str(o[0]), "interno", "Error interno de script.")
	_tx_previa = tx
	_ocupado = false
	return {"ok": true, "comando": "previsualizar", "resultado": {}, "cambios": tx.cambios.duplicate(), "errores": [], "avisos": []}


func cancelar_previa() -> void:
	if _tx_previa != null:
		_tx_previa.revertir()
		_tx_previa = null


func hay_previa() -> bool:
	return _tx_previa != null


## Ejecuta un comando. Nunca lanza: siempre devuelve una respuesta estructurada.
func ejecutar(nombre: String, args: Dictionary = {}, origen: String = "api") -> Dictionary:
	if _ocupado:
		return _responder(origen, nombre, args, _error(nombre, "ocupado", "Hay otro comando en curso."))
	# Nada se escribe encima de una vista previa: se descarta antes (y el
	# arrastre que la mostraba se cancela, ver previa_descartada). Las
	# consultas la respetan: ven lo mismo que se ve en el visor.
	if hay_previa() and (nombre == "lote" or (_comandos.has(nombre) and _comandos[nombre].escribe) or nombre in ["guardar", "abrir_escena", "nueva_escena", "deshacer", "rehacer"]):
		cancelar_previa()
		previa_descartada.emit()
	_ocupado = true
	vigilar_escena()
	# Sin tipo a proposito: si un manejador sufre un error de script, Godot
	# devuelve null; una asignacion tipada abortaria aqui y dejaria el
	# servicio ocupado para siempre.
	var r: Variant
	if nombre == "lote":
		r = await _ejecutar_lote(args, origen)
	else:
		r = await _ejecutar_uno(nombre, args, null)
	_ocupado = false
	vigilar_escena()
	# Un error de script dentro de una funcion tipada devuelve {} y no null.
	if not (r is Dictionary) or not r.has("ok"):
		r = _error(nombre, "interno", "El comando termino con un error interno de script; revisa la salida de Godot.")
	return _responder(origen, nombre, args, r)


func _responder(origen: String, nombre: String, args: Dictionary, r: Dictionary) -> Dictionary:
	ejecutado.emit(origen, nombre, args, r)
	return r


## tx_lote: si no es null, el comando forma parte de un lote y no registra su
## propia accion de deshacer.
func _ejecutar_uno(nombre: String, args: Dictionary, tx_lote: Variant) -> Dictionary:
	if not _comandos.has(nombre):
		return _error(nombre, "comando_desconocido", "No existe el comando '%s'. Usa describir_capacidades." % nombre)
	var d: Dictionary = _comandos[nombre]
	var validos := _validar(d, args)
	if validos.has("error"):
		return _error(nombre, validos.error.codigo, validos.error.mensaje, validos.error)
	if tx_lote != null and not d.en_lote:
		return _error(nombre, "no_permitido_en_lote", "'%s' no se puede usar dentro de un lote." % nombre)
	for cap in d.requiere:
		if not contexto.capacidades().get(cap, false):
			return _error(nombre, "no_disponible", "'%s' necesita la capacidad '%s', que este entorno (%s) no tiene." % [nombre, cap, contexto.modo()])
	if d.escribe:
		var bloqueo: String = contexto.motivo_solo_lectura()
		if bloqueo != "":
			return _error(nombre, "solo_lectura", bloqueo)
	var tx = tx_lote if tx_lote != null else Transaccion.new()
	var desde: int = tx.cambios.size()
	var res: Variant = await d.manejador.call(validos.args, tx)
	if not (res is Dictionary):
		# Un error de script en el manejador devuelve null: lo aplicado hasta
		# ahi se revierte para no dejar la escena a medias.
		if tx_lote == null:
			tx.revertir()
		return _error(nombre, "interno", "'%s' termino con un error interno de script; revisa la salida de Godot." % nombre)
	if res.has("error"):
		if tx_lote == null:
			tx.revertir()
		var e: Dictionary = res.error
		return _error(nombre, str(e.get("codigo", "error")), str(e.get("mensaje", "")), e)
	# Vertices enlazados (como los sectores de Turok): lo que el comando
	# cambio arrastra a sus vertices enlazados en la misma transaccion.
	if d.escribe:
		var arrastre: Dictionary = Enlaces.propagar(self, tx, desde)
		if arrastre.has("error"):
			if tx_lote == null:
				tx.revertir()
			return _error(nombre, str(arrastre.error.codigo), str(arrastre.error.mensaje), arrastre.error)
	var avisos: Array = res.get("_avisos", [])
	res.erase("_avisos")
	var cambios: Array = tx.cambios.duplicate() if tx_lote == null else []
	if tx_lote == null and d.escribe and not tx.vacia():
		contexto.registrar_accion("Editor nivel: " + nombre, tx)
	return {"ok": true, "comando": nombre, "resultado": res, "cambios": cambios, "errores": [], "avisos": avisos}


## Lote: una sola accion de deshacer. Si atomico (por defecto) y algo falla,
## se revierte todo lo aplicado. Un argumento "$N.campo" se sustituye por el
## campo del resultado del comando N del mismo lote (empieza en 0), para poder
## crear un nodo y usarlo en el paso siguiente sin conocer su id de antemano.
func _ejecutar_lote(args: Dictionary, _origen: String) -> Dictionary:
	var validos := _validar(_comandos["lote"], args)
	if validos.has("error"):
		return _error("lote", validos.error.codigo, validos.error.mensaje)
	var lista: Array = validos.args.comandos
	var atomico: bool = validos.args.atomico
	# Validar la estructura completa antes de aplicar el primer cambio.
	for i in lista.size():
		var paso: Variant = lista[i]
		if not (paso is Dictionary) or not (paso.get("comando") is String) or not (paso.get("args", {}) is Dictionary):
			return _error("lote", "paso_invalido", "El paso %d debe contener comando de texto y args objeto." % i, {"paso": i})
	var tx := Transaccion.new()
	var resultados := []
	for i in lista.size():
		var paso: Dictionary = lista[i]
		var nombre := str(paso.get("comando", ""))
		var a: Variant = _sustituir(paso.get("args", {}), resultados)
		if not (a is Dictionary):
			a = {}
		var r: Variant = await _ejecutar_uno(nombre, a, tx)
		if not (r is Dictionary) or not r.has("ok"):
			r = _error(nombre, "interno", "Error interno de script en el paso %d." % i)
		resultados.append(r)
		if not r.ok and atomico:
			tx.revertir()
			var e := _error("lote", "lote_fallido", "Fallo el paso %d (%s): %s" % [i, nombre, r.errores[0].mensaje])
			e["resultados"] = resultados
			e["errores"][0]["paso"] = i
			return e
	var cambios := tx.cambios.duplicate()
	if not tx.vacia():
		contexto.registrar_accion("Editor nivel: lote de %d" % lista.size(), tx)
	return {"ok": true, "comando": "lote", "resultado": {"resultados": resultados}, "cambios": cambios, "errores": [], "avisos": []}


func _sustituir(v: Variant, resultados: Array) -> Variant:
	if v is String and v.begins_with("$"):
		var partes: PackedStringArray = v.substr(1).split(".")
		if partes.size() >= 1 and partes[0].is_valid_int():
			var i := int(partes[0])
			if i >= 0 and i < resultados.size() and resultados[i].ok:
				var actual: Variant = resultados[i].resultado
				for k in range(1, partes.size()):
					if actual is Dictionary and actual.has(partes[k]):
						actual = actual[partes[k]]
					elif actual is Array and partes[k].is_valid_int() and int(partes[k]) >= 0 and int(partes[k]) < actual.size():
						# "$0.caras_nuevas.0": elementos de listas del resultado.
						actual = actual[int(partes[k])]
					else:
						return v
				return actual
		return v
	if v is Dictionary:
		var d := {}
		for k in v:
			d[k] = _sustituir(v[k], resultados)
		return d
	if v is Array:
		var l := []
		for e in v:
			l.append(_sustituir(e, resultados))
		return l
	return v


func _validar(d: Dictionary, args: Dictionary) -> Dictionary:
	var salida := {}
	var defs: Dictionary = d.args
	for k in args:
		if not defs.has(k):
			return {"error": {"codigo": "argumento_desconocido", "mensaje": "'%s' no admite el argumento '%s'. Admite: %s" % [d.nombre, k, ", ".join(defs.keys())], "argumento": k}}
	for k in defs:
		var a: Dictionary = defs[k]
		if args.has(k) and args[k] != null:
			var v: Variant = args[k]
			if not _tipo_ok(str(a.get("tipo", "any")), v):
				return {"error": {"codigo": "tipo_incorrecto", "mensaje": "'%s' debe ser %s." % [k, a.get("tipo", "any")], "argumento": k}}
			if a.has("enum") and not (v in a.enum):
				return {"error": {"codigo": "valor_no_permitido", "mensaje": "'%s' debe ser uno de %s." % [k, a.enum], "argumento": k}}
			salida[k] = v
		elif a.get("requerido", false):
			return {"error": {"codigo": "falta_argumento", "mensaje": "Falta el argumento '%s'." % k, "argumento": k}}
		elif a.has("defecto"):
			salida[k] = a.defecto
	return {"args": salida}


static func _tipo_ok(tipo: String, v: Variant) -> bool:
	match tipo:
		"texto": return v is String
		"numero": return v is float or v is int
		"entero": return v is int or (v is float and v == floor(v))
		"booleano": return v is bool
		"lista": return v is Array
		"objeto": return v is Dictionary
		"vector3":
			if not (v is Array) or v.size() != 3:
				return false
			for componente in v:
				if not (componente is int or componente is float) or not is_finite(float(componente)):
					return false
			return true
		"nodo": return v is String or v is Dictionary
	return true


func subseleccion_json() -> Array:
	var lista := []
	for id in subseleccion:
		var e: Dictionary = subseleccion[id]
		if not e.vertices.is_empty() or not e.caras.is_empty():
			lista.append({"pieza": id, "vertices": e.vertices, "caras": e.caras})
	return lista


static func _error(nombre: String, codigo: String, mensaje: String, extra: Dictionary = {}) -> Dictionary:
	var e := {"codigo": codigo, "mensaje": mensaje}
	for k in extra:
		if k != "codigo" and k != "mensaje":
			e[k] = extra[k]
	return {"ok": false, "comando": nombre, "resultado": {}, "cambios": [], "errores": [e], "avisos": []}
