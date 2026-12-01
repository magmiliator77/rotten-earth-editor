@tool
extends RefCounted
## Comandos H0: consulta, seleccion, nodos genericos, CSG, guardado, deshacer
## y captura. Son genericos a proposito: con crear_nodo + establecer_propiedad
## la IA puede montar cualquier nodo de Godot (luces, niebla, entorno) sin
## esperar a que exista un comando especifico.

const Ids := preload("res://addons/editor_nivel/nucleo/ids.gd")
const Valores := preload("res://addons/editor_nivel/nucleo/valores.gd")

var _servicio: WeakRef
var s: Object:
	get:
		return _servicio.get_ref()


func _init(servicio) -> void:
	# El servicio conserva nuestros Callables; evitar el ciclo de referencias.
	_servicio = weakref(servicio)


func registrar() -> void:
	var ref := {"tipo": "nodo", "descripcion": "Id estable (editor_nivel_id), ruta relativa a la raiz ('.' es la raiz) o {id}/{ruta}."}

	s.registrar("describir_capacidades", {
		"descripcion": "Lista todos los comandos con su esquema de argumentos, el entorno (editor o sin interfaz) y sus limites. Empieza siempre por aqui.",
	}, _describir_capacidades)

	s.registrar("estado", {
		"descripcion": "Escena abierta, si hay cambios sin guardar, historial de deshacer y seleccion actual.",
	}, _estado)

	s.registrar("lote", {
		"descripcion": "Ejecuta varios comandos como UNA accion de deshacer. atomico=true revierte todo si falla un paso. En los argumentos, '$N.campo' se sustituye por el campo del resultado del paso N (desde 0), p. ej. '$0.id'.",
		"args": {
			"comandos": {"tipo": "lista", "requerido": true, "descripcion": "Lista de {comando, args}."},
			"atomico": {"tipo": "booleano", "defecto": true},
		},
		"en_lote": false,
	}, func(_a, _tx): return {"error": {"codigo": "interno", "mensaje": "El lote lo resuelve el servicio."}})

	s.registrar("abrir_escena", {
		"descripcion": "Abre una escena para editarla (en el editor, la abre en una pestaña).",
		"args": {"ruta": {"tipo": "texto", "requerido": true, "descripcion": "res://..."}},
		"en_lote": false,
	}, func(a, _tx): return _o(s.contexto.abrir_escena(str(a.ruta))))

	s.registrar("nueva_escena", {
		"descripcion": "Crea, guarda y abre una escena nueva vacia.",
		"args": {
			"ruta": {"tipo": "texto", "requerido": true, "descripcion": "res://....tscn"},
			"tipo_raiz": {"tipo": "texto", "defecto": "Node3D"},
			"nombre": {"tipo": "texto", "defecto": ""},
			"sobrescribir": {"tipo": "booleano", "defecto": false},
		},
		"en_lote": false,
	}, _nueva_escena)

	s.registrar("guardar", {
		"descripcion": "Guarda la escena abierta en su archivo.",
		"en_lote": false,
	}, func(_a, _tx): return _o(s.contexto.guardar()))

	s.registrar("deshacer", {
		"descripcion": "Deshace la ultima accion de la escena (la haya hecho la persona o la IA).",
		"escribe": true,
		"en_lote": false,
	}, func(_a, _tx): return _o(s.contexto.deshacer()))

	s.registrar("rehacer", {
		"descripcion": "Rehace la ultima accion deshecha.",
		"escribe": true,
		"en_lote": false,
	}, func(_a, _tx): return _o(s.contexto.rehacer()))

	s.registrar("consultar_escena", {
		"descripcion": "Arbol de nodos con id, ruta, clase, posicion global y AABB si es visual.",
		"args": {
			"desde": ref.duplicate().merged({"defecto": "."}),
			"profundidad": {"tipo": "entero", "defecto": -1, "descripcion": "-1 sin limite."},
			"clase": {"tipo": "texto", "defecto": "", "descripcion": "Filtrar por clase (incluye herencia), p. ej. CSGShape3D."},
		},
	}, _consultar_escena)

	s.registrar("consultar_nodo", {
		"descripcion": "Todas las propiedades editables de un nodo (las mismas que el Inspector), o solo las pedidas.",
		"args": {
			"nodo": ref.duplicate().merged({"requerido": true}),
			"propiedades": {"tipo": "lista", "defecto": [], "descripcion": "Vacia = todas."},
		},
	}, _consultar_nodo)

	s.registrar("consultar_clase", {
		"descripcion": "Propiedades que admite una clase de Godot, para usar crear_nodo/establecer_propiedad sin adivinar.",
		"args": {"clase": {"tipo": "texto", "requerido": true}},
	}, _consultar_clase)

	s.registrar("seleccionar", {
		"descripcion": "Fija la seleccion (en el editor, la seleccion real del editor).",
		"args": {
			"nodos": {"tipo": "lista", "requerido": true, "descripcion": "Lista de referencias de nodo. Vacia = deseleccionar."},
			"anadir": {"tipo": "booleano", "defecto": false},
		},
		"en_lote": false,
	}, _seleccionar)

	s.registrar("obtener_seleccion", {
		"descripcion": "Nodos seleccionados ahora mismo.",
	}, _obtener_seleccion)

	s.registrar("asignar_ids", {
		"descripcion": "Da id estable a los nodos que no lo tengan (bajo 'desde') y repara ids duplicados (Ctrl+D los copia). Se puede deshacer.",
		"args": {"desde": ref.duplicate().merged({"defecto": "."})},
		"escribe": true,
	}, _asignar_ids)

	s.registrar("crear_nodo", {
		"descripcion": "Crea cualquier nodo de Godot (clase instanciable) con propiedades iniciales. Devuelve su id.",
		"args": {
			"clase": {"tipo": "texto", "requerido": true, "descripcion": "p. ej. OmniLight3D, WorldEnvironment, Marker3D."},
			"padre": ref.duplicate().merged({"defecto": "."}),
			"nombre": {"tipo": "texto", "defecto": ""},
			"propiedades": {"tipo": "objeto", "defecto": {}, "descripcion": "nombre -> valor JSON (Vector3 = [x,y,z], Color = [r,g,b,a], recurso = 'res://...' o {nuevo: Clase, propiedades})."},
		},
		"escribe": true,
	}, _crear_nodo)

	s.registrar("crear_csg", {
		"descripcion": "Crea un volumen CSG (caja, cilindro, esfera, toro). Con operacion 'resta' bajo otro CSG hace huecos.",
		"args": {
			"forma": {"tipo": "texto", "requerido": true, "enum": ["caja", "cilindro", "esfera", "toro"]},
			"padre": ref.duplicate().merged({"defecto": "."}),
			"nombre": {"tipo": "texto", "defecto": ""},
			"posicion": {"tipo": "vector3", "defecto": [0, 0, 0]},
			"rotacion_grados": {"tipo": "vector3", "defecto": [0, 0, 0]},
			"tamano": {"tipo": "vector3", "defecto": [2, 2, 2], "descripcion": "Caja: ancho, alto, fondo."},
			"radio": {"tipo": "numero", "defecto": 1.0},
			"altura": {"tipo": "numero", "defecto": 2.0},
			"operacion": {"tipo": "texto", "defecto": "union", "enum": ["union", "interseccion", "resta"]},
			"colision": {"tipo": "booleano", "defecto": true},
		},
		"escribe": true,
	}, _crear_csg)

	s.registrar("establecer_propiedad", {
		"descripcion": "Cambia cualquier propiedad de un nodo (lo mismo que tocarla en el Inspector).",
		"args": {
			"nodo": ref.duplicate().merged({"requerido": true}),
			"propiedad": {"tipo": "texto", "requerido": true},
			"valor": {"descripcion": "Valor JSON; se convierte al tipo de la propiedad."},
		},
		"escribe": true,
	}, _establecer_propiedad)

	s.registrar("transformar_nodo", {
		"descripcion": "Mueve, gira o escala un Node3D. Solo se cambia lo que se pasa.",
		"args": {
			"nodo": ref.duplicate().merged({"requerido": true}),
			"posicion": {"tipo": "vector3"},
			"rotacion_grados": {"tipo": "vector3"},
			"escala": {"tipo": "vector3"},
			"relativo": {"tipo": "booleano", "defecto": false, "descripcion": "true: suma a los valores actuales."},
			"espacio": {"tipo": "texto", "defecto": "local", "enum": ["local", "global"], "descripcion": "Solo afecta a la posicion."},
		},
		"escribe": true,
	}, _transformar_nodo)

	s.registrar("mover_nodos", {
		"descripcion": "Desplaza varios Node3D a la vez con un vector global comun, en UN solo comando. Usalo para mover juntas piezas enlazadas: con transformar_nodo una por una, el enlace de la primera deformaria la segunda antes de moverla. Un nodo cuyo ancestro tambien esta en la lista no se desplaza dos veces.",
		"args": {
			"nodos": {"tipo": "lista", "requerido": true, "descripcion": "Referencias de nodo."},
			"desplazamiento": {"tipo": "vector3", "requerido": true, "descripcion": "Metros en espacio global."},
		},
		"escribe": true,
	}, _mover_nodos)

	s.registrar("renombrar_nodo", {
		"descripcion": "Cambia el nombre de un nodo (el id estable no cambia).",
		"args": {"nodo": ref.duplicate().merged({"requerido": true}), "nombre": {"tipo": "texto", "requerido": true}},
		"escribe": true,
	}, _renombrar)

	s.registrar("reparentar_nodo", {
		"descripcion": "Mueve un nodo bajo otro padre conservando su transformacion global.",
		"args": {"nodo": ref.duplicate().merged({"requerido": true}), "padre": ref.duplicate().merged({"requerido": true})},
		"escribe": true,
	}, _reparentar)

	s.registrar("eliminar_nodo", {
		"descripcion": "Elimina un nodo y sus hijos. Se puede deshacer.",
		"args": {"nodo": ref.duplicate().merged({"requerido": true})},
		"escribe": true,
	}, _eliminar)

	s.registrar("captura", {
		"descripcion": "PNG del visor 3D del editor o desde una camara {posicion, mirar_a, fov}. Devuelve la ruta absoluta.",
		"args": {
			"ancho": {"tipo": "entero", "defecto": 1280},
			"alto": {"tipo": "entero", "defecto": 720},
			"camara": {"tipo": "objeto", "descripcion": "{posicion:[x,y,z], mirar_a:[x,y,z], fov:70}. Sin ella, el visor actual."},
			"ruta_salida": {"tipo": "texto", "defecto": ""},
		},
		"requiere": ["render"],
		"en_lote": false,
	}, func(a, _tx): return _o(await s.contexto.captura(a)))


