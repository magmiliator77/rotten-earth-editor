@tool
extends RefCounted
## Bloque 3 del nivel 1: autoria de la progresion original (objetos que se
## recogen, accesos que piden objetos o puntos, oleadas que dan los puntos)
## como nodos editables. Los nodos llevan los scripts de juego/ y funcionan al
## jugar sin el editor (ver juego/progresion_ree.gd).
##
## Estructura fija, la que lee ProgresionREE:
##   Progresion (ProgresionREE)
##     Objetos/<nombre>   ObjetoProgresionREE   (objeto, nombre, zona)
##     Accesos/<nombre>   AccesoREE             (zona, nombre, objetos, coste)
##       <entrada>        EntradaAccesoREE      (tamano; capa 5)
## Todo comando valida antes de tocar nada y es un paso de deshacer. Mover y
## borrar son transformar_nodo y eliminar_nodo, como cualquier nodo.

const Ids := preload("res://addons/editor_nivel/nucleo/ids.gd")
const Valores := preload("res://addons/editor_nivel/nucleo/valores.gd")
const Progresion := preload("res://addons/editor_nivel/juego/progresion_ree.gd")
const Objeto := preload("res://addons/editor_nivel/juego/objeto_progresion.gd")
const Acceso := preload("res://addons/editor_nivel/juego/acceso.gd")
const Entrada := preload("res://addons/editor_nivel/juego/entrada_acceso.gd")

const NOMBRE := "Progresion"
## Capas 1 y 3: el jugador choca y el horneado de navegacion la ve (mascara 4).
const CAPA_ENTRADA := 5
## Campos de configurar_progresion: [tipo, minimo, maximo].
const CAMPOS := {
	"nombre_nivel": ["texto"], "arma_inicial": ["texto"], "oleadas_automaticas": ["booleano"],
	"enemigos_base": ["entero", 1, 50], "incremento": ["numero", 0.0, 10.0], "maximo_a_la_vez": ["entero", 1, 40],
	"alcance_interaccion": ["numero", 0.5, 50.0], "distancia_minima_aparicion": ["numero", 0.0, 500.0],
}

var _servicio: WeakRef
var s: Object:
	get:
		return _servicio.get_ref()


func _init(servicio) -> void:
	_servicio = weakref(servicio)


