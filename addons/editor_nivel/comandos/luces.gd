@tool
extends RefCounted
## Luces nativas: el mapa guarda nodos Godot y no necesita scripts al jugar.
const Ids := preload("res://addons/editor_nivel/nucleo/ids.gd")
const Valores := preload("res://addons/editor_nivel/nucleo/valores.gd")
const TIPOS := ["puntual", "foco", "direccional"]
const CAMPOS := {"color": {"tipo": "lista", "defecto": [1.0, 0.93, 0.8]}, "energia": {"tipo": "numero", "defecto": 1.0}, "activa": {"tipo": "booleano", "defecto": true}, "sombras": {"tipo": "booleano", "defecto": false}, "alcance": {"tipo": "numero", "defecto": 10.0}, "atenuacion": {"tipo": "numero", "defecto": 1.0}, "angulo": {"tipo": "numero", "defecto": 45.0}, "suavidad": {"tipo": "numero", "defecto": 1.0}}
var _servicio: WeakRef
var s: Object:
	get: return _servicio.get_ref()

func _init(servicio) -> void: _servicio = weakref(servicio)

func registrar() -> void:
	var crear := CAMPOS.duplicate(true)
	crear.merge({"tipo": {"tipo": "texto", "enum": TIPOS, "defecto": "puntual"}, "nombre": {"tipo": "texto", "defecto": "Luz"}, "posicion": {"tipo": "vector3", "requerido": true}, "rotacion_grados": {"tipo": "vector3", "defecto": [-90, 0, 0]}})
	s.registrar("crear_luz", {"descripcion": "Crea una luz puntual, foco o direccional en el mapa; alcance en metros, color RGB, energia 0..16. Nodos nativos, guardado y un paso de deshacer.", "args": crear, "escribe": true}, _crear)
	var editar := CAMPOS.duplicate(true)
	for k in editar: editar[k].erase("defecto")
	editar["nodo"] = {"tipo": "nodo"}
	editar["nodos"] = {"tipo": "lista", "defecto": []}
	s.registrar("configurar_luz", {"descripcion": "Edita solo los campos enviados de una o varias luces. Sin nodos usa la seleccion. Valida todas antes de cambiar; un paso de deshacer. Alcance/atenuacion: puntual o foco; angulo/suavidad: foco.", "args": editar, "escribe": true}, _configurar)
	s.registrar("consultar_luces", {"descripcion": "Luces del mapa con IDs, transformaciones y valores reales; no incluye luces auxiliares del visor."}, _consultar)

func _error(m: String) -> Dictionary: return {"error": {"codigo": "luz_invalida", "mensaje": m}}

static func tipo(n: Node) -> String:
	if n is OmniLight3D: return "puntual"
	if n is SpotLight3D: return "foco"
	if n is DirectionalLight3D: return "direccional"
	return ""

func _validar(a: Dictionary) -> Dictionary:
	if a.has("color"):
		var c: Variant = a.color
		if not (c is Array and c.size() in [3, 4] and c.all(func(x): return (x is float or x is int) and is_finite(float(x)) and x >= 0 and x <= 1)):
			return _error("El color debe tener tres o cuatro componentes entre 0 y 1.")
	for k in ["energia", "alcance", "atenuacion", "angulo", "suavidad"]:
		if not a.has(k): continue
		var v := float(a[k])
		if not is_finite(v): return _error("%s debe ser finito." % k)
		var limites: Array = {"energia": [0.0, 16.0], "alcance": [0.1, 1000.0], "atenuacion": [0.1, 8.0], "angulo": [1.0, 89.0], "suavidad": [0.1, 8.0]}[k]
		if v < limites[0] or v > limites[1]: return _error("%s debe estar entre %s y %s." % [k, limites[0], limites[1]])
	return {}

func _aplicar(n: Light3D, a: Dictionary, tx = null) -> void:
	var propiedades := {}
	for par in [["energia", "light_energy"], ["activa", "visible"], ["sombras", "shadow_enabled"]]:
		if a.has(par[0]): propiedades[par[1]] = a[par[0]]
	if a.has("color"):
		propiedades.light_color = Color(a.color[0], a.color[1], a.color[2])
	if n is OmniLight3D:
		if a.has("alcance"): propiedades.omni_range = a.alcance
		if a.has("atenuacion"): propiedades.omni_attenuation = a.atenuacion
	if n is SpotLight3D:
		if a.has("alcance"): propiedades.spot_range = a.alcance
		if a.has("atenuacion"): propiedades.spot_attenuation = a.atenuacion
		if a.has("angulo"): propiedades.spot_angle = a.angulo
		if a.has("suavidad"): propiedades.spot_angle_attenuation = a.suavidad
	for k in propiedades:
		if tx == null: n.set(k, propiedades[k])
		else: tx.propiedad(n, k, propiedades[k])

