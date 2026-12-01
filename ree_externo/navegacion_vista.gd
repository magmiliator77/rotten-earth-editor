extends Node3D
## Ayuda de autoria para builds release. Dibuja la malla horneada real;
## no modifica regiones, navegacion, colisiones ni el mapa guardado.

const CONFIG := "user://visor_ree.cfg"
var activa := false
var regiones := 0
var triangulos := 0
var _raiz: WeakRef

func _init() -> void:
	name = "AyudaNavegacionREE"
	var cfg := ConfigFile.new()
	if cfg.load(CONFIG) == OK:
		activa = bool(cfg.get_value("visor", "navegacion", false))
	visible = activa

func mostrar(valor: bool) -> void:
	activa = valor
	visible = valor
	var cfg := ConfigFile.new()
	cfg.load(CONFIG)
	cfg.set_value("visor", "navegacion", valor)
	cfg.save(CONFIG)
	sincronizar(_raiz.get_ref() if _raiz != null else null)

func sincronizar(raiz: Node) -> void:
	_raiz = weakref(raiz) if raiz != null else null
	for hijo in get_children():
		remove_child(hijo)
		hijo.queue_free()
	regiones = 0
	triangulos = 0
	if not activa or raiz == null: return
	_recoger(raiz)

func _material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = color
	return mat

func _malla(vertices: PackedVector3Array, tipo: Mesh.PrimitiveType, material: Material, base: Transform3D) -> void:
	if vertices.is_empty(): return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(tipo, arrays)
	var instancia := MeshInstance3D.new()
	instancia.mesh = mesh
	instancia.material_override = material
	instancia.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instancia)
	instancia.global_transform = base
	instancia.global_position += Vector3.UP * 0.035

func _recoger(nodo: Node) -> void:
	if nodo is NavigationRegion3D and nodo.enabled and nodo.is_visible_in_tree() and nodo.navigation_mesh != null:
		var nav: NavigationMesh = nodo.navigation_mesh
		var puntos := nav.get_vertices()
		var caras := PackedVector3Array()
		var aristas := PackedVector3Array()
		for i in nav.get_polygon_count():
			var poligono := nav.get_polygon(i)
			if poligono.size() < 3: continue
			for j in range(1, poligono.size()-1):
				caras.append_array(PackedVector3Array([puntos[poligono[0]], puntos[poligono[j]], puntos[poligono[j+1]]]))
				triangulos += 1
			for j in poligono.size():
				aristas.append_array(PackedVector3Array([puntos[poligono[j]], puntos[poligono[(j+1)%poligono.size()]]]))
		if not caras.is_empty():
			regiones += 1
			_malla(caras, Mesh.PRIMITIVE_TRIANGLES, _material(Color(0.12,0.65,0.75,0.18)), nodo.global_transform)
			_malla(aristas, Mesh.PRIMITIVE_LINES, _material(Color(0.2,0.9,1,0.9)), nodo.global_transform)
	for hijo in nodo.get_children():
		_recoger(hijo)
