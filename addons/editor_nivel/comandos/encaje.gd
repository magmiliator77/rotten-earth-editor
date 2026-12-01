@tool
extends RefCounted
## Encaje entre piezas (REE, hito R1).
##
## Tres operaciones distintas, que no se mezclan:
## - encajar_piezas: MUEVE una pieza (o un vertice) para que un vertice suyo
##   coincida con el de otra pieza. Las dos siguen siendo solidos separados.
## - alinear_piezas: iguala el minimo, centro o maximo de varias piezas en un eje.
## - fusionar_piezas: une varias piezas en una sola, quitando las caras que
##   coinciden enfrentadas. Solo si el resultado es un solido cerrado, sin
##   vertices que unan volumenes por un punto y en una sola pieza conexa;
##   si no, se rechaza explicando por que. Nunca se elimina volumen para
##   aparentar una soldadura.
## Ademas: duplicar_nodo, posar_en_suelo (tecla Fin, como End en Turok),
## ajustar_a_rejilla y deseleccionar_elementos (Esc).

const Ids := preload("res://addons/editor_nivel/nucleo/ids.gd")

const Enlaces := preload("res://addons/editor_nivel/comandos/enlaces.gd")
var _servicio: WeakRef
var s: Object:
	get:
		return _servicio.get_ref()


func _init(servicio) -> void:
	_servicio = weakref(servicio)


func registrar() -> void:
	var nodos := {"tipo": "lista", "defecto": [], "descripcion": "Ids o rutas de nodos. Vacio = segun la seleccion (ver cada comando)."}
	s.registrar("encajar_piezas", {
		"descripcion": "Hace coincidir un vertice de una pieza (origen) con el de otra (destino). mover=pieza traslada la pieza origen entera (las dos siguen siendo solidos separados); mover=vertice mueve solo ese vertice (cambia la forma, se valida). Sin argumentos: destino = vertice activo (el ultimo elegido), origen = el otro vertice seleccionado. Atajo en el visor: J.",
		"args": {
			"nodo_origen": {"tipo": "nodo"}, "vertice_origen": {"tipo": "entero"},
			"nodo_destino": {"tipo": "nodo"}, "vertice_destino": {"tipo": "entero"},
			"mover": {"tipo": "texto", "defecto": "pieza", "enum": ["pieza", "vertice"]},
		},
		"escribe": true,
	}, _encajar)
	s.registrar("alinear_piezas", {
		"descripcion": "Alinea las cajas globales de varias piezas en un eje (min, centro o max) con la de referencia (por defecto la ultima). Vacio = piezas con elementos seleccionados.",
		"args": {
			"nodos": nodos,
			"eje": {"tipo": "texto", "defecto": "y", "enum": ["x", "y", "z"]},
			"modo": {"tipo": "texto", "defecto": "min", "enum": ["min", "centro", "max"]},
			"referencia": {"tipo": "nodo"},
		},
		"escribe": true,
	}, _alinear)
	s.registrar("fusionar_piezas", {
		"descripcion": "Une varias piezas en la primera (conserva su id, nombre y transformacion; las demas se borran). Suelda vertices a menos de `tolerancia` y quita caras coincidentes enfrentadas. Se rechaza si el resultado no es un unico solido cerrado (p. ej. piezas que solo se tocan en un punto o arista, o caras en contacto que no coinciden vertice a vertice). Vacio = piezas con elementos seleccionados, la del vertice activo primero. Atajo: Ctrl+J.",
		"args": {"nodos": nodos, "tolerancia": {"tipo": "numero", "defecto": 0.0001}},
		"escribe": true,
	}, _fusionar)
	s.registrar("duplicar_nodo", {
		"descripcion": "Duplica un nodo (piezas con datos propios e ids nuevos) en el mismo sitio o desplazado en espacio global.",
		"args": {"nodo": {"tipo": "nodo", "requerido": true}, "desplazamiento": {"tipo": "vector3", "defecto": [0, 0, 0]}},
		"escribe": true,
	}, _duplicar)
	s.registrar("posar_en_suelo", {
		"descripcion": "Baja cada nodo hasta apoyarlo en la pieza o malla que tenga debajo (como End en el editor de Turok). Vacio = seleccion del editor. Atajo: Fin.",
		"args": {"nodos": nodos},
		"escribe": true,
	}, _posar)
	s.registrar("ajustar_a_rejilla", {
		"descripcion": "Redondea la posicion global de los nodos al paso de rejilla; con vertices=true tambien los vertices de las piezas.",
		"args": {"nodos": nodos, "paso": {"tipo": "numero", "defecto": 0.5}, "vertices": {"tipo": "booleano", "defecto": false}},
		"escribe": true,
	}, _rejilla)
	s.registrar("deseleccionar_elementos", {
		"descripcion": "Vacia la seleccion de vertices y caras de todas las piezas. Atajo: Esc en el visor.",
		"args": {},
		"en_lote": false,
	}, _deseleccionar)