func _crear(a: Dictionary, tx) -> Dictionary:
	var raiz: Node3D = s.contexto.raiz()
	if raiz == null: return _error("Crea o abre un mapa antes de colocar una luz.")
	var error := _validar(a)
	if not error.is_empty(): return error
	var nombre := str(a.nombre).strip_edges()
	if nombre == "" or nombre.length() > 64 or nombre.validate_node_name() != nombre: return _error("Usa un nombre de luz valido de 1 a 64 caracteres.")
	var posicion := Valores.vector3(a.posicion)
	var rotacion := Valores.vector3(a.rotacion_grados)
	if not posicion.is_finite() or not rotacion.is_finite(): return _error("Posicion y rotacion deben ser finitas.")
	var n: Light3D
	match a.tipo:
		"puntual": n = OmniLight3D.new()
		"foco": n = SpotLight3D.new()
		"direccional": n = DirectionalLight3D.new()
	n.name = nombre
	n.set_meta(Ids.META, Ids.nuevo())
	_aplicar(n, a)
	var base := Basis.from_euler(rotacion * PI / 180.0)
	n.transform = raiz.global_transform.affine_inverse() * Transform3D(base, posicion)
	tx.crear_nodo(raiz, n, raiz)
	tx.anotar("creado", n, raiz)
	return datos(n)

func _configurar(a: Dictionary, tx) -> Dictionary:
	var raiz: Node = s.contexto.raiz()
	if raiz == null: return _error("Crea o abre un mapa primero.")
	var error := _validar(a)
	if not error.is_empty(): return error
	var refs: Array = a.nodos.duplicate()
	if a.has("nodo"): refs.append(a.nodo)
	var nodos: Array = s.contexto.seleccion().duplicate() if refs.is_empty() else []
	for ref in refs:
		var n: Node = s.indice.resolver(raiz, ref)
		if n == null: return _error("No se encuentra la luz: %s." % str(ref))
		if not n in nodos: nodos.append(n)
	if nodos.is_empty(): return _error("Selecciona al menos una luz.")
	for n in nodos:
		if not n is Light3D: return _error("%s no es una luz." % n.name)
		if n is DirectionalLight3D and (a.has("alcance") or a.has("atenuacion")): return _error("Una luz direccional no usa alcance ni atenuacion.")
		if not n is SpotLight3D and (a.has("angulo") or a.has("suavidad")): return _error("Angulo y suavidad solo se aplican a focos.")
	var resultado := []
	for n in nodos:
		_aplicar(n, a, tx)
		tx.anotar("modificado", n, raiz)
		resultado.append(datos(n))
	return {"luces": resultado}

static func datos(n: Light3D) -> Dictionary:
	var c: Color = n.light_color
	var d := {"id": Ids.leer(n), "nombre": str(n.name), "tipo": tipo(n), "color": [c.r, c.g, c.b], "energia": n.light_energy, "activa": n.visible, "sombras": n.shadow_enabled, "posicion": Valores.a_json(n.global_position), "rotacion_grados": Valores.a_json(n.global_rotation_degrees)}
	if n is OmniLight3D:
		d.merge({"alcance": n.omni_range, "atenuacion": n.omni_attenuation})
	if n is SpotLight3D:
		d.merge({"alcance": n.spot_range, "atenuacion": n.spot_attenuation, "angulo": n.spot_angle, "suavidad": n.spot_angle_attenuation})
	return d

func _consultar(_a: Dictionary, _tx) -> Dictionary:
	var lista := []
	var raiz: Node = s.contexto.raiz()
	var pila: Array[Node] = []
	if raiz != null: pila.append(raiz)
	while not pila.is_empty():
		var n: Node = pila.pop_back()
		if n is Light3D:
			var d := datos(n)
			d["ruta"] = Ids.ruta(n, raiz)
			lista.append(d)
		pila.append_array(n.get_children())
	return {"luces": lista}
