@tool
extends RefCounted
const Ids := preload("res://addons/editor_nivel/nucleo/ids.gd")
const Valores := preload("res://addons/editor_nivel/nucleo/valores.gd")
const Catalogo := preload("res://scripts/catalogo_enemigos.gd")
const Aparicion := preload("res://addons/editor_nivel/juego/aparicion.gd")
var _servicio: WeakRef
var s: Object:
	get: return _servicio.get_ref()
func _init(servicio) -> void: _servicio = weakref(servicio)

static func catalogo() -> Array:
	var c := Catalogo.new()
	var lista := []
	for codigo in c.codigos(): lista.append(c.obtener(codigo))
	c.free()
	return lista

func registrar() -> void:
	var codigos := catalogo().map(func(d): return d.codigo)
	var campos := {"codigo": {"tipo": "texto", "enum": codigos, "defecto": "zombi_civil"}, "cantidad": {"tipo": "entero", "defecto": 1}, "intervalo": {"tipo": "numero", "defecto": 1.0}, "al_inicio": {"tipo": "booleano", "defecto": true}, "una_vez": {"tipo": "booleano", "defecto": true}}
	var crear := campos.duplicate(true)
	crear["posicion"] = {"tipo": "vector3", "requerido": true}
	crear["giro"] = {"tipo": "numero", "defecto": 0.0}
	s.registrar("catalogo_enemigos", {"descripcion": "Catalogo del juego sin reequilibrar: codigos, escenas y estadisticas."}, func(_a, _tx): return {"enemigos": catalogo()})
	s.registrar("crear_enemigo", {"descripcion": "Coloca una aparicion de enemigo orientable (+Z). En autoria solo marcador; en juego instancia el catalogo. al_inicio=false espera trigger. Cantidad 1..100, intervalo >=0.05s. Puede ser destino de eventos/interruptores.", "args": crear, "escribe": true}, _crear)
	var editar := campos.duplicate(true)
	for k in editar: editar[k].erase("defecto")
	editar["nodo"] = {"tipo": "nodo", "requerido": true}
	s.registrar("configurar_enemigo", {"descripcion": "Modifica solo parametros de una aparicion, con validacion atomica y deshacer.", "args": editar, "escribe": true}, _configurar)
	s.registrar("consultar_enemigos", {"descripcion": "Apariciones configuradas con IDs y parametros. La comprobacion de navegacion usa comprobar_nivel."}, _consultar)

func _error(m: String) -> Dictionary: return {"error": {"codigo": "valor_invalido", "mensaje": m}}

func _validar(d: Dictionary) -> Dictionary:
	if d.cantidad < 1 or d.cantidad > 100: return _error("cantidad debe estar entre 1 y 100.")
	if not is_finite(float(d.intervalo)) or d.intervalo < 0.05 or d.intervalo > 3600: return _error("intervalo debe estar entre 0.05 y 3600 segundos.")
	return {}

func _crear(a: Dictionary, tx) -> Dictionary:
	var v := _validar(a)
	if not v.is_empty(): return v
	if not is_finite(float(a.giro)): return _error("giro debe ser finito.")
	var r: Node3D = s.contexto.raiz()
	if r == null: return _error("Crea o abre un mapa primero.")
	var n := Aparicion.new()
	n.name = "Enemigo_" + str(a.codigo)
	n.set_meta(Ids.META, Ids.nuevo())
	for k in ["codigo", "cantidad", "intervalo", "al_inicio", "una_vez"]: n.set(k, a[k])
	n.transform = r.global_transform.affine_inverse() * Transform3D(Basis(Vector3.UP, deg_to_rad(a.giro)), Valores.vector3(a.posicion))
	tx.crear_nodo(r, n, r)
	tx.anotar("creado", n, r)
	return {"id": Ids.leer(n), "codigo": n.codigo}

func _configurar(a: Dictionary, tx) -> Dictionary:
	var r: Node = s.contexto.raiz()
	var n: Node = s.indice.resolver(r, a.nodo)
	if n == null or not n.has_method("_es_aparicion_ree"): return _error("Selecciona una aparicion REE.")
	var d := {}
	for k in ["codigo", "cantidad", "intervalo", "al_inicio", "una_vez"]: d[k] = a.get(k, n.get(k))
	var v := _validar(d)
	if not v.is_empty(): return v
	for k in d:
		if a.has(k): tx.propiedad(n, k, d[k])
	tx.anotar("modificado", n, r)
	return {"id": Ids.leer(n), "campos": d}

func _consultar(_a: Dictionary, _tx) -> Dictionary:
	var lista := []
	var problemas := []
	if s.contexto.raiz() == null: return {"enemigos": lista, "problemas": problemas}
	var enlazados := {}
	var todos: Array[Node] = [s.contexto.raiz()]
	while not todos.is_empty():
		var emisor: Node = todos.pop_back()
		if "destinos" in emisor and (emisor.has_method("_es_interruptor_ree") or (emisor.has_method("_es_zona_ree") and emisor.tipo == "evento")):
			for id in emisor.destinos: enlazados[str(id)] = true
		todos.append_array(emisor.get_children())
	var pila: Array[Node] = [s.contexto.raiz()]
	while not pila.is_empty():
		var n: Node = pila.pop_back()
		if n.has_method("_es_aparicion_ree"):
			var d := {"id": Ids.leer(n), "nombre": str(n.name), "posicion": Valores.a_json(n.global_position)}
			for k in ["codigo", "cantidad", "intervalo", "al_inicio", "una_vez"]: d[k] = n.get(k)
			lista.append(d)
			if not n.al_inicio and not enlazados.has(d.id):
				problemas.append({"id": d.id, "nombre": d.nombre, "mensaje": "%s no aparece al inicio ni tiene un disparador enlazado." % n.name})
		pila.append_array(n.get_children())
	return {"enemigos": lista, "problemas": problemas}
