extends "res://addons/editor_nivel/nucleo/contexto_headless.gd"
## El historial y la persistencia son los del addon. Solo cambia el visor.

var mundo: Node3D
var visor: SubViewport


func _init(tree: SceneTree, contenedor: Node3D, viewport: SubViewport) -> void:
	super(tree)
	mundo = contenedor
	visor = viewport


func modo() -> String:
	return "externo"


func capacidades() -> Dictionary:
	return {"render": DisplayServer.get_name() != "headless", "seleccion_editor": false, "editor_abierto": false, "jugar": false}


func abrir_escena(ruta: String) -> Dictionary:
	if not (ruta.begins_with("res://mapas/") or ruta.begins_with("user://mapas/")) or not ruta.ends_with(".tscn") or ruta.contains(".."):
		return {"error": {"codigo": "ruta", "mensaje": "Este primer port abre mapas .tscn de la carpeta de mapas."}}
	var paquete := ResourceLoader.load(ruta, "", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	if paquete == null:
		return {"error": {"codigo": "no_existe", "mensaje": "No se pudo abrir el mapa."}}
	# Antes de instanciar: un script de juego podria activar jugadores o mover
	# mecanismos en _ready. No se ejecutan escenas arbitrarias en este MVP.
	var problema := _validar_estado(paquete.get_state())
	if problema != "":
		return {"error": {"codigo": "mapa_no_admitido", "mensaje": problema}}
	var nueva := paquete.instantiate()
	if not nueva is Node3D:
		nueva.free()
		return {"error": {"codigo": "raiz", "mensaje": "El mapa debe tener raiz Node3D."}}
	_cerrar()
	_raiz = nueva
	mundo.add_child(_raiz)
	_ruta = ruta
	_deshacer.clear_history()
	_seleccion.clear()
	_sin_guardar = false
	return {"ruta": ruta}


## Scripts de autoria segura: en modo autoria (Autoria.activa(), que la app
## marca al arrancar) no ejecutan comportamiento de juego. Cualquier otro
## script, incluidos los incrustados, se rechaza antes de instanciar.
const SCRIPTS_ADMITIDOS := [
	"res://addons/editor_nivel/juego/clima.gd",
	"res://addons/editor_nivel/juego/musica_capas.gd",
	"res://addons/editor_nivel/piezas/pieza_roca.gd",
	"res://addons/editor_nivel/juego/zona.gd",
	"res://addons/editor_nivel/juego/mecanismo.gd",
	"res://addons/editor_nivel/juego/interruptor.gd",
	"res://addons/editor_nivel/juego/llave.gd",
	"res://addons/editor_nivel/juego/arranque.gd",
	"res://addons/editor_nivel/juego/aparicion.gd",
	# Progresion (bloque 3): en autoria ProgresionREE no hace nada y los
	# objetos y entradas solo construyen su vista y su forma internas.
	"res://addons/editor_nivel/juego/progresion_ree.gd",
	"res://addons/editor_nivel/juego/objeto_progresion.gd",
	"res://addons/editor_nivel/juego/acceso.gd",
	"res://addons/editor_nivel/juego/entrada_acceso.gd",
	# Pincel de decoracion: la celda solo rehace sus MultiMesh desde sus datos.
	"res://addons/editor_nivel/juego/decoracion_celda.gd",
	# Sonido: en autoria solo suena con Escuchar; al_inicio actua en el juego.
	"res://addons/editor_nivel/juego/sonido_ambiente.gd",
]


func _validar_estado(estado: SceneState) -> String:
	if estado.get_base_scene_state() != null:
		return "Las escenas heredadas requieren adaptar el modo de autoria."
	for i in estado.get_node_count():
		if estado.get_node_instance(i) != null:
			return "Las escenas instanciadas requieren adaptar el modo de autoria."
		for j in estado.get_node_property_count(i):
			if estado.get_node_property_name(i, j) == &"script":
				var script: Variant = estado.get_node_property_value(i, j)
				if script != null and not (script is Script and script.resource_path in SCRIPTS_ADMITIDOS):
					return "REE admite geometria, zonas y mecanismos; el script %s no es de autoria segura." % (script.resource_path if script is Resource and script.resource_path != "" else "incrustado")
	return ""


func nueva_escena(ruta: String, raiz_nueva: Node) -> Dictionary:
	if not raiz_nueva is Node3D:
		raiz_nueva.free()
		return {"error": {"codigo": "raiz", "mensaje": "El mapa debe tener raiz Node3D."}}
	if not (ruta.begins_with("res://mapas/") or ruta.begins_with("user://mapas/")) or ruta.contains("..") or not ruta.ends_with(".tscn"):
		raiz_nueva.free()
		return {"error": {"codigo": "ruta", "mensaje": "Guarda dentro de la carpeta de mapas con extension .tscn."}}
	_cerrar()
	_raiz = raiz_nueva
	mundo.add_child(_raiz)
	_ruta = ruta
	_deshacer.clear_history()
	_seleccion.clear()
	_sin_guardar = true
	return guardar()


func captura(args: Dictionary) -> Dictionary:
	if DisplayServer.get_name() == "headless":
		return {"error": {"codigo": "no_disponible", "mensaje": "No hay render en modo headless."}}
	if args.get("camara") != null:
		return {"error": {"codigo": "no_disponible", "mensaje": "El port captura el visor actual; la camara de captura independiente aun no esta migrada."}}
	await arbol.process_frame
	await RenderingServer.frame_post_draw
	var ruta := str(args.get("ruta_salida", ""))
	if ruta == "": ruta = "user://captura_ree.png"
	if ruta.begins_with("res://") or ruta.begins_with("user://"):
		ruta = ProjectSettings.globalize_path(ruta)
	if not ruta.is_absolute_path():
		return {"error": {"codigo": "ruta", "mensaje": "La captura necesita una ruta absoluta, res:// o user://."}}
	var imagen := visor.get_texture().get_image()
	var error := imagen.save_png(ruta)
	return {"ruta": ruta, "ancho": imagen.get_width(), "alto": imagen.get_height()} if error == OK else {"error": {"codigo": "captura", "mensaje": error_string(error)}}
