@tool
extends Marker3D
## Autor seguro sin instanciar IA en REE. En el juego usa la escena y las
## estadisticas originales del catalogo, cargadas solo al activar el punto.
const Autoria := preload("res://addons/editor_nivel/nucleo/autoria.gd")
const Catalogo := preload("res://scripts/catalogo_enemigos.gd")
signal enemigo_creado(enemigo: Node)
@export var codigo := "zombi_civil"
@export var cantidad := 1
@export var intervalo := 1.0
@export var al_inicio := true
@export var una_vez := true
var _ocupado := false
var _usado := false
var creados := 0
var _temporizador: Timer

func _es_aparicion_ree() -> bool: return true

func _ready() -> void:
	if not Autoria.activa() and al_inicio: activar.call_deferred()

func activar(_emisor: Node = null) -> bool:
	if Autoria.activa() or _ocupado or (_usado and una_vez): return false
	_ocupado = true
	_usado = true
	_generar.call_deferred()
	return true

func _generar() -> void:
	var catalogo := Catalogo.new()
	var datos: Dictionary = catalogo.obtener(codigo) if codigo in catalogo.codigos() else {}
	catalogo.free()
	if datos.is_empty() or not ResourceLoader.exists(str(datos.escena)):
		push_error("Aparicion REE: no existe el enemigo %s en este proyecto." % codigo)
		_ocupado = false
		return
	var escena := load(str(datos.escena)) as PackedScene
	for i in cantidad:
		if not is_inside_tree(): return
		var enemigo := escena.instantiate() as Node3D
		if enemigo == null: break
		enemigo.set("codigo", codigo)
		# Transform antes de _ready: el enemigo puede capturar su origen alli.
		enemigo.transform = get_parent().global_transform.affine_inverse() * global_transform
		get_parent().add_child(enemigo)
		creados += 1
		enemigo_creado.emit(enemigo)
		if i + 1 < cantidad:
			if _temporizador == null:
				_temporizador = Timer.new()
				_temporizador.one_shot = true
				_temporizador.process_mode = Node.PROCESS_MODE_PAUSABLE
				add_child(_temporizador)
			# La senal desaparece con el nivel; no queda un SceneTreeTimer vivo
			# que reanude una tanda de una escena que ya se ha cerrado.
			_temporizador.start(maxf(intervalo, 0.05))
			await _temporizador.timeout
	_ocupado = false
