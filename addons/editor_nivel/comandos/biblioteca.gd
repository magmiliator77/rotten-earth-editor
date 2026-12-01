@tool
extends RefCounted
## Biblioteca REE (hito R3), equivalente al Model Picker de Turok (manual
## p. 7): formas base, prefabs guardados por el usuario o la IA y materiales
## reutilizables. Insertar un prefab crea una COPIA editable (como Turok, que
## coloca una malla nueva): piezas con datos propios e ids nuevos, sin
## enlaces de vertices ni referencia viva al archivo del prefab.

const Ids := preload("res://addons/editor_nivel/nucleo/ids.gd")
const Valores := preload("res://addons/editor_nivel/nucleo/valores.gd")

const CARPETA_PREFABS := "res://ree/prefabs"
const CARPETA_MATERIALES := "res://ree/materiales"
const FORMAS := ["caja", "rampa", "prisma"]
const META_ORIGEN := &"ree_prefab_origen"
const SCRIPTS_CONJUNTO := [
	"res://addons/editor_nivel/juego/clima.gd",
	"res://addons/editor_nivel/juego/musica_capas.gd",
	"res://addons/editor_nivel/piezas/pieza_roca.gd",
	"res://addons/editor_nivel/juego/zona.gd",
	"res://addons/editor_nivel/juego/mecanismo.gd",
	"res://addons/editor_nivel/juego/interruptor.gd",
	"res://addons/editor_nivel/juego/llave.gd",
	"res://addons/editor_nivel/juego/aparicion.gd",
	"res://addons/editor_nivel/juego/decoracion_celda.gd",
	"res://addons/editor_nivel/juego/sonido_ambiente.gd",
]
## Metadatos que no viajan a un prefab: identidad y estado de esta escena.
const META_LOCALES := [&"ree_enlaces", &"_edit_lock_", &"ree_candado", &"ree_candado_temporal", &"ree_oculto"]

var _servicio: WeakRef
var s: Object:
	get:
		return _servicio.get_ref()


func _init(servicio) -> void:
	_servicio = weakref(servicio)


func registrar() -> void:
	var nombre := {"tipo": "texto", "requerido": true, "descripcion": "Letras, numeros, espacio, guion y guion bajo (max. 40)."}
	s.registrar("listar_biblioteca", {
		"descripcion": "Biblioteca REE: formas base de crear_pieza, prefabs de %s y materiales de %s." % [CARPETA_PREFABS, CARPETA_MATERIALES],
		"args": {},
	}, _listar)
	s.registrar("guardar_prefab", {
		"descripcion": "Guarda un conjunto editable con geometria, luces, decoracion, zonas y mecanismos. Conserva destinos internos; rechaza enlaces a nodos fuera del conjunto. Base centrada. No conserva enlaces de vertices ni candados.",
		"args": {"nombre": nombre, "nodos": {"tipo": "lista", "defecto": []}, "sobrescribir": {"tipo": "booleano", "defecto": false}},
		"en_lote": false,
	}, _guardar_prefab)
	s.registrar("insertar_prefab", {
		"descripcion": "Inserta una copia editable de un prefab (nombre o ruta res://) con su base en posicion. Ids nuevos y datos propios en cada pieza. Un paso de deshacer. En el visor: Biblioteca > prefab y clic donde ponerlo.",
		"args": {
			"prefab": {"tipo": "texto", "requerido": true},
			"posicion": {"tipo": "vector3", "defecto": [0, 0, 0], "descripcion": "Global."},
			"rotacion_grados": {"tipo": "vector3", "defecto": [0, 0, 0]},
			"padre": {"tipo": "nodo", "defecto": "."},
			"aislar_llaves": {"tipo": "booleano", "defecto": true, "descripcion": "Cada copia usa sus propias llaves/cerraduras; false comparte los nombres originales con el mapa."},
		},
		"escribe": true,
	}, _insertar_prefab)
	s.registrar("agrupar_conjunto", {
		"descripcion": "Agrupa nodos (vacio = seleccion) sin moverlos en el mundo. Un paso de deshacer; el grupo se puede transformar y guardar como conjunto.",
		"args": {"nombre": nombre, "nodos": {"tipo": "lista", "defecto": []}}, "escribe": true,
	}, _agrupar)
	s.registrar("desagrupar_conjunto", {
		"descripcion": "Saca los hijos de un grupo creado por agrupar_conjunto o insertar_prefab, conservando sus transformaciones globales. Un paso de deshacer.",
		"args": {"nodo": {"tipo": "nodo", "requerido": true}}, "escribe": true,
	}, _desagrupar)
	s.registrar("guardar_material", {
		"descripcion": "Guarda un material reutilizable en %s/<nombre>.tres. Despues se aplica con asignar_material material='<nombre>' o la ruta." % CARPETA_MATERIALES,
		"args": {"nombre": nombre, "material": {"requerido": true, "descripcion": "{nuevo: StandardMaterial3D, propiedades: {...}} o 'res://...'."}, "sobrescribir": {"tipo": "booleano", "defecto": false}},
		"en_lote": false,
	}, _guardar_material)
	s.registrar("aplicar_material", {
		"descripcion": "Aplica un material de la biblioteca (nombre o ruta) a caras de una pieza (vacio = todas; sin nodo = caras seleccionadas en modo elementos).",
		"args": {"material": {"tipo": "texto", "requerido": true}, "nodo": {"tipo": "nodo"}, "caras": {"tipo": "lista", "defecto": []}},
		"escribe": true,
	}, _aplicar_material)
	s.registrar("insercion", {
		"descripcion": "Insercion con el raton (interaccion del visor): empezar con tipo forma|prefab y nombre; el siguiente clic en el visor inserta ahi (sobre la pieza bajo el cursor o el suelo y=0). cancelar o Esc la anulan.",
		"args": {"accion": {"tipo": "texto", "requerido": true, "enum": ["empezar", "cancelar", "estado"]}, "tipo": {"tipo": "texto", "enum": ["forma", "prefab"]}, "nombre": {"tipo": "texto"}},
		"en_lote": false,
	}, _insercion)


