@tool
extends RefCounted
## Pincel de decoracion (P1, 30/11/2026): pintar y borrar copias de un modelo
## (hojas, piedras, hierba) sobre la geometria del mapa, por trazos.
##
## - pintar_decoracion: un trazo es UNA orden y un paso de deshacer. La UI
##   acumula los puntos mientras se arrastra y la envia al soltar; la IA envia
##   la misma orden con los mismos argumentos y obtiene las mismas copias
##   (semilla).
## - borrar_decoracion: quita copias pintadas a lo largo de un trazo. Solo
##   toca celdas de decoracion: nunca geometria ni elementos de juego.
## - consultar_decoracion: capas, recursos, copias y celdas.
## - Paredes y techos (proyeccion = superficie): el trazo se proyecta sobre
##   el plano perpendicular a normal_trazo; radio, desnivel, pendiente, giro y
##   alineacion se miden respecto a esa normal. Internamente es el mismo
##   algoritmo del suelo dentro de un marco girado; con proyeccion = suelo no
##   se toca el marco y el resultado es el de siempre.
## - Mascara por material (materiales): solo (o nunca) sobre caras con esos
##   materiales; la cara de apoyo que no pasa descarta la muestra, sin buscar
##   otra detras.
## - Varias fuentes en un trazo (fuentes): cada muestra elige un modelo segun
##   su peso, con su propia separacion, alineacion, escala y hundido. Con una
##   sola fuente el sorteo es identico al de `fuente`: los trazos anteriores
##   se repiten igual con su semilla.
##
## Apoyo local: cada muestra se proyecta en un tramo vertical acotado
## (salto_max) alrededor de la altura del trazo, contra los triangulos de las
## superficies admitidas (TriangleMesh nativo con BVH, sin fisica). Asi no se
## salta al techo de una cueva ni a otra planta, y un hueco no se rellena con
## un suelo lejano: sin superficie cerca no hay copia.
##
## Datos: Raiz/Decoracion/<capa>/<recurso>/<celda>, con una DecoracionCelda
## por trozo de CELDA m (descarte por zonas). El recurso guarda copias de las
## mallas de la fuente con sus materiales activos ya aplicados, asi que el
## mapa no depende de la fuente: se puede borrar el modelo original.

const Ids := preload("res://addons/editor_nivel/nucleo/ids.gd")
const Valores := preload("res://addons/editor_nivel/nucleo/valores.gd")
const Exportar := preload("res://addons/editor_nivel/comandos/exportar.gd")
const Celda := preload("res://addons/editor_nivel/juego/decoracion_celda.gd")

const CELDA := 16.0
const MAX_PUNTOS_TRAZO := 4000
const MAX_MUESTRAS := 40000
const MAX_COPIAS_CAPA := 200000
const MAX_PARTES := 16
const MAX_TRIANGULOS_FUENTE := 20000
const MAX_FUENTES := 8
## Claves admitidas en cada entrada de fuentes (las demas son un error: la IA
## sabe enseguida que ha escrito mal un nombre).
const CLAVES_FUENTE := ["fuente", "peso", "separacion", "alinear_normal", "escala", "hundir"]
const META_RAIZ := &"ree_decoracion_raiz"
const META_CAPA := &"ree_decoracion_capa"
const META_RECURSO := &"ree_decoracion_recurso"
const PROYECCIONES := ["suelo", "superficie"]
const MODOS_MATERIAL := ["incluir", "excluir"]
## Referencia a las caras sin material en la mascara.
const SIN_MATERIAL := "ninguno"

var _servicio: WeakRef
var s: Object:
	get: return _servicio.get_ref()


func _init(servicio) -> void:
	_servicio = weakref(servicio)


func registrar() -> void:
	var proyeccion := {"tipo": "texto", "enum": PROYECCIONES, "defecto": "suelo", "descripcion": "suelo: en planta, apoyado en caras hacia arriba. superficie: paredes y techos; usa normal_trazo y mide radio en su plano y salto_max sobre ella."}
	var normal_trazo := {"tipo": "lista", "descripcion": "[x, y, z] hacia fuera de la superficie (pared ~horizontal, techo [0, -1, 0]). Obligatoria con proyeccion superficie."}
	var trazo := {"tipo": "lista", "requerido": true, "descripcion": "Puntos globales [[x, y, z], ...] sobre la superficie, en orden. Un punto solo pinta un circulo. Dos puntos con mas desnivel que salto_max no se unen (otra planta o un hueco); null corta el trazo (el cursor salio de la superficie)."}
	s.registrar("pintar_decoracion", {
		"descripcion": "Pinta copias de un modelo del mapa (fuente: modelo importado, prefab insertado, pieza o un recurso de decoracion ya pintado) a lo largo de un trazo, apoyadas en la superficie mas cercana a la altura del trazo. Determinista con semilla. Un trazo = un paso de deshacer. Las copias no tienen colision ni afectan a la navegacion. En el visor: herramienta Decorar.",
		"args": {
			"fuente": {"tipo": "nodo", "descripcion": "Nodo del mapa que se copia (sus mallas visibles con sus materiales) o un recurso de decoracion existente. Usa fuente o fuentes."},
			"fuentes": {"tipo": "lista", "descripcion": "Varios modelos en el mismo trazo (max 8): [{fuente, peso, separacion, alinear_normal, escala, hundir}, ...] o solo referencias. peso es la proporcion relativa (por defecto 1); lo demas, si falta, toma el valor general del trazo. La separacion entre dos copias es la mayor de las de sus modelos."},
			"trazo": trazo,
			"capa": {"tipo": "texto", "defecto": "Decoracion", "descripcion": "Grupo de decoracion (p. ej. Hojas). La separacion se respeta dentro de la capa."},
			"radio": {"tipo": "numero", "defecto": 1.5, "descripcion": "Metros alrededor del trazo (0.05..50)."},
			"densidad": {"tipo": "numero", "defecto": 4.0, "descripcion": "Copias por m2 de area barrida (0.01..200), antes de descartar."},
			"separacion": {"tipo": "numero", "defecto": -1.0, "descripcion": "Distancia minima entre copias de la capa; -1 = automatica (0.5/raiz(densidad)). Evita amontonar al repasar."},
			"semilla": {"tipo": "entero", "defecto": 1},
			"escala": {"tipo": "lista", "defecto": [0.8, 1.2], "descripcion": "[min, max] de escala uniforme."},
			"giro_aleatorio": {"tipo": "numero", "defecto": 360.0, "descripcion": "Grados de giro aleatorio sobre la vertical (0..360)."},
			"alinear_normal": {"tipo": "numero", "defecto": 0.0, "descripcion": "0 = de pie (vertical), 1 = perpendicular a la superficie."},
			"inclinacion_max": {"tipo": "numero", "defecto": 45.0, "descripcion": "Grados: no se pinta en superficies mas empinadas."},
			"hundir": {"tipo": "numero", "defecto": 0.0, "descripcion": "Metros que se entierra cada copia (negativo = levantar)."},
			"salto_max": {"tipo": "numero", "defecto": 1.0, "descripcion": "Desnivel maximo (m) respecto al trazo en el que se busca superficie."},
			"superficies": {"tipo": "lista", "defecto": [], "descripcion": "Solo estas piezas/grupos/modelos (y sus hijos). Vacio = toda la geometria estatica."},
			"zona": {"tipo": "nodo", "descripcion": "Solo dentro de esta zona REE (su forma de caja o prisma)."},
			"proyeccion": proyeccion,
			"normal_trazo": normal_trazo,
			"materiales": {"tipo": "lista", "defecto": [], "descripcion": "Mascara por material de la cara de apoyo: {nodo, ranura} (pieza), {nodo, superficie} (modelo) o \"ninguno\" (caras sin material), como los da consultar_materiales_superficie. Vacio = sin mascara."},
			"materiales_modo": {"tipo": "texto", "enum": MODOS_MATERIAL, "defecto": "incluir", "descripcion": "incluir: solo sobre esos materiales; excluir: nunca sobre ellos. Una cara que no pasa descarta la muestra (no se pinta lo que haya detras)."},
		},
		"escribe": true,
	}, _pintar)
	s.registrar("borrar_decoracion", {
		"descripcion": "Borra copias pintadas a menos de radio del trazo (en planta) y a menos de salto_max de su altura. Solo toca decoracion. Un paso de deshacer.",
		"args": {
			"trazo": trazo,
			"radio": {"tipo": "numero", "defecto": 1.5},
			"salto_max": {"tipo": "numero", "defecto": 1.0},
			"capa": {"tipo": "texto", "defecto": "", "descripcion": "Vacio = todas las capas."},
			"recurso": {"tipo": "nodo", "descripcion": "Solo las copias de este recurso de decoracion."},
			"proyeccion": proyeccion,
			"normal_trazo": normal_trazo,
		},
		"escribe": true,
	}, _borrar)
	s.registrar("consultar_materiales_superficie", {
		"descripcion": "Materiales de la geometria que se puede decorar (sin juego ni decoracion), uno por instancia: ref es lo que acepta materiales de pintar_decoracion. Incluye ref \"ninguno\" si hay caras sin material.",
		"args": {
			"superficies": {"tipo": "lista", "defecto": [], "descripcion": "Solo estas piezas/grupos/modelos. Vacio = todo el mapa."},
			"zona": {"tipo": "nodo", "descripcion": "Solo geometria que toque esta zona REE."},
		},
	}, _consultar_materiales)
	s.registrar("consultar_decoracion", {
		"descripcion": "Capas y recursos de decoracion pintada: ids, copias, celdas, partes y caja (AABB global).",
		"args": {"capa": {"tipo": "texto", "defecto": ""}},
	}, _consultar)