func registrar() -> void:
	var ref := {"tipo": "nodo", "requerido": true}
	var args_prog := {}
	for k in CAMPOS:
		args_prog[k] = {"tipo": CAMPOS[k][0], "descripcion": ("%s..%s" % [CAMPOS[k][1], CAMPOS[k][2]]) if CAMPOS[k].size() == 3 else ""}
	s.registrar("configurar_progresion", {
		"descripcion": "Parametros de partida del mapa (nodo Progresion; se crea si falta): nombre_nivel del HUD, arma_inicial (vacio = desarmado), oleadas_automaticas, enemigos_base, incremento y maximo_a_la_vez de las oleadas (los puntos de matar caminantes pagan los accesos), alcance_interaccion de E y distancia_minima_aparicion. Solo cambia los campos indicados; un paso de deshacer.",
		"args": args_prog,
		"escribe": true,
	}, _configurar_progresion)
	s.registrar("crear_objeto_progresion", {
		"descripcion": "Coloca un objeto de progresion (pieza que se recoge con E y piden los accesos). posicion = punto de apoyo en el suelo; la pieza flota 1 m encima. objeto es el id que nombran los accesos y no se puede repetir. zona ('03') indica en que zona esta, para comprobar la secuencia.",
		"args": {
			"objeto": {"tipo": "texto", "requerido": true},
			"nombre": {"tipo": "texto", "defecto": ""},
			"zona": {"tipo": "texto", "defecto": ""},
			"posicion": {"tipo": "vector3", "requerido": true},
		},
		"escribe": true,
	}, _crear_objeto)
	s.registrar("configurar_objeto_progresion", {
		"descripcion": "Cambia id, nombre o zona de un objeto de progresion. Al cambiar el id se actualizan los accesos que lo piden (renombrar_en_accesos).",
		"args": {
			"nodo": ref,
			"objeto": {"tipo": "texto"},
			"nombre": {"tipo": "texto"},
			"zona": {"tipo": "texto"},
			"renombrar_en_accesos": {"tipo": "booleano", "defecto": true},
		},
		"escribe": true,
	}, _configurar_objeto)
	s.registrar("crear_acceso", {
		"descripcion": "Crea el acceso que cierra una zona ('04' o 'Z04'), compartido por todas sus entradas: se abre con E junto a cualquiera si el jugador lleva todos los objetos y paga coste puntos. Despues se le anaden entradas con crear_entrada_acceso. Una zona solo puede tener un acceso.",
		"args": {
			"zona": {"tipo": "texto", "requerido": true},
			"nombre": {"tipo": "texto", "defecto": ""},
			"objetos": {"tipo": "lista", "defecto": [], "descripcion": "Ids de objeto necesarios."},
			"coste": {"tipo": "entero", "defecto": 0},
		},
		"escribe": true,
	}, _crear_acceso)
	s.registrar("configurar_acceso", {
		"descripcion": "Cambia zona, nombre, objetos o coste de un acceso.",
		"args": {
			"nodo": ref,
			"zona": {"tipo": "texto"},
			"nombre": {"tipo": "texto"},
			"objetos": {"tipo": "lista"},
			"coste": {"tipo": "entero"},
		},
		"escribe": true,
	}, _configurar_acceso)
	s.registrar("crear_entrada_acceso", {
		"descripcion": "Anade a un acceso un bloque que tapa una entrada de su zona: caja de tamano centrada en posicion (global), girada rotacion_y_grados; capa 5, la del nivel 1 (bloquea al jugador y al horneado de navegacion).",
		"args": {
			"acceso": ref,
			"posicion": {"tipo": "vector3", "requerido": true},
			"rotacion_y_grados": {"tipo": "numero", "defecto": 0.0},
			"tamano": {"tipo": "vector3", "defecto": [32, 14, 2]},
		},
		"escribe": true,
	}, _crear_entrada)
	s.registrar("configurar_entrada_acceso", {
		"descripcion": "Cambia el tamano de una entrada de acceso.",
		"args": {"nodo": ref, "tamano": {"tipo": "vector3", "requerido": true}},
		"escribe": true,
	}, _configurar_entrada)
	s.registrar("consultar_progresion", {
		"descripcion": "Progresion del mapa: parametros, objetos, accesos con sus entradas, problemas (objeto pedido que no existe, id o zona repetidos, acceso sin entradas, objeto sin acceso que lo pida) y la secuencia logica que la resuelve con puntos de sobra, abriendo una zona en cuanto se puede y recogiendo los objetos de las zonas abiertas. No prueba rutas: eso lo hace el horneado (comprobar_nivel) y Probar.",
	}, _consultar)


func _raiz() -> Node:
	return s.contexto.raiz()


func _err(codigo: String, mensaje: String) -> Dictionary:
	return {"error": {"codigo": codigo, "mensaje": mensaje}}


func progresion() -> Node:
	var r := _raiz()
	if r == null:
		return null
	var p := r.get_node_or_null(NOMBRE)
	return p if p != null and p.has_method("_es_progresion_ree") else null


## Progresion con sus dos contenedores, creados en la transaccion si faltan.
func _asegurar(tx) -> Variant:
	var r := _raiz()
	if r == null:
		return _err("sin_escena", "No hay escena abierta.")
	var p := progresion()
	if p == null:
		if r.get_node_or_null(NOMBRE) != null:
			return _err("nombre_ocupado", "Ya hay un nodo %s que no es de progresion." % NOMBRE)
		p = Node3D.new()
		p.set_script(Progresion)
		p.name = NOMBRE
		p.set_meta(Ids.META, Ids.nuevo())
		tx.crear_nodo(r, p, r)
		tx.anotar("creado", p, r)
	for nombre in ["Objetos", "Accesos"]:
		if p.get_node_or_null(nombre) == null:
			var c := Node3D.new()
			c.name = nombre
			c.set_meta(Ids.META, Ids.nuevo())
			tx.crear_nodo(p, c, r)
			tx.anotar("creado", c, r)
	return p


