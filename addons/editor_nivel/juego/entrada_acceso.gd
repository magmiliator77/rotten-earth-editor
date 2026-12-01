@tool
extends StaticBody3D
## Entrada de un AccesoREE: el bloque que tapa un recorrido hasta que se
## abre el acceso. Como en pruebas/nivel_1/progresion.gd: caja de `tamano`
## centrada en el nodo, capa 5 (paredes y navegacion, asi el horneado la
## trata como pared) y color segun se pague con puntos o con objetos.
##
## La forma y la malla son hijos internos (INTERNAL_MODE_BACK): no salen en
## get_children(), asi crear_nodo no les pone owner y el .tscn solo guarda el
## tamano y la transformacion; se reconstruyen al cargar o al cambiarlo.

@export var tamano := Vector3(32, 14, 2):
	set(v):
		tamano = v
		if is_inside_tree():
			_construir()

var _forma: CollisionShape3D
var _malla: MeshInstance3D


func _es_entrada_acceso_ree() -> bool:
	return true


func _ready() -> void:
	_construir()


func acceso() -> Node:
	var p := get_parent()
	return p if p != null and p.has_method("_es_acceso_ree") else null


func _construir() -> void:
	for h in get_children(true):
		if str(h.name).begins_with("_"):
			h.free()
	_forma = CollisionShape3D.new()
	_forma.name = "_Forma"
	var caja := BoxShape3D.new()
	caja.size = tamano
	_forma.shape = caja
	add_child(_forma, false, INTERNAL_MODE_BACK)
	_malla = MeshInstance3D.new()
	_malla.name = "_VistaBloque"
	var m := BoxMesh.new()
	m.size = tamano
	_malla.mesh = m
	add_child(_malla, false, INTERNAL_MODE_BACK)
	refrescar()


func refrescar() -> void:
	if _malla == null:
		return
	var a := acceso()
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.24, 0.29, 0.27) if a != null and int(a.coste) > 0 else Color(0.37, 0.23, 0.12)
	_malla.material_override = material


func abrir() -> void:
	if _forma != null:
		_forma.set_deferred("disabled", true)
	# Fuera tambien de la capa: el horneado filtra por capa, asi no depende de
	# como trate el analizador las formas desactivadas.
	set_deferred("collision_layer", 0)
	hide()