func _err(codigo: String, mensaje: String) -> Dictionary:
	return {"error": {"codigo": codigo, "mensaje": mensaje}}


# --- estructura -------------------------------------------------------------

static func es_decoracion(n: Node) -> bool:
	return n.has_meta(META_RAIZ) or n.has_meta(META_CAPA) or n.has_meta(META_RECURSO) or n.has_method("_es_decoracion_ree")


static func raiz_decoracion(raiz: Node) -> Node3D:
	for h in raiz.get_children():
		if h.has_meta(META_RAIZ): return h
	return null


static func _hijo_meta(padre: Node, clave: StringName, valor: Variant) -> Node3D:
	if padre == null: return null
	for h in padre.get_children():
		if h.has_meta(clave) and h.get_meta(clave) == valor: return h
	return null


## Elemento de juego (zona, puerta, aparicion...): ni superficie ni fuente.
static func _es_juego(n: Node) -> bool:
	for m in ["_es_zona_ree", "_es_mecanismo_ree", "_es_interruptor_ree", "_es_llave_ree", "_es_aparicion_ree", "_es_acceso_ree", "_es_entrada_acceso_ree", "_es_objeto_progresion_ree", "_es_arranque_ree"]:
		if n.has_method(m): return true
	return false


static func _bajo_juego_o_decoracion(n: Node, raiz: Node) -> bool:
	var x := n
	while x != null and x != raiz:
		if _es_juego(x) or es_decoracion(x): return true
		x = x.get_parent()
	return false


static func _clave_celda(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / CELDA), floori(p.z / CELDA))


static func _nombre_valido(t: String) -> bool:
	return t != "" and t.length() <= 64 and t.validate_node_name() == t


# --- fuente -----------------------------------------------------------------

## Partes de la fuente: [{malla, local}], con los materiales que se ven
## horneados en una copia de la malla (sin resource_path: se incrusta).
func _partes_de(fuente: Node3D) -> Variant:
	if fuente.has_meta(META_RECURSO):
		return fuente.get_meta(&"partes", [])
	# La fuente puede estar oculta (un modelo guardado aparte para pintar):
	# se miran sus mallas como si se viera, sin tocar el mapa.
	var oculta := not fuente.visible
	fuente.visible = true
	var visibles := Exportar._visibles(fuente, [])
	fuente.visible = not oculta
	if visibles.is_empty():
		return _err("fuente_vacia", "%s no tiene mallas visibles que copiar." % fuente.name)
	if visibles.size() > MAX_PARTES:
		return _err("fuente_pesada", "%s tiene %d mallas; el maximo para decorar es %d." % [fuente.name, visibles.size(), MAX_PARTES])
	# Se quitan giro y posicion de la fuente, no su escala: un modelo puesto
	# a 0,2 en el mapa se pinta a 0,2.
	var f := fuente.global_transform
	var inv := Transform3D(f.basis.orthonormalized(), f.origin).affine_inverse()
	var partes := []
	var tri := 0
	for par in visibles:
		var visual: MeshInstance3D = par[0] if par[0] is MeshInstance3D else par[0].get("_malla")
		var m: Mesh = Exportar._con_materiales(par[1], visual)
		tri += Exportar.triangulos(m)
		partes.append({"malla": m, "local": inv * (par[0] as Node3D).global_transform})
	if tri > MAX_TRIANGULOS_FUENTE:
		return _err("fuente_pesada", "%s tiene %d triangulos; el maximo para decorar es %d (cada copia los dibuja todos)." % [fuente.name, tri, MAX_TRIANGULOS_FUENTE])
	return partes


# --- superficies -------------------------------------------------------------

## [{nodo, malla, xf, inv, normal_xf, aabb, tm}] de la geometria admitida que
## toca la caja del trazo. Las TriangleMesh se crean solo para esas.
## caja en coordenadas globales. Con marco (proyeccion superficie) cada
## superficie se guarda en coordenadas del marco: el apoyo trabaja igual que
## en el suelo, con Y = normal del trazo.
func _superficies(raiz: Node, refs: Array, fuentes: Array, caja: AABB, inv_marco: Variant = null) -> Variant:
	var bases: Array = []
	if refs.is_empty():
		bases.append(raiz)
	else:
		for ref in refs:
			var n: Node = s.indice.resolver(raiz, ref)
			if n == null: return _err("nodo_no_encontrado", "No se encuentra la superficie %s." % str(ref))
			if _bajo_juego_o_decoracion(n, raiz) or _es_juego(n) or es_decoracion(n):
				return _err("superficie_invalida", "%s es un elemento de juego o decoracion, no una superficie." % n.name)
			bases.append(n)
	var lista := []
	var vistos := {}
	for b in bases:
		for par in Exportar._visibles(b, []):
			var n: Node3D = par[0]
			if vistos.has(n): continue
			vistos[n] = true
			if _de_fuente(n, fuentes): continue
			if _bajo_juego_o_decoracion(n, raiz) or _es_juego(n) or es_decoracion(n): continue
			var m: Mesh = par[1]
			var xf := n.global_transform
			var aabb := xf * m.get_aabb()
			if not aabb.grow(0.01).intersects(caja): continue
			if inv_marco != null:
				xf = (inv_marco as Transform3D) * xf
				aabb = xf * m.get_aabb()
			lista.append({"nodo": n, "malla": m, "xf": xf, "inv": xf.affine_inverse(), "normal_xf": xf.basis.inverse().transposed(), "espejo": xf.basis.determinant() < 0, "aabb": aabb, "tm": null, "caras": null})
	return lista


