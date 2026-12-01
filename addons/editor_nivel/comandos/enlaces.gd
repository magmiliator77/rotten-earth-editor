@tool
extends RefCounted
## Vertices enlazados entre piezas, como los sectores de Turok que comparten
## vertices (manual pp. 17, 23-24 y 30, «attach»): las piezas siguen siendo
## solidos separados, pero el vertice enlazado es uno solo a efectos de
## edicion. Mover cualquiera de los dos deforma ambas piezas en el mismo paso
## de deshacer.
##
## El enlace se guarda como metadato en las dos piezas:
##   ree_enlaces = [{"v": vertice propio, "pieza": id de la otra, "w": su vertice}]
## y lo mantiene el post-paso propagar(), que el servicio llama despues de
## cada comando que escribe.

const Ids := preload("res://addons/editor_nivel/nucleo/ids.gd")
const META := &"ree_enlaces"
## Candado nativo de Godot: impide mover con el gizmo una pieza enlazada (su
## arrastre no pasaria por el bus y no propagaria). ree_candado marca que lo
## puso REE, para no quitar nunca un candado puesto por el usuario.
const CANDADO := &"_edit_lock_"
const CANDADO_REE := &"ree_candado"
## Candado que pone el modo elementos para ocultar el gizmo nativo.
const CANDADO_TEMPORAL := &"ree_candado_temporal"
const TOL := 1e-5
const ARISTA_MIN := 1e-4

var _servicio: WeakRef
var s: Object:
	get:
		return _servicio.get_ref()


func _init(servicio) -> void:
	_servicio = weakref(servicio)


func registrar() -> void:
	var nodo := {"tipo": "nodo"}
	s.registrar("enlazar_vertices", {
		"descripcion": "Une un vertice de una pieza con el de otra, como en Turok: el vertice origen se mueve a la posicion del destino y quedan enlazados (mover uno mueve el otro). Las piezas siguen separadas. Sin argumentos: destino = vertice activo (el ultimo elegido), origen = el otro vertice seleccionado en otra pieza. Atajo U en el visor.",
		"args": {"nodo_origen": nodo, "vertice_origen": {"tipo": "entero"}, "nodo_destino": nodo, "vertice_destino": {"tipo": "entero"}},
		"escribe": true,
	}, _enlazar)
	s.registrar("desenlazar_vertices", {
		"descripcion": "Quita los enlaces de un vertice (o de todos los vertices de la pieza si no se indica). No mueve nada. Sin argumentos: los vertices seleccionados.",
		"args": {"nodo": nodo, "vertice": {"tipo": "entero"}},
		"escribe": true,
	}, _desenlazar)
	s.registrar("consultar_enlaces", {
		"descripcion": "Enlaces de vertices de una pieza (o de toda la escena): separacion de cada par, los separados (p. ej. tras mover con el Inspector o mover un padre) y los rotos (pieza o vertice que ya no existe, o enlace sin su pareja).",
		"args": {"nodo": nodo},
	}, _consultar)
	s.registrar("reparar_enlaces", {
		"descripcion": "Arregla los enlaces separados o rotos de la escena. accion=juntar: el vertice del lado origen vuelve al del destino (se valida). accion=soltar: se quitan los enlaces separados. Los rotos siempre se quitan.",
		"args": {"accion": {"tipo": "texto", "defecto": "juntar", "enum": ["juntar", "soltar"]}},
		"escribe": true,
	}, _reparar)


func _raiz() -> Node:
	return s.contexto.raiz()


func _err(codigo: String, mensaje: String, extra: Dictionary = {}) -> Dictionary:
	var e := {"codigo": codigo, "mensaje": mensaje}
	e.merge(extra)
	return {"error": e}


static func _es_pieza(n: Variant) -> bool:
	return n is Node and is_instance_valid(n) and n.has_method("_es_pieza_roca")


static func enlaces(n: Node) -> Array:
	return (n.get_meta(META, []) as Array).duplicate(true)


static func _global(n: Node3D, v: int) -> Vector3:
	return n.global_transform * n.datos.posicion(v)


