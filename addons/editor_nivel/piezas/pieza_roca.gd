@tool
extends Node3D
## Pieza de nivel editable por vertices y caras.
##
## La fuente de verdad es `datos` (DatosPieza). La malla visible y la
## colision son hijos derivados SIN propietario: no se guardan en el .tscn y
## se reconstruyen al cargar o al cambiar los datos, asi que no pueden
## desincronizarse de la topologia. Al no tener propietario tampoco aparecen
## en el arbol del editor ni en consultar_escena.
##
## Funciona igual en el juego (sin @tool haria falta hornear la malla), y el
## horneado de navegacion la ve porque los hijos no son internos.

const DatosPieza := preload("res://addons/editor_nivel/piezas/datos_pieza.gd")
const META_DERIVADO := &"editor_nivel_derivado"

@export var datos: Resource:
	set(valor):
		datos = valor
		_regenerar()
@export var colision := true:
	set(valor):
		colision = valor
		_regenerar()
## 5 = capas 1 y 3, igual que el nivel 1 (la navegacion hornea la capa 3).
@export_flags_3d_physics var capa_colision := 5:
	set(valor):
		capa_colision = valor
		if _cuerpo != null:
			_cuerpo.collision_layer = valor
## Forma de la colision derivada:
## - auto: convexa si la pieza lo es; si no, concava con las caras exteriores.
## - malla: concava con todas las caras y choque por las dos caras, como el
##   create_trimesh_shape que usaba construir.gd del nivel 1.
## - sin_verticales: como malla pero sin las caras casi verticales
##   (|normal.y| <= 0,02). Es la del suelo y los enlaces del nivel 1: las
##   juntas verticales entre terrenos continuos enganchaban al jugador; el
##   perimetro lo cierran las paredes, que son piezas aparte.
@export_enum("auto", "malla", "sin_verticales") var modo_colision := "auto":
	set(valor):
		modo_colision = valor
		_regenerar()
@export var material_override: Material:
	set(valor):
		material_override = valor
		if _malla != null:
			_malla.material_override = valor

var _malla: MeshInstance3D
var _cuerpo: StaticBody3D
var _forma: CollisionShape3D
var _resalte: MeshInstance3D
## Ultima validacion, para que el editor y la API la lean sin recalcular.
var ultima_validacion: Dictionary = {}


func _es_pieza_roca() -> bool:
	return true


func _ready() -> void:
	_regenerar()
	# Node.duplicate copia tambien los hijos sin propietario: quitar las
	# copias sobrantes para no pintar ni colisionar dos veces.
	for h in get_children():
		if h.has_meta(META_DERIVADO) and h != _malla and h != _cuerpo and h != _resalte:
			remove_child(h)
			h.queue_free()


func _asegurar_hijos() -> void:
	if _malla != null and is_instance_valid(_malla):
		return
	# Duplicar el nodo en el editor copia tambien los hijos derivados: se
	# reutilizan en vez de acumular copias.
	for h in get_children():
		if h.has_meta(META_DERIVADO):
			match str(h.get_meta(META_DERIVADO)):
				"malla": _malla = h
				"cuerpo": _cuerpo = h
				"resalte": _resalte = h
	if _malla == null:
		_malla = MeshInstance3D.new()
		_malla.name = "_Malla"
		_malla.set_meta(META_DERIVADO, "malla")
		add_child(_malla)
	if _cuerpo == null:
		_cuerpo = StaticBody3D.new()
		_cuerpo.name = "_Colision"
		_cuerpo.set_meta(META_DERIVADO, "cuerpo")
		add_child(_cuerpo)
	_forma = null
	for h in _cuerpo.get_children():
		if h is CollisionShape3D:
			_forma = h
	if _forma == null:
		_forma = CollisionShape3D.new()
		_cuerpo.add_child(_forma)


func _regenerar() -> void:
	_asegurar_hijos()
	_cuerpo.collision_layer = capa_colision
	_malla.material_override = material_override
	if datos == null or not ("vertices" in datos):
		_malla.mesh = null
		_forma.shape = null
		ultima_validacion = {"errores": [{"codigo": "sin_datos", "mensaje": "La pieza no tiene datos."}], "avisos": []}
		return
	ultima_validacion = datos.validar()
	_malla.mesh = datos.construir_malla()
	if not ultima_validacion.errores.is_empty():
		push_warning("PiezaRoca %s no es valida: %s" % [name, ultima_validacion.errores[0].mensaje])
	_forma.disabled = not colision
	if not colision:
		_forma.shape = null
	elif modo_colision in ["malla", "sin_verticales"]:
		var t: PackedVector3Array = datos.todos_los_triangulos()
		var caras := PackedVector3Array()
		for k in range(0, t.size(), 3):
			if modo_colision == "sin_verticales":
				var n := (t[k + 1] - t[k]).cross(t[k + 2] - t[k]).normalized()
				if absf(n.y) <= 0.02:
					continue
			caras.append_array([t[k], t[k + 2], t[k + 1]])
		var concava := ConcavePolygonShape3D.new()
		concava.set_faces(caras)
		concava.backface_collision = true
		_forma.shape = concava
	elif datos.es_cerrada() and datos.es_convexa():
		var convexa := ConvexPolygonShape3D.new()
		convexa.points = datos.vertices
		_forma.shape = convexa
	else:
		var concava := ConcavePolygonShape3D.new()
		var t: PackedVector3Array = datos.todos_los_triangulos()
		# Godot espera el orden de sus caras delanteras (horario).
		for k in range(0, t.size(), 3):
			var b := t[k + 1]
			t[k + 1] = t[k + 2]
			t[k + 2] = b
		concava.set_faces(t)
		# Toda pieza valida es cerrada: basta con las caras exteriores. Una
		# pieza invalida (datos editados a mano) no recibe colision a doble
		# cara que disimule el defecto.
		concava.backface_collision = false
		_forma.shape = concava
	if _resalte != null:
		_resalte.visible = false


