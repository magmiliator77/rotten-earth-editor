@tool
extends Node3D
## Objeto de progresion REE (bloque 3 del nivel 1): pieza que el jugador
## recoge con E y que piden los accesos (AccesoREE.objetos). Es la forma
## persistente de pruebas/nivel_1/progresion.gd::OBJETOS: el nodo esta en el
## punto de apoyo (suelo) y el cilindro naranja flota 1 m por encima sobre
## su pedestal, como en el original.
##
## La malla visible son hijos internos (INTERNAL_MODE_BACK): crear_nodo no
## les pone owner, no se guardan y se reconstruyen al cargar; el .tscn solo
## lleva id, nombre, zona y posicion.

const Autoria := preload("res://addons/editor_nivel/nucleo/autoria.gd")

## Id que nombran los accesos (p. ej. "fusible").
@export var objeto := "fusible":
	set(v):
		objeto = v
		update_configuration_warnings()
## Nombre visible en el HUD («Recoger Fusible», «Falta: Fusible»).
@export var nombre := "Fusible"
## Zona donde esta ("03"): consultar_progresion la usa para la secuencia.
@export var zona := ""

var recogido := false
var _pieza: MeshInstance3D


func _es_objeto_progresion_ree() -> bool:
	return true


## Punto con el que se mide la distancia de interaccion y la linea de vista
## (el centro de la pieza, igual que el original).
func punto_interaccion() -> Vector3:
	return global_position + Vector3.UP


func _ready() -> void:
	_construir()


func _construir() -> void:
	for h in get_children(true):
		if str(h.name).begins_with("_Vista"):
			h.free()
	_pieza = MeshInstance3D.new()
	_pieza.name = "_VistaPieza"
	var forma := CylinderMesh.new()
	forma.top_radius = 0.5
	forma.bottom_radius = 0.65
	forma.height = 0.7
	_pieza.mesh = forma
	_pieza.position = Vector3.UP
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.9, 0.52, 0.12)
	material.emission_enabled = true
	material.emission = Color(0.3, 0.12, 0.01)
	_pieza.material_override = material
	add_child(_pieza, false, INTERNAL_MODE_BACK)
	var soporte := MeshInstance3D.new()
	soporte.name = "_VistaPedestal"
	var pedestal := BoxMesh.new()
	pedestal.size = Vector3(0.8, 0.65, 0.8)
	soporte.mesh = pedestal
	soporte.position = Vector3.UP * 0.325
	add_child(soporte, false, INTERNAL_MODE_BACK)


## Lo llama ProgresionREE al recogerlo: solo desaparece la pieza, el
## pedestal se queda (como en el original).
func recoger() -> bool:
	if recogido or Autoria.activa():
		return false
	recogido = true
	if _pieza != null:
		_pieza.hide()
	return true


func _get_configuration_warnings() -> PackedStringArray:
	return PackedStringArray(["Sin id de objeto: ningun acceso puede pedirlo."]) if objeto.strip_edges() == "" else PackedStringArray()
