extends Node3D
## Representacion de autoria del modelo completo del jugador. Nunca guarda
## modelos derivados en el mapa ni instancia el controlador FPS.
const Modelos := preload("res://ree_externo/previa_enemigos.gd")
const RUTA := "res://modelos/personajes/marine/Marine.glb"
var _editor: WeakRef
var _marcador: Marker3D
var _modelo: Node3D
var _fallo := ""
var _id_marcador := 0
func _init(editor):
	_editor = weakref(editor)
	name = "PreviaInicioJugador"
func _process(_delta):
	sincronizar()
func sincronizar():
	var e = _editor.get_ref()
	var raiz: Node = e.contexto.raiz()
	var inicio: Marker3D = raiz.get_node_or_null("Puntos/Inicio") as Marker3D if raiz != null else null
	var id := inicio.get_instance_id() if inicio != null else 0
	if id != _id_marcador:
		Modelos._cajas.erase(_id_marcador)
		_id_marcador = id
	if inicio == null:
		visible = false
		return
	_marcador = inicio
	if _modelo == null and _fallo == "":
		if not ResourceLoader.exists(RUTA):
			_fallo = "Edición pública: se utiliza el marcador de inicio sin modelo del juego."
			return
		var escena := load(RUTA) as PackedScene
		if escena == null:
			_fallo = "Falta el modelo del jugador en la entrega."
			return
		_fallo = Modelos.revisar(escena.get_state())
		if _fallo != "": return
		_modelo = escena.instantiate()
		add_child(_modelo)
		_modelo.rotation.y = PI
		_modelo.scale = Vector3.ONE*(2.75/1.965)
		# Accesorios de aspecto opcionales: misma silueta base del Marine,
		# sin superponer todos los sombreros, chalecos y gafas del archivo.
		for m in _modelo.find_children("*","MeshInstance3D",true,false):
			if str(m.name) in ["Goggle","Pack","Vest"]: m.hide()
		e.previas._posar(_modelo,"")
		var biblioteca := load("res://modelos/personajes/marine/movimiento_editable.tres") as AnimationLibrary
		if biblioteca != null and biblioteca.has_animation("de_pie"):
			var animador := AnimationPlayer.new()
			_modelo.add_child(animador)
			animador.add_animation_library("",biblioteca)
			animador.play("de_pie")
			animador.seek(0,true)
			animador.pause()
	if _modelo != null: Modelos._cajas[inicio.get_instance_id()] = AABB(Vector3(-0.65,0,-0.65),Vector3(1.3,2.75,1.3))
	global_transform = inicio.global_transform
	visible = e.actores_visibles
func datos() -> Dictionary:
	sincronizar()
	return {"con_modelo":_modelo != null,"visible":visible and _modelo != null,"modelo":RUTA,"alto":2.75,"aviso":_fallo}
func caja(n: Node) -> Variant:
	if n == _marcador and _modelo != null: return Modelos._caja_mallas(self)
	return null
func _exit_tree():
	Modelos._cajas.erase(_id_marcador)