static func zona_normal(v: Variant) -> String:
	var t := str(v).strip_edges().trim_prefix("Z").trim_prefix("z")
	if t == "":
		return ""
	if not t.is_valid_int() or int(t) < 1 or int(t) > 99:
		return "!"
	return "%02d" % int(t)


static func _finito(v: Vector3) -> bool:
	return is_finite(v.x) and is_finite(v.y) and is_finite(v.z)


func _objetos() -> Array:
	var p := progresion()
	var o: Node = p.get_node_or_null("Objetos") if p != null else null
	return o.get_children().filter(func(n): return n.has_method("_es_objeto_progresion_ree")) if o != null else []


func _accesos() -> Array:
	var p := progresion()
	var a: Node = p.get_node_or_null("Accesos") if p != null else null
	return a.get_children().filter(func(n): return n.has_method("_es_acceso_ree")) if a != null else []


func _de_clase(ref: Variant, metodo: String, que: String) -> Variant:
	var n: Node = s.indice.resolver(_raiz(), ref)
	if n == null or not n.has_method(metodo):
		return _err("nodo_no_encontrado", "No hay %s %s." % [que, JSON.stringify(ref)])
	return n


func _id_valido(t: String) -> bool:
	return t != "" and t.length() <= 64 and t.is_valid_identifier()


func _lista_ids(v: Variant) -> Variant:
	if not v is Array:
		return _err("valor_invalido", "objetos debe ser una lista de ids.")
	var salida := PackedStringArray()
	for x in v:
		if not x is String or not _id_valido(x):
			return _err("valor_invalido", "Id de objeto no valido: %s (letras, numeros y _)." % JSON.stringify(x))
		if x in salida:
			return _err("valor_invalido", "El objeto %s esta repetido." % x)
		salida.append(x)
	return salida


# --- comandos ---------------------------------------------------------------

func _configurar_progresion(a: Dictionary, tx) -> Dictionary:
	var cambios := {}
	for k in CAMPOS:
		var v: Variant = a.get(k)
		if v == null:
			continue
		var def: Array = CAMPOS[k]
		match def[0]:
			"texto":
				v = str(v)
				if k == "arma_inicial" and v != "" and not (v as String).is_valid_identifier():
					return _err("valor_invalido", "arma_inicial debe ser un codigo de arma (p. ej. c19) o vacio.")
			"booleano":
				v = bool(v)
			"entero", "numero":
				if not (v is int or v is float) or not is_finite(float(v)):
					return _err("valor_invalido", "%s debe ser un numero." % k)
				if float(v) < def[1] or float(v) > def[2]:
					return _err("valor_invalido", "%s debe estar entre %s y %s." % [k, def[1], def[2]])
				v = int(v) if def[0] == "entero" else float(v)
		cambios[k] = v
	var p: Variant = _asegurar(tx)
	if p is Dictionary:
		return p
	for k in cambios:
		tx.propiedad(p, k, cambios[k])
	if not cambios.is_empty():
		tx.anotar("modificado", p, _raiz(), {"campo": "progresion"})
	return {"id": Ids.leer(p), "campos": _campos(p)}


func _campos(p: Node) -> Dictionary:
	var c := {}
	for k in CAMPOS:
		c[k] = p.get(k)
	return c


