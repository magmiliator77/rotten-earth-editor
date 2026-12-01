@tool
extends RefCounted
## R4: zonas y mecanismos con comportamiento real en juego (ver
## docs/diseno/editor_nivel/MATRIZ_TUROK.md). Los nodos llevan los scripts de
## addons/editor_nivel/juego/, que funcionan al jugar sin el editor. Los
## enlaces emisor -> destino son ids persistentes (editor_nivel_id), los mismos
## de toda la API, y el visor los dibuja como lineas.

const Ids := preload("res://addons/editor_nivel/nucleo/ids.gd")
const Valores := preload("res://addons/editor_nivel/nucleo/valores.gd")
const Zona := preload("res://addons/editor_nivel/juego/zona.gd")
const Mecanismo := preload("res://addons/editor_nivel/juego/mecanismo.gd")
const Interruptor := preload("res://addons/editor_nivel/juego/interruptor.gd")
const Llave := preload("res://addons/editor_nivel/juego/llave.gd")
const Arranque := preload("res://addons/editor_nivel/juego/arranque.gd")

## Capa del jugador del juego (JugadorPrueba.tscn: collision_layer = 2).
const CAPA_JUGADOR := 2

var _servicio: WeakRef
var s: Object:
	get:
		return _servicio.get_ref()


func _init(servicio) -> void:
	_servicio = weakref(servicio)