# --- utilidades ---------------------------------------------------------------

func _raiz() -> Node:
	return s.contexto.raiz()


func _err(codigo: String, mensaje: String, extra: Dictionary = {}) -> Dictionary:
	var e := {"codigo": codigo, "mensaje": mensaje}
	e.merge(extra)
	return {"error": e}


static func _es_pieza(n: Variant) -> bool:
	return n is Node and n.has_method("_es_pieza_roca") and n.datos != null


func _nodo(ref: Variant) -> Node:
	return s.indice.resolver(_raiz(), ref)


## Lista de nodos de `refs`; si esta vacia, la de `por_defecto`.
func _lista(refs: Array, por_defecto: Callable) -> Variant:
	var salida := []
	if refs.is_empty():
		salida = por_defecto.call()
	else:
		for r in refs:
			var n := _nodo(r)
			if n == null:
				return _err("nodo_no_encontrado", "No hay nodo para %s." % JSON.stringify(r))
			if not n in salida:
				salida.append(n)
	return salida


func _piezas_seleccionadas() -> Array:
	var lista := []
	var activo: String = s.elemento_activo.get("pieza", "")
	if activo != "":
		var n: Node = s.indice.buscar(_raiz(), activo)
		if _es_pieza(n):
			lista.append(n)
	for id in s.subseleccion:
		var e: Dictionary = s.subseleccion[id]
		if e.vertices.is_empty() and e.caras.is_empty():
			continue
		var n: Node = s.indice.buscar(_raiz(), id)
		if _es_pieza(n) and not n in lista:
			lista.append(n)
	return lista


func _seleccion_editor() -> Array:
	var lista := []
	for n in s.contexto.seleccion():
		if n is Node3D:
			lista.append(n)
	return lista if not lista.is_empty() else _piezas_seleccionadas()


func _global_vertice(p: Node3D, id: int) -> Vector3:
	return p.global_transform * p.datos.posicion(id)


## Transformacion local que deja el nodo trasladado `delta` en espacio global.
func _trasladado(n: Node3D, delta: Vector3) -> Transform3D:
	var g := n.global_transform
	g.origin += delta
	var padre := n.get_parent()
	if padre is Node3D:
		return padre.global_transform.affine_inverse() * g
	return g


func _aabb_global(n: Node3D) -> AABB:
	if _es_pieza(n):
		return n.global_transform * n.datos.aabb()
	if n is VisualInstance3D:
		return n.global_transform * n.get_aabb()
	return AABB(n.global_position, Vector3.ZERO)


# --- encajar ------------------------------------------------------------------

func _encajar(a: Dictionary, tx) -> Dictionary:
	var origen: Node
	var v_origen := -1
	var destino: Node
	var v_destino := -1
	if a.get("nodo_destino") != null:
		destino = _nodo(a.nodo_destino)
		v_destino = int(a.get("vertice_destino", -1)) if a.get("vertice_destino") != null else -1
	elif not s.elemento_activo.is_empty():
		destino = s.indice.buscar(_raiz(), s.elemento_activo.pieza)
		v_destino = int(s.elemento_activo.vertice)
	if a.get("nodo_origen") != null:
		origen = _nodo(a.nodo_origen)
		v_origen = int(a.get("vertice_origen", -1)) if a.get("vertice_origen") != null else -1
	elif destino != null:
		# El otro vertice seleccionado, en una pieza distinta del destino.
		var candidatos := []
		for id in s.subseleccion:
			var n: Node = s.indice.buscar(_raiz(), id)
			if n == destino or not _es_pieza(n):
				continue
			for v in s.subseleccion[id].vertices:
				candidatos.append([n, int(v)])
		if candidatos.size() != 1:
			return _err("seleccion_ambigua", "Selecciona exactamente un vertice en la pieza que se mueve y, al final, el vertice destino en otra pieza (hay %d candidatos a origen)." % candidatos.size())
		origen = candidatos[0][0]
		v_origen = candidatos[0][1]
	if not _es_pieza(origen) or not _es_pieza(destino):
		return _err("sin_piezas", "encajar_piezas necesita una pieza origen y una destino con vertices (ver seleccionar_elementos).")
	if origen == destino:
		return _err("misma_pieza", "Origen y destino son la misma pieza: para unir vertices de una pieza usa soldar_vertices.")
	if origen.datos.indice_vertice(v_origen) < 0 or destino.datos.indice_vertice(v_destino) < 0:
		return _err("elemento_no_encontrado", "No existen los vertices %d / %d." % [v_origen, v_destino])
	var p_o := _global_vertice(origen, v_origen)
	var p_d := _global_vertice(destino, v_destino)
	var delta := p_d - p_o
	if str(a.mover) == "pieza":
		tx.propiedad(origen, "transform", _trasladado(origen, delta))
	else:
		var copia: Resource = origen.datos.copiar()
		copia.fijar_posicion(v_origen, origen.global_transform.affine_inverse() * p_d)
		var v: Dictionary = copia.validar()
		if not v.errores.is_empty():
			return _err("edicion_invalida", "Mover el vertice deja la pieza invalida: %s" % v.errores[0].mensaje, {"errores": v.errores})
		tx.propiedad(origen, "datos", copia)
	tx.anotar("modificado", origen, _raiz(), {"encajado_en": Ids.leer(destino)})
	return {"origen": Ids.leer(origen), "vertice_origen": v_origen, "destino": Ids.leer(destino), "vertice_destino": v_destino, "desplazamiento": [delta.x, delta.y, delta.z], "mover": a.mover}