func _raiz() -> Node:
	return s.contexto.raiz()


func _carpeta_prefabs() -> String:
	return "user://ree_biblioteca/prefabs" if s.contexto.modo() == "externo" else CARPETA_PREFABS


func _err(codigo: String, mensaje: String, extra: Dictionary = {}) -> Dictionary:
	var e := {"codigo": codigo, "mensaje": mensaje}
	e.merge(extra)
	return {"error": e}


static func nombre_valido(n: String) -> bool:
	var re := RegEx.create_from_string("^[\\p{L}\\p{N}_\\- ]{1,40}$")
	return re.search(n) != null and n.strip_edges() == n


static func _listar_carpeta(carpeta: String, ext: String) -> Array:
	var lista := []
	var dir := DirAccess.open(carpeta)
	if dir == null:
		return lista
	for f in dir.get_files():
		# En exportaciones los recursos quedan como .remap.
		var limpio := f.trim_suffix(".remap")
		if limpio.get_extension() == ext:
			lista.append({"nombre": limpio.get_basename(), "ruta": carpeta.path_join(limpio)})
	lista.sort_custom(func(x, y): return x.nombre < y.nombre)
	return lista


func _listar(_a: Dictionary, _tx) -> Dictionary:
	return {"formas": FORMAS, "prefabs": _listar_carpeta(_carpeta_prefabs(), "tscn"), "materiales": _listar_carpeta(CARPETA_MATERIALES, "tres")}


func _ruta(nombre_o_ruta: String, carpeta: String, ext: String) -> String:
	if carpeta.begins_with("user://"):
		if nombre_o_ruta.begins_with("user://"):
			if nombre_o_ruta.get_base_dir() != carpeta or nombre_o_ruta.get_extension() != ext or not nombre_valido(nombre_o_ruta.get_file().get_basename()): return ""
			return nombre_o_ruta
		if not nombre_valido(nombre_o_ruta): return ""
		return carpeta.path_join(nombre_o_ruta + "." + ext)
	if nombre_o_ruta.begins_with("res://"):
		return nombre_o_ruta
	if not nombre_valido(nombre_o_ruta):
		return ""
	return carpeta.path_join(nombre_o_ruta + "." + ext)


