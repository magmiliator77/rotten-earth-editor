@tool
extends RefCounted
## Modo autoria: los scripts de juego (zonas, mecanismos, interruptores,
## llaves, arranque) no deben ejecutar su comportamiento mientras se editan.
## En el editor de Godot eso lo dice `Engine.is_editor_hint()`; en la
## aplicacion externa REE (un ejecutable, donde is_editor_hint() es false) lo
## dice una marca de motor que solo pone REE al arrancar. En el juego nadie
## pone la marca, asi que alli no cambia nada.

const MARCA := &"ree_autoria"


static func activa() -> bool:
	return Engine.is_editor_hint() or bool(Engine.get_meta(MARCA, false))


## Solo la llama la aplicacion externa REE, antes de abrir ningun mapa.
static func marcar(valor := true) -> void:
	if valor:
		Engine.set_meta(MARCA, true)
	elif Engine.has_meta(MARCA):
		Engine.remove_meta(MARCA)
