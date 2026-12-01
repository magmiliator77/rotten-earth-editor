@tool
extends Node3D
## Arranque REE (R5): al jugar la escena (F6 o jugar_escena), si no hay ya un
## jugador (grupo "jugador"), instancia el del juego en Puntos/Inicio, igual
## que pruebas/nivel_1/nivel.gd. Asi un nivel hecho con REE se prueba con el
## jugador real sin escribir codigo. En el editor no hace nada.

const Estado := preload("res://addons/editor_nivel/juego/estado_nivel.gd")
const Autoria := preload("res://addons/editor_nivel/nucleo/autoria.gd")

@export_file("*.tscn") var escena_jugador := "res://escenas/JugadorPrueba.tscn"
## Quita la animacion de entrada del jugador (Entrada, AnimEntrada), como nivel.gd.
@export var sin_entrada := true

var jugador: Node3D


func _es_arranque_ree() -> bool:
	return true


func _ready() -> void:
	if Autoria.activa():
		return
	# Diferido: si la escena ya trae su propio jugador, este entra antes.
	_colocar.call_deferred()


func _colocar() -> void:
	if get_tree().get_first_node_in_group("jugador") != null:
		return
	if not ResourceLoader.exists(escena_jugador):
		push_warning("REE: no existe la escena del jugador %s" % escena_jugador)
		return
	var escena := Estado._escena_de(self)
	var inicio := escena.get_node_or_null("Puntos/Inicio") as Node3D
	var punto := inicio.global_position if inicio != null else global_position
	var j: Node3D = (load(escena_jugador) as PackedScene).instantiate()
	if sin_entrada:
		for n in ["Entrada", "AnimEntrada"]:
			var h := j.get_node_or_null(n)
			if h != null:
				h.free()
	# Antes de add_child: el jugador toma posicion_inicial en su _ready.
	j.position = (escena as Node3D).global_transform.affine_inverse() * (punto + Vector3.UP * 0.15) if escena is Node3D else punto + Vector3.UP * 0.15
	# Mirada inicial: el giro horizontal del marcador (su frente es -Z, el
	# mismo que el del jugador). REE lo coloca al orientar el inicio.
	var giro := 0.0
	if inicio != null:
		giro = inicio.global_rotation.y - ((escena as Node3D).global_rotation.y if escena is Node3D else 0.0)
		j.rotation.y = giro
	escena.add_child(j)
	jugador = j
	Estado.de(self)._suceso("arranque", {"escena_jugador": escena_jugador, "punto": [punto.x, punto.y, punto.z], "giro_grados": rad_to_deg(giro)})