## Fuera del editor (modo sin interfaz) no hay EditorInterface: se pregunta
## antes con has_singleton para no provocar errores del motor.
static func _editor() -> Object:
	# has_singleton dice que si tambien sin editor; is_editor_hint distingue.
	if not Engine.is_editor_hint() or not Engine.has_singleton(&"EditorInterface"):
		return null
	return Engine.get_singleton(&"EditorInterface")


func _abierta_en_editor(ruta: String) -> bool:
	var ei: Object = _editor()
	if ei == null:
		return false
	for p in ei.get_open_scenes():
		if str(p).simplify_path().to_lower() == ruta.simplify_path().to_lower():
			return true
	return false


# --- prefabs --------------------------------------------------------------------

func _guardar_prefab(a: Dictionary, _tx) -> Dictionary:
	var nombre := str(a.nombre)
	if not nombre_valido(nombre):
		return _err("nombre_invalido", "Nombre de prefab no valido: usa letras, numeros, espacio, - o _ (max. 40).")
	var ruta := _carpeta_prefabs().path_join(nombre + ".tscn")
	if FileAccess.file_exists(ruta) and not bool(a.sobrescribir):
		return _err("ya_existe", "Ya hay un prefab '%s'. Pasa sobrescribir=true para reemplazarlo." % nombre)
	if _abierta_en_editor(ruta):
		return _err("solo_lectura", "El prefab %s esta abierto en el editor: cierralo antes de sobrescribirlo." % ruta)
	var nodos := []
	if (a.nodos as Array).is_empty():
		for n in s.contexto.seleccion():
			nodos.append(n)
	for r in a.nodos:
		var n: Node = s.indice.resolver(_raiz(), r)
		if n == null:
			return _err("nodo_no_encontrado", "No hay nodo para %s." % JSON.stringify(r))
		nodos.append(n)
	# Un nodo cuyo ancestro tambien esta en la lista ya viaja con el.
	nodos = nodos.filter(func(n): return n is Node3D and n != _raiz() and not nodos.any(func(m): return m != n and m.is_ancestor_of(n)))
	if nodos.is_empty():
		return _err("sin_seleccion", "No hay nodos 3D que guardar (selecciona alguno o pasalos en nodos).")
	# El mismo nodo puede llegar seleccionado y tambien por referencia.
	var unicos := []
	for n in nodos:
		if not unicos.has(n): unicos.append(n)
	nodos = unicos
	var incluidos := {}
	for n in nodos:
		for m in _descendientes(n):
			var identidad := Ids.leer(m)
			if identidad != "" and incluidos.has(identidad):
				return _err("ids_duplicados", "El conjunto tiene identidades repetidas; asigna ids antes de guardarlo.")
			if identidad != "": incluidos[identidad] = true
			var script: Script = m.get_script()
			if script != null and not script.resource_path in SCRIPTS_CONJUNTO:
				return _err("prefab_no_admitido", "El conjunto admite piezas, zonas, mecanismos, apariciones, decoracion y luces; no admite %s." % script.resource_path)
	for n in nodos:
		for m in _descendientes(n):
			if m.get("destinos") != null:
				for destino in m.destinos:
					if destino == "" or not incluidos.has(str(destino)):
						return _err("enlace_externo", "%s apunta fuera del conjunto. Incluye su destino antes de guardarlo." % m.name)
	# Pivote: centro de la base del conjunto (asi se apoya donde se inserta).
	var caja := AABB()
	var primera := true
	for n in nodos:
		for p in _puntos_globales(n):
			if primera:
				caja = AABB(p, Vector3.ZERO)
				primera = false
			else:
				caja = caja.expand(p)
	var pivote := Vector3(caja.get_center().x, caja.position.y, caja.get_center().z)
	var raiz_prefab := Node3D.new()
	raiz_prefab.name = nombre.validate_node_name()
	for n in nodos:
		var copia: Node3D = n.duplicate()
		raiz_prefab.add_child(copia, true)
		copia.transform = Transform3D(Basis.IDENTITY, -pivote) * n.global_transform
	var piezas := 0
	for m in _descendientes(raiz_prefab):
		if m == raiz_prefab:
			continue
		if m.has_meta(&"editor_nivel_derivado"):
			continue
		m.owner = raiz_prefab
		if Ids.leer(m) != "": m.set_meta(META_ORIGEN, Ids.leer(m))
		for k in META_LOCALES + [Ids.META]:
			if m.has_meta(k):
				m.remove_meta(k)
		if m.has_method("_es_pieza_roca"):
			m.datos = m.datos.copiar()
			piezas += 1
	var paquete := PackedScene.new()
	var err := paquete.pack(raiz_prefab)
	raiz_prefab.free()
	if err != OK:
		return _err("empaquetar", error_string(err))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_carpeta_prefabs()))
	err = ResourceSaver.save(paquete, ruta)
	if err != OK:
		return _err("guardar", "No se pudo guardar %s: %s" % [ruta, error_string(err)])
	_avisar_sistema_archivos(ruta)
	return {"ruta": ruta, "nodos": nodos.size(), "piezas": piezas, "pivote": [pivote.x, pivote.y, pivote.z]}


