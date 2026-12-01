extends RefCounted
## Navegacion del visor con el boton derecho (peticion del usuario, 30/11/2026).
##
## Mantener el boton derecho y mover el raton mira desde la posicion de la
## camara; mientras esta pulsado, WASD avanza y se desplaza, Q/E bajan y
## suben, Mayus acelera y la rueda cambia la velocidad. Soltar el boton sin
## haber navegado (ni arrastre ni teclas de vuelo) es un clic: abre el menu
## contextual, aunque se haya mantenido pulsado mucho rato. Alt+derecho
## orbita alrededor del punto de interes y Mayus+derecho desplaza la vista.
##
## La camara sigue descrita por centro, distancia y angulo (lo que usan
## Enfocar, las vistas y el encaje): mirar en el sitio gira el angulo y
## recoloca el centro para que la posicion de la camara no cambie.

const SENSIBILIDAD := 0.006
## Pixeles de arrastre a partir de los que el boton derecho deja de ser clic.
const UMBRAL := 4.0
const VELOCIDAD_MIN := 0.5
const VELOCIDAD_MAX := 200.0
## Direccion local de la camara para cada tecla (fisica, para que WASD este en
## el mismo sitio con cualquier distribucion de teclado).
const TECLAS := {KEY_W: Vector3.FORWARD, KEY_S: Vector3.BACK, KEY_A: Vector3.LEFT, KEY_D: Vector3.RIGHT, KEY_E: Vector3.UP, KEY_Q: Vector3.DOWN}

var _editor: WeakRef
## Metros por segundo del vuelo; la rueda con el boton derecho la cambia.
var velocidad := 8.0
## Boton derecho pulsado dentro del visor.
var activo := false
## Hubo arrastre, rueda o tecla de vuelo durante esta pulsacion: al soltar no
## se abre el menu.
var navego := false
var _modo := "mirar"
var _arrastre := Vector2.ZERO
var _teclas := {}
var _rapido := false
## Raton capturado mientras se navega: el giro no se corta en el borde de la
## pantalla. Al soltar se devuelve al punto donde se pulso.
var capturado := false
var _pulsado_en := Vector2.ZERO


func _init(editor) -> void:
	_editor = weakref(editor)


func ed():
	return _editor.get_ref()


## raton: punto del visor donde se pulso (para devolver ahi el cursor).
func empezar(alt: bool, mayus: bool, raton := Vector2.ZERO) -> void:
	_soltar_raton()
	_pulsado_en = raton
	activo = true
	navego = false
	_arrastre = Vector2.ZERO
	_modo = "orbitar" if alt else ("desplazar" if mayus else "mirar")


## Suelta el boton. Devuelve true si fue un clic (sin navegar).
func terminar() -> bool:
	var clic := activo and not navego
	cancelar()
	return clic


func cancelar() -> void:
	_soltar_raton()
	activo = false
	navego = false
	_teclas.clear()
	_rapido = false


## Se captura solo al empezar a navegar con el raton: un clic quieto no
## cambia el cursor y el menu se abre donde se pulso.
func _capturar() -> void:
	if capturado: return
	capturado = true
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _soltar_raton() -> void:
	if not capturado: return
	capturado = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var e = ed()
	if e != null and e._contenedor != null and e._contenedor.is_inside_tree():
		e.get_viewport().warp_mouse(e._contenedor.get_global_transform_with_canvas() * _pulsado_en)


func movimiento(relativo: Vector2, mayus: bool) -> void:
	if not activo: return
	_arrastre += relativo
	if not navego:
		if _arrastre.length() < UMBRAL: return
		navego = true
		# El tramo bajo el umbral tambien cuenta: la vista no da un salto.
		relativo = _arrastre
	# Primer giro efectivo, aunque ya se navegara con WASD o la rueda.
	_capturar()
	var e = ed()
	# Mayus desplaza solo si no se esta volando: con WASD pulsado acelera y
	# el raton sigue mirando.
	if _modo == "desplazar" or (mayus and not volando()) or e.camara.projection == Camera3D.PROJECTION_ORTHOGONAL:
		e._centro += (-e.camara.global_basis.x * relativo.x + e.camara.global_basis.y * relativo.y) * e._distancia * 0.0015
	else:
		var posicion: Vector3 = e.camara.global_position
		e._angulo += Vector2(-relativo.y, -relativo.x) * SENSIBILIDAD
		e._angulo.x = clampf(e._angulo.x, -1.55, 1.55)
		if _modo == "mirar":
			e._centro = posicion - Basis.from_euler(Vector3(e._angulo.x, e._angulo.y, 0)) * Vector3(0, 0, e._distancia)
	e._camara()


