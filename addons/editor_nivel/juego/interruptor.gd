@tool
extends Area3D
## Interruptor REE (R4): boton de Turok (manual pp. 50-52). Activa sus
## destinos (ids persistentes) al pulsar E dentro del area (modo usar) o al
## pisarla (modo pisar). La pieza hija, si hay, es el boton que se ve.

const Estado := preload("res://addons/editor_nivel/juego/estado_nivel.gd")
const Autoria := preload("res://addons/editor_nivel/nucleo/autoria.gd")

@export_enum("usar", "pisar") var modo := "usar"
@export var destinos := PackedStringArray()
@export var una_vez := false

var _usado := false
var _jugador_dentro: Node = null


func _es_interruptor_ree() -> bool:
	return true


func _ready() -> void:
	if Autoria.activa():
		return
	monitoring = true
	body_entered.connect(func(b):
		if b.is_in_group("jugador"):
			_jugador_dentro = b
			if modo == "pisar":
				pulsar())
	body_exited.connect(func(b):
		if b == _jugador_dentro:
			_jugador_dentro = null)


func pulsar() -> int:
	if una_vez and _usado:
		return 0
	_usado = true
	return Estado.de(self).activar(self, destinos)


func _unhandled_input(evento: InputEvent) -> void:
	if Autoria.activa() or modo != "usar" or _jugador_dentro == null:
		return
	if evento is InputEventKey and evento.pressed and not evento.echo and (evento as InputEventKey).keycode == KEY_E:
		pulsar()