func _puntos_globales(n: Node) -> Array:
	var puntos := []
	for m in _descendientes(n):
		if m.has_meta(&"editor_nivel_derivado"):
			continue
		if m.has_method("_es_pieza_roca") and m.datos != null:
			for p in m.datos.vertices:
				puntos.append(m.global_transform * p)
		elif m is CollisionShape3D and m.shape is BoxShape3D:
			var caja := AABB(-m.shape.size * 0.5, m.shape.size)
			for i in 8: puntos.append(m.global_transform * caja.get_endpoint(i))
		elif m is CollisionShape3D and m.shape is ConvexPolygonShape3D:
			for p in m.shape.points: puntos.append(m.global_transform * p)
		elif m is VisualInstance3D and m.get_aabb().has_volume():
			# Mallas normales, CSG, etc.: las 8 esquinas de su caja, no su origen.
			var caja: AABB = m.get_aabb()
			for i in 8:
				puntos.append(m.global_transform * caja.get_endpoint(i))
		elif m is Node3D and m.get_child_count() == 0:
			puntos.append(m.global_position)
	return puntos


## Nodo y descendientes sin los hijos derivados de las piezas (malla,
## cuerpo y su forma): esos los regenera la pieza y no son contenido.
static func _descendientes(n: Node) -> Array:
	var lista := [n]
	var i := 0
	while i < lista.size():
		for h in lista[i].get_children():
			if not h.has_meta(&"editor_nivel_derivado"):
				lista.append(h)
		i += 1
	return lista


func _avisar_sistema_archivos(ruta: String) -> void:
	var ei: Object = _editor()
	if ei != null:
		ei.get_resource_filesystem().update_file(ruta)


func _insertar_prefab(a: Dictionary, tx) -> Dictionary:
	var ruta := _ruta(str(a.prefab), _carpeta_prefabs(), "tscn")
	if ruta == "" or not ResourceLoader.exists(ruta):
		return _err("no_existe", "No existe el prefab '%s' (ver listar_biblioteca)." % a.prefab)
	var paquete: PackedScene = ResourceLoader.load(ruta, "PackedScene", ResourceLoader.CACHE_MODE_REPLACE)
	if paquete == null:
		return _err("no_existe", "%s no es una escena." % ruta)
	if s.contexto.modo() == "externo":
		var problema: String = s.contexto._validar_estado(paquete.get_state())
		if problema != "": return _err("prefab_no_admitido", problema)
	var padre: Node = s.indice.resolver(_raiz(), a.padre)
	if padre == null:
		return _err("nodo_no_encontrado", "No hay padre %s." % JSON.stringify(a.padre))
	var inst := paquete.instantiate()
	if not (inst is Node3D):
		inst.free()
		return _err("valor_invalido", "El prefab no tiene raiz 3D.")
	# Copia local, no instancia enlazada al archivo.
	inst.scene_file_path = ""
	var ids := []
	var remapeo := {}
	for m in _descendientes(inst):
		if m.has_meta(&"editor_nivel_derivado"):
			continue
		for k in META_LOCALES:
			if m.has_meta(k):
				m.remove_meta(k)
		if m.has_method("_es_pieza_roca") and m.datos != null:
			m.datos = m.datos.copiar()
		m.set_meta(Ids.META, Ids.nuevo())
		var origen := str(m.get_meta(META_ORIGEN, ""))
		if origen != "":
			if remapeo.has(origen):
				inst.free()
				return _err("ids_duplicados", "El conjunto tiene identidades internas repetidas.")
			remapeo[origen] = Ids.leer(m)
		if m.has_meta(META_ORIGEN): m.remove_meta(META_ORIGEN)
		ids.append(Ids.leer(m))
	for m in _descendientes(inst):
		if m.get("destinos") != null:
			var destinos := PackedStringArray()
			for destino in m.destinos:
				if not remapeo.has(str(destino)):
					inst.free()
					return _err("enlace_externo", "El conjunto tiene un destino sin correspondencia interna.")
				destinos.append(remapeo[str(destino)])
			m.destinos = destinos
		if a.aislar_llaves:
			for campo in ["llave", "cerradura"]:
				if m.get(campo) is String and m.get(campo) != "": m.set(campo, str(m.get(campo)) + "_" + Ids.leer(inst))
	inst.set_meta(&"ree_conjunto", true)
	var pos := Vector3(a.posicion[0], a.posicion[1], a.posicion[2])
	var rot := Vector3(a.rotacion_grados[0], a.rotacion_grados[1], a.rotacion_grados[2])
	var global := Transform3D(Basis.from_euler(rot * PI / 180.0), pos)
	var p3: Transform3D = padre.global_transform if padre is Node3D else Transform3D.IDENTITY
	inst.transform = p3.affine_inverse() * global
	tx.crear_nodo(padre, inst, _raiz())
	tx.anotar("creado", inst, _raiz(), {"prefab": ruta})
	return {"id": Ids.leer(inst), "nombre": str(inst.name), "ids": ids, "prefab": ruta, "remapeo": remapeo}