# --- alinear ------------------------------------------------------------------

func _alinear(a: Dictionary, tx) -> Dictionary:
	var lista: Variant = _lista(a.nodos, _piezas_seleccionadas)
	if lista is Dictionary:
		return lista
	if lista.size() < 2:
		return _err("pocas_piezas", "Alinear necesita al menos dos nodos.")
	var ref: Node = lista[-1]
	if a.get("referencia") != null:
		ref = _nodo(a.referencia)
		if ref == null:
			return _err("nodo_no_encontrado", "No existe la referencia.")
	var eje := {"x": 0, "y": 1, "z": 2}[str(a.eje)] as int
	var valor := func(caja: AABB) -> float:
		match str(a.modo):
			"min": return caja.position[eje]
			"max": return caja.end[eje]
		return caja.get_center()[eje]
	var objetivo: float = valor.call(_aabb_global(ref))
	var movidos := []
	for n in lista:
		if n == ref or not n is Node3D:
			continue
		var d: float = objetivo - valor.call(_aabb_global(n))
		if absf(d) < 1e-9:
			continue
		var delta := Vector3.ZERO
		delta[eje] = d
		tx.propiedad(n, "transform", _trasladado(n, delta))
		tx.anotar("modificado", n, _raiz())
		movidos.append(Ids.leer(n))
	return {"referencia": Ids.leer(ref), "valor": objetivo, "movidos": movidos}


# --- fusionar -----------------------------------------------------------------