func registrar() -> void:
	var ref := {"tipo": "nodo", "defecto": "."}
	var ids := {"tipo": "lista", "defecto": [], "descripcion": "Ids (o referencias) de los nodos destino."}
	s.registrar("crear_zona", {
		"descripcion": "Crea una zona (Area3D) con comportamiento en juego, como las propiedades de sector de Turok. Tipos: muerte, danio (danio cada intervalo s), checkpoint (reaparecer aqui o en destinos[0]), teletransporte (a destinos[0] o carga escena), ambiente (niebla), secreto, restringida (los enemigos no pasan: obstaculo al hornear), evento (activa destinos), fin_nivel. Forma: caja (tamano; posicion = centro de la base) o prisma (contorno [[x, z], ...] relativo a posicion, que queda en la base, y alto; concavos validos, sin autocruces). Para cambiar la forma despues: forma_zona.",
		"args": {
			"tipo": {"tipo": "texto", "requerido": true, "enum": Zona.TIPOS},
			"posicion": {"tipo": "vector3", "requerido": true},
			"tamano": {"tipo": "vector3", "defecto": [4, 3, 4]},
			"contorno": {"tipo": "lista", "defecto": [], "descripcion": "Planta [[x, z], ...] relativa a posicion (3 puntos o mas, sin autocruces; orden libre). Vacio = caja."},
			"alto": {"tipo": "numero", "defecto": 0.0, "descripcion": "Alto del prisma; 0 = tamano[1]."},
			"nombre": {"tipo": "texto", "defecto": ""},
			"padre": ref,
			"destinos": ids,
			"danio": {"tipo": "entero", "defecto": 4},
			"intervalo": {"tipo": "numero", "defecto": 1.0},
			"escena": {"tipo": "texto", "defecto": ""},
			"color_niebla": {"tipo": "lista", "descripcion": "[r, g, b] o [r, g, b, a].", "defecto": [0.32, 0.36, 0.3, 1]},
			"densidad_niebla": {"tipo": "numero", "defecto": 0.04},
			"una_vez": {"tipo": "booleano", "defecto": false},
		},
		"escribe": true,
	}, _crear_zona)
	s.registrar("forma_zona", {
		"descripcion": "Cambia la forma de una zona: prisma (contorno [[x, z], ...] en el espacio de la zona, desde su origen en la base, y alto) o caja (contorno vacio y tamano). Sustituye su colision (y el obstaculo de navegacion si es restringida) sin cambiar tipo ni destinos. Valida antes de tocar nada; un paso de deshacer.",
		"args": {
			"nodo": {"tipo": "nodo", "requerido": true},
			"contorno": {"tipo": "lista", "defecto": []},
			"alto": {"tipo": "numero", "defecto": 0.0, "descripcion": "0 = conservar el alto actual."},
			"tamano": {"tipo": "vector3", "descripcion": "Caja: medidas (por defecto las de la caja actual o 4x3x4)."},
		},
		"escribe": true,
	}, _forma_zona)
	s.registrar("crear_mecanismo", {
		"descripcion": "Crea un mecanismo jugable. puerta/plataforma: AnimatableBody3D con una pieza caja (tamano) que se desplaza recorrido en duracion s al activarse; espera>0 = vuelve sola; cerradura = llave necesaria; la puerta se abre tambien con E (usar_con_e). interruptor: area que activa destinos al pulsar E (modo usar) o al pisarla (modo pisar). llave: se recoge al tocarla; abre las puertas con cerradura igual. posicion = centro de la base.",
		"args": {
			"tipo": {"tipo": "texto", "requerido": true, "enum": ["puerta", "plataforma", "interruptor", "llave"]},
			"posicion": {"tipo": "vector3", "requerido": true},
			"tamano": {"tipo": "lista", "defecto": [], "descripcion": "[x, y, z]. Por defecto puerta 3x3x0.3, plataforma 3x0.4x3, interruptor 1.5x2x1.5 (area), llave 0.4."},
			"nombre": {"tipo": "texto", "defecto": ""},
			"padre": ref,
			"recorrido": {"tipo": "lista", "defecto": [], "descripcion": "Desplazamiento al activarse (espacio del padre). Por defecto puerta sube su alto, plataforma sube 3 m."},
			"duracion": {"tipo": "numero", "defecto": 1.0},
			"espera": {"tipo": "numero", "defecto": -1.0, "descripcion": "Segundos antes de volver sola; 0 = se queda. Por defecto puerta 0, plataforma 2."},
			"cerradura": {"tipo": "texto", "defecto": ""},
			"usar_con_e": {"tipo": "booleano", "defecto": true},
			"llave": {"tipo": "texto", "defecto": "roja"},
			"modo": {"tipo": "texto", "defecto": "usar", "enum": ["usar", "pisar"]},
			"destinos": ids,
			"una_vez": {"tipo": "booleano", "defecto": false},
		},
		"escribe": true,
	}, _crear_mecanismo)
	s.registrar("enlazar_destinos", {
		"descripcion": "Fija, anade o quita destinos de un emisor (zona evento/teletransporte/checkpoint o interruptor). Los destinos de evento e interruptor deben ser activables (puerta, plataforma).",
		"args": {
			"emisor": {"tipo": "nodo", "requerido": true},
			"destinos": ids,
			"accion": {"tipo": "texto", "defecto": "fijar", "enum": ["fijar", "anadir", "quitar"]},
		},
		"escribe": true,
	}, _enlazar_destinos)
	s.registrar("configurar_elemento", {
		"descripcion": "Cambia parametros de una zona, puerta, plataforma, interruptor o llave REE, solo los de su clase (los destinos van con enlazar_destinos y la forma con forma_zona). Zona: tipo, danio, intervalo, escena, color_niebla, densidad_niebla, una_vez; cambiar a o desde restringida rehace su obstaculo de navegacion. Puerta/plataforma: recorrido, duracion, espera, cerradura, usar_con_e. Interruptor: modo, una_vez. Llave: llave. Valida todo antes de tocar nada; un paso de deshacer.",
		"args": {
			"nodo": {"tipo": "nodo", "requerido": true},
			"campos": {"tipo": "objeto", "requerido": true, "descripcion": "{campo: valor}, p. ej. {\"tipo\": \"danio\", \"danio\": 10}."},
		},
		"escribe": true,
	}, _configurar_elemento)
	s.registrar("preparar_arranque", {
		"descripcion": "Prepara la escena para jugarla con el jugador real: anade (o actualiza) el nodo ArranqueREE, que al jugar instancia escena_jugador en Puntos/Inicio si la escena no trae jugador. Avisa si falta el marcador de inicio (crear_marcador tipo=inicio).",
		"args": {"escena_jugador": {"tipo": "texto", "defecto": "res://escenas/JugadorPrueba.tscn"}},
		"escribe": true,
	}, _preparar_arranque)
	s.registrar("consultar_mecanismos", {
		"descripcion": "Zonas, mecanismos, interruptores y llaves de la escena con sus parametros, sus destinos (resueltos) y los problemas: destino inexistente o no activable, teletransporte sin destino, cerradura sin llave en la escena.",
	}, _consultar)


