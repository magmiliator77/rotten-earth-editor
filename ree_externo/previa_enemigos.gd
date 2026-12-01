extends Node3D
## Vista previa de los enemigos en el visor: el modelo real del juego (el
## mismo .glb, escala, adjuntos como el rifle en su hueso) sobre cada
## aparicion, sin ejecutar IA ni ningun script. Vive en el visor, fuera del
## mapa: no se guarda, no entra en el arbol de elementos ni en el historial.
##
## Los datos (modelo y transformaciones de cada codigo) los extrae preparar.py
## de las escenas enemigas del juego sin instanciarlas; aqui solo se cargan
## .glb ya importados, y su SceneState completo, con escenas anidadas, se
## revisa antes de instanciar: cualquier script hace caer al marcador.

const Datos := preload("res://ree_externo/enemigos_previa.gd")
## Mas apariciones que esto se quedan en marcador: el visor sigue fluido.
const MAX_PREVIAS := 48
## Escenas distintas en cache (codigos del catalogo y sus adjuntos).
const MAX_ESCENAS := 16

## Cajas locales de cada aparicion con modelo (id de instancia -> AABB en el
## espacio de la aparicion), para seleccionar y enfocar por el modelo.
static var _cajas := {}

var _editor: WeakRef
var _escenas := {}  # ruta -> PackedScene o String con el motivo del fallo
var _previas := {}  # id de instancia de la aparicion -> {nodo, codigo, aparicion}
var avisos := {}  # codigo -> motivo por el que no hay modelo


func _init(editor) -> void:
	_editor = weakref(editor)
	name = "PreviasEnemigos"


func registrar(s) -> void:
	s.registrar("consultar_previas", {
		"descripcion": "Que modelo del juego muestra el visor en cada aparicion de enemigo (sin IA ni scripts), su caja en metros y, si cae al marcador, por que.",
	}, func(_a, _tx): return consultar())


func consultar() -> Dictionary:
	sincronizar()
	var lista := []
	var e = _editor.get_ref()
	var raiz: Node = e.contexto.raiz() if e != null else null
	var pila: Array[Node] = []
	if raiz != null: pila.append(raiz)
	while not pila.is_empty():
		var n: Node = pila.pop_back()
		if n.has_method("_es_aparicion_ree"):
			var p := previa_de(n)
			var c: Variant = caja(n)
			lista.append({"nombre": str(n.name), "codigo": str(n.codigo), "con_modelo": p != null,
				"modelo": str(Datos.DATOS[n.codigo].modelo) if p != null else "",
				"visible": p != null and p.visible, "alto": snappedf((c as AABB).size.y, 0.01) if c != null else 0.0,
				"aviso": "" if p != null else descripcion(n)})
		pila.append_array(n.get_children())
	return {"previas": lista, "limite": MAX_PREVIAS, "problemas_manifiesto": Datos.PROBLEMAS}


static func caja(n: Node) -> Variant:
	return _cajas.get(n.get_instance_id())


func previa_de(n: Node) -> Node3D:
	var p: Dictionary = _previas.get(n.get_instance_id(), {})
	return p.get("nodo") as Node3D if not p.is_empty() else null


## Texto para el inspector: modelo usado o por que se ve el marcador.
func descripcion(n: Node) -> String:
	if previa_de(n) != null:
		return "Vista previa: modelo del juego (%s), pose de reposo. La piel aleatoria del caminante se elige al jugar." % str(Datos.DATOS[n.codigo].modelo).get_file()
	return "Vista previa no disponible: %s Se muestra el marcador." % avisos.get(str(n.codigo), "límite de modelos en el visor alcanzado.")


func _process(_delta: float) -> void:
	sincronizar()