func _enlazar(a: Dictionary, tx) -> Dictionary:
	# El movimiento y la eleccion por seleccion son los de encajar_piezas
	# mover=vertice; aqui solo se anade el enlace.
	var args := {"mover": "vertice"}
	for k in ["nodo_origen", "vertice_origen", "nodo_destino", "vertice_destino"]:
		if a.get(k) != null:
			args[k] = a[k]
	var r: Dictionary = await s._ejecutar_uno("encajar_piezas", args, tx)
	if not r.ok:
		var e: Dictionary = r.errores[0].duplicate()
		e.mensaje = str(e.mensaje).replace("encajar_piezas", "enlazar_vertices")
		return {"error": e}
	var res: Dictionary = r.resultado
	var origen: Node = s.indice.buscar(_raiz(), res.origen)
	var destino: Node = s.indice.buscar(_raiz(), res.destino)
	var vo := int(res.vertice_origen)
	var vd := int(res.vertice_destino)
	var nulas := aristas_nulas(origen.datos)
	var degenerada: Node = origen
	if nulas.is_empty():
		nulas = aristas_nulas(destino.datos)
		degenerada = destino
	if not nulas.is_empty():
		return _err("arista_nula", "%s tendria una arista de longitud cero (%s): dos vertices de la misma pieza en el mismo punto. Elige otro vertice o suelda los de la pieza (soldar_vertices) antes de enlazar." % [degenerada.name, nulas[0]])
	for e in enlaces(origen):
		if int(e.v) == vo and e.pieza == res.destino and int(e.w) == vd:
			return _err("ya_enlazados", "Esos vertices ya estan enlazados.")
	var lo := enlaces(origen)
	lo.append({"v": vo, "pieza": res.destino, "w": vd, "destino": false})
	tx.meta(origen, META, lo)
	var ld := enlaces(destino)
	ld.append({"v": vd, "pieza": res.origen, "w": vo, "destino": true})
	tx.meta(destino, META, ld)
	tx.anotar("modificado", destino, _raiz(), {"enlazado_con": res.origen})
	return {"origen": res.origen, "vertice_origen": vo, "destino": res.destino, "vertice_destino": vd}


func _desenlazar(a: Dictionary, tx) -> Dictionary:
	var objetivos := []  # [pieza, vertice o -1]
	if a.get("nodo") != null:
		var n: Node = s.indice.resolver(_raiz(), a.nodo)
		if not _es_pieza(n):
			return _err("nodo_no_encontrado", "No hay pieza %s." % JSON.stringify(a.nodo))
		objetivos.append([n, int(a.vertice) if a.get("vertice") != null else -1])
	else:
		for id in s.subseleccion:
			var n: Node = s.indice.buscar(_raiz(), id)
			if _es_pieza(n):
				for v in s.subseleccion[id].vertices:
					objetivos.append([n, int(v)])
	if objetivos.is_empty():
		return _err("sin_seleccion", "Indica nodo (y vertice) o selecciona vertices.")
	var quitados := 0
	var nuevos := {}  # nodo -> lista de enlaces resultante
	for o in objetivos:
		var n: Node = o[0]
		var lista: Array = nuevos.get(n, enlaces(n))
		for e in lista.duplicate():
			if o[1] >= 0 and int(e.v) != o[1]:
				continue
			lista.erase(e)
			quitados += 1
			var otro: Node = s.indice.buscar(_raiz(), e.pieza)
			if _es_pieza(otro):
				var lo: Array = nuevos.get(otro, enlaces(otro))
				for f in lo.duplicate():
					if f.pieza == Ids.leer(n) and int(f.w) == int(e.v) and int(f.v) == int(e.w):
						lo.erase(f)
				nuevos[otro] = lo
		nuevos[n] = lista
	for n in nuevos:
		tx.meta(n, META, nuevos[n])
		tx.anotar("modificado", n, _raiz(), {"campo": "enlaces"})
	return {"quitados": quitados}