func _agrupar(a: Dictionary, tx) -> Dictionary:
	if not nombre_valido(str(a.nombre)): return _err("nombre_invalido", "Nombre de conjunto no valido.")
	var nodos: Array = []
	if a.nodos.is_empty(): nodos.assign(s.contexto.seleccion())
	for ref in a.nodos:
		var n: Node = s.indice.resolver(_raiz(), ref)
		if n == null: return _err("nodo_no_encontrado", "No existe un nodo del conjunto.")
		if not nodos.has(n): nodos.append(n)
	if nodos.is_empty(): return _err("sin_seleccion", "Selecciona los elementos que quieres agrupar.")
	for n in nodos:
		if not n is Node3D or n == _raiz(): return _err("valor_invalido", "Agrupa elementos 3D del mapa, no su raiz.")
	nodos = nodos.filter(func(n): return not nodos.any(func(m): return m != n and m.is_ancestor_of(n)))
	var grupo := Node3D.new()
	grupo.name = str(a.nombre).validate_node_name()
	grupo.set_meta(Ids.META, Ids.nuevo())
	grupo.set_meta(&"ree_conjunto", true)
	tx.crear_nodo(_raiz(), grupo, _raiz())
	var centro := Vector3.ZERO
	for n in nodos: centro += n.global_position
	grupo.global_position = centro / nodos.size()
	# La transformacion inicial debe quedar registrada tambien para rehacer.
	tx.propiedad(grupo, "transform", grupo.transform)
	for n in nodos:
		var r: Dictionary = await s._ejecutar_uno("reparentar_nodo", {"nodo": Ids.leer(n), "padre": Ids.leer(grupo)}, tx)
		if not r.ok: return {"error": r.errores[0]}
	tx.anotar("creado", grupo, _raiz())
	return {"id": Ids.leer(grupo), "nombre": str(grupo.name), "elementos": nodos.size()}


func _desagrupar(a: Dictionary, tx) -> Dictionary:
	var grupo: Node = s.indice.resolver(_raiz(), a.nodo)
	if grupo == null: return _err("nodo_no_encontrado", "No existe el conjunto.")
	if grupo == _raiz() or not grupo.has_meta(&"ree_conjunto") or grupo.get_script() != null:
		return _err("valor_invalido", "Selecciona un grupo de conjunto.")
	var ids := []
	for n in grupo.get_children():
		var id := Ids.leer(n)
		var r: Dictionary = await s._ejecutar_uno("reparentar_nodo", {"nodo": id, "padre": Ids.ruta(grupo.get_parent(), _raiz())}, tx)
		if not r.ok: return {"error": r.errores[0]}
		ids.append(id)
	var r: Dictionary = await s._ejecutar_uno("eliminar_nodo", {"nodo": Ids.leer(grupo)}, tx)
	if not r.ok: return {"error": r.errores[0]}
	return {"ids": ids}