# --- utilidades -------------------------------------------------------------

func _raiz() -> Node:
	return s.contexto.raiz()


func _o(d: Dictionary) -> Dictionary:
	return d


func _err(codigo: String, mensaje: String, extra: Dictionary = {}) -> Dictionary:
	var e := {"codigo": codigo, "mensaje": mensaje}
	e.merge(extra)
	return {"error": e}


func _nodo(ref: Variant) -> Node:
	return s.indice.resolver(_raiz(), ref)


func _sin_nodo(ref: Variant) -> Dictionary:
	return _err("nodo_no_encontrado", "No hay nodo para la referencia %s." % JSON.stringify(ref), {"referencia": ref})


func _resumen(n: Node) -> Dictionary:
	var r := _raiz()
	var d := {"id": Ids.leer(n), "nombre": str(n.name), "ruta": Ids.ruta(n, r), "clase": n.get_class()}
	var guion: Script = n.get_script()
	if guion != null:
		d["script"] = guion.resource_path
	if n is Node3D and n.is_inside_tree():
		d["posicion_global"] = Valores.a_json(n.global_position)
	if n is VisualInstance3D and n.is_inside_tree():
		var caja: AABB = n.global_transform * n.get_aabb()
		d["aabb_global"] = Valores.a_json(caja)
	if n.scene_file_path != "" and n != r:
		d["instancia_de"] = n.scene_file_path
	return d