## El nodo es (o cuelga de) alguna de las fuentes: no sirve de suelo.
static func _de_fuente(n: Node, fuentes: Array) -> bool:
	for f in fuentes:
		if f != null and (n == f or (f as Node).is_ancestor_of(n)): return true
	return false


## Grosor bajo el que una cara hacia abajo tapa el suelo: una pieza apoyada
## encima (una caja, una tarima) cubre el suelo y alli no se pinta.
const TAPADO := 0.05


## Superficie de apoyo: el punto con cara hacia arriba mas cercano a y0 en el
## tramo [y0 - salto, y0 + salto]. Las caras hacia abajo (techos) se saltan
## siguiendo el rayo por debajo de ellas; si una queda pegada encima del
## suelo elegido, ese suelo esta tapado por otra pieza y no hay apoyo.
static func _apoyo(sups: Array, x: float, z: float, y0: float, salto: float) -> Variant:
	var mejor: Variant = null
	var mejor_d := INF
	var tapas := []
	var arriba := Vector3(x, y0 + salto, z)
	var abajo := Vector3(x, y0 - salto, z)
	for sup in sups:
		var a: AABB = sup.aabb
		if x < a.position.x - 0.001 or x > a.end.x + 0.001 or z < a.position.z - 0.001 or z > a.end.z + 0.001: continue
		if a.end.y < abajo.y or a.position.y > arriba.y: continue
		if sup.tm == null:
			var cache := _malla_triangulos(sup.malla)
			if cache.is_empty(): continue
			sup.tm = cache.tm
			sup.caras = cache.caras
		var tm: TriangleMesh = sup.tm
		var inv: Transform3D = sup.inv
		var desde: Vector3 = arriba
		for intento in 4:
			var r: Dictionary = tm.intersect_segment(inv * desde, inv * abajo)
			if r.is_empty(): break
			var p: Vector3 = sup.xf * r.position
			# La normal que devuelve intersect_segment mira siempre contra el
			# rayo; la de verdad sale de la cara (Godot: frente en sentido
			# horario), para distinguir un suelo de la base de una pieza.
			var caras: PackedVector3Array = sup.caras
			var k: int = int(r.face_index) * 3
			var local := (caras[k + 2] - caras[k]).cross(caras[k + 1] - caras[k])
			if sup.espejo: local = -local
			var n: Vector3 = ((sup.normal_xf as Basis) * local).normalized()
			if n.y > 0.0:
				var d := absf(p.y - y0)
				if d < mejor_d:
					mejor_d = d
					mejor = [p, n, sup, int(r.face_index)]
				break
			tapas.append(p.y)
			desde = p + Vector3.DOWN * 0.002
			if desde.y <= abajo.y: break
	if mejor != null:
		var y: float = mejor[0].y
		for t in tapas:
			if t >= y - 0.001 and t - y < TAPADO: return null
	return mejor


## Golpe del cursor contra la misma geometria que admite el pincel (piezas y
## modelos, tambien sin colision; sin juego ni decoracion ni la fuente): la
## UI y la API ven las mismas superficies. {posicion, normal} o {}.
static func rayo(raiz: Node, desde: Vector3, hasta: Vector3, fuente: Variant = null) -> Dictionary:
	var mejor := {}
	var mejor_d := INF
	var fuentes: Array = fuente if fuente is Array else [fuente]
	for par in Exportar._visibles(raiz, []):
		var n: Node3D = par[0]
		if _de_fuente(n, fuentes): continue
		if _bajo_juego_o_decoracion(n, raiz) or _es_juego(n) or es_decoracion(n): continue
		var m: Mesh = par[1]
		var xf := n.global_transform
		if not (xf * m.get_aabb()).grow(0.01).intersects_segment(desde, hasta): continue
		var tm := _malla_triangulos(m)
		if tm.is_empty(): continue
		var inv := xf.affine_inverse()
		var r: Dictionary = (tm.tm as TriangleMesh).intersect_segment(inv * desde, inv * hasta)
		if r.is_empty(): continue
		var p: Vector3 = xf * r.position
		var d := desde.distance_to(p)
		if d < mejor_d:
			mejor_d = d
			var caras: PackedVector3Array = tm.caras
			var k: int = int(r.face_index) * 3
			var local := (caras[k + 2] - caras[k]).cross(caras[k + 1] - caras[k])
			if xf.basis.determinant() < 0: local = -local
			mejor = {"posicion": p, "normal": (xf.basis.inverse().transposed() * local).normalized(), "nodo": n}
	return mejor


## TriangleMesh por malla, reutilizada mientras la malla no cambie (las
## ediciones de piezas asignan una malla nueva). Debil: no retiene mallas.
static var _cache_triangulos := {}


static func _malla_triangulos(m: Mesh) -> Dictionary:
	var id := m.get_instance_id()
	var e: Dictionary = _cache_triangulos.get(id, {})
	if not e.is_empty() and (e.ref as WeakRef).get_ref() == m: return e
	var tm := m.generate_triangle_mesh()
	if tm == null: return {}
	if _cache_triangulos.size() > 4096: _cache_triangulos.clear()
	e = {"ref": weakref(m), "tm": tm, "caras": tm.get_faces()}
	_cache_triangulos[id] = e
	return e


# --- zona ---------------------------------------------------------------------

static func _dentro_zona(zona: Node3D, p: Vector3) -> bool:
	for h in zona.get_children():
		if not h is CollisionShape3D or (h as CollisionShape3D).shape == null: continue
		var cs: CollisionShape3D = h
		var local := cs.global_transform.affine_inverse() * p
		if cs.shape is BoxShape3D:
			var t: Vector3 = (cs.shape as BoxShape3D).size * 0.5
			if absf(local.x) <= t.x and absf(local.y) <= t.y and absf(local.z) <= t.z: return true
		elif cs.shape is ConvexPolygonShape3D:
			# Las zonas prisma son prismas verticales convexos: planta y alto.
			var pts: PackedVector3Array = (cs.shape as ConvexPolygonShape3D).points
			var planta := PackedVector2Array()
			var y_min := INF
			var y_max := -INF
			for q in pts:
				planta.append(Vector2(q.x, q.z))
				y_min = minf(y_min, q.y)
				y_max = maxf(y_max, q.y)
			if local.y >= y_min - 0.001 and local.y <= y_max + 0.001 and Geometry2D.is_point_in_polygon(Vector2(local.x, local.z), Geometry2D.convex_hull(planta)): return true
	return false


# --- trazo --------------------------------------------------------------------