# --- materiales -------------------------------------------------------------

func _guardar_material(a: Dictionary, _tx) -> Dictionary:
	var nombre := str(a.nombre)
	if not nombre_valido(nombre):
		return _err("nombre_invalido", "Nombre de material no valido: usa letras, numeros, espacio, - o _ (max. 40).")
	var ruta := CARPETA_MATERIALES.path_join(nombre + ".tres")
	if FileAccess.file_exists(ruta) and not bool(a.sobrescribir):
		return _err("ya_existe", "Ya hay un material '%s'. Pasa sobrescribir=true para reemplazarlo." % nombre)
	var motivo := Valores.validar_json(a.material, TYPE_OBJECT)
	if motivo != "":
		return _err("valor_invalido", "material: " + motivo)
	var m: Variant = Valores.desde_json(a.material, TYPE_OBJECT)
	if not (m is Material):
		return _err("valor_invalido", "material no es un Material.")
	var copia: Material = m.duplicate()
	copia.resource_name = nombre
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CARPETA_MATERIALES))
	var err := ResourceSaver.save(copia, ruta)
	if err != OK:
		return _err("guardar", "No se pudo guardar %s: %s" % [ruta, error_string(err)])
	_avisar_sistema_archivos(ruta)
	return {"ruta": ruta}


func _aplicar_material(a: Dictionary, tx) -> Dictionary:
	var ruta := _ruta(str(a.material), CARPETA_MATERIALES, "tres")
	if ruta == "" or not ResourceLoader.exists(ruta):
		return _err("no_existe", "No existe el material '%s' (ver listar_biblioteca)." % a.material)
	var objetivos := []  # [nodo, caras]
	if a.get("nodo") != null:
		objetivos.append([a.nodo, a.caras])
	else:
		for id in s.subseleccion:
			var caras: Array = s.subseleccion[id].caras
			if not caras.is_empty():
				objetivos.append([id, caras])
	if objetivos.is_empty():
		return _err("sin_seleccion", "Indica nodo (y caras) o selecciona caras en modo elementos.")
	var aplicadas := []
	for o in objetivos:
		var r: Dictionary = await s._ejecutar_uno("asignar_material", {"nodo": o[0], "caras": o[1], "material": ruta}, tx)
		if not r.ok:
			return {"error": r.errores[0]}
		aplicadas.append(o[0])
	return {"material": ruta, "piezas": aplicadas}


# --- insercion con el raton ------------------------------------------------

func _insercion(a: Dictionary, _tx) -> Dictionary:
	match str(a.accion):
		"empezar":
			var tipo := str(a.get("tipo", ""))
			var nombre := str(a.get("nombre", ""))
			if tipo == "forma" and not nombre in FORMAS:
				return _err("valor_invalido", "Forma desconocida: %s (%s)." % [nombre, ", ".join(FORMAS)])
			if tipo == "prefab":
				var ruta := _ruta(nombre, CARPETA_PREFABS, "tscn")
				if ruta == "" or not ResourceLoader.exists(ruta):
					return _err("no_existe", "No existe el prefab '%s'." % nombre)
			elif tipo != "forma":
				return _err("valor_invalido", "tipo debe ser forma o prefab.")
			s.insercion = {"activa": true, "tipo": tipo, "nombre": nombre}
		"cancelar":
			s.insercion = {}
	return {"activa": s.insercion.get("activa", false), "tipo": s.insercion.get("tipo", ""), "nombre": s.insercion.get("nombre", "")}


## Lo que inserta el clic del visor en un punto de superficie: un prefab o una
## forma base apoyada en ese punto. Lo llama el plugin por el bus.
static func comando_para(insercion: Dictionary, punto: Vector3) -> Array:
	if insercion.tipo == "prefab":
		return ["insertar_prefab", {"prefab": insercion.nombre, "posicion": [punto.x, punto.y, punto.z]}]
	# crear_pieza coloca las formas base por su centro: se sube media altura.
	return ["crear_pieza", {"forma": insercion.nombre, "posicion": [punto.x, punto.y + 1.0, punto.z]}]