## Asigna id si falta. Dentro de la transaccion, para que deshacer lo quite.
func _asegurar_id(n: Node, tx) -> String:
	var id := Ids.leer(n)
	if id == "":
		id = Ids.nuevo()
		tx.meta(n, Ids.META, id)
	return id


# --- manejadores -----------------------------------------------------------

func _describir_capacidades(_a: Dictionary, _tx) -> Dictionary:
	return {
		"version_api": s.VERSION_API,
		"modo": s.contexto.modo(),
		"entorno": s.contexto.capacidades(),
		"escena": s.contexto.ruta_escena(),
		"convenciones": {
			"referencia_nodo": "Id estable (metadato editor_nivel_id) o ruta relativa a la raiz; '.' es la raiz.",
			"vector3": "[x, y, z] en metros; rotaciones en grados.",
			"recurso": "'res://...' para cargar, {nuevo: Clase, propiedades: {...}} para crear uno incrustado.",
			"respuesta": "{ok, comando, resultado, cambios[], errores[{codigo, mensaje, ...}], avisos[]}",
			"deshacer": "Cada comando que escribe, o cada lote, es una accion del historial de la escena.",
		},
		"limites": _limites(),
		"comandos": s.describir_todo(),
	}


func _limites() -> Array:
	var l := []
	if s.contexto.modo() == "headless":
		l.append("Sin interfaz: no hay render (captura no disponible) y la seleccion es simulada.")
		l.append("Sin interfaz no se escribe en escenas abiertas en el editor; se usa el servidor del editor.")
	l.append("Las piezas editables son PiezaRoca: vertices y caras con ids persistentes (crear_pieza, consultar_pieza, mover_vertices, extruir_caras...).")
	l.append("Mover algo con el gizmo nativo de Godot no pasa por el bus: la IA ve el resultado pero no recibe aviso.")
	return l