func _consultar(a: Dictionary, _tx) -> Dictionary:
	var piezas := []
	if a.get("nodo") != null:
		var n: Node = s.indice.resolver(_raiz(), a.nodo)
		if not _es_pieza(n):
			return _err("nodo_no_encontrado", "No hay pieza %s." % JSON.stringify(a.nodo))
		piezas.append(n)
	else:
		piezas = _todas_las_piezas()
	return diagnosticar(s, piezas)


func _todas_las_piezas() -> Array:
	var lista := []
	var pila: Array = [_raiz()]
	while not pila.is_empty():
		var n: Node = pila.pop_back()
		if _es_pieza(n):
			lista.append(n)
		for h in n.get_children():
			if h.owner == _raiz():
				pila.append(h)
	return lista


## Post-paso del servicio: las piezas que el comando acaba de cambiar
## (cambios desde el indice desde) arrastran a sus vertices enlazados, y estos
## a los suyos. Todo entra en la misma transaccion. Devuelve {} o {error}.
static func propagar(servicio: Object, tx, desde: int) -> Dictionary:
	var raiz: Node = servicio.contexto.raiz()
	if raiz == null:
		return {}
	var lideres := {}
	for k in range(desde, tx.cambios.size()):
		var c: Dictionary = tx.cambios[k]
		if c.get("tipo") in ["modificado", "creado"] and str(c.get("id", "")) != "":
			var n: Node = servicio.indice.buscar(raiz, c.id)
			if _es_pieza(n) and n.has_meta(META):
				lideres[n] = true
	if lideres.is_empty():
		normalizar(servicio, tx)
		return {}
	for p in lideres:
		for e in enlaces(p):
			if p.datos.indice_vertice(int(e.v)) < 0:
				# Soldar, sustituir datos u otra edicion topologica ha quitado un
				# vertice enlazado: no se adivina su sustituto.
				return {"error": {"codigo": "enlace_vertice_eliminado", "mensaje": "El vertice %d de %s esta enlazado con otra pieza y esta operacion lo elimina. Desenlazalo antes (desenlazar_vertices) y vuelve a enlazar despues." % [int(e.v), p.name]}}
		var nulas_p := aristas_nulas(p.datos)
		if not nulas_p.is_empty():
			return {"error": {"codigo": "enlace_invalido", "mensaje": "%s tiene vertices enlazados y quedaria con una arista de longitud cero (%s)." % [p.name, nulas_p[0]]}}
	var fijados := lideres.duplicate()
	var copias := {}  # nodo -> datos copiados
	var destinos := {}  # nodo -> {vertice: posicion global}
	var cola: Array = lideres.keys()
	var pasos := 0
	while not cola.is_empty():
		pasos += 1
		if pasos > 10000:
			return {"error": {"codigo": "enlace_invalido", "mensaje": "Demasiados enlaces encadenados."}}
		var p: Node3D = cola.pop_front()
		var datos_p: Resource = copias.get(p, p.datos)
		for e in enlaces(p):
			if datos_p.indice_vertice(int(e.v)) < 0:
				continue  # extremo propio inexistente: enlace roto, no mueve a nadie
			var q: Node = servicio.indice.buscar(raiz, e.pieza)
			if not _es_pieza(q) or q.datos.indice_vertice(int(e.w)) < 0:
				continue  # enlace roto: lo informa consultar_enlaces/comprobar_nivel
			var objetivo: Vector3 = p.global_transform * datos_p.posicion(int(e.v))
			var w := int(e.w)
			var ya: Dictionary = destinos.get(q, {})
			if ya.has(w):
				if (ya[w] as Vector3).distance_to(objetivo) > TOL:
					return {"error": {"codigo": "enlace_conflicto", "mensaje": "El vertice %d de %s esta enlazado a dos posiciones distintas a la vez." % [w, q.name]}}
				continue
			if lideres.has(q):
				# Las dos piezas las cambio el propio comando: deben coincidir.
				var actual: Vector3 = q.global_transform * q.datos.posicion(w)
				if actual.distance_to(objetivo) > TOL:
					return {"error": {"codigo": "enlace_conflicto", "mensaje": "%s y %s estan enlazadas y el comando las movio de forma distinta; desenlaza antes (desenlazar_vertices)." % [p.name, q.name]}}
				continue
			var actual_q: Vector3 = q.global_transform * copias.get(q, q.datos).posicion(w)
			ya[w] = objetivo
			destinos[q] = ya
			if actual_q.distance_to(objetivo) <= TOL:
				continue
			if not copias.has(q):
				copias[q] = q.datos.copiar()
			copias[q].fijar_posicion(w, q.global_transform.affine_inverse() * objetivo)
			if not fijados.has(q):
				fijados[q] = true
			cola.append(q)
	for q in copias:
		var v: Dictionary = copias[q].validar()
		if not v.errores.is_empty():
			return {"error": {"codigo": "enlace_invalido", "mensaje": "Arrastrar los vertices enlazados deja %s invalida: %s" % [q.name, v.errores[0].mensaje], "errores": v.errores}}
		var nulas := aristas_nulas(copias[q])
		if not nulas.is_empty():
			return {"error": {"codigo": "enlace_invalido", "mensaje": "Arrastrar los vertices enlazados deja en %s una arista de longitud cero (%s)." % [q.name, nulas[0]]}}
	for q in copias:
		tx.propiedad(q, "datos", copias[q])
		tx.anotar("modificado", q, raiz, {"por_enlace": true})
	normalizar(servicio, tx)
	return {}