## Tramos del trazo: listas de Vector3 sin saltos de altura mayores que salto.
static func _tramos(trazo: Array, salto: float) -> Variant:
	if trazo.is_empty(): return "El trazo necesita al menos un punto."
	if trazo.size() > MAX_PUNTOS_TRAZO: return "El trazo tiene %d puntos; maximo %d." % [trazo.size(), MAX_PUNTOS_TRAZO]
	var tramos := []
	var actual := []
	for q in trazo:
		if q == null:
			if not actual.is_empty(): tramos.append(actual)
			actual = []
			continue
		if Valores.validar_json(q, TYPE_VECTOR3) != "": return "Cada punto del trazo debe ser [x, y, z] o null."
		var p := Valores.vector3(q)
		if not p.is_finite(): return "Punto del trazo no finito."
		if not actual.is_empty():
			var u: Vector3 = actual[-1]
			if u.is_equal_approx(p): continue
			if absf(p.y - u.y) > salto:
				tramos.append(actual)
				actual = []
		actual.append(p)
	if not actual.is_empty(): tramos.append(actual)
	if tramos.is_empty(): return "El trazo necesita al menos un punto."
	return tramos


static func _longitud(t: Array) -> float:
	var l := 0.0
	for i in range(1, t.size()): l += (t[i] as Vector3).distance_to(t[i - 1])
	return l


static func _punto_en(t: Array, d: float) -> Vector3:
	for i in range(1, t.size()):
		var l: float = (t[i] as Vector3).distance_to(t[i - 1])
		if d <= l or i == t.size() - 1:
			return (t[i - 1] as Vector3).lerp(t[i], clampf(d / maxf(l, 0.000001), 0, 1))
		d -= l
	return t[0]


static func _caja_tramos(tramos: Array, margen: Vector3) -> AABB:
	var caja := AABB(tramos[0][0], Vector3.ZERO)
	for t in tramos:
		for p in t: caja = caja.expand(p)
	return caja.grow(0).expand(caja.position - margen).expand(caja.end + margen)


## Altura del trazo mas cercana en planta a p y su distancia, o null si no
## hay tramo a menos de radio.
static func _cerca_trazo(tramos: Array, p: Vector3, radio: float) -> Variant:
	var q := Vector2(p.x, p.z)
	var mejor: Variant = null
	var mejor_d := radio
	for t in tramos:
		if t.size() == 1:
			var d := q.distance_to(Vector2(t[0].x, t[0].z))
			if d <= mejor_d:
				mejor_d = d
				mejor = t[0].y
			continue
		for i in range(1, t.size()):
			var a: Vector3 = t[i - 1]
			var b: Vector3 = t[i]
			var c := Geometry2D.get_closest_point_to_segment(q, Vector2(a.x, a.z), Vector2(b.x, b.z))
			var d := q.distance_to(c)
			if d <= mejor_d:
				mejor_d = d
				var l := Vector2(a.x, a.z).distance_to(Vector2(b.x, b.z))
				mejor = lerpf(a.y, b.y, Vector2(a.x, a.z).distance_to(c) / l if l > 0.000001 else 0.0)
	return mejor


# --- proyeccion -----------------------------------------------------------------

## Marco de la proyeccion superficie: Y = normal_trazo, origen en el primer
## punto. null en el suelo (no se transforma nada); String si hay error.
static func _marco(a: Dictionary) -> Variant:
	if str(a.get("proyeccion", "suelo")) == "suelo": return null
	var v: Variant = a.get("normal_trazo")
	if v == null or Valores.validar_json(v, TYPE_VECTOR3) != "": return "Con proyeccion superficie hace falta normal_trazo [x, y, z]."
	var n := Valores.vector3(v)
	if not n.is_finite() or n.length() < 0.000001: return "normal_trazo debe ser un vector finito y no nulo."
	n = n.normalized()
	var origen := Vector3.ZERO
	for q in a.trazo:
		if q != null and Valores.validar_json(q, TYPE_VECTOR3) == "":
			origen = Valores.vector3(q)
			break
	var x := (Vector3.UP if absf(n.y) < 0.9 else Vector3.RIGHT).cross(n).normalized()
	return Transform3D(Basis(x, n, x.cross(n)), origen)


## Trazo pasado al marco (mismo formato JSON, null conservado).
static func _trazo_en_marco(trazo: Array, inv: Transform3D) -> Variant:
	var l := []
	for q in trazo:
		if q == null:
			l.append(null)
			continue
		if Valores.validar_json(q, TYPE_VECTOR3) != "": return "Cada punto del trazo debe ser [x, y, z] o null."
		var p := Valores.vector3(q)
		if not p.is_finite(): return "Punto del trazo no finito."
		var t := inv * p
		l.append([t.x, t.y, t.z])
	return l


# --- materiales -----------------------------------------------------------------

## Material efectivo de una superficie de malla en un nodo: override del nodo
## (piezas y GeometryInstance3D), override de la superficie, el de la malla.
static func material_efectivo(n: Node, m: Mesh, i: int) -> Material:
	var o: Variant = n.get("material_override")
	if o is Material: return o
	if n is MeshInstance3D and i < (n as MeshInstance3D).get_surface_override_material_count():
		var so: Material = (n as MeshInstance3D).get_surface_override_material(i)
		if so != null: return so
	return m.surface_get_material(i) if i < m.get_surface_count() else null


