@tool
extends RefCounted
## Registro unico de comandos. El plugin, el modo sin interfaz y las pruebas
## llaman aqui: es imposible que un comando exista en un entorno y no en otro.

const Basicos := preload("res://addons/editor_nivel/comandos/basicos.gd")
const Piezas := preload("res://addons/editor_nivel/comandos/piezas.gd")
const Juego := preload("res://addons/editor_nivel/comandos/juego.gd")
const Interfaz := preload("res://addons/editor_nivel/comandos/interfaz.gd")
const Encaje := preload("res://addons/editor_nivel/comandos/encaje.gd")
const Vista := preload("res://addons/editor_nivel/comandos/vista.gd")
const Enlaces := preload("res://addons/editor_nivel/comandos/enlaces.gd")
const Biblioteca := preload("res://addons/editor_nivel/comandos/biblioteca.gd")
const Zonas := preload("res://addons/editor_nivel/comandos/zonas.gd")
const Exportar := preload("res://addons/editor_nivel/comandos/exportar.gd")
const Similares := preload("res://addons/editor_nivel/comandos/similares.gd")
const Filtros := preload("res://addons/editor_nivel/comandos/filtros.gd")
const Sol := preload("res://addons/editor_nivel/comandos/sol.gd")
const Ambiente := preload("res://addons/editor_nivel/comandos/ambiente.gd")
const Actores := preload("res://addons/editor_nivel/comandos/actores.gd")
const Progresion := preload("res://addons/editor_nivel/comandos/progresion.gd")
const Luces := preload("res://addons/editor_nivel/comandos/luces.gd")
const Recursos := preload("res://addons/editor_nivel/comandos/recursos.gd")
const Decoracion := preload("res://addons/editor_nivel/comandos/decoracion.gd")
const Sonidos := preload("res://addons/editor_nivel/comandos/sonidos.gd")
const Avanzados := preload("res://addons/editor_nivel/comandos/avanzados.gd")


static func registrar_todo(servicio) -> void:
	for clase in [Basicos, Piezas, Juego, Encaje, Enlaces, Vista, Biblioteca, Zonas, Exportar, Similares, Filtros, Sol, Ambiente, Actores, Progresion, Luces, Recursos, Decoracion, Sonidos, Avanzados, Interfaz]:
		var m = clase.new(servicio)
		servicio.modulos.append(m)
		m.registrar()


## Huella de las ordenes del nucleo (nombre, argumentos y si escriben): dos
## copias del editor con la misma huella hablan el mismo idioma. La app la
## compara con la del proyecto del juego antes de empaquetar un nivel, para
## no exportarlo con unos addons de otra version. Solo cuentan las ordenes de
## los modulos de este registro, no las que anade cada entorno (la app).
static func huella(servicio) -> String:
	return JSON.stringify(partes_huella(servicio), "", true).sha256_text()


static func partes_huella(servicio) -> Array:
	var partes := []
	var nombres: Array = servicio._comandos.keys()
	nombres.sort()
	for n in nombres:
		var d: Dictionary = servicio._comandos[n]
		var dueno: Object = (d.manejador as Callable).get_object()
		if not servicio.modulos.has(dueno):
			continue
		partes.append([n, d.args, d.escribe, d.en_lote])
	return partes