## Rueda con el boton derecho pulsado: velocidad de vuelo. Devuelve true si
## la ha consumido.
func rueda(arriba: bool) -> bool:
	if not activo: return false
	navego = true
	velocidad = clampf(velocidad * (1.25 if arriba else 0.8), VELOCIDAD_MIN, VELOCIDAD_MAX)
	ed().estado.text = "Vuelo · %.1f m/s · rueda: velocidad · Mayús: rápido" % velocidad
	return true


## Teclas mientras el boton derecho esta pulsado. Devuelve true si la tecla
## es de vuelo o debe quedarse sin atajo (W/E/R del manipulador, Q...).
func tecla(e: InputEventKey) -> bool:
	var codigo: Key = e.physical_keycode if e.physical_keycode != KEY_NONE else e.keycode
	if codigo == KEY_SHIFT:
		_rapido = e.pressed
		return activo
	if not TECLAS.has(codigo):
		# Con el derecho pulsado ninguna letra dispara atajos (R escalar, G
		# mover, Supr...): solo Esc sigue llegando para cancelar.
		return activo and e.pressed and codigo != KEY_ESCAPE
	if not e.pressed:
		# La suelta siempre se recoge: el boton pudo soltarse antes que la tecla.
		var tenia := _teclas.has(codigo)
		_teclas.erase(codigo)
		return tenia or activo
	if not activo or e.ctrl_pressed or e.alt_pressed: return false
	_teclas[codigo] = true
	navego = true
	return true


func volando() -> bool:
	return activo and not _teclas.is_empty()


func procesar(delta: float) -> void:
	if not volando(): return
	var local := Vector3.ZERO
	for codigo in _teclas: local += TECLAS[codigo]
	if local.is_zero_approx(): return
	var e = ed()
	var paso := velocidad * delta * (3.0 if _rapido else 1.0)
	if e.camara.projection == Camera3D.PROJECTION_ORTHOGONAL:
		# En planta, frente y lateral no hay profundidad que recorrer:
		# W/S acercan y alejan, el resto desplaza en el plano de la vista.
		e._distancia = clampf(e._distancia * pow(0.5, -local.z * paso / 10.0), 1, 1000)
		local.z = 0
	if not local.is_zero_approx():
		e._centro += e.camara.global_basis * local.normalized() * paso
	e._camara()


## Estado para la API (comando vista).
func datos() -> Dictionary:
	var e = ed()
	var p: Vector3 = e.camara.global_position
	var m: Vector3 = e._centro
	return {"modo": e._vista_actual, "posicion": [p.x, p.y, p.z], "mirar": [m.x, m.y, m.z], "distancia": e._distancia, "velocidad": velocidad}


## Coloca la camara en posicion mirando a un punto (API). Sin proyeccion
## ortografica: es la camara libre de perspectiva.
func colocar(posicion: Vector3, mirar: Vector3) -> Variant:
	var d := mirar - posicion
	if d.length() < 0.05: return "posicion y mirar deben estar separados al menos 5 cm."
	var e = ed()
	if e._vista_actual != "perspectiva": e._vista("perspectiva")
	var horizontal := Vector2(d.x, d.z).length()
	# Basis.from_euler(x, y) * (0,0,dist) es la posicion relativa al centro.
	e._angulo = Vector2(clampf(atan2(d.y, horizontal), -1.55, 1.55), atan2(-d.x, -d.z))
	e._distancia = clampf(d.length(), 1, 1000)
	e._centro = posicion + Basis.from_euler(Vector3(e._angulo.x, e._angulo.y, 0)) * Vector3(0, 0, -e._distancia)
	e._camara()
	return null