func _estado(_a: Dictionary, _tx) -> Dictionary:
	var sel := []
	for n in s.contexto.seleccion():
		sel.append(_resumen(n))
	var r := _raiz()
	return {
		"modo": s.contexto.modo(),
		"escena": s.contexto.ruta_escena(),
		"raiz": _resumen(r) if r != null else null,
		"sin_guardar": s.contexto.sin_guardar(),
		"historial": s.contexto.historial() if r != null else {},
		"seleccion": sel,
		"elementos": s.subseleccion_json(),
		"elemento_activo": s.elemento_activo,
		"solo_lectura": s.contexto.motivo_solo_lectura(),
		"ids_duplicados": _duplicados(),
	}


func _duplicados() -> Array:
	var r := _raiz()
	if r == null:
		return []
	s.indice.reconstruir(r)
	return s.indice.duplicados.keys()


func _nueva_escena(a: Dictionary, _tx) -> Dictionary:
	var ruta := str(a.ruta)
	# user:// se admite para pruebas que no deben ensuciar el repositorio.
	if not (ruta.begins_with("res://") or ruta.begins_with("user://")) or not ruta.ends_with(".tscn"):
		return _err("ruta_invalida", "La ruta debe ser res://....tscn")
	if FileAccess.file_exists(ruta) and not a.sobrescribir:
		return _err("ya_existe", "%s ya existe; usa abrir_escena o sobrescribir=true." % ruta)
	var clase := str(a.tipo_raiz)
	if not ClassDB.class_exists(clase) or not ClassDB.is_parent_class(clase, "Node") or not ClassDB.can_instantiate(clase):
		return _err("clase_invalida", "%s no es un nodo instanciable." % clase)
	var n: Node = ClassDB.instantiate(clase)
	n.name = str(a.nombre) if str(a.nombre) != "" else ruta.get_file().get_basename()
	n.set_meta(Ids.META, Ids.nuevo())
	return s.contexto.nueva_escena(ruta, n)


func _consultar_escena(a: Dictionary, _tx) -> Dictionary:
	var desde := _nodo(a.desde)
	if desde == null:
		return _sin_nodo(a.desde)
	var lista := []
	_recorrer(desde, int(a.profundidad), 0, str(a.clase), lista)
	return {"escena": s.contexto.ruta_escena(), "nodos": lista, "total": lista.size()}


func _recorrer(n: Node, limite: int, nivel: int, clase: String, lista: Array) -> void:
	if clase == "" or n.is_class(clase):
		var d := _resumen(n)
		d["nivel"] = nivel
		d["hijos"] = n.get_child_count()
		lista.append(d)
	if limite >= 0 and nivel >= limite:
		return
	# No se baja dentro de escenas instanciadas: su contenido es de otro
	# archivo y editarlo aqui no se guardaria.
	if n.scene_file_path != "" and n != _raiz():
		return
	for h in n.get_children():
		if h.owner == _raiz() or h.owner == null and n == _raiz():
			_recorrer(h, limite, nivel + 1, clase, lista)


