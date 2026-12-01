@tool
extends AnimatableBody3D
## Mecanismo movil REE (R4): puerta o plataforma, como los Movers de Turok
## (manual pp. 48-54). Las piezas hijas son lo que se ve; al jugar su
## colision pasa a este AnimatableBody3D para que lo que va encima se mueva
## con el (sync_to_physics) y la puerta cerrada bloquee de verdad.
##
## - puerta: activar() la abre `recorrido` en `duracion` s. Con `espera` > 0
##   se cierra sola tras esos segundos. Con `cerradura` solo se abre si el
##   jugador tiene esa llave. Con `usar_con_e` el jugador la abre con E.
## - plataforma: activar() la lleva al final; con `espera` > 0 vuelve sola.
##   Activarla en el final la devuelve.
##
## `recorrido` esta en el espacio del padre (normalmente el mundo).

const Estado := preload("res://addons/editor_nivel/juego/estado_nivel.gd")
const Autoria := preload("res://addons/editor_nivel/nucleo/autoria.gd")
## En el editor el cuerpo lleva una forma DESACTIVADA con este nombre solo
## para que Godot no marque el nodo con el aviso «sin forma»: la colision real
## es la de las piezas hijas y se adopta al jugar.
const FORMA_EDITOR := "FormaEditor"

@export_enum("puerta", "plataforma") var tipo := "puerta"
@export var recorrido := Vector3(0, 3, 0)
@export var duracion := 1.0
## Segundos antes de cerrarse/volver solo; 0 = se queda.
@export var espera := 0.0
## Llave necesaria (vacio = ninguna).
@export var cerradura := ""
## Puertas: el jugador la abre pulsando E a menos de `alcance` m.
@export var usar_con_e := true
@export var alcance := 2.5
@export var abierta := false

var _origen := Vector3.ZERO
var _al_final := false
var _moviendo := false
var _tween: Tween


func _es_mecanismo_ree() -> bool:
	return true


func _ready() -> void:
	if Autoria.activa():
		return
	sync_to_physics = true
	_origen = position
	_adoptar_colisiones()
	if abierta:
		position = _origen + recorrido
		_al_final = true


## La colision de las piezas hijas (StaticBody3D derivado) no se moveria con
## velocidad: se copia a este cuerpo y se apaga en la pieza.
func _adoptar_colisiones() -> void:
	# La forma desactivada del editor (ver FORMA_EDITOR) sobra al jugar.
	var marcador := get_node_or_null(FORMA_EDITOR)
	if marcador != null:
		marcador.free()
	var pila: Array[Node] = [self]
	while not pila.is_empty():
		var n: Node = pila.pop_back()
		if n != self and n.has_method("_es_pieza_roca"):
			var forma: Shape3D = n.forma_derivada() if n.has_method("forma_derivada") else null
			if forma != null and n.get("colision"):
				var cs := CollisionShape3D.new()
				cs.shape = forma
				add_child(cs)
				cs.global_transform = (n as Node3D).global_transform
				collision_layer |= int(n.get("capa_colision"))
				n.set("colision", false)
			continue
		pila.append_array(n.get_children())


func al_final() -> bool:
	return _al_final


func moviendo() -> bool:
	return _moviendo


## Lo llaman zonas de evento, interruptores y la tecla E. Devuelve si hizo algo.
func activar(_emisor: Node = null) -> bool:
	var estado = Estado.de(self)
	if cerradura != "" and not estado.tiene_llave(cerradura):
		estado.avisar("Necesitas la llave %s" % cerradura)
		return false
	if _moviendo:
		return false
	if tipo == "puerta" and _al_final:
		return false
	_mover(not _al_final)
	return true


func _mover(al_final: bool) -> void:
	_moviendo = true
	if _tween != null:
		_tween.kill()
	_tween = create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	_tween.tween_property(self, "position", _origen + recorrido if al_final else _origen, maxf(duracion, 0.01))
	_tween.tween_callback(func():
		_moviendo = false
		_al_final = al_final
		if al_final and espera > 0.0:
			_tween = create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
			_tween.tween_interval(espera)
			_tween.tween_callback(func(): _mover(false)))


func _unhandled_input(evento: InputEvent) -> void:
	if Autoria.activa() or tipo != "puerta" or not usar_con_e:
		return
	if not (evento is InputEventKey and evento.pressed and not evento.echo and (evento as InputEventKey).keycode == KEY_E):
		return
	var j := get_tree().get_first_node_in_group("jugador") as Node3D
	if j != null and _distancia_a(j.global_position) <= alcance:
		activar(j)


## Distancia del punto a la puerta (a su caja, no a su origen).
func _distancia_a(p: Vector3) -> float:
	var mejor := INF
	for h in get_children():
		if h is CollisionShape3D and h.shape != null:
			var caja: AABB = h.global_transform * h.shape.get_debug_mesh().get_aabb()
			var cerca := p.clamp(caja.position, caja.end)
			mejor = minf(mejor, cerca.distance_to(p))
	return mejor if mejor < INF else global_position.distance_to(p)
