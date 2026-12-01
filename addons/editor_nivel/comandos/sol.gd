@tool
extends RefCounted
## sol_desde_camara: el «Draw Sun» de Turok (manual, p. 26), que orientaba el
## sol con la vista del editor. Gira un DirectionalLight3D para que alumbre
## hacia donde mira la camara de un visor 3D: su -Z global pasa a ser el
## «delante» de la camara y su +Y el «arriba» de la camara. Solo cambia la
## orientacion (posicion y escala se conservan) y tiene en cuenta los padres
## transformados. Un paso de deshacer. Lo usan igual la IA y el panel.

const Ids := preload("res://addons/editor_nivel/nucleo/ids.gd")
const Visores := preload("res://addons/editor_nivel/ui/visores.gd")

var _servicio: WeakRef
var s: Object:
	get:
		return _servicio.get_ref()


func _init(servicio) -> void:
	_servicio = weakref(servicio)


func registrar() -> void:
	s.registrar("sol_desde_camara", {
		"descripcion": "Orienta el sol (DirectionalLight3D) para que alumbre hacia donde mira la camara del visor (como Draw Sun de Turok). Luz: 'nodo', o la DirectionalLight3D seleccionada, o la unica de la escena; si no hay ninguna la crea ('Sol', en la raiz); con varias y ninguna indicada, error. Camara: la del visor 'visor' (0-3) o, con -1, la del visor activo (el que tiene el raton o el primero visible). Sin editor abierto, pasa 'direccion' [x,y,z] (hacia donde alumbra). Conserva posicion y escala y respeta padres transformados. Un paso de deshacer.",
		"args": {
			"nodo": {"tipo": "nodo", "descripcion": "DirectionalLight3D a orientar."},
			"visor": {"tipo": "entero", "defecto": -1},
			"direccion": {"tipo": "vector3", "descripcion": "Direccion global hacia la que alumbra (en vez de la camara)."},
			"crear": {"tipo": "booleano", "defecto": true, "descripcion": "Crear 'Sol' si la escena no tiene ninguna DirectionalLight3D."},
		},
		"escribe": true,
	}, _sol)


static func soles(raiz: Node) -> Array:
	var lista := []
	if raiz == null:
		return lista
	var pila: Array = [raiz]
	while not pila.is_empty():
		var n: Node = pila.pop_back()
		if n is DirectionalLight3D:
			lista.append(n)
		for h in n.get_children():
			if not h.has_meta(&"editor_nivel_derivado"):
				pila.append(h)
	return lista


## Base global recorriendo los padres (producto de las base locales) en vez
## de global_basis, cuya cache puede ir un paso por detras justo despues de
## cambiar una transformacion (con scale recien puesto daba escala 1).
## Como hace Godot: la cadena se corta en un nodo top_level (su transform
## local ya es la global) y en el primer antecesor que no es Node3D (un Node
## organizador no transmite transformacion). Revision de Codex: antes se
## saltaban los Node y top_level se trataba mal.
static func base_global(n: Node3D) -> Basis:
	var b := n.basis
	var actual: Node = n
	while not (actual as Node3D).top_level:
		actual = actual.get_parent()
		if not (actual is Node3D):
			break
		b = (actual as Node3D).basis * b
	return b


## Base global del espacio en que vive la transformacion local de n.
static func base_padre(n: Node3D) -> Basis:
	var p := n.get_parent()
	if n.top_level or not (p is Node3D):
		return Basis.IDENTITY
	return base_global(p)


## Base global con -Z = delante y +Y lo mas cerca posible de arriba.
static func base_mirando(delante: Vector3, arriba: Vector3) -> Basis:
	var z := -delante.normalized()
	var y := arriba - z * arriba.dot(z)
	if y.length() < 1e-4:
		# Arriba paralelo a la direccion (sol vertical): cualquier perpendicular.
		y = Vector3.FORWARD if absf(z.dot(Vector3.UP)) > 0.9 else Vector3.UP
		y = y - z * y.dot(z)
	y = y.normalized()
	return Basis(y.cross(z), y, z)