## Tambien la llama el editor al refrescar, antes de montar el inspector.
func sincronizar() -> void:
	var e = _editor.get_ref()
	if e == null:
		return
	var raiz: Node = e.contexto.raiz()
	var vistos := {}
	if raiz != null:
		var pila: Array[Node] = [raiz]
		while not pila.is_empty():
			var n: Node = pila.pop_back()
			if n.has_method("_es_aparicion_ree"):
				vistos[n.get_instance_id()] = n
			pila.append_array(n.get_children())
	# Fuera del mapa (eliminada, deshecha, otro mapa): se libera su modelo.
	for id in _previas.keys():
		if not vistos.has(id) or vistos[id].codigo != _previas[id].codigo:
			_quitar(id)
	var visibles: bool = e.actores_visibles
	for id in vistos:
		var n: Node3D = vistos[id]
		if not _previas.has(id):
			if _previas.size() >= MAX_PREVIAS:
				continue
			var nodo := construir(str(n.codigo))
			if nodo == null:
				continue
			add_child(nodo)
			_previas[id] = {"nodo": nodo, "codigo": n.codigo, "caja": false}
		var p: Node3D = _previas[id].nodo
		# Sigue a la aparicion tambien mientras se arrastra (vista previa de
		# movimiento) y con escala o giro del nodo.
		p.global_transform = n.global_transform
		p.visible = visibles
		# Un frame despues de entrar: el hueso del rifle ya tiene su pose.
		if not _previas[id].caja and p.is_inside_tree():
			if _previas[id].get("listo", false):
				_cajas[id] = _caja_mallas(p)
				_previas[id].caja = true
				if e.juego != null: e.juego.dibujar()
			_previas[id]["listo"] = true


func _quitar(id: int) -> void:
	var p: Dictionary = _previas[id]
	if is_instance_valid(p.nodo):
		# Fuera del arbol ya: el modelo nuevo del mismo codigo conserva su nombre.
		if p.nodo.get_parent() == self: remove_child(p.nodo)
		p.nodo.queue_free()
	_previas.erase(id)
	_cajas.erase(id)


func limpiar() -> void:
	for id in _previas.keys():
		_quitar(id)


func _exit_tree() -> void:
	limpiar()


## Modelo de un codigo, o null (con el motivo en avisos[codigo]).
func construir(codigo: String) -> Node3D:
	if not Datos.DATOS.has(codigo):
		avisos[codigo] = "el juego no define modelo para %s." % codigo
		return null
	var d: Dictionary = Datos.DATOS[codigo]
	var modelo: Variant = _instanciar(str(d.modelo))
	if modelo is String:
		avisos[codigo] = modelo
		return null
	var contenedor := Node3D.new()
	contenedor.name = "Previa_" + codigo
	(modelo as Node3D).transform = transformada(d.transform)
	contenedor.add_child(modelo)
	for ruta in d.get("ocultos", []):
		var oculto := (modelo as Node).get_node_or_null(NodePath(ruta))
		if oculto is Node3D: oculto.visible = false
	for adj in d.get("adjuntos", []):
		var padre := (modelo as Node).get_node_or_null(NodePath(str(adj.padre)))
		var pieza: Variant = _instanciar(str(adj.modelo))
		if padre == null or pieza is String:
			avisos[codigo] = "falta el adjunto %s." % str(adj.modelo).get_file()
			if not pieza is String: pieza.free()
			continue
		var base: Node = padre
		if str(adj.get("hueso", "")) != "" and padre is Skeleton3D:
			var hueso := BoneAttachment3D.new()
			hueso.bone_name = str(adj.hueso)
			padre.add_child(hueso)
			base = hueso
		(pieza as Node3D).transform = transformada(adj.transform)
		base.add_child(pieza)
	_posar(modelo, str(d.get("pose", "")))
	return contenedor


## Pose de reposo del clip del juego (primer frame), detenida: sin ella el
## modelo se veria en la pose de rest (brazos en T).
func _posar(modelo: Node, pose: String) -> void:
	for ap in modelo.find_children("*", "AnimationPlayer", true, false):
		var clip := pose if ap.has_animation(pose) else ""
		if clip == "":
			for nombre in ap.get_animation_list():
				if nombre.to_lower().contains("quieto") or nombre.to_lower().contains("idle"):
					clip = nombre
					break
		if clip != "":
			ap.play(clip)
			ap.seek(0.0, true)
			ap.pause()


func _instanciar(ruta: String) -> Variant:
	var escena: Variant = _cargar(ruta)
	if escena is String:
		return escena
	var n := (escena as PackedScene).instantiate()
	if not n is Node3D:
		if n != null: n.free()
		return "%s no es un modelo 3D." % ruta.get_file()
	return n


func _cargar(ruta: String) -> Variant:
	if _escenas.has(ruta):
		return _escenas[ruta]
	var r: Variant
	if not (ruta.begins_with("res://") and ruta.get_extension().to_lower() in ["glb", "gltf"]):
		r = "%s no es un modelo .glb del juego." % ruta
	elif not ResourceLoader.exists(ruta):
		r = "no se incluyó %s en el editor." % ruta.get_file()
	else:
		var escena := load(ruta) as PackedScene
		if escena == null:
			r = "no se pudo cargar %s." % ruta.get_file()
		else:
			var problema := revisar(escena.get_state())
			r = escena if problema == "" else "%s: %s" % [ruta.get_file(), problema]
	if _escenas.size() < MAX_ESCENAS:
		_escenas[ruta] = r
	return r