func _crear_objeto(a: Dictionary, tx) -> Dictionary:
	var id := str(a.objeto).strip_edges()
	if not _id_valido(id):
		return _err("valor_invalido", "objeto debe ser un id (letras, numeros y _).")
	for o in _objetos():
		if str(o.objeto) == id:
			return _err("duplicado", "Ya hay un objeto %s (%s)." % [id, o.name])
	var zona := zona_normal(a.zona)
	if zona == "!":
		return _err("valor_invalido", "zona debe ser '01'..'99' o 'Z01'.")
	var pos := Valores.vector3(a.posicion)
	if not _finito(pos):
		return _err("valor_invalido", "posicion no es finita.")
	var p: Variant = _asegurar(tx)
	if p is Dictionary:
		return p
	var n := Node3D.new()
	n.set_script(Objeto)
	n.objeto = id
	n.nombre = str(a.nombre) if str(a.nombre) != "" else id.capitalize()
	n.zona = zona
	n.name = "Objeto_" + id
	n.set_meta(Ids.META, Ids.nuevo())
	var contenedor: Node3D = p.get_node("Objetos")
	n.position = contenedor.global_transform.affine_inverse() * pos
	tx.crear_nodo(contenedor, n, _raiz())
	tx.anotar("creado", n, _raiz())
	return _objeto_json(n)


func _configurar_objeto(a: Dictionary, tx) -> Dictionary:
	var n: Variant = _de_clase(a.nodo, "_es_objeto_progresion_ree", "objeto de progresion")
	if n is Dictionary:
		return n
	if a.get("objeto") == null and a.get("nombre") == null and a.get("zona") == null:
		return _err("valor_invalido", "Indica objeto, nombre o zona.")
	var viejo := str(n.objeto)
	var nuevo := viejo
	if a.get("objeto") != null:
		nuevo = str(a.objeto).strip_edges()
		if not _id_valido(nuevo):
			return _err("valor_invalido", "objeto debe ser un id (letras, numeros y _).")
		for o in _objetos():
			if o != n and str(o.objeto) == nuevo:
				return _err("duplicado", "Ya hay un objeto %s." % nuevo)
	var zona: Variant = null
	if a.get("zona") != null:
		zona = zona_normal(a.zona)
		if zona == "!":
			return _err("valor_invalido", "zona debe ser '01'..'99' o 'Z01'.")
	if nuevo != viejo:
		tx.propiedad(n, "objeto", nuevo)
		if bool(a.get("renombrar_en_accesos", true)):
			for ac in _accesos():
				if viejo in ac.objetos:
					var l := PackedStringArray(ac.objetos)
					l[l.find(viejo)] = nuevo
					tx.propiedad(ac, "objetos", l)
					tx.anotar("modificado", ac, _raiz(), {"campo": "objetos"})
	if a.get("nombre") != null:
		tx.propiedad(n, "nombre", str(a.nombre))
	if zona != null:
		tx.propiedad(n, "zona", zona)
	tx.anotar("modificado", n, _raiz(), {"campo": "objeto_progresion"})
	return _objeto_json(n, {"objeto": nuevo, "nombre": str(a.nombre) if a.get("nombre") != null else str(n.nombre), "zona": zona if zona != null else str(n.zona)})


func _objeto_json(n: Node, sobre := {}) -> Dictionary:
	var g: Vector3 = (n as Node3D).global_position
	var d := {"id": Ids.leer(n), "nodo": str(n.name), "objeto": str(n.objeto), "nombre": str(n.nombre), "zona": str(n.zona), "posicion": [g.x, g.y, g.z]}
	d.merge(sobre, true)
	return d


func _crear_acceso(a: Dictionary, tx) -> Dictionary:
	var zona := zona_normal(a.zona)
	if zona == "" or zona == "!":
		return _err("valor_invalido", "zona debe ser '01'..'99' o 'Z01'.")
	for ac in _accesos():
		if str(ac.zona) == zona:
			return _err("duplicado", "La zona %s ya tiene el acceso %s." % [zona, ac.name])
	var objetos: Variant = _lista_ids(a.objetos)
	if objetos is Dictionary:
		return objetos
	if int(a.coste) < 0:
		return _err("valor_invalido", "coste no puede ser negativo.")
	var p: Variant = _asegurar(tx)
	if p is Dictionary:
		return p
	var n := Node3D.new()
	n.set_script(Acceso)
	n.zona = zona
	n.nombre = str(a.nombre) if str(a.nombre) != "" else "Acceso %s" % zona
	n.objetos = objetos
	n.coste = int(a.coste)
	n.name = "Acceso_" + zona
	n.set_meta(Ids.META, Ids.nuevo())
	tx.crear_nodo(p.get_node("Accesos"), n, _raiz())
	tx.anotar("creado", n, _raiz())
	return _acceso_json(n)