func _consultar_nodo(a: Dictionary, _tx) -> Dictionary:
	var n := _nodo(a.nodo)
	if n == null:
		return _sin_nodo(a.nodo)
	var pedidas: Array = a.propiedades
	var props := {}
	for p in n.get_property_list():
		if not (p.usage & PROPERTY_USAGE_EDITOR) and not pedidas.has(p.name):
			continue
		if not pedidas.is_empty() and not pedidas.has(p.name):
			continue
		props[p.name] = {"valor": Valores.a_json(n.get(p.name), _raiz()), "tipo": type_string(p.type)}
	var d := _resumen(n)
	d["propiedades"] = props
	return d


func _consultar_clase(a: Dictionary, _tx) -> Dictionary:
	var clase := str(a.clase)
	if not ClassDB.class_exists(clase):
		return _err("clase_desconocida", "No existe la clase %s." % clase)
	var props := []
	for p in ClassDB.class_get_property_list(clase):
		if p.usage & PROPERTY_USAGE_EDITOR:
			props.append({"nombre": p.name, "tipo": type_string(p.type), "pista": p.hint_string})
	return {"clase": clase, "hereda": ClassDB.get_parent_class(clase), "instanciable": ClassDB.can_instantiate(clase), "propiedades": props}


func _seleccionar(a: Dictionary, _tx) -> Dictionary:
	var nodos: Array = s.contexto.seleccion() if a.anadir else []
	for ref in a.nodos:
		var n := _nodo(ref)
		if n == null:
			return _sin_nodo(ref)
		if not nodos.has(n):
			nodos.append(n)
	s.contexto.fijar_seleccion(nodos)
	return _obtener_seleccion({}, null)


func _obtener_seleccion(_a: Dictionary, _tx) -> Dictionary:
	var lista := []
	for n in s.contexto.seleccion():
		lista.append(_resumen(n))
	return {"seleccion": lista}


func _asignar_ids(a: Dictionary, tx) -> Dictionary:
	var desde := _nodo(a.desde)
	if desde == null:
		return _sin_nodo(a.desde)
	var nuevos := 0
	var reparados := 0
	var vistos := {}
	# Ids repetidos (Ctrl+D copia el metadato): se conserva el primero en
	# orden de arbol y los demas reciben uno nuevo.
	for n in _todos_con_id(_raiz()):
		var id := Ids.leer(n)
		if vistos.has(id) and (n == desde or desde.is_ancestor_of(n)):
			tx.meta(n, Ids.META, Ids.nuevo())
			tx.anotar("modificado", n, _raiz(), {"campo": "id", "motivo": "duplicado"})
			reparados += 1
		vistos[id] = true
	for n in _propios(desde):
		if Ids.leer(n) == "":
			_asegurar_id(n, tx)
			tx.anotar("modificado", n, _raiz(), {"campo": "id"})
			nuevos += 1
	return {"asignados": nuevos, "duplicados_reparados": reparados}


func _todos_con_id(n: Node) -> Array:
	var lista := []
	if Ids.leer(n) != "":
		lista.append(n)
	for h in n.get_children():
		lista.append_array(_todos_con_id(h))
	return lista


func _propios(n: Node) -> Array:
	var lista := [n]
	if n.scene_file_path != "" and n != _raiz():
		return lista
	for h in n.get_children():
		if h.owner == _raiz():
			lista.append_array(_propios(h))
	return lista