static func _piezas_escena(raiz: Node) -> Array:
	var lista := []
	if raiz == null:
		return lista
	var pila: Array = [raiz]
	while not pila.is_empty():
		var n: Node = pila.pop_back()
		if _es_pieza(n):
			lista.append(n)
		for h in n.get_children():
			if h.owner == raiz:
				pila.append(h)
	return lista


static func _reciproco(n: Node, e: Dictionary, otro: Node) -> bool:
	var id := Ids.leer(n)
	for f in enlaces(otro):
		if str(f.pieza) == id and int(f.w) == int(e.v) and int(f.v) == int(e.w):
			return true
	return false


## Enlaces de las piezas dadas (o de toda la escena), clasificados. Solo lee:
## lo usa el plugin tras cada cambio nativo para avisar al momento.
static func diagnosticar(servicio: Object, piezas: Variant = null) -> Dictionary:
	var raiz: Node = servicio.contexto.raiz()
	var lista: Array = piezas if piezas != null else _piezas_escena(raiz)
	var salida := []
	var separados := []
	var rotos := []
	for n in lista:
		for e in enlaces(n):
			var otro: Node = servicio.indice.buscar(raiz, str(e.pieza))
			var fila := {"pieza": Ids.leer(n), "nombre": str(n.name), "vertice": int(e.v), "otra": str(e.pieza), "vertice_otra": int(e.w)}
			if n.datos.indice_vertice(int(e.v)) < 0 or not _es_pieza(otro) or otro.datos.indice_vertice(int(e.w)) < 0 or not _reciproco(n, e, otro):
				rotos.append(fila)
				continue
			fila["separacion"] = _global(n, int(e.v)).distance_to(_global(otro, int(e.w)))
			fila["nombre_otra"] = str(otro.name)
			salida.append(fila)
			if fila.separacion > 1e-4:
				separados.append(fila)
	return {"enlaces": salida, "separados": separados, "rotos": rotos}


## Aristas de longitud (casi) cero: el validador general no las rechaza, pero
## un enlace que junta dos vertices de la misma pieza degeneraria la pieza.
static func aristas_nulas(d: Resource) -> Array:
	var nulas := []
	for c in d.caras:
		for k in c.size():
			var a: int = c[k]
			var b: int = c[(k + 1) % c.size()]
			if d.posicion(a).distance_to(d.posicion(b)) < ARISTA_MIN:
				nulas.append("v%d-v%d" % [mini(a, b), maxi(a, b)])
	return nulas


