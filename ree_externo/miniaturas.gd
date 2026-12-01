extends Node
## Miniaturas de modelos y conjuntos para la biblioteca. Se dibujan de una en
## una en un SubViewport propio, con su propio mundo, para que el modelo no
## aparezca en el visor ni toque el mapa, y se guardan en memoria por clave.

const Estilo := preload("res://ree_externo/estilo.gd")
const ModelosUI := preload("res://ree_externo/modelos_ui.gd")
const TAM := 112

var _visor: SubViewport
var _camara: Camera3D
var _cola: Array = []
var _cache := {}
## Tamano en metros de cada clave dibujada (o medida sin GPU).
var medidas := {}
var _trabajando := false
## Sin GPU (pruebas --headless) no hay imagen que leer: se devuelve null y la
## interfaz muestra el icono generico en vez de una miniatura.
var activo := DisplayServer.get_name() != "headless"


func _ready() -> void:
	_visor = SubViewport.new()
	_visor.size = Vector2i(TAM, TAM)
	_visor.own_world_3d = true
	_visor.msaa_3d = Viewport.MSAA_4X
	_visor.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_visor)
	_camara = Camera3D.new()
	_camara.fov = 40
	_camara.current = true
	_visor.add_child(_camara)
	var sol := DirectionalLight3D.new()
	sol.rotation_degrees = Vector3(-50, -35, 0)
	sol.light_energy = 1.2
	_visor.add_child(sol)
	var ambiente := Environment.new()
	ambiente.background_mode = Environment.BG_COLOR
	ambiente.background_color = Color("1d2127")
	ambiente.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	ambiente.ambient_light_color = Color("c5d0dc")
	ambiente.ambient_light_energy = 0.8
	_camara.environment = ambiente


## crear devuelve un Node3D nuevo (lo libera la cola); destino recibe la
## textura o null. Pedir la misma clave otra vez reutiliza la imagen.
func pedir(clave: String, crear: Callable, destino: Callable) -> void:
	if _cache.has(clave):
		destino.call(_cache[clave])
		return
	_cola.append([clave, crear, destino])
	if not _trabajando:
		_siguiente()


func olvidar(clave: String) -> void:
	_cache.erase(clave)


func pendientes() -> int:
	return _cola.size() + (1 if _trabajando else 0)


func _siguiente() -> void:
	_trabajando = true
	while not _cola.is_empty():
		var tarea: Array = _cola.pop_front()
		var textura: Texture2D = null
		if _cache.has(tarea[0]):
			textura = _cache[tarea[0]]
		else:
			textura = await _dibujar(tarea[0], tarea[1])
			_cache[tarea[0]] = textura
		var destino: Callable = tarea[2]
		if destino.is_valid():
			destino.call(textura)
	_trabajando = false


func _dibujar(clave: String, crear: Callable) -> Texture2D:
	var nodo: Node3D = crear.call() if crear.is_valid() else null
	if nodo == null:
		return null
	_visor.add_child(nodo)
	var caja: Variant = ModelosUI.caja(nodo)
	if caja == null:
		# Las piezas pueden generar su malla un fotograma despues de entrar.
		await get_tree().process_frame
		caja = ModelosUI.caja(nodo)
	if caja == null:
		nodo.free()
		return null
	var c: AABB = nodo.global_transform * (caja as AABB)
	medidas[clave] = c.size
	if not activo:
		nodo.free()
		return null
	var centro := c.get_center()
	var radio := maxf(c.size.length() * 0.5, 0.05)
	# Distancia para que la esfera envolvente quepa en el fov vertical.
	var distancia := radio / sin(deg_to_rad(_camara.fov * 0.5)) * 1.05
	_camara.position = centro + Vector3(1, 0.8, 1).normalized() * distancia
	_camara.look_at(centro)
	_camara.near = maxf(distancia - radio * 2.0, 0.01)
	_camara.far = distancia + radio * 2.0
	_visor.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var imagen := _visor.get_texture().get_image()
	nodo.free()
	if imagen == null or imagen.is_empty():
		return null
	return ImageTexture.create_from_image(imagen)