func _crear_nodo(a: Dictionary, tx) -> Dictionary:
	var clase := str(a.clase)
	if not ClassDB.class_exists(clase) or not ClassDB.is_parent_class(clase, "Node") or not ClassDB.can_instantiate(clase):
		return _err("clase_invalida", "%s no es un nodo instanciable. Usa consultar_clase." % clase)
	var padre := _nodo(a.padre)
	if padre == null:
		return _sin_nodo(a.padre)
	var n: Node = ClassDB.instantiate(clase)
	if str(a.nombre) != "":
		n.name = str(a.nombre)
	# Las propiedades se validan antes de tocar la escena: un error no deja nada a medias.
	var props: Dictionary = a.propiedades
	for nombre in props:
		var tipo := Valores.tipo_propiedad(n, nombre)
		if tipo == TYPE_NIL and not (nombre in n):
			n.free()
			return _err("propiedad_desconocida", "%s no tiene la propiedad '%s'." % [clase, nombre], {"propiedad": nombre})
		var conv := Valores.convertir(n, nombre, props[nombre], _raiz())
		if conv.has("error"):
			n.free()
			return _err("valor_invalido", conv.error, {"propiedad": nombre})
		n.set(nombre, conv.valor)
	n.set_meta(Ids.META, Ids.nuevo())
	tx.crear_nodo(padre, n, _raiz())
	tx.anotar("creado", n, _raiz())
	return _resumen(n)


func _crear_csg(a: Dictionary, tx) -> Dictionary:
	var padre := _nodo(a.padre)
	if padre == null:
		return _sin_nodo(a.padre)
	var n: CSGShape3D
	match str(a.forma):
		"caja":
			var c := CSGBox3D.new()
			c.size = Valores.vector3(a.tamano)
			n = c
		"cilindro":
			var c := CSGCylinder3D.new()
			c.radius = float(a.radio)
			c.height = float(a.altura)
			n = c
		"esfera":
			var c := CSGSphere3D.new()
			c.radius = float(a.radio)
			n = c
		"toro":
			var c := CSGTorus3D.new()
			c.outer_radius = float(a.radio)
			c.inner_radius = float(a.radio) * 0.5
			n = c
	n.name = str(a.nombre) if str(a.nombre) != "" else "CSG_" + str(a.forma).capitalize()
	n.operation = {"union": CSGShape3D.OPERATION_UNION, "interseccion": CSGShape3D.OPERATION_INTERSECTION, "resta": CSGShape3D.OPERATION_SUBTRACTION}[str(a.operacion)]
	# La colision solo la calcula el CSG raiz; en hijos se ignora, pero activarla no estorba.
	n.use_collision = bool(a.colision)
	n.position = Valores.vector3(a.posicion)
	n.rotation_degrees = Valores.vector3(a.rotacion_grados)
	n.set_meta(Ids.META, Ids.nuevo())
	tx.crear_nodo(padre, n, _raiz())
	tx.anotar("creado", n, _raiz())
	var r := _resumen(n)
	if str(a.operacion) != "union" and not (padre is CSGShape3D):
		r["_avisos"] = ["La operacion '%s' solo tiene efecto si el padre es otro CSG." % a.operacion]
	return r


func _establecer_propiedad(a: Dictionary, tx) -> Dictionary:
	var n := _nodo(a.nodo)
	if n == null:
		return _sin_nodo(a.nodo)
	var nombre := str(a.propiedad)
	var tipo := Valores.tipo_propiedad(n, nombre)
	if tipo == TYPE_NIL and not (nombre in n):
		return _err("propiedad_desconocida", "%s no tiene la propiedad '%s'. Usa consultar_nodo." % [n.get_class(), nombre], {"propiedad": nombre})
	if nombre in ["owner", "script", "name"] or nombre.begins_with("metadata/"):
		return _err("propiedad_protegida", "'%s' no se cambia con establecer_propiedad (usa renombrar_nodo o los comandos de ids)." % nombre, {"propiedad": nombre})
	var conv := Valores.convertir(n, nombre, a.get("valor"), _raiz())
	if conv.has("error"):
		return _err("valor_invalido", conv.error, {"propiedad": nombre})
	var valor: Variant = conv.valor
	tx.propiedad(n, nombre, valor)
	tx.anotar("modificado", n, _raiz(), {"propiedad": nombre})
	return {"id": Ids.leer(n), "propiedad": nombre, "valor": Valores.a_json(n.get(nombre), _raiz())}