func _raiz() -> Node:
	return s.contexto.raiz()


func _err(codigo: String, mensaje: String, extra: Dictionary = {}) -> Dictionary:
	var e := {"codigo": codigo, "mensaje": mensaje}
	e.merge(extra)
	return {"error": e}


## Referencias de destino -> ids persistentes (asigna id si no lo tenia).
func _ids_destino(lista: Array, tx) -> Variant:
	var res := PackedStringArray()
	for ref in lista:
		var n: Node = s.indice.resolver(_raiz(), ref)
		if n == null:
			return _err("nodo_no_encontrado", "No hay destino %s." % JSON.stringify(ref))
		var id := Ids.leer(n)
		if id == "":
			id = Ids.nuevo()
			tx.meta(n, Ids.META, id)
		if not id in res:
			res.append(id)
	return res


func _forma_caja(tam: Vector3, centro_base: bool) -> CollisionShape3D:
	var cs := CollisionShape3D.new()
	cs.name = "Forma"
	var caja := BoxShape3D.new()
	caja.size = tam
	cs.shape = caja
	if centro_base:
		cs.position.y = tam.y * 0.5
	return cs


## Lista [[x, z], ...] -> PackedVector2Array, o {error}.
func _leer_contorno(lista: Array) -> Variant:
	var pts := PackedVector2Array()
	for p in lista:
		if not (p is Array) or p.size() != 2 or not (p[0] is float or p[0] is int) or not (p[1] is float or p[1] is int):
			return _err("contorno_invalido", "contorno debe ser [[x, z], ...] (cada punto con dos numeros).", {"motivo": "formato"})
		pts.append(Vector2(float(p[0]), float(p[1])))
	return Zona.normalizar_contorno(pts)


## Forma pedida, validada: {contorno, alto, tamano} o {error}. Atomico: no toca
## nada, para que un contorno malo no deje la zona a medias.
func _forma_pedida(contorno: Array, alto: float, tam: Vector3) -> Dictionary:
	if contorno.is_empty():
		if tam.x <= 0 or tam.y <= 0 or tam.z <= 0:
			return _err("valor_invalido", "tamano debe ser positivo en los tres ejes.")
		return {"contorno": PackedVector2Array(), "alto": 0.0, "tamano": tam}
	var pts: Variant = _leer_contorno(contorno)
	if pts is Dictionary:
		return pts
	var h := alto if alto != 0.0 else tam.y
	var v := Zona.validar_contorno(pts, h)
	if not v.is_empty():
		var extra := v.duplicate()
		extra.erase("mensaje")
		return _err("contorno_invalido", v.mensaje, extra)
	return {"contorno": pts, "alto": h, "tamano": tam}


## Nodos de forma nuevos (colision y, si es restringida, obstaculo).
func _nodos_forma(tipo: String, f: Dictionary) -> Array:
	var nodos := []
	var huella := PackedVector3Array()
	var h: float
	if (f.contorno as PackedVector2Array).is_empty():
		var tam: Vector3 = f.tamano
		nodos.append(_forma_caja(tam, true))
		var hx := tam.x * 0.5
		var hz := tam.z * 0.5
		huella = PackedVector3Array([Vector3(-hx, 0, -hz), Vector3(hx, 0, -hz), Vector3(hx, 0, hz), Vector3(-hx, 0, hz)])
		h = tam.y
	else:
		h = f.alto
		var i := 0
		for forma in Zona.prismas(f.contorno, h):
			var cs := CollisionShape3D.new()
			cs.name = "Forma" if i == 0 else "Forma%d" % (i + 1)
			cs.shape = forma
			nodos.append(cs)
			i += 1
		# Mismo sentido de giro que la huella de la caja (area 2D positiva).
		var pts: PackedVector2Array = (f.contorno as PackedVector2Array).duplicate()
		if Zona.area_contorno(pts) < 0.0:
			pts.reverse()
		for q in pts:
			huella.append(Vector3(q.x, 0, q.y))
	if tipo == "restringida":
		# Huella de la zona como obstaculo que talla la malla al hornear: los
		# enemigos (que siguen la navegacion) no la cruzan.
		var ob := NavigationObstacle3D.new()
		ob.name = "Obstaculo"
		ob.vertices = huella
		ob.height = h
		ob.affect_navigation_mesh = true
		ob.carve_navigation_mesh = true
		ob.avoidance_enabled = false
		nodos.append(ob)
	return nodos