func _sol(a: Dictionary, tx) -> Dictionary:
	var raiz: Node = s.contexto.raiz()
	if raiz == null:
		return _err("sin_escena", "No hay escena abierta.")
	# --- direccion -------------------------------------------------------------
	var delante: Vector3
	var arriba := Vector3.UP
	var origen := ""
	if a.get("direccion") != null:
		delante = Vector3(a.direccion[0], a.direccion[1], a.direccion[2])
		if delante.length() < 1e-6:
			return _err("valor_invalido", "La direccion no puede ser nula.")
		origen = "direccion"
	else:
		if s.contexto.modo() != "editor":
			return _err("sin_visor", "Sin editor abierto no hay camara: pasa 'direccion' [x,y,z].")
		var i := int(a.visor)
		if i < 0:
			var plugin: Object = s.contexto.plugin
			i = plugin._visor_activo() if plugin != null and plugin.has_method("_visor_activo") else 0
		var d := Visores.datos(i)
		if d.is_empty():
			return _err("visor_no_visible", "El visor 3D %d no esta visible. Visibles: %s." % [i, Visores.visibles().map(func(x): return x.indice)])
		delante = -d.camara.global_basis.z
		arriba = d.camara.global_basis.y
		origen = "visor %d" % i
	# --- luz ---------------------------------------------------------------------
	var luz: Node = null
	var creada := false
	if a.get("nodo") != null:
		luz = s.indice.resolver(raiz, a.nodo)
		if luz == null:
			return _err("nodo_no_encontrado", "No hay nodo para la referencia %s." % JSON.stringify(a.nodo))
		if not (luz is DirectionalLight3D):
			return _err("no_es_sol", "%s es %s, no una DirectionalLight3D." % [luz.name, luz.get_class()])
	else:
		var sel: Array = s.contexto.seleccion().filter(func(n): return n is DirectionalLight3D)
		var todas := soles(raiz)
		if sel.size() == 1:
			luz = sel[0]
		elif todas.size() == 1:
			luz = todas[0]
		elif todas.size() > 1:
			return _err("varios_soles", "Hay %d DirectionalLight3D (%s): indica 'nodo' o selecciona una." % [todas.size(), ", ".join(todas.map(func(n): return str(n.name)))])
		elif bool(a.crear):
			luz = DirectionalLight3D.new()
			luz.name = "Sol"
			luz.shadow_enabled = true
			luz.set_meta(Ids.META, Ids.nuevo())
			tx.crear_nodo(raiz, luz, raiz)
			tx.anotar("creado", luz, raiz)
			creada = true
		else:
			return _err("sin_sol", "La escena no tiene ninguna DirectionalLight3D (crear=false).")
	# --- orientacion ---------------------------------------------------------------
	var global_base := base_mirando(delante, arriba)
	var padre_base := base_padre(luz)
	if is_zero_approx(padre_base.determinant()):
		return _err("padre_degenerado", "El padre de %s tiene escala nula: no se puede orientar." % luz.name)
	# Base global exacta (con la escala global que ya tenia el sol) y luego a
	# local sin ortonormalizar: con un padre de escala no uniforme, la base
	# local no es ortogonal, pero la global sale justo la pedida.
	# Padre * local y no global_basis: la cache global puede ir un paso por
	# detras justo despues de cambiar scale (visto en la prueba: daba 1 con
	# scale 2), y se perderia la escala del sol.
	var escala_global: Vector3 = Vector3.ONE if creada else base_global(luz).get_scale().abs()
	var local := padre_base.inverse() * global_base.scaled_local(escala_global)
	tx.propiedad(luz, "basis", local)
	tx.anotar("modificado", luz, raiz, {"campo": "transform"})
	var dn := delante.normalized()
	# Hacia donde alumbra de verdad tras aplicar (la luz ya tiene la base
	# nueva), con la misma cadena que usa Godot: top_level y Node incluidos.
	var al := (-base_global(luz).z).normalized()
	return {"nodo": Ids.leer(luz), "nombre": str(luz.name), "creado": creada, "origen": origen, "direccion": [dn.x, dn.y, dn.z], "alumbra": [al.x, al.y, al.z]}


func _err(codigo: String, mensaje: String, extra: Dictionary = {}) -> Dictionary:
	var e := {"codigo": codigo, "mensaje": mensaje}
	e.merge(extra)
	return {"error": e}