func _configurar_acceso(a: Dictionary, tx) -> Dictionary:
	var n: Variant = _de_clase(a.nodo, "_es_acceso_ree", "acceso")
	if n is Dictionary:
		return n
	var cambios := {}
	if a.get("zona") != null:
		var zona := zona_normal(a.zona)
		if zona == "" or zona == "!":
			return _err("valor_invalido", "zona debe ser '01'..'99' o 'Z01'.")
		for ac in _accesos():
			if ac != n and str(ac.zona) == zona:
				return _err("duplicado", "La zona %s ya tiene el acceso %s." % [zona, ac.name])
		cambios["zona"] = zona
	if a.get("nombre") != null:
		cambios["nombre"] = str(a.nombre)
	if a.get("objetos") != null:
		var objetos: Variant = _lista_ids(a.objetos)
		if objetos is Dictionary:
			return objetos
		cambios["objetos"] = objetos
	if a.get("coste") != null:
		if int(a.coste) < 0:
			return _err("valor_invalido", "coste no puede ser negativo.")
		cambios["coste"] = int(a.coste)
	if cambios.is_empty():
		return _err("valor_invalido", "Indica zona, nombre, objetos o coste.")
	for k in cambios:
		tx.propiedad(n, k, cambios[k])
	tx.anotar("modificado", n, _raiz(), {"campo": "acceso"})
	var j := _acceso_json(n)
	for k in cambios:
		j[k] = Array(cambios[k]) if cambios[k] is PackedStringArray else cambios[k]
	return j


func _acceso_json(n: Node) -> Dictionary:
	var entradas := []
	for e in n.entradas():
		var g: Vector3 = e.global_position
		entradas.append({"id": Ids.leer(e), "nodo": str(e.name), "posicion": [g.x, g.y, g.z], "rotacion_y_grados": rad_to_deg(e.global_rotation.y), "tamano": [e.tamano.x, e.tamano.y, e.tamano.z]})
	return {"id": Ids.leer(n), "nodo": str(n.name), "zona": str(n.zona), "nombre": str(n.nombre), "objetos": Array(n.objetos), "coste": int(n.coste), "entradas": entradas}


func _tamano(v: Variant) -> Variant:
	var t := Valores.vector3(v)
	if not _finito(t) or t.x <= 0 or t.y <= 0 or t.z <= 0 or t.x > 500 or t.y > 500 or t.z > 500:
		return _err("valor_invalido", "tamano debe ser positivo y menor de 500 m en los tres ejes.")
	return t


func _crear_entrada(a: Dictionary, tx) -> Dictionary:
	var ac: Variant = _de_clase(a.acceso, "_es_acceso_ree", "acceso")
	if ac is Dictionary:
		return ac
	var t: Variant = _tamano(a.tamano)
	if t is Dictionary:
		return t
	var pos := Valores.vector3(a.posicion)
	var giro := float(a.rotacion_y_grados)
	if not _finito(pos) or not is_finite(giro):
		return _err("valor_invalido", "posicion y rotacion_y_grados deben ser finitos.")
	var e := StaticBody3D.new()
	e.set_script(Entrada)
	e.tamano = t
	e.collision_layer = CAPA_ENTRADA
	e.collision_mask = 0
	e.name = "Entrada_%s_%d" % [ac.zona, ac.entradas().size()]
	e.set_meta(Ids.META, Ids.nuevo())
	var inv: Transform3D = (ac as Node3D).global_transform.affine_inverse()
	e.transform = inv * Transform3D(Basis(Vector3.UP, deg_to_rad(giro)), pos)
	tx.crear_nodo(ac, e, _raiz())
	tx.anotar("creado", e, _raiz())
	return {"id": Ids.leer(e), "nodo": str(e.name), "acceso": Ids.leer(ac), "tamano": [t.x, t.y, t.z]}


