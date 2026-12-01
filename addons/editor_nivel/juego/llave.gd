@tool
extends Area3D
## Llave REE (R4): el jugador la recoge al tocarla; las puertas con
## `cerradura` igual a `llave` solo se abren si la tiene. La pieza hija es lo
## que se ve (gira al jugar).

const Estado := preload("res://addons/editor_nivel/juego/estado_nivel.gd")
const Autoria := preload("res://addons/editor_nivel/nucleo/autoria.gd")

@export var llave := "roja"


func _es_llave_ree() -> bool:
	return true


func _ready() -> void:
	if Autoria.activa():
		return
	monitoring = true
	body_entered.connect(func(b):
		if b.is_in_group("jugador") and visible:
			Estado.de(self).recoger_llave(llave)
			visible = false
			set_deferred("monitoring", false))


func _process(delta: float) -> void:
	if not Autoria.activa() and visible:
		rotate_y(delta * 1.5)