func _fusionar(a: Dictionary, tx) -> Dictionary:
	var lista: Variant = _lista(a.nodos, _piezas_seleccionadas)
	if lista is Dictionary:
		return lista
	if lista.size() < 2:
		return _err("pocas_piezas", "Fusionar necesita al menos dos piezas.")
	for n in lista:
		if not _es_pieza(n):
			return _err("no_es_pieza", "%s no es una PiezaRoca." % n.name)
	# Si una pieza cuelga de otra, borrar la de arriba se llevaria a la otra
	# (y con ella el resultado). Se rechaza antes de tocar nada.
	for i in lista.size():
		for j in lista.size():
			if i != j and lista[i].is_ancestor_of(lista[j]):
				return _err("jerarquia", "%s cuelga de %s: no se fusionan piezas que dependen una de otra. Reparenta una de ellas (reparentar_nodo) antes de fusionar." % [lista[j].name, lista[i].name])
	var base: Node3D = lista[0]
	var copia: Resource = base.datos.copiar()
	var vol_antes := 0.0
	for n in lista:
		vol_antes += n.datos.volumen() * absf(n.global_transform.basis.determinant())
	var inversa := base.global_transform.affine_inverse()
	for i in range(1, lista.size()):
		copia.combinar(lista[i].datos, inversa * lista[i].global_transform)
	var quitadas: int = copia.fusionar_coincidentes(float(a.tolerancia))
	var v: Dictionary = copia.validar()
	if not v.errores.is_empty():
		var motivo: String = v.errores[0].mensaje
		if v.errores[0].codigo == "no_cerrada":
			motivo = "las piezas se tocan por una arista o por caras que no coinciden vertice a vertice (divide las caras con subdividir_arista/dividir_cara para que coincidan, o usa encajar_piezas para dejarlas juntas sin fusionar)"
		return _err("fusion_invalida", "La union no seria un unico solido valido: %s." % motivo, {"errores": v.errores})
	var piezas_conexas := _componentes(copia)
	if piezas_conexas > 1:
		var caja: AABB = _aabb_global(lista[0])
		var tocan := false
		for i in range(1, lista.size()):
			if caja.grow(float(a.tolerancia) * 2.0).intersects(_aabb_global(lista[i])):
				tocan = true
		if tocan:
			return _err("fusion_invalida", "Las piezas se tocan, pero las caras en contacto no comparten vertices: la union serian %d solidos sueltos. Divide las caras con subdividir_arista/dividir_cara para que coincidan vertice a vertice, o dejalas juntas sin fusionar (encajar_piezas)." % piezas_conexas)
		return _err("fusion_invalida", "Las piezas no se tocan: la union serian %d solidos sueltos. Usa encajar_piezas para juntarlas primero." % piezas_conexas)
	var vol_despues: float = copia.volumen() * absf(base.global_transform.basis.determinant())
	if absf(vol_despues - vol_antes) > 1e-4 * maxf(vol_antes, 1.0):
		return _err("fusion_invalida", "La union cambiaria el volumen (%.4f -> %.4f m3): las piezas se solapan. Separalas o encajalas cara con cara." % [vol_antes, vol_despues])
	tx.propiedad(base, "datos", copia)
	# Enlaces de vertices con piezas de fuera: pasan a la pieza que queda.
	var enlaces_perdidos: Array = Enlaces.remapear_fusion(s, tx, base, lista, copia, float(a.tolerancia))
	var borradas := []
	var adoptados := []
	for i in range(1, lista.size()):
		# Los hijos guardados (marcadores, luces, logica...) pasan a la pieza
		# resultante con su posicion global; los derivados se regeneran.
		for h in lista[i].get_children():
			if h.owner != _raiz() or h.has_meta(&"editor_nivel_derivado"):
				continue
			var global: Variant = h.global_transform if h is Node3D else null
			tx.eliminar_nodo(h, false)
			tx.crear_nodo(base, h, _raiz(), false)
			if global != null:
				tx.propiedad(h, "global_transform", global)
			adoptados.append(Ids.leer(h) if Ids.leer(h) != "" else str(h.name))
		borradas.append(Ids.leer(lista[i]))
		s.subseleccion.erase(Ids.leer(lista[i]))
		tx.eliminar_nodo(lista[i])
	s.subseleccion.erase(Ids.leer(base))
	s.elemento_activo = {}
	base.resaltar([], [])
	tx.anotar("modificado", base, _raiz(), {"fusionadas": borradas})
	return {"id": Ids.leer(base), "borradas": borradas, "hijos_conservados": adoptados, "enlaces_perdidos": enlaces_perdidos, "caras_quitadas": quitadas * 2, "volumen": vol_despues, "num_caras": copia.caras.size()}


## Numero de componentes conexas (por vertices compartidos).
static func _componentes(d: Resource) -> int:
	var padre := {}
	for id in d.ids_vertices:
		padre[id] = id
	var raiz := func(x: int) -> int:
		while padre[x] != x:
			padre[x] = padre[padre[x]]
			x = padre[x]
		return x
	for c in d.caras:
		for k in range(1, c.size()):
			var ra: int = raiz.call(c[0])
			var rb: int = raiz.call(c[k])
			if ra != rb:
				padre[ra] = rb
	var raices := {}
	for id in d.ids_vertices:
		raices[raiz.call(id)] = true
	return raices.size()


# --- duplicar, posar, rejilla ------------------------------------------------

func _duplicar(a: Dictionary, tx) -> Dictionary:
	var n := _nodo(a.nodo)
	if n == null or not n is Node3D:
		return _err("nodo_no_encontrado", "No hay Node3D para %s." % JSON.stringify(a.nodo))
	if n == _raiz():
		return _err("es_raiz", "La raiz no se puede duplicar.")
	var copia: Node3D = n.duplicate()
	var nuevos := []
	for m in _con_descendientes(copia):
		if m.has_meta(&"editor_nivel_derivado"):
			continue
		if _es_pieza(m):
			m.datos = m.datos.copiar()
		if m.has_meta(Ids.META):
			m.set_meta(Ids.META, Ids.nuevo())
			nuevos.append(Ids.leer(m))
	var desp := Vector3(a.desplazamiento[0], a.desplazamiento[1], a.desplazamiento[2])
	copia.transform = _trasladado(n, desp)
	tx.crear_nodo(n.get_parent(), copia, _raiz())
	tx.anotar("creado", copia, _raiz(), {"duplicado_de": Ids.leer(n)})
	return {"id": Ids.leer(copia), "nombre": str(copia.name), "ids_nuevos": nuevos}