## Reparar. Los rotos se quitan siempre. Con juntar, cada grupo de vertices
## enlazados entre si (una cadena A-B-C es un solo grupo) se resuelve entero
## antes de aplicar nada: el ancla es el vertice que no es origen de ningun
## enlace (el destino final de la cadena) y todos los demas van a su
## posicion. Varias anclas en sitios distintos, o ninguna (ciclo), es un
## error explicito sin cambios.
func _reparar(a: Dictionary, tx) -> Dictionary:
	var d := diagnosticar(s)
	var cambios := {}  # nodo -> lista nueva de enlaces
	var copias := {}
	var juntados := 0
	var soltados := 0
	var quitar: Array = d.rotos.duplicate()
	if str(a.accion) == "soltar":
		quitar.append_array(d.separados)
	for f in quitar:
		var n: Node = s.indice.buscar(_raiz(), f.pieza)
		var lista: Array = cambios.get(n, enlaces(n))
		for e in lista.duplicate():
			if int(e.v) == f.vertice and str(e.pieza) == f.otra and int(e.w) == f.vertice_otra:
				lista.erase(e)
				soltados += 1
		cambios[n] = lista
	if str(a.accion) == "juntar" and not d.separados.is_empty():
		# Grafo de vertices enlazados validos: clave "id_pieza:vertice".
		var vecinos := {}
		var es_origen := {}
		for f in d.enlaces:
			var x := "%s:%d" % [f.pieza, f.vertice]
			var y := "%s:%d" % [f.otra, f.vertice_otra]
			if not vecinos.has(x):
				vecinos[x] = []
			vecinos[x].append(y)
			es_origen[x] = es_origen.get(x, false)
		for n in _piezas_escena(_raiz()):
			for e in enlaces(n):
				if not e.get("destino", false):
					es_origen["%s:%d" % [Ids.leer(n), int(e.v)]] = true
		var visto := {}
		for f in d.separados:
			var inicio := "%s:%d" % [f.pieza, f.vertice]
			if visto.has(inicio):
				continue
			var grupo := []
			var pila := [inicio]
			visto[inicio] = true
			while not pila.is_empty():
				var x: String = pila.pop_back()
				grupo.append(x)
				for y in vecinos.get(x, []):
					if not visto.has(y):
						visto[y] = true
						pila.append(y)
			var anclas := grupo.filter(func(x): return not es_origen.get(x, false))
			if anclas.is_empty():
				return _err("anclas_incompatibles", "Los vertices enlazados %s forman un ciclo sin destino: no hay a donde juntarlos. Usa accion=soltar." % ", ".join(grupo))
			var objetivo := _pos_clave(anclas[0])
			for x in anclas:
				if _pos_clave(x).distance_to(objetivo) > 1e-4:
					return _err("anclas_incompatibles", "El grupo de vertices enlazados %s tiene varios destinos en sitios distintos. Usa accion=soltar o mueve los destinos a mano." % ", ".join(grupo))
			for x in grupo:
				if _pos_clave(x).distance_to(objetivo) <= TOL:
					continue
				var partes: PackedStringArray = x.split(":")
				var n: Node3D = s.indice.buscar(_raiz(), partes[0])
				if not copias.has(n):
					copias[n] = n.datos.copiar()
				copias[n].fijar_posicion(int(partes[1]), n.global_transform.affine_inverse() * objetivo)
				juntados += 1
	for n in copias:
		var v: Dictionary = copias[n].validar()
		var nulas := aristas_nulas(copias[n])
		if not v.errores.is_empty() or not nulas.is_empty():
			var motivo: String = v.errores[0].mensaje if not v.errores.is_empty() else "arista nula " + nulas[0]
			return _err("enlace_invalido", "Juntar los vertices de %s la deja invalida (%s). Usa accion=soltar." % [n.name, motivo])
	for n in copias:
		tx.propiedad(n, "datos", copias[n])
		tx.anotar("modificado", n, _raiz(), {"campo": "enlaces"})
	for n in cambios:
		tx.meta(n, META, cambios[n] if not cambios[n].is_empty() else null)
		tx.anotar("modificado", n, _raiz(), {"campo": "enlaces"})
	return {"juntados": juntados, "soltados": soltados}