func _crear_zona(a: Dictionary, tx) -> Dictionary:
	var padre: Node = s.indice.resolver(_raiz(), a.padre)
	if padre == null:
		return _err("nodo_no_encontrado", "No hay padre %s." % JSON.stringify(a.padre))
	var forma := _forma_pedida(a.contorno, float(a.alto), Valores.vector3(a.tamano))
	if forma.has("error"):
		return forma
	var destinos: Variant = _ids_destino(a.destinos, tx)
	if destinos is Dictionary:
		return destinos
	var z := Area3D.new()
	z.set_script(Zona)
	z.name = str(a.nombre) if str(a.nombre) != "" else "Zona_" + str(a.tipo).capitalize()
	z.position = Valores.vector3(a.posicion)
	z.collision_layer = 0
	z.collision_mask = CAPA_JUGADOR
	z.monitorable = false
	z.tipo = str(a.tipo)
	z.contorno = forma.contorno
	z.alto = forma.alto
	for f in _nodos_forma(z.tipo, forma):
		z.add_child(f)
	z.danio = int(a.danio)
	z.intervalo = float(a.intervalo)
	z.destinos = destinos
	z.escena = str(a.escena)
	var cn: Array = a.color_niebla
	z.color_niebla = Color(float(cn[0]), float(cn[1]), float(cn[2]), float(cn[3]) if cn.size() > 3 else 1.0) if cn.size() >= 3 else Color(0.32, 0.36, 0.3)
	z.densidad_niebla = float(a.densidad_niebla)
	z.una_vez = bool(a.una_vez)
	z.set_meta(Ids.META, Ids.nuevo())
	tx.crear_nodo(padre, z, _raiz())
	tx.anotar("creado", z, _raiz())
	return {"id": Ids.leer(z), "nombre": str(z.name), "tipo": z.tipo, "destinos": Array(destinos), "forma": _forma_json(z)}


func _forma_json(z: Node) -> Dictionary:
	var n := 0
	for h in z.get_children():
		if h is CollisionShape3D:
			n += 1
	if z.es_prisma():
		var pts := []
		for q in z.contorno:
			pts.append([q.x, q.y])
		return {"forma": "prisma", "contorno": pts, "alto": z.alto, "prismas": n, "area": absf(Zona.area_contorno(z.contorno))}
	for h in z.get_children():
		if h is CollisionShape3D and h.shape is BoxShape3D:
			return {"forma": "caja", "tamano": Valores.a_json(h.shape.size)}
	return {"forma": "desconocida", "formas": n}


func _forma_zona(a: Dictionary, tx) -> Dictionary:
	var z: Node = s.indice.resolver(_raiz(), a.nodo)
	if z == null:
		return _err("nodo_no_encontrado", "No hay nodo %s." % JSON.stringify(a.nodo))
	if not z.has_method("_es_zona_ree"):
		return _err("no_es_zona", "%s no es una zona REE." % z.name)
	# Valores actuales por defecto: alto del prisma o de la caja.
	var caja_actual := Vector3(4, 3, 4)
	for h in z.get_children():
		if h is CollisionShape3D and h.shape is BoxShape3D:
			caja_actual = h.shape.size
	var alto_actual: float = z.alto if z.es_prisma() else caja_actual.y
	var tam: Vector3 = Valores.vector3(a.tamano) if a.get("tamano") != null else caja_actual
	var alto := float(a.alto) if float(a.alto) != 0.0 else alto_actual
	if (a.contorno as Array).is_empty() and a.get("tamano") == null and float(a.alto) != 0.0:
		tam.y = alto
	var forma := _forma_pedida(a.contorno, alto, tam)
	if forma.has("error"):
		return forma
	for h in z.get_children():
		if h is CollisionShape3D or h is NavigationObstacle3D:
			tx.eliminar_nodo(h)
	for f in _nodos_forma(str(z.tipo), forma):
		tx.crear_nodo(z, f, _raiz())
	tx.propiedad(z, "contorno", forma.contorno)
	tx.propiedad(z, "alto", forma.alto)
	# El color por tipo se pone en _ready o al cambiar el tipo: las formas
	# nuevas tambien lo necesitan (debug_color no entra en el deshacer: es solo
	# como se ve).
	z._colorear()
	tx.anotar("modificado", z, _raiz(), {"campo": "forma"})
	return {"id": Ids.leer(z), "nombre": str(z.name), "forma": _forma_json(z)}