func _con_descendientes(n: Node) -> Array:
	var lista := [n]
	for h in n.get_children():
		lista.append_array(_con_descendientes(h))
	return lista


func _posar(a: Dictionary, tx) -> Dictionary:
	var lista: Variant = _lista(a.nodos, _seleccion_editor)
	if lista is Dictionary:
		return lista
	if lista.is_empty():
		return _err("sin_seleccion", "No hay nodos que posar.")
	var obstaculos := []
	_recoger_superficies(_raiz(), lista, obstaculos)
	var posados := []
	for n in lista:
		if not n is Node3D:
			continue
		var puntos := []
		if _es_pieza(n):
			for p in n.datos.vertices:
				puntos.append(n.global_transform * p)
		else:
			puntos.append(n.global_position)
		var caida := INF
		for p in puntos:
			for tri in obstaculos:
				var hit: Variant = Geometry3D.ray_intersects_triangle(p + Vector3.UP * 1e-4, Vector3.DOWN, tri[0], tri[1], tri[2])
				if hit != null:
					caida = minf(caida, p.y - hit.y)
		if caida == INF:
			return _err("sin_suelo", "No hay ninguna pieza ni malla debajo de %s." % n.name)
		if caida > 1e-6:
			tx.propiedad(n, "transform", _trasladado(n, Vector3.DOWN * caida))
			tx.anotar("modificado", n, _raiz())
		posados.append({"id": Ids.leer(n), "bajado": maxf(caida, 0.0)})
	return {"posados": posados}


## Triangulos globales de piezas y mallas que no estan en `excluir`.
func _recoger_superficies(n: Node, excluir: Array, salida: Array) -> void:
	if n in excluir or n.has_meta(&"editor_nivel_derivado"):
		return
	var t: PackedVector3Array
	var g: Transform3D
	if _es_pieza(n):
		t = n.datos.todos_los_triangulos()
		g = n.global_transform
	elif n is MeshInstance3D and n.mesh != null:
		t = n.mesh.get_faces()
		g = n.global_transform
	for k in range(0, t.size(), 3):
		salida.append([g * t[k], g * t[k + 1], g * t[k + 2]])
	for h in n.get_children():
		_recoger_superficies(h, excluir, salida)


func _rejilla(a: Dictionary, tx) -> Dictionary:
	var paso := float(a.paso)
	if paso <= 0.0:
		return _err("valor_invalido", "El paso de rejilla debe ser positivo.")
	var lista: Variant = _lista(a.nodos, _seleccion_editor)
	if lista is Dictionary:
		return lista
	var ajustados := []
	for n in lista:
		if not n is Node3D:
			continue
		var g: Vector3 = n.global_position
		var delta := g.snappedf(paso) - g
		if delta.length() > 1e-9:
			tx.propiedad(n, "transform", _trasladado(n, delta))
		if bool(a.vertices) and _es_pieza(n):
			var copia: Resource = n.datos.copiar()
			# tx.propiedad ya aplico la traslacion: global_transform la incluye.
			var g_nueva: Transform3D = n.global_transform
			var inv := g_nueva.affine_inverse()
			for k in copia.vertices.size():
				copia.vertices[k] = inv * (g_nueva * copia.vertices[k]).snappedf(paso)
			var v: Dictionary = copia.validar()
			if not v.errores.is_empty():
				return _err("edicion_invalida", "Ajustar los vertices de %s a la rejilla la deja invalida: %s" % [n.name, v.errores[0].mensaje])
			tx.propiedad(n, "datos", copia)
		tx.anotar("modificado", n, _raiz())
		ajustados.append(Ids.leer(n))
	return {"ajustados": ajustados, "paso": paso}


func _deseleccionar(_a: Dictionary, _tx) -> Dictionary:
	for id in s.subseleccion.keys():
		var n: Node = s.indice.buscar(_raiz(), id)
		if _es_pieza(n):
			n.resaltar([], [])
	s.subseleccion.clear()
	s.elemento_activo = {}
	return {}
