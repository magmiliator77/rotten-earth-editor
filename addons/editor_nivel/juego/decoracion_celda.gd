@tool
extends Node3D
## Celda de decoracion pintada (pincel REE, 30/11/2026): un trozo de mapa
## (CELDA m en XZ) con las copias de un recurso (hojas, piedras, hierba).
##
## Los datos que se guardan son las transformaciones de cada copia
## (`instancias`, 12 floats por copia, en el espacio de la celda) y las partes
## del recurso (malla con sus materiales y su transformacion local). Los
## MultiMeshInstance3D que se ven se rehacen al cargar: son derivados, no se
## guardan, porque el buffer de un MultiMesh vive en el servidor de render y
## sin pantalla (MCP, pruebas) se perderia al guardar.
##
## Una celda por zona del mapa da descarte por distancia y por camara a cada
## trozo; un MultiMesh unico para todo el mapa se dibujaria siempre entero.

const FLOTANTES := 12

## Transformaciones de las copias: base (9) y origen (3) por copia.
@export var instancias := PackedFloat32Array():
	set(v):
		instancias = v
		if is_inside_tree(): reconstruir()
## Separacion minima con la que se pinto cada copia (pincel con varias
## fuentes): un trazo posterior la respeta aunque use otra menor. Paralelo a
## instancias; vacio o mas corto (celdas de antes) = 0 para las que faltan.
@export var separaciones := PackedFloat32Array()
## [{malla: Mesh, local: Transform3D}, ...]
@export var partes: Array = []:
	set(v):
		partes = v
		if is_inside_tree(): reconstruir()


func _es_decoracion_ree() -> bool:
	return true


func _ready() -> void:
	reconstruir()


func numero() -> int:
	return instancias.size() / FLOTANTES


func transformacion(i: int) -> Transform3D:
	var o := i * FLOTANTES
	var f := instancias
	return Transform3D(Vector3(f[o], f[o + 1], f[o + 2]), Vector3(f[o + 3], f[o + 4], f[o + 5]), Vector3(f[o + 6], f[o + 7], f[o + 8]), Vector3(f[o + 9], f[o + 10], f[o + 11]))


func separacion(i: int) -> float:
	return separaciones[i] if i < separaciones.size() else 0.0


static func anadir(f: PackedFloat32Array, t: Transform3D) -> void:
	f.append_array([t.basis.x.x, t.basis.x.y, t.basis.x.z, t.basis.y.x, t.basis.y.y, t.basis.y.z, t.basis.z.x, t.basis.z.y, t.basis.z.z, t.origin.x, t.origin.y, t.origin.z])


func reconstruir() -> void:
	for h in get_children():
		if h.has_meta(&"editor_nivel_derivado"):
			remove_child(h)
			h.queue_free()
	var n := numero()
	if n == 0: return
	for i in partes.size():
		var p: Dictionary = partes[i]
		var malla: Mesh = p.get("malla")
		if malla == null: continue
		var local: Transform3D = p.get("local", Transform3D.IDENTITY)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = malla
		mm.instance_count = n
		for k in n:
			mm.set_instance_transform(k, transformacion(k) * local)
		var mi := MultiMeshInstance3D.new()
		mi.name = "Parte%d" % i
		mi.multimesh = mm
		# Hojas y piedras pequenas: sin sombra propia, que con miles de copias
		# es lo que mas cuesta y apenas se aprecia.
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.set_meta(&"editor_nivel_derivado", true)
		add_child(mi)