## Cero scripts en toda la escena: nodos, recursos de sus propiedades
## (mallas y materiales incluidos) y escenas anidadas o heredadas.
static func revisar(estado: SceneState, profundidad := 0) -> String:
	if profundidad > 8:
		return "demasiadas escenas anidadas."
	if estado.get_base_scene_state() != null:
		var base := revisar(estado.get_base_scene_state(), profundidad + 1)
		if base != "": return base
	for i in estado.get_node_count():
		var instancia := estado.get_node_instance(i)
		if instancia != null:
			var anidada := revisar(instancia.get_state(), profundidad + 1)
			if anidada != "": return anidada
		for j in estado.get_node_property_count(i):
			var nombre := estado.get_node_property_name(i, j)
			var valor: Variant = estado.get_node_property_value(i, j)
			if nombre == &"script" and valor != null:
				return "contiene scripts (%s)." % estado.get_node_name(i)
			if _con_script(valor, {}, 0):
				return "un recurso de %s lleva script." % estado.get_node_name(i)
	return ""


## Recorre el valor entero: recursos y sus propiedades guardadas (bibliotecas
## de animacion, materiales next_pass, subrecursos), Array y Dictionary. Los
## arrays empaquetados no pueden contener objetos y se saltan. vistos evita
## ciclos; la profundidad y el presupuesto de objetos acotan recursos
## patologicos, que se tratan como rechazo. Un Script guardado como valor
## (en metadata o en un Array) se rechaza aunque no este asignado: el propio
## GDScript no tiene get_script() y pasaria inadvertido.
const PRESUPUESTO_REVISION := 20000

static func _con_script(valor: Variant, vistos: Dictionary, profundidad: int) -> bool:
	if profundidad > 32 or vistos.size() > PRESUPUESTO_REVISION:
		return true
	if valor is Object:
		if valor == null or not is_instance_valid(valor): return false
		if valor is Script: return true
		var id: int = (valor as Object).get_instance_id()
		if vistos.has(id): return false
		vistos[id] = true
		if (valor as Object).get_script() != null: return true
		if valor is Node: return true  # un nodo dentro de una propiedad no es un modelo
		# Sin filtrar por tipo declarado: metadata y propiedades Variant
		# pueden guardar objetos aunque su tipo figure como NIL.
		for prop in (valor as Object).get_property_list():
			if not (int(prop.usage) & PROPERTY_USAGE_STORAGE): continue
			if prop.name == "script": continue
			var dentro: Variant = (valor as Object).get(prop.name)
			if (dentro is Object or dentro is Array or dentro is Dictionary) and _con_script(dentro, vistos, profundidad + 1): return true
	elif valor is Array:
		for x in valor:
			if (x is Object or x is Array or x is Dictionary) and _con_script(x, vistos, profundidad + 1): return true
	elif valor is Dictionary:
		for k in valor:
			for x in [k, valor[k]]:
				if (x is Object or x is Array or x is Dictionary) and _con_script(x, vistos, profundidad + 1): return true
	return false


static func transformada(v: Array) -> Transform3D:
	if v.size() != 12:
		return Transform3D.IDENTITY
	return Transform3D(Vector3(v[0], v[1], v[2]), Vector3(v[3], v[4], v[5]), Vector3(v[6], v[7], v[8]), Vector3(v[9], v[10], v[11]))


## Caja de todas las mallas en el espacio del contenedor (el de la
## aparicion), con la escala del modelo y el rifle en su hueso incluidos.
static func _caja_mallas(contenedor: Node3D) -> Variant:
	var caja: Variant = null
	var inversa := contenedor.global_transform.affine_inverse()
	var raiz_modelo: Node3D = contenedor.get_child(0) if contenedor.get_child_count() > 0 else contenedor
	for mi in contenedor.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null: continue
		# Una malla con esqueleto ya esta en metros del modelo: la escala del
		# armazon de Mixamo (0,01) la anulan los huesos, no se aplica dos veces.
		var base: Node3D = raiz_modelo if (mi as MeshInstance3D).skin != null else mi
		var parte: AABB = (inversa * base.global_transform) * (mi as MeshInstance3D).get_aabb()
		caja = parte if caja == null else (caja as AABB).merge(parte)
	return caja