func _crear_mecanismo(a: Dictionary, tx) -> Dictionary:
	var padre: Node = s.indice.resolver(_raiz(), a.padre)
	if padre == null:
		return _err("nodo_no_encontrado", "No hay padre %s." % JSON.stringify(a.padre))
	var tipo := str(a.tipo)
	var por_defecto := {"puerta": Vector3(3, 3, 0.3), "plataforma": Vector3(3, 0.4, 3), "interruptor": Vector3(1.5, 2, 1.5), "llave": Vector3(0.4, 0.4, 0.4)}
	var tam: Vector3 = Valores.vector3(a.tamano) if (a.tamano as Array).size() == 3 else por_defecto[tipo]
	if tam.x <= 0 or tam.y <= 0 or tam.z <= 0:
		return _err("valor_invalido", "tamano debe ser positivo en los tres ejes.")
	var destinos: Variant = _ids_destino(a.destinos, tx)
	if destinos is Dictionary:
		return destinos
	var nombre := str(a.nombre) if str(a.nombre) != "" else tipo.capitalize()
	var n: Node3D
	var pieza := {}  # args de la pieza visible, en coordenadas del mecanismo
	match tipo:
		"puerta", "plataforma":
			var m := AnimatableBody3D.new()
			m.set_script(Mecanismo)
			m.tipo = tipo
			m.recorrido = Valores.vector3(a.recorrido) if (a.recorrido as Array).size() == 3 else (Vector3(0, tam.y, 0) if tipo == "puerta" else Vector3(0, 3, 0))
			m.duracion = float(a.duracion)
			m.espera = float(a.espera) if float(a.espera) >= 0.0 else (0.0 if tipo == "puerta" else 2.0)
			m.cerradura = str(a.cerradura)
			m.usar_con_e = bool(a.usar_con_e)
			m.collision_layer = 0
			var fe := _forma_caja(tam, true)
			fe.name = Mecanismo.FORMA_EDITOR
			fe.disabled = true
			m.add_child(fe)
			n = m
			pieza = {"forma": "caja", "nombre": "Hoja" if tipo == "puerta" else "Tablero", "tamano": [tam.x, tam.y, tam.z], "posicion": [0, tam.y * 0.5, 0]}
		"interruptor":
			var i := Area3D.new()
			i.set_script(Interruptor)
			i.modo = str(a.modo)
			i.destinos = destinos
			i.una_vez = bool(a.una_vez)
			i.collision_layer = 0
			i.collision_mask = CAPA_JUGADOR
			i.monitorable = false
			i.add_child(_forma_caja(tam, true))
			n = i
			# Boton visible: un poste bajo en el centro del area.
			pieza = {"forma": "caja", "nombre": "Boton", "tamano": [0.3, 1.0, 0.3], "posicion": [0, 0.5, 0]}
		"llave":
			var l := Area3D.new()
			l.set_script(Llave)
			l.llave = str(a.llave)
			l.collision_layer = 0
			l.collision_mask = CAPA_JUGADOR
			l.monitorable = false
			l.add_child(_forma_caja(tam * 2.0, true))
			n = l
			pieza = {"forma": "prisma", "lados": 6, "radio": tam.x * 0.5, "altura": tam.y, "nombre": "Gema", "posicion": [0, tam.y * 0.5 + 0.6, 0], "colision": false}
	n.name = nombre
	n.position = Valores.vector3(a.posicion)
	n.set_meta(Ids.META, Ids.nuevo())
	tx.crear_nodo(padre, n, _raiz())
	tx.anotar("creado", n, _raiz())
	pieza["padre"] = Ids.leer(n)
	var r: Dictionary = await s._ejecutar_uno("crear_pieza", pieza, tx)
	if not r.get("ok", false):
		return _err("pieza", "No se pudo crear la pieza visible: %s" % str(r.get("errores")))
	return {"id": Ids.leer(n), "nombre": str(n.name), "tipo": tipo, "pieza": r.resultado.get("id", ""), "destinos": Array(destinos)}