func _transformar_nodo(a: Dictionary, tx) -> Dictionary:
	var n := _nodo(a.nodo)
	if n == null:
		return _sin_nodo(a.nodo)
	if not (n is Node3D):
		return _err("no_es_3d", "%s no es un Node3D." % n.name)
	var n3: Node3D = n
	var rel: bool = a.relativo
	if a.has("posicion"):
		var p := Valores.vector3(a.posicion)
		if str(a.espacio) == "global":
			var g := n3.global_position + p if rel else p
			var local := g if n3.get_parent() == null or not (n3.get_parent() is Node3D) else (n3.get_parent() as Node3D).global_transform.affine_inverse() * g
			tx.propiedad(n3, "position", local)
		else:
			tx.propiedad(n3, "position", n3.position + p if rel else p)
	if a.has("rotacion_grados"):
		var r := Valores.vector3(a.rotacion_grados)
		tx.propiedad(n3, "rotation_degrees", n3.rotation_degrees + r if rel else r)
	if a.has("escala"):
		var e := Valores.vector3(a.escala)
		tx.propiedad(n3, "scale", n3.scale * e if rel else e)
	tx.anotar("modificado", n3, _raiz(), {"campo": "transform"})
	return {"id": Ids.leer(n3), "posicion": Valores.a_json(n3.position), "rotacion_grados": Valores.a_json(n3.rotation_degrees), "escala": Valores.a_json(n3.scale), "posicion_global": Valores.a_json(n3.global_position)}


func _mover_nodos(a: Dictionary, tx) -> Dictionary:
	var delta := Valores.vector3(a.desplazamiento)
	var nodos: Array[Node3D] = []
	for ref in a.nodos:
		var n := _nodo(ref)
		if n == null:
			return _sin_nodo(ref)
		if not (n is Node3D):
			return _err("no_es_3d", "%s no es un Node3D." % n.name)
		if not n in nodos:
			nodos.append(n)
	if nodos.is_empty():
		return _err("falta_argumento", "Indica al menos un nodo.")
	var ids := []
	for n3 in nodos:
		# Si un ancestro tambien se mueve, el hijo ya va con el.
		var arrastrado := false
		for otro in nodos:
			if otro != n3 and otro.is_ancestor_of(n3):
				arrastrado = true
				break
		if not arrastrado:
			var g := n3.global_position + delta
			var padre := n3.get_parent()
			var local := (padre as Node3D).global_transform.affine_inverse() * g if padre is Node3D else g
			tx.propiedad(n3, "position", local)
		# Todos cuentan como cambiados: propagar trata sus enlaces como lideres
		# y comprueba que siguen coincidiendo, en lugar de deformar la otra.
		tx.anotar("modificado", n3, _raiz(), {"campo": "transform"})
		ids.append(Ids.leer(n3))
	return {"ids": ids}


func _renombrar(a: Dictionary, tx) -> Dictionary:
	var n := _nodo(a.nodo)
	if n == null:
		return _sin_nodo(a.nodo)
	var nuevo := str(a.nombre).validate_node_name()
	if nuevo == "":
		return _err("nombre_invalido", "Nombre vacio o invalido.")
	tx.propiedad(n, "name", nuevo)
	tx.anotar("modificado", n, _raiz(), {"campo": "nombre"})
	return _resumen(n)


func _reparentar(a: Dictionary, tx) -> Dictionary:
	var n := _nodo(a.nodo)
	var padre := _nodo(a.padre)
	if n == null:
		return _sin_nodo(a.nodo)
	if padre == null:
		return _sin_nodo(a.padre)
	if n == _raiz():
		return _err("es_raiz", "La raiz no se puede reparentar.")
	if n == padre or n.is_ancestor_of(padre):
		return _err("ciclo", "Un nodo no puede colgar de si mismo ni de un descendiente.")
	var global: Variant = n.global_transform if n is Node3D else null
	tx.eliminar_nodo(n, false)
	tx.crear_nodo(padre, n, _raiz(), false)
	if global != null:
		tx.propiedad(n, "global_transform", global)
	tx.anotar("modificado", n, _raiz(), {"campo": "padre"})
	return _resumen(n)


func _eliminar(a: Dictionary, tx) -> Dictionary:
	var n := _nodo(a.nodo)
	if n == null:
		return _sin_nodo(a.nodo)
	if n == _raiz():
		return _err("es_raiz", "No se puede eliminar la raiz de la escena.")
	tx.anotar("eliminado", n, _raiz())
	var id := Ids.leer(n)
	tx.eliminar_nodo(n)
	return {"id": id}