func malla_derivada() -> Mesh:
	_asegurar_hijos()
	return _malla.mesh


func forma_derivada() -> Shape3D:
	_asegurar_hijos()
	return _forma.shape


func cuerpo_derivado() -> StaticBody3D:
	_asegurar_hijos()
	return _cuerpo


## Resalta caras y vertices seleccionados (solo se ve en el editor: es una
## ayuda visual, no geometria del nivel).
## activo: vertice activo (destino de encajar), se pinta en naranja y mayor.
func resaltar(ids_caras: Array, ids_vertices: Array, activo := -1) -> void:
	if datos == null:
		return
	if _resalte == null:
		_resalte = MeshInstance3D.new()
		_resalte.name = "_Resalte"
		_resalte.set_meta(META_DERIVADO, "resalte")
		_resalte.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(0.1, 0.85, 1.0, 0.8)
		mat.no_depth_test = true
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.vertex_color_use_as_albedo = true
		_resalte.material_override = mat
		add_child(_resalte)
	if ids_caras.is_empty() and ids_vertices.is_empty():
		_resalte.visible = false
		return
	var im := ImmediateMesh.new()
	var hay := false
	if not ids_caras.is_empty():
		im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
		for idc in ids_caras:
			var i: int = datos.indice_cara(int(idc))
			if i < 0:
				continue
			var t: PackedVector3Array = datos.triangulos_cara(i)
			var n: Vector3 = datos.normal_cara(i) * 0.01
			for k in range(0, t.size(), 3):
				for p in [t[k], t[k + 2], t[k + 1]]:
					im.surface_set_color(Color(0.1, 0.85, 1.0, 0.8))
					im.surface_add_vertex(p + n)
					hay = true
		im.surface_end()
	if not ids_vertices.is_empty():
		var lado := clampf(datos.aabb().size.length() * 0.01, 0.03, 0.3)
		im.surface_begin(Mesh.PRIMITIVE_LINES)
		for id in ids_vertices:
			var k: int = datos.indice_vertice(int(id))
			if k < 0:
				continue
			var p: Vector3 = datos.vertices[k]
			var es_activo := int(id) == activo
			var color := Color(1, 0.45, 0.05, 1) if es_activo else Color(1, 1, 0.2, 1)
			var l := lado * (1.8 if es_activo else 1.0)
			for eje in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
				im.surface_set_color(color)
				im.surface_add_vertex(p - eje * l)
				im.surface_set_color(color)
				im.surface_add_vertex(p + eje * l)
				hay = true
		im.surface_end()
	_resalte.mesh = im if hay else null
	_resalte.visible = hay


## Rayo en espacio global -> {cara, vertice_mas_cercano, punto} o {}.
func elegir(origen: Vector3, direccion: Vector3) -> Dictionary:
	if datos == null:
		return {}
	var inv := global_transform.affine_inverse()
	var o: Vector3 = inv * origen
	var d: Vector3 = (inv.basis * direccion).normalized()
	var mejor := INF
	var res := {}
	for i in datos.caras.size():
		var t: PackedVector3Array = datos.triangulos_cara(i)
		for k in range(0, t.size(), 3):
			var hit: Variant = Geometry3D.ray_intersects_triangle(o, d, t[k], t[k + 1], t[k + 2])
			if hit != null:
				var dist := o.distance_to(hit)
				if dist < mejor:
					mejor = dist
					res = {"cara": datos.ids_caras[i], "punto_local": hit, "indice": i}
	if res.is_empty():
		return res
	var cerca := -1
	var dmin := INF
	for id in datos.caras[res.indice]:
		var dd: float = datos.posicion(id).distance_to(res.punto_local)
		if dd < dmin:
			dmin = dd
			cerca = id
	res["vertice"] = cerca
	res["punto"] = global_transform * res.punto_local
	res.erase("punto_local")
	res.erase("indice")
	return res