func _preparar_arranque(a: Dictionary, tx) -> Dictionary:
	var raiz := _raiz()
	if raiz == null:
		return _err("sin_escena", "No hay escena abierta.")
	var ruta := str(a.escena_jugador)
	if not ResourceLoader.exists(ruta):
		return _err("no_existe", "No existe la escena del jugador %s." % ruta)
	var avisos := []
	if raiz.get_node_or_null("Puntos/Inicio") == null:
		avisos.append("Falta Puntos/Inicio: el jugador aparecera en el origen del ArranqueREE. Usa crear_marcador tipo=inicio.")
	var ar: Node = null
	for h in raiz.get_children():
		if h.has_method("_es_arranque_ree"):
			ar = h
	if ar == null:
		ar = Node3D.new()
		ar.set_script(Arranque)
		ar.name = "ArranqueREE"
		ar.escena_jugador = ruta
		ar.set_meta(Ids.META, Ids.nuevo())
		tx.crear_nodo(raiz, ar, raiz)
		tx.anotar("creado", ar, raiz)
	elif str(ar.escena_jugador) != ruta:
		tx.propiedad(ar, "escena_jugador", ruta)
		tx.anotar("modificado", ar, raiz, {"campo": "escena_jugador"})
	return {"id": Ids.leer(ar), "escena_jugador": ruta, "_avisos": avisos}


func _enlazar_destinos(a: Dictionary, tx) -> Dictionary:
	var e: Node = s.indice.resolver(_raiz(), a.emisor)
	if e == null:
		return _err("nodo_no_encontrado", "No hay emisor %s." % JSON.stringify(a.emisor))
	if not ("destinos" in e and (e.has_method("_es_zona_ree") or e.has_method("_es_interruptor_ree"))):
		return _err("no_es_emisor", "%s no es una zona ni un interruptor REE." % e.name)
	var nuevos: Variant = _ids_destino(a.destinos, tx)
	if nuevos is Dictionary:
		return nuevos
	var lista := PackedStringArray(e.destinos)
	match str(a.accion):
		"fijar":
			lista = nuevos
		"anadir":
			for id in nuevos:
				if not id in lista:
					lista.append(id)
		"quitar":
			lista = PackedStringArray(Array(lista).filter(func(x): return not x in nuevos))
	tx.propiedad(e, "destinos", lista)
	tx.anotar("modificado", e, _raiz(), {"campo": "destinos"})
	return {"id": Ids.leer(e), "destinos": Array(lista)}


## Campos que configurar_elemento admite por clase. Es una lista cerrada a
## proposito: la aplicacion externa no expone establecer_propiedad (permitiria
## tocar cualquier propiedad, incluido el script).
const CAMPOS_CLASE := {
	"zona": ["tipo", "danio", "intervalo", "escena", "color_niebla", "densidad_niebla", "una_vez"],
	"puerta": ["recorrido", "duracion", "espera", "cerradura", "usar_con_e"],
	"plataforma": ["recorrido", "duracion", "espera", "cerradura", "usar_con_e"],
	"interruptor": ["modo", "una_vez"],
	"llave": ["llave"],
}