func _pos_clave(x: String) -> Vector3:
	var partes: PackedStringArray = x.split(":")
	return _global(s.indice.buscar(_raiz(), partes[0]), int(partes[1]))


## Tras cada comando que escribe: quita enlaces que han perdido su pareja
## (pieza borrada, o copia duplicada que no debe heredar enlaces) y pone o
## quita el candado nativo segun la pieza tenga enlaces.
static func normalizar(servicio: Object, tx) -> void:
	var raiz: Node = servicio.contexto.raiz()
	for n in _piezas_escena(raiz):
		var lista := enlaces(n)
		var limpia := []
		for e in lista:
			var otro: Node = servicio.indice.buscar(raiz, str(e.pieza))
			if _es_pieza(otro) and otro != n and _reciproco(n, e, otro):
				limpia.append(e)
		if limpia.size() != lista.size():
			tx.meta(n, META, limpia if not limpia.is_empty() else null)
			tx.anotar("modificado", n, raiz, {"campo": "enlaces", "motivo": "pareja_perdida"})
		var quiere := not limpia.is_empty()
		if quiere and not n.has_meta(CANDADO_REE) and (not n.has_meta(CANDADO) or n.has_meta(CANDADO_TEMPORAL)):
			# Un candado temporal del modo elementos (ui/candado_elementos.gd)
			# no es del usuario: el enlace se lo queda. Se quita antes para
			# que el historial lo registre como puesto por el enlace y
			# deshacer lo quite; el modo elementos lo repone si sigue activo.
			if n.has_meta(CANDADO_TEMPORAL):
				n.remove_meta(CANDADO)
				n.remove_meta(CANDADO_TEMPORAL)
			tx.meta(n, CANDADO, true)
			tx.meta(n, CANDADO_REE, true)
		elif not quiere and n.has_meta(CANDADO_REE):
			tx.meta(n, CANDADO, null)
			tx.meta(n, CANDADO_REE, null)


## Fusion: antes de borrar las piezas absorbidas, sus enlaces con piezas de
## fuera pasan a la base con los ids de vertice del resultado (se buscan por
## posicion: soldar puede cambiar ids). Los enlaces entre piezas fusionadas
## quedan dentro del solido y se quitan. Devuelve los que no se conservaron.
static func remapear_fusion(servicio: Object, tx, base: Node3D, lista: Array, copia: Resource, tol: float) -> Array:
	var raiz: Node = servicio.contexto.raiz()
	var dentro := {}
	for n in lista:
		dentro[Ids.leer(n)] = true
	var id_base := Ids.leer(base)
	var inv := base.global_transform.affine_inverse()
	var nuevos_base := []
	var perdidos := []
	var externos := {}  # nodo externo -> lista
	for n in lista:
		for e in enlaces(n):
			if dentro.has(str(e.pieza)):
				continue
			if n.datos.indice_vertice(int(e.v)) < 0:
				perdidos.append("%s.v%d" % [n.name, int(e.v)])
				continue
			var p: Vector3 = inv * _global(n, int(e.v))
			var nuevo := -1
			for k in copia.vertices.size():
				if copia.vertices[k].distance_to(p) <= maxf(tol, TOL) * 10.0:
					nuevo = copia.ids_vertices[k]
			var otro: Node = servicio.indice.buscar(raiz, str(e.pieza))
			if nuevo < 0 or not _es_pieza(otro):
				perdidos.append("%s.v%d" % [n.name, int(e.v)])
				continue
			var ne: Dictionary = e.duplicate()
			ne.v = nuevo
			nuevos_base.append(ne)
			var lo: Array = externos.get(otro, enlaces(otro))
			for f in lo:
				if str(f.pieza) == Ids.leer(n) and int(f.w) == int(e.v):
					f.pieza = id_base
					f.w = nuevo
			externos[otro] = lo
	tx.meta(base, META, nuevos_base if not nuevos_base.is_empty() else null)
	for o in externos:
		tx.meta(o, META, externos[o])
	return perdidos
