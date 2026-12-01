@tool
extends Node3D
## Precipitacion local determinista. El MultiMesh es derivado y no se guarda.
## Cada particula comprueba el tramo recorrido: no atraviesa techos/colliders.
@export_enum("lluvia", "nieve") var tipo := "lluvia":
	set(v):
		tipo = v
		_sucio = true
@export var tamano := Vector3(20, 12, 20):
	set(v):
		tamano = v
		_sucio = true
@export_range(0, 2048) var cantidad := 256:
	set(v):
		cantidad = clampi(v, 0, 2048)
		_sucio = true
@export var velocidad := 12.0
@export var viento := Vector3.ZERO
@export var activo := true
@export var semilla := 1:
	set(v):
		semilla = v
		_sucio = true
var _sucio := true
var _vista: MultiMeshInstance3D
var _puntos := PackedVector3Array()
var _edades := PackedFloat32Array()
var _tasas := PackedFloat32Array()
var _rng := RandomNumberGenerator.new()

func _es_clima_ree() -> bool: return true

func _reconstruir() -> void:
	if is_instance_valid(_vista): _vista.free()
	_vista = MultiMeshInstance3D.new()
	_vista.set_meta(&"editor_nivel_derivado", true)
	var m := MultiMesh.new()
	m.transform_format = MultiMesh.TRANSFORM_3D
	var forma := BoxMesh.new()
	forma.size = Vector3(.018, .28, .018) if tipo == "lluvia" else Vector3(.065, .065, .065)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(.55, .7, .85) if tipo == "lluvia" else Color(.94, .96, 1)
	forma.material = mat
	m.mesh = forma
	m.instance_count = cantidad
	_vista.multimesh = m
	add_child(_vista)
	_rng.seed = semilla
	_puntos.resize(cantidad)
	_edades.resize(cantidad)
	_tasas.resize(cantidad)
	# Empiezan arriba, no en un punto aleatorio bajo un techo.
	for i in cantidad:
		_puntos[i] = _arriba()
		_edades[i] = -_rng.randf_range(0,tamano.y/maxf(velocidad,.1))
		_tasas[i] = _rng.randf_range(.8,1.2)
		m.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), _puntos[i]))
	_sucio = false

func _arriba() -> Vector3:
	return Vector3(_rng.randf_range(-tamano.x/2, tamano.x/2), tamano.y/2, _rng.randf_range(-tamano.z/2, tamano.z/2))

func _physics_process(delta: float) -> void:
	if _sucio: _reconstruir()
	_vista.visible = activo and is_visible_in_tree()
	if not _vista.visible: return
	var espacio := get_world_3d().direct_space_state
	for i in _puntos.size():
		_edades[i] += delta
		if _edades[i]<0: continue
		var deriva := Vector3(sin(_edades[i]*1.7+i)*.35,0,cos(_edades[i]*1.3+i)*.35) if tipo=="nieve" else Vector3.ZERO
		var paso := (viento + deriva + Vector3.DOWN * velocidad * _tasas[i]) * minf(delta, .1)
		var antes := _puntos[i]
		var despues := antes + paso
		var q := PhysicsRayQueryParameters3D.create(to_global(antes), to_global(despues))
		var golpe := espacio.intersect_ray(q)
		if not golpe.is_empty() or despues.y < -tamano.y/2 or absf(despues.x) > tamano.x/2 or absf(despues.z) > tamano.z/2:
			despues = _arriba()
		_puntos[i] = despues
		_vista.multimesh.set_instance_transform(i, Transform3D(Basis.IDENTITY, despues))

func activar(_emisor: Node = null) -> bool:
	activo = not activo
	return true