## Valor convertido o {error}: mensaje legible por persona e IA.
func _valor_campo(campo: String, v: Variant) -> Variant:
	var numero := v is float or v is int
	match campo:
		"tipo":
			if not (v is String and v in Zona.TIPOS):
				return _err("valor_invalido", "tipo debe ser uno de %s." % ", ".join(Zona.TIPOS), {"campo": campo})
			return v
		"modo":
			if not (v is String and v in ["usar", "pisar"]):
				return _err("valor_invalido", "modo debe ser usar o pisar.", {"campo": campo})
			return v
		"danio":
			if not numero or float(v) < 0 or float(v) != floorf(float(v)):
				return _err("valor_invalido", "danio debe ser un entero de 0 o mas.", {"campo": campo})
			return int(v)
		"intervalo", "duracion":
			if not numero or not is_finite(float(v)) or float(v) <= 0.0:
				return _err("valor_invalido", "%s debe ser un numero positivo." % campo, {"campo": campo})
			return float(v)
		"densidad_niebla", "espera":
			if not numero or not is_finite(float(v)) or float(v) < 0.0:
				return _err("valor_invalido", "%s debe ser un numero de 0 o mas." % campo, {"campo": campo})
			return float(v)
		"una_vez", "usar_con_e":
			if not v is bool:
				return _err("valor_invalido", "%s debe ser verdadero o falso." % campo, {"campo": campo})
			return v
		"escena":
			if not v is String or (v != "" and (not v.begins_with("res://") or not v.ends_with(".tscn") or v.contains(".."))):
				return _err("valor_invalido", "escena debe ser vacia o una ruta res://....tscn.", {"campo": campo})
			return v
		"cerradura", "llave":
			if not v is String or (campo == "llave" and v.strip_edges() == ""):
				return _err("valor_invalido", "%s debe ser un texto%s." % [campo, " no vacio" if campo == "llave" else ""], {"campo": campo})
			return v.strip_edges()
		"color_niebla":
			if not (v is Array and v.size() in [3, 4] and v.all(func(c): return (c is float or c is int) and is_finite(float(c)))):
				return _err("valor_invalido", "color_niebla debe ser [r, g, b] o [r, g, b, a].", {"campo": campo})
			return Color(float(v[0]), float(v[1]), float(v[2]), float(v[3]) if v.size() > 3 else 1.0)
		"recorrido":
			if not (v is Array and v.size() == 3 and v.all(func(c): return (c is float or c is int) and is_finite(float(c)))):
				return _err("valor_invalido", "recorrido debe ser [x, y, z].", {"campo": campo})
			return Valores.vector3(v)
	return _err("campo_no_admitido", "Campo desconocido: %s." % campo, {"campo": campo})


func _configurar_elemento(a: Dictionary, tx) -> Dictionary:
	var n: Node = s.indice.resolver(_raiz(), a.nodo)
	if n == null:
		return _err("nodo_no_encontrado", "No hay nodo %s." % JSON.stringify(a.nodo))
	if not (n.has_method("_es_zona_ree") or n.has_method("_es_mecanismo_ree") or n.has_method("_es_interruptor_ree") or n.has_method("_es_llave_ree")):
		return _err("no_es_elemento", "%s no es una zona, mecanismo, interruptor ni llave REE." % n.name)
	var clase := _clase_ree(n)
	var campos: Dictionary = a.campos
	if campos.is_empty():
		return _err("valor_invalido", "campos esta vacio.")
	# Todo validado antes de tocar el nodo: un campo malo no deja nada a medias.
	var nuevos := {}
	for campo in campos:
		if not str(campo) in CAMPOS_CLASE[clase]:
			return _err("campo_no_admitido", "%s (%s) no tiene el campo '%s'. Admite: %s." % [n.name, clase, campo, ", ".join(CAMPOS_CLASE[clase])], {"campo": str(campo)})
		var v: Variant = _valor_campo(str(campo), campos[campo])
		if v is Dictionary and v.has("error"):
			return v
		nuevos[str(campo)] = v
	var tipo_antes: String = str(n.tipo) if clase == "zona" else ""
	for campo in nuevos:
		tx.propiedad(n, campo, nuevos[campo])
	if clase == "zona" and nuevos.has("tipo") and (tipo_antes == "restringida") != (nuevos.tipo == "restringida"):
		# El obstaculo de navegacion depende del tipo: se rehace con la forma
		# actual, igual que en forma_zona.
		for h in n.get_children():
			if h is NavigationObstacle3D:
				tx.eliminar_nodo(h)
		if nuevos.tipo == "restringida":
			for f in _nodos_forma("restringida", _forma_actual(n)):
				if f is NavigationObstacle3D:
					tx.crear_nodo(n, f, _raiz())
				else:
					f.free()
	tx.anotar("modificado", n, _raiz(), {"campos": nuevos.keys()})
	var salida := {}
	for campo in nuevos:
		salida[campo] = Valores.a_json(n.get(campo))
	return {"id": Ids.leer(n), "nombre": str(n.name), "clase": clase, "campos": salida}