func _configurar_entrada(a: Dictionary, tx) -> Dictionary:
	var e: Variant = _de_clase(a.nodo, "_es_entrada_acceso_ree", "entrada de acceso")
	if e is Dictionary:
		return e
	var t: Variant = _tamano(a.tamano)
	if t is Dictionary:
		return t
	tx.propiedad(e, "tamano", t)
	tx.anotar("modificado", e, _raiz(), {"campo": "tamano"})
	return {"id": Ids.leer(e), "tamano": [t.x, t.y, t.z]}


func _consultar(_a: Dictionary, _tx) -> Dictionary:
	var p := progresion()
	if p == null:
		return {"existe": false, "objetos": [], "accesos": [], "problemas": [], "secuencia": [], "resuelta": true}
	var objetos := _objetos().map(func(o): return _objeto_json(o))
	var accesos := _accesos().map(func(ac): return _acceso_json(ac))
	var problemas := []
	var ids := {}
	for o in objetos:
		if ids.has(o.objeto):
			problemas.append({"codigo": "objeto_repetido", "mensaje": "El objeto %s esta repetido (%s y %s)." % [o.objeto, ids[o.objeto], o.nodo]})
		ids[o.objeto] = o.nodo
	var zonas := {}
	var pedidos := {}
	for ac in accesos:
		if zonas.has(ac.zona):
			problemas.append({"codigo": "zona_repetida", "mensaje": "La zona %s tiene dos accesos." % ac.zona})
		zonas[ac.zona] = ac
		if ac.entradas.is_empty():
			problemas.append({"codigo": "acceso_sin_entradas", "mensaje": "%s no tiene entradas: la zona %s no esta cerrada." % [ac.nodo, ac.zona], "nodo": ac.id})
		for id in ac.objetos:
			pedidos[id] = true
			if not ids.has(id):
				problemas.append({"codigo": "objeto_inexistente", "mensaje": "%s pide %s y no hay ese objeto." % [ac.nodo, id], "nodo": ac.id})
	for o in objetos:
		if not pedidos.has(o.objeto):
			problemas.append({"codigo": "objeto_sin_uso", "mensaje": "Ningun acceso pide %s." % o.objeto, "nodo": o.id})
	# Secuencia logica: los objetos de zonas sin acceso (o sin zona) estan
	# libres; los de una zona cerrada, cuando se abre. Puntos de sobra.
	var pasos := []
	var tengo := {}
	var abiertas := {}
	var avance := true
	while avance:
		avance = false
		for o in objetos:
			if not tengo.has(o.objeto) and (o.zona == "" or not zonas.has(o.zona) or abiertas.has(o.zona)):
				tengo[o.objeto] = true
				pasos.append("Recoger " + o.objeto)
				avance = true
		for ac in accesos:
			if abiertas.has(ac.zona):
				continue
			if ac.objetos.all(func(id): return tengo.has(id)):
				abiertas[ac.zona] = true
				pasos.append("Abrir %s%s" % [ac.zona, (" (%d puntos)" % ac.coste) if ac.coste > 0 else ""])
				avance = true
				break
	var cerradas := accesos.filter(func(ac): return not abiertas.has(ac.zona)).map(func(ac): return ac.zona)
	for z in cerradas:
		problemas.append({"codigo": "zona_inalcanzable", "mensaje": "La zona %s no se puede abrir con los objetos alcanzables." % z})
	return {"existe": true, "id": Ids.leer(p), "campos": _campos(p), "objetos": objetos, "accesos": accesos, "problemas": problemas, "secuencia": pasos, "resuelta": cerradas.is_empty()}