## Caras de cada superficie en el orden de generate_triangle_mesh (solo
## triangulos): fin acumulado por superficie.
static func _caras_por_superficie(m: Mesh) -> PackedInt32Array:
	var acum := PackedInt32Array()
	var total := 0
	for i in m.get_surface_count():
		# Mesh no expone el tipo ni las longitudes: solo ArrayMesh. Las
		# primitivas (BoxMesh...) son siempre triangulos.
		if not (m is ArrayMesh and (m as ArrayMesh).surface_get_primitive_type(i) != Mesh.PRIMITIVE_TRIANGLES):
			var arr := m.surface_get_arrays(i)
			var ind: Variant = arr[Mesh.ARRAY_INDEX]
			total += ((ind as PackedInt32Array).size() if ind != null and not (ind as PackedInt32Array).is_empty() else (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
		acum.append(total)
	return acum


static func _material_cara(sup: Dictionary, cara: int) -> Material:
	if not sup.has("acum"): sup["acum"] = _caras_por_superficie(sup.malla)
	var acum: PackedInt32Array = sup.acum
	var i := acum.bsearch(cara, false)
	return material_efectivo(sup.nodo, sup.malla, mini(i, acum.size() - 1)) if not acum.is_empty() else null


## {ids: {instance_id: true}, ninguno, excluir} o null sin mascara; Dictionary
## de error si una referencia no resuelve.
func _mascara(a: Dictionary, raiz: Node) -> Variant:
	var lista: Array = a.get("materiales", [])
	if lista == null or lista.is_empty(): return null
	var m := {"ids": {}, "ninguno": false, "excluir": str(a.get("materiales_modo", "incluir")) == "excluir"}
	for ref in lista:
		if ref is String and ref == SIN_MATERIAL:
			m.ninguno = true
			continue
		var mat: Variant = _material_referido(ref, raiz)
		if mat is Dictionary: return mat
		m.ids[(mat as Material).get_instance_id()] = true
	return m


func _material_referido(ref: Variant, raiz: Node) -> Variant:
	var forma := "Cada material es {nodo, ranura}, {nodo, superficie} o \"ninguno\"; recibido %s." % JSON.stringify(ref)
	# Exactamente nodo y una de ranura/superficie: con las dos no se sabe
	# cual manda y una clave mal escrita no debe ignorarse.
	if not ref is Dictionary or ref.size() != 2 or not ref.has("nodo") or ref.has("ranura") == ref.has("superficie"):
		return _err("valor_invalido", forma)
	if not (ref.nodo is String or ref.nodo is Dictionary) or str(ref.nodo) == "":
		return _err("valor_invalido", "nodo del material debe ser un id, una ruta o {id|ruta|nodo}; recibido %s." % JSON.stringify(ref.nodo))
	var clave := "ranura" if ref.has("ranura") else "superficie"
	var v: Variant = ref[clave]
	# JSON trae los enteros como float: se admiten si son enteros exactos. Un
	# booleano, texto, lista o 0.5 es un error, no un indice truncado.
	if not ((v is int) or (v is float and is_finite(v) and v == floorf(v))):
		return _err("valor_invalido", "%s del material debe ser un entero; recibido %s." % [clave, JSON.stringify(v)])
	var indice := int(v)
	var n: Node = s.indice.resolver(raiz, ref.nodo)
	if n == null: return _err("material_no_encontrado", "No se encuentra el nodo %s del material." % str(ref.nodo))
	var mat: Material = null
	if ref.has("ranura"):
		var d: Variant = n.get("datos")
		var r := indice
		if d != null and r >= 0 and r < (d.materiales as Array).size(): mat = d.materiales[r]
	else:
		var malla: Mesh = n.malla_derivada() if n.has_method("malla_derivada") else (n.mesh if n is MeshInstance3D else null)
		var i := indice
		if malla != null and i >= 0 and i < malla.get_surface_count(): mat = material_efectivo(n, malla, i)
	if mat == null: return _err("material_no_encontrado", "%s no tiene material en %s; para caras sin material usa \"ninguno\"." % [n.name, JSON.stringify(ref)])
	return mat


static func _pasa_mascara(mascara: Variant, mat: Material) -> bool:
	if mascara == null: return true
	var dentro: bool = mascara.ninguno if mat == null else mascara.ids.has(mat.get_instance_id())
	return dentro != mascara.excluir


func _consultar_materiales(a: Dictionary, _tx) -> Dictionary:
	_cache_triangulos.clear()
	var raiz: Node3D = s.contexto.raiz()
	if raiz == null: return _err("sin_escena", "No hay mapa abierto.")
	var caja := AABB(Vector3(-1e9, -1e9, -1e9), Vector3(2e9, 2e9, 2e9))
	var zona: Node3D = null
	if a.has("zona") and a.zona != null:
		zona = s.indice.resolver(raiz, a.zona)
		if zona == null or not zona.has_method("_es_zona_ree"): return _err("zona_invalida", "%s no es una zona REE." % str(a.zona))
		caja = AABB()
		var primero := true
		for h in zona.get_children():
			if h is CollisionShape3D and (h as CollisionShape3D).shape != null:
				var c: AABB = (h as Node3D).global_transform * (h as CollisionShape3D).shape.get_debug_mesh().get_aabb()
				caja = c if primero else caja.merge(c)
				primero = false
	var sups: Variant = _superficies(raiz, a.superficies, [], caja)
	if sups is Dictionary: return sups
	return {"materiales": _agrupar_materiales(sups)}


## Materiales de todo el mapa decorable, para la lista de la UI sin pasar
## por una orden (la UI la rehace en cada sincronizacion).
static func materiales_mapa(raiz: Node) -> Array:
	var sups := []
	for par in Exportar._visibles(raiz, []):
		var n: Node3D = par[0]
		if _bajo_juego_o_decoracion(n, raiz) or _es_juego(n) or es_decoracion(n): continue
		sups.append({"nodo": n, "malla": par[1]})
	return _agrupar_materiales(sups)


## Un elemento por instancia de Material ({ref, nombre, biblioteca, caras,
## nodos}) mas "ninguno" si hay caras sin material.
static func _agrupar_materiales(sups: Array) -> Array:
	var por := {}
	var orden := []
	var sin := 0
	for sup in sups:
		var malla: Mesh = sup.malla
		var acum := _caras_por_superficie(malla)
		var antes := 0
		for i in malla.get_surface_count():
			var caras: int = acum[i] - antes
			antes = acum[i]
			if caras <= 0: continue
			var mat := material_efectivo(sup.nodo, malla, i)
			if mat == null:
				sin += caras
				continue
			var k := mat.get_instance_id()
			if not por.has(k):
				var ref := {"nodo": Ids.leer(sup.nodo)}
				var d: Variant = (sup.nodo as Node).get("datos")
				var ranura: int = (d.materiales as Array).find(mat) if d != null and sup.nodo.has_method("_es_pieza_roca") and sup.nodo.get("material_override") == null else -1
				if ranura >= 0: ref["ranura"] = ranura
				else: ref["superficie"] = i
				por[k] = {"ref": ref, "nombre": mat.resource_name if mat.resource_name != "" else str(mat.get_meta("ree_material", mat.get_class())), "biblioteca": str(mat.get_meta("ree_material", "")), "origen": str((sup.nodo as Node).name), "caras": 0, "nodos": {}}
				orden.append(k)
			por[k].caras += caras
			por[k].nodos[sup.nodo] = true
	var lista := []
	for k in orden:
		var e: Dictionary = por[k]
		e.nodos = e.nodos.size()
		lista.append(e)
	if sin > 0: lista.append({"ref": SIN_MATERIAL, "nombre": "(sin material)", "biblioteca": "", "origen": "", "caras": sin, "nodos": 0})
	return lista


# --- pintar ---------------------------------------------------------------------

func _validar_numeros(a: Dictionary, limites: Dictionary) -> String:
	for k in limites:
		if not a.has(k): continue
		var v := float(a[k])
		if not is_finite(v) or v < limites[k][0] or v > limites[k][1]:
			return "%s debe estar entre %s y %s." % [k, limites[k][0], limites[k][1]]
	return ""


static func _escala_valida(escala: Variant) -> bool:
	return escala is Array and escala.size() == 2 and (escala[0] is float or escala[0] is int) and (escala[1] is float or escala[1] is int) and is_finite(float(escala[0])) and is_finite(float(escala[1])) and float(escala[0]) >= 0.01 and float(escala[1]) <= 100.0 and float(escala[0]) <= float(escala[1])


## Entradas normalizadas [{ref, peso, separacion, alinear, escala, hundir}]
## a partir de fuente o fuentes; los valores que faltan son los generales.
func _entradas(a: Dictionary) -> Variant:
	var general := {"peso": 1.0, "separacion": float(a.separacion), "alinear_normal": float(a.alinear_normal), "escala": a.escala, "hundir": float(a.hundir)}
	var hay_lista: bool = a.has("fuentes") and a.fuentes != null and not (a.fuentes as Array).is_empty()
	var hay_una: bool = a.has("fuente") and a.fuente != null
	if hay_lista and hay_una: return "Usa fuente o fuentes, no las dos."
	if not hay_lista and not hay_una: return "Falta la fuente: indica fuente (un modelo) o fuentes (varios)."
	var lista: Array = a.fuentes if hay_lista else [a.fuente]
	if lista.size() > MAX_FUENTES: return "Como mucho %d fuentes por trazo (hay %d)." % [MAX_FUENTES, lista.size()]
	var entradas := []
	var vistas := {}
	for i in lista.size():
		# Una referencia de nodo tambien puede ser {"id"|"ruta"|"nodo": ...}:
		# solo es una entrada con opciones si trae la clave fuente.
		var d: Dictionary = lista[i] if (lista[i] is Dictionary and (lista[i] as Dictionary).has("fuente")) else {"fuente": lista[i]}
		for k in d:
			if not k in CLAVES_FUENTE: return "fuentes[%d]: clave desconocida «%s» (admitidas: %s)." % [i, k, ", ".join(CLAVES_FUENTE)]
		if not d.has("fuente") or d.fuente == null: return "fuentes[%d] necesita fuente." % i
		var e := general.duplicate()
		for k in d:
			if k != "fuente": e[k] = d[k]
		for k in ["peso", "separacion", "alinear_normal", "hundir"]:
			if not (e[k] is float or e[k] is int) or not is_finite(float(e[k])): return "fuentes[%d].%s debe ser un numero." % [i, k]
		if float(e.peso) <= 0.0 or float(e.peso) > 1000.0: return "fuentes[%d].peso debe estar entre 0 (sin incluir) y 1000." % i
		if float(e.separacion) < -1.0 or float(e.separacion) > 20.0: return "fuentes[%d].separacion debe estar entre -1 y 20." % i
		if float(e.alinear_normal) < 0.0 or float(e.alinear_normal) > 1.0: return "fuentes[%d].alinear_normal debe estar entre 0 y 1." % i
		if float(e.hundir) < -2.0 or float(e.hundir) > 2.0: return "fuentes[%d].hundir debe estar entre -2 y 2." % i
		if not _escala_valida(e.escala): return "fuentes[%d].escala debe ser [min, max] con 0.01 <= min <= max <= 100." % i
		var clave := JSON.stringify(d.fuente)
		if vistas.has(clave): return "La fuente %s esta repetida en fuentes." % clave
		vistas[clave] = true
		entradas.append({"ref": d.fuente, "peso": float(e.peso), "separacion": float(e.separacion), "alinear": float(e.alinear_normal), "escala": [float(e.escala[0]), float(e.escala[1])], "hundir": float(e.hundir)})
	return entradas


func _pintar(a: Dictionary, tx) -> Dictionary:
	# Las mallas pueden haber cambiado desde la orden anterior.
	_cache_triangulos.clear()
	var raiz: Node3D = s.contexto.raiz()
	if raiz == null: return _err("sin_escena", "Crea o abre un mapa antes de decorar.")
	var mal := _validar_numeros(a, {"radio": [0.05, 50.0], "densidad": [0.01, 200.0], "separacion": [-1.0, 20.0], "giro_aleatorio": [0.0, 360.0], "alinear_normal": [0.0, 1.0], "inclinacion_max": [0.0, 90.0], "hundir": [-2.0, 2.0], "salto_max": [0.05, 20.0]})
	if mal != "": return _err("valor_invalido", mal)
	if not _escala_valida(a.escala):
		return _err("valor_invalido", "escala debe ser [min, max] con 0.01 <= min <= max <= 100.")
	var capa_nombre := str(a.capa).strip_edges()
	if not _nombre_valido(capa_nombre): return _err("valor_invalido", "La capa necesita un nombre valido de 1 a 64 caracteres.")
	var entradas: Variant = _entradas(a)
	if entradas is String: return _err("valor_invalido", entradas)
	var nodos_fuente := []
	for e in entradas:
		var fuente: Node = s.indice.resolver(raiz, e.ref)
		if fuente == null or not fuente is Node3D: return _err("nodo_no_encontrado", "No se encuentra la fuente %s." % str(e.ref))
		if fuente == raiz or (not fuente.has_meta(META_RECURSO) and (es_decoracion(fuente) or _es_juego(fuente) or _bajo_juego_o_decoracion(fuente, raiz))):
			return _err("fuente_invalida", "%s no sirve de fuente: usa un modelo, prefab o pieza que no sea de juego ni el mapa entero." % fuente.name)
		if fuente in nodos_fuente: return _err("valor_invalido", "%s esta repetida en fuentes." % fuente.name)
		e["nodo"] = fuente
		nodos_fuente.append(fuente)
	var zona: Node3D = null
	if a.has("zona") and a.zona != null:
		zona = s.indice.resolver(raiz, a.zona)
		if zona == null or not zona.has_method("_es_zona_ree"): return _err("zona_invalida", "%s no es una zona REE." % str(a.zona))
	var radio := float(a.radio)
	var salto := float(a.salto_max)
	var marco: Variant = _marco(a)
	if marco is String: return _err("valor_invalido", marco)
	var inv_marco: Variant = null
	var trazo: Variant = a.trazo
	if marco != null:
		inv_marco = (marco as Transform3D).affine_inverse()
		trazo = _trazo_en_marco(a.trazo, inv_marco)
		if trazo is String: return _err("trazo_invalido", trazo)
	var tramos: Variant = _tramos(trazo, salto)
	if tramos is String: return _err("trazo_invalido", tramos)
	var mascara: Variant = _mascara(a, raiz)
	if mascara is Dictionary and mascara.has("error"): return mascara
	var area := 0.0
	var pesos := []
	for t in tramos:
		area += 2.0 * radio * _longitud(t) + PI * radio * radio
		pesos.append(area)
	var muestras := int(round(float(a.densidad) * area))
	if muestras > MAX_MUESTRAS:
		return _err("trazo_grande", "El trazo pide %d muestras (densidad x area); el maximo por trazo es %d. Baja densidad o radio, o pinta en varios trazos." % [muestras, MAX_MUESTRAS])
	for e in entradas:
		var partes: Variant = _partes_de(e.nodo)
		if partes is Dictionary: return partes
		e["partes"] = partes
	# caja: en el marco con superficie; caja_mundo la abarca en global.
	var caja := _caja_tramos(tramos, Vector3(radio, salto, radio))
	var caja_mundo: AABB = caja if marco == null else (marco as Transform3D) * caja
	var sups: Variant = _superficies(raiz, a.superficies, nodos_fuente, caja_mundo, inv_marco)
	if sups is Dictionary: return sups
	if (sups as Array).is_empty(): return _err("sin_superficie", "No hay superficie admitida bajo el trazo.")

	# Estructura: Decoracion/<capa>/<recurso>. Se crea dentro de la
	# transaccion, asi que deshacer la quita si el trazo la habia creado.
	var deco := raiz_decoracion(raiz)
	if deco == null:
		deco = Node3D.new()
		deco.name = "Decoracion"
		deco.set_meta(META_RAIZ, true)
		deco.set_meta(Ids.META, Ids.nuevo())
		tx.crear_nodo(raiz, deco, raiz)
	var capa := _hijo_meta(deco, META_CAPA, capa_nombre)
	if capa == null:
		capa = Node3D.new()
		capa.name = capa_nombre
		capa.set_meta(META_CAPA, capa_nombre)
		capa.set_meta(Ids.META, Ids.nuevo())
		tx.crear_nodo(deco, capa, raiz)
	for e in entradas:
		var fuente: Node3D = e.nodo
		var recurso: Node3D = null
		if fuente.has_meta(META_RECURSO):
			recurso = fuente if fuente.get_parent() == capa else null
		else:
			recurso = _hijo_meta(capa, META_RECURSO, Ids.leer(fuente))
		if recurso == null:
			recurso = Node3D.new()
			recurso.name = str(fuente.name)
			# La clave del recurso es el id de la fuente original: repintar con
			# la misma fuente amplia el mismo recurso.
			recurso.set_meta(META_RECURSO, fuente.get_meta(META_RECURSO) if fuente.has_meta(META_RECURSO) else Ids.leer(fuente))
			recurso.set_meta(&"partes", e.partes)
			recurso.set_meta(Ids.META, Ids.nuevo())
			tx.crear_nodo(capa, recurso, raiz)
		# Un recurso pintado y su modelo original son la misma fuente: si no,
		# sus copias se escribirian dos veces en las mismas celdas.
		for otra in entradas:
			if otra.get("recurso") == recurso: return _err("valor_invalido", "%s y %s pintan el mismo recurso: deja solo uno en fuentes." % [otra.nodo.name, fuente.name])
		e["recurso"] = recurso
		var sep: float = e.separacion
		e["sep"] = sep if sep >= 0 else 0.5 / sqrt(float(a.densidad))

	# Copias existentes de la capa cerca del trazo (separacion) y total. Cada
	# copia guarda la separacion con la que se pinto (Celda.separaciones) y
	# entre dos copias manda la mayor. Las celdas de antes no la tienen y
	# cuentan como 0: con una sola fuente el resultado es el de siempre.
	var separacion: float = 0.0
	for e in entradas: separacion = maxf(separacion, e.sep)
	# La rejilla y la busqueda deben abarcar la mayor separacion guardada:
	# una piedra a 1,9 m con 2 m propios tambien cuenta.
	for r in capa.get_children():
		if not r.has_meta(META_RECURSO): continue
		for c in r.get_children():
			if c.has_method("_es_decoracion_ree"):
				for v in c.separaciones: separacion = maxf(separacion, v)
	var rejilla := {}
	var total := 0
	var ocupar := func(p: Vector3, sep: float) -> void:
		if separacion <= 0: return
		var k := Vector3i(floori(p.x / separacion), floori(p.y / separacion), floori(p.z / separacion))
		if not rejilla.has(k): rejilla[k] = []
		rejilla[k].append([p, sep])
	var celdas := {}
	for e in entradas: celdas[e.recurso] = {}
	for r in capa.get_children():
		if not r.has_meta(META_RECURSO): continue
		for c in r.get_children():
			if not c.has_method("_es_decoracion_ree"): continue
			total += c.numero()
			var xf: Transform3D = (c as Node3D).global_transform
			if celdas.has(r): celdas[r][_clave_celda(xf.origin + Vector3(CELDA * 0.5, 0, CELDA * 0.5))] = c
			for i in c.numero():
				var p: Vector3 = xf * c.transformacion(i).origin
				if caja_mundo.grow(separacion).has_point(p): ocupar.call(p, c.separacion(i))
	var libre := func(p: Vector3, sep: float) -> bool:
		if separacion <= 0: return true
		var k := Vector3i(floori(p.x / separacion), floori(p.y / separacion), floori(p.z / separacion))
		for dx in [-1, 0, 1]:
			for dy in [-1, 0, 1]:
				for dz in [-1, 0, 1]:
					for q in rejilla.get(k + Vector3i(dx, dy, dz), []):
						if (q[0] as Vector3).distance_to(p) < maxf(sep, q[1]): return false
		return true
	var acumulado := []
	var suma := 0.0
	for e in entradas:
		suma += e.peso
		acumulado.append(suma)

	var rng := RandomNumberGenerator.new()
	rng.seed = hash([int(a.semilla), "pintar_decoracion"])
	var limite_pendiente := cos(deg_to_rad(float(a.inclinacion_max)))
	var rechazos := {"sin_apoyo": 0, "pendiente": 0, "separacion": 0, "zona": 0, "material": 0}
	var nuevas := {}
	for e in entradas:
		nuevas[e.recurso] = {}
		e["creadas"] = 0
	var creadas := 0
	for i in muestras:
		# Todos los sorteos de una muestra se hacen siempre, se acepte o no:
		# asi cambiar un filtro no desplaza las demas muestras.
		var u := rng.randf() * area
		var d := rng.randf()
		var ang := rng.randf() * TAU
		var rr := radio * sqrt(rng.randf())
		var giro := deg_to_rad((rng.randf() - 0.5) * float(a.giro_aleatorio))
		var t_esc := rng.randf()
		# El modelo se sortea al final y solo si hay varios: con uno, la
		# secuencia es exactamente la de siempre.
		var e: Dictionary = entradas[0]
		if entradas.size() > 1:
			e = entradas[mini(acumulado.bsearch(rng.randf() * suma, false), entradas.size() - 1)]
		var esc := lerpf(e.escala[0], e.escala[1], t_esc)
		var ti := pesos.bsearch(u)
		ti = mini(ti, tramos.size() - 1)
		var t: Array = tramos[ti]
		var c := _punto_en(t, d * _longitud(t))
		var x := c.x + cos(ang) * rr
		var z := c.z + sin(ang) * rr
		var apoyo: Variant = _apoyo(sups, x, z, c.y, salto)
		if apoyo == null:
			rechazos.sin_apoyo += 1
			continue
		var p: Vector3 = apoyo[0]
		var n: Vector3 = apoyo[1]
		if mascara != null and not _pasa_mascara(mascara, _material_cara(apoyo[2], apoyo[3])):
			rechazos.material += 1
			continue
		# p y n en el marco: la pendiente se mide respecto a normal_trazo.
		if n.y < limite_pendiente - 0.0001:
			rechazos.pendiente += 1
			continue
		var n_local := n
		if marco != null: p = (marco as Transform3D) * p
		if zona != null and not _dentro_zona(zona, p + Vector3.UP * 0.01):
			rechazos.zona += 1
			continue
		if not libre.call(p, e.sep):
			rechazos.separacion += 1
			continue
		ocupar.call(p, e.sep)
		var arriba := Vector3.UP.slerp(n_local, e.alinear).normalized()
		var base := Basis(Quaternion(Vector3.UP, arriba)) * Basis(Vector3.UP, giro) * Basis.from_scale(Vector3.ONE * esc)
		if marco != null:
			base = (marco as Transform3D).basis * base
			arriba = (marco as Transform3D).basis * arriba
		var xf := Transform3D(base, p - arriba * e.hundir)
		var clave := _clave_celda(p)
		var del_recurso: Dictionary = nuevas[e.recurso]
		if not del_recurso.has(clave): del_recurso[clave] = []
		del_recurso[clave].append([xf, e.sep])
		e.creadas += 1
		creadas += 1
	if total + creadas > MAX_COPIAS_CAPA:
		return _err("capa_llena", "La capa %s tendria %d copias; el maximo es %d." % [capa_nombre, total + creadas, MAX_COPIAS_CAPA])

	# Cada celda tocada recibe un array NUEVO: deshacer devuelve el anterior
	# sin compartir datos con el que queda en el historial.
	var tocadas := 0
	var resumen := []
	for e in entradas:
		var recurso: Node3D = e.recurso
		var claves: Array = nuevas[recurso].keys()
		claves.sort()
		tocadas += claves.size()
		for clave in claves:
			var celda: Node3D = celdas[recurso].get(clave)
			if celda == null:
				celda = Celda.new()
				celda.name = "Celda_%d_%d" % [clave.x, clave.y]
				celda.set_meta(Ids.META, Ids.nuevo())
				celda.partes = recurso.get_meta(&"partes")
				# Origen de la celda en su esquina: transformaciones pequenas y
				# precisas aunque el mapa sea grande.
				celda.transform = recurso.global_transform.affine_inverse() * Transform3D(Basis(), Vector3(clave.x * CELDA, 0, clave.y * CELDA))
				tx.crear_nodo(recurso, celda, raiz)
			var inv := celda.global_transform.affine_inverse()
			var f: PackedFloat32Array = celda.instancias.duplicate()
			var seps: PackedFloat32Array = celda.separaciones.duplicate()
			seps.resize(celda.numero())
			for par in nuevas[recurso][clave]:
				Celda.anadir(f, inv * (par[0] as Transform3D))
				seps.append(par[1])
			tx.propiedad(celda, "separaciones", seps)
			tx.propiedad(celda, "instancias", f)
			tx.anotar("modificado", celda, raiz, {"copias": celda.numero()})
		resumen.append({"fuente": str(e.ref), "recurso": Ids.leer(recurso), "peso": e.peso, "separacion": e.sep, "creadas": e.creadas})
	var normal_res: Vector3 = Vector3.UP if marco == null else (marco as Transform3D).basis.y
	return {"capa": Ids.leer(capa), "recurso": Ids.leer(entradas[0].recurso), "proyeccion": "suelo" if marco == null else "superficie", "normal_trazo": [normal_res.x, normal_res.y, normal_res.z], "fuentes": resumen, "creadas": creadas, "muestras": muestras, "rechazadas": rechazos, "celdas": tocadas, "total_capa": total + creadas, "separacion": entradas[0].sep if entradas.size() == 1 else separacion}


# --- borrar ---------------------------------------------------------------------

func _borrar(a: Dictionary, tx) -> Dictionary:
	var raiz: Node3D = s.contexto.raiz()
	if raiz == null: return _err("sin_escena", "No hay mapa abierto.")
	var mal := _validar_numeros(a, {"radio": [0.05, 50.0], "salto_max": [0.05, 20.0]})
	if mal != "": return _err("valor_invalido", mal)
	var radio := float(a.radio)
	var salto := float(a.salto_max)
	var marco: Variant = _marco(a)
	if marco is String: return _err("valor_invalido", marco)
	var inv_marco := Transform3D.IDENTITY
	var trazo: Variant = a.trazo
	if marco != null:
		inv_marco = (marco as Transform3D).affine_inverse()
		trazo = _trazo_en_marco(a.trazo, inv_marco)
		if trazo is String: return _err("trazo_invalido", trazo)
	var tramos: Variant = _tramos(trazo, salto)
	if tramos is String: return _err("trazo_invalido", tramos)
	var solo_recurso: Node = null
	if a.has("recurso") and a.recurso != null:
		solo_recurso = s.indice.resolver(raiz, a.recurso)
		if solo_recurso == null or not solo_recurso.has_meta(META_RECURSO): return _err("recurso_invalido", "%s no es un recurso de decoracion." % str(a.recurso))
	var deco := raiz_decoracion(raiz)
	var borradas := 0
	var caja := _caja_tramos(tramos, Vector3(radio, salto, radio))
	var caja_mundo: AABB = caja if marco == null else (marco as Transform3D) * caja
	if deco != null:
		for capa in deco.get_children():
			if not capa.has_meta(META_CAPA) or (str(a.capa) != "" and capa.get_meta(META_CAPA) != str(a.capa)): continue
			for r in capa.get_children():
				if not r.has_meta(META_RECURSO) or (solo_recurso != null and r != solo_recurso): continue
				for c in r.get_children():
					if not c.has_method("_es_decoracion_ree"): continue
					var xf: Transform3D = (c as Node3D).global_transform
					var celda_caja := AABB(xf.origin + Vector3(0, -1000, 0), Vector3(CELDA, 2000, CELDA))
					if not celda_caja.intersects(caja_mundo): continue
					var f := PackedFloat32Array()
					var seps := PackedFloat32Array()
					var quitadas := 0
					for i in c.numero():
						var t: Transform3D = c.transformacion(i)
						var p: Vector3 = xf * t.origin
						# En el marco del trazo: radio en su plano, salto sobre la normal.
						if marco != null: p = inv_marco * p
						var y: Variant = _cerca_trazo(tramos, p, radio) if caja.has_point(p) else null
						if y != null and absf(p.y - float(y)) <= salto:
							quitadas += 1
						else:
							Celda.anadir(f, t)
							seps.append(c.separacion(i))
					if quitadas == 0: continue
					borradas += quitadas
					# Las separaciones siguen alineadas con las copias que quedan;
					# una celda de antes (sin datos) se queda sin ellos.
					if not c.separaciones.is_empty(): tx.propiedad(c, "separaciones", seps)
					tx.propiedad(c, "instancias", f)
					tx.anotar("modificado", c, raiz, {"copias": f.size() / Celda.FLOTANTES})
	return {"borradas": borradas}


# --- consultar ------------------------------------------------------------------

func _consultar(a: Dictionary, _tx) -> Dictionary:
	var raiz: Node = s.contexto.raiz()
	var capas := []
	var deco := raiz_decoracion(raiz) if raiz != null else null
	if deco != null:
		for capa in deco.get_children():
			if not capa.has_meta(META_CAPA) or (str(a.capa) != "" and capa.get_meta(META_CAPA) != str(a.capa)): continue
			var recursos := []
			var total := 0
			for r in capa.get_children():
				if not r.has_meta(META_RECURSO): continue
				var copias := 0
				var celdas := 0
				var caja: Variant = null
				for c in r.get_children():
					if not c.has_method("_es_decoracion_ree"): continue
					celdas += 1
					copias += c.numero()
					var xf: Transform3D = (c as Node3D).global_transform
					for i in c.numero():
						var p: Vector3 = xf * c.transformacion(i).origin
						caja = AABB(p, Vector3.ZERO) if caja == null else (caja as AABB).expand(p)
				total += copias
				recursos.append({"id": Ids.leer(r), "nombre": str(r.name), "ruta": Ids.ruta(r, raiz), "fuente": r.get_meta(META_RECURSO), "partes": (r.get_meta(&"partes", []) as Array).size(), "copias": copias, "celdas": celdas, "caja": null if caja == null else {"min": Valores.a_json(caja.position), "max": Valores.a_json(caja.end)}})
			capas.append({"id": Ids.leer(capa), "nombre": str(capa.get_meta(META_CAPA)), "copias": total, "recursos": recursos})
	return {"capas": capas}