## Forma actual de una zona en el formato de _forma_pedida.
func _forma_actual(z: Node) -> Dictionary:
	if z.es_prisma():
		return {"contorno": z.contorno, "alto": z.alto, "tamano": Vector3.ZERO}
	var caja := Vector3(4, 3, 4)
	for h in z.get_children():
		if h is CollisionShape3D and h.shape is BoxShape3D:
			caja = h.shape.size
	return {"contorno": PackedVector2Array(), "alto": 0.0, "tamano": caja}


## Todos los nodos REE de juego de la escena.
func _elementos() -> Array:
	var lista := []
	var raiz := _raiz()
	if raiz == null:
		return lista
	var pila: Array[Node] = [raiz]
	while not pila.is_empty():
		var n: Node = pila.pop_back()
		if n.has_method("_es_zona_ree") or n.has_method("_es_mecanismo_ree") or n.has_method("_es_interruptor_ree") or n.has_method("_es_llave_ree"):
			lista.append(n)
		pila.append_array(n.get_children())
	return lista


func _clase_ree(n: Node) -> String:
	if n.has_method("_es_zona_ree"):
		return "zona"
	if n.has_method("_es_mecanismo_ree"):
		return n.tipo
	if n.has_method("_es_interruptor_ree"):
		return "interruptor"
	return "llave"


func _consultar(_a: Dictionary, _tx) -> Dictionary:
	var raiz := _raiz()
	var elementos := _elementos()
	var llaves := {}
	for n in elementos:
		if n.has_method("_es_llave_ree"):
			llaves[str(n.llave)] = true
	var res := []
	var problemas := []
	for n in elementos:
		var clase := _clase_ree(n)
		var f := {"id": Ids.leer(n), "nombre": str(n.name), "clase": clase, "posicion": Valores.a_json((n as Node3D).global_position)}
		if clase == "zona":
			f["tipo"] = n.tipo
			f.merge(_forma_json(n))
			for k in ["danio", "intervalo", "escena", "densidad_niebla", "una_vez"]:
				f[k] = n.get(k)
		elif clase in ["puerta", "plataforma"]:
			for k in ["recorrido", "duracion", "espera", "cerradura", "usar_con_e"]:
				f[k] = Valores.a_json(n.get(k))
			if str(n.cerradura) != "" and not llaves.has(str(n.cerradura)):
				problemas.append({"id": f.id, "nombre": f.nombre, "problema": "cerradura_sin_llave", "mensaje": "%s necesita la llave '%s' y no hay ninguna en la escena." % [n.name, n.cerradura]})
		elif clase == "interruptor":
			f["modo"] = n.modo
		else:
			f["llave"] = n.llave
		if "destinos" in n:
			var ds := []
			for id in n.destinos:
				var d: Node = Ids.buscar(raiz, id)
				ds.append({"id": id, "nombre": str(d.name) if d != null else ""})
				var activador: bool = clase == "interruptor" or (clase == "zona" and n.tipo == "evento")
				if d == null:
					problemas.append({"id": f.id, "nombre": f.nombre, "problema": "destino_inexistente", "mensaje": "%s apunta a %s, que no existe." % [n.name, id]})
				elif activador and not d.has_method("activar"):
					problemas.append({"id": f.id, "nombre": f.nombre, "problema": "destino_no_activable", "mensaje": "%s activa %s, que no es una puerta ni una plataforma." % [n.name, d.name]})
			f["destinos"] = ds
			if clase == "zona" and n.tipo == "teletransporte" and str(n.escena) == "" and n.destinos.is_empty():
				problemas.append({"id": f.id, "nombre": f.nombre, "problema": "teletransporte_sin_destino", "mensaje": "%s no tiene marcador destino ni escena." % n.name})
			if clase in ["interruptor"] or (clase == "zona" and n.tipo == "evento"):
				if n.destinos.is_empty():
					problemas.append({"id": f.id, "nombre": f.nombre, "problema": "sin_destinos", "mensaje": "%s no activa nada." % n.name})
		res.append(f)
	return {"elementos": res, "problemas": problemas}
