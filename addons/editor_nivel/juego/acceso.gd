@tool
extends Node3D
## Acceso de progresion REE (bloque 3 del nivel 1): el cierre de una zona,
## compartido por todas sus entradas (hijos EntradaAccesoREE). Es la forma
## persistente de pruebas/nivel_1/progresion.gd::REQUISITOS: se abre con E
## junto a cualquiera de sus entradas si el jugador lleva todos los `objetos`
## y paga `coste` puntos de caminantes; al abrirse desaparecen todas a la vez
## y se rehornea la navegacion.

## Zona que cierra, en el formato del nivel 1 ("04").
@export var zona := "04"
## Nombre visible («Compuerta del cauce»).
@export var nombre := "Acceso"
## Ids de ObjetoProgresionREE necesarios (todos).
@export var objetos := PackedStringArray()
## Puntos de caminantes que cuesta abrirlo (0 = gratis).
@export var coste := 0:
	set(v):
		coste = v
		for e in entradas():
			e.refrescar()

var abierto := false


func _es_acceso_ree() -> bool:
	return true


func entradas() -> Array:
	return get_children().filter(func(h): return h.has_method("_es_entrada_acceso_ree"))


## Quita todas las entradas del juego (colision y vista).
func abrir() -> void:
	abierto = true
	for e in entradas():
		e.abrir()
