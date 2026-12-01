extends RefCounted
## Colocar y orientar desde el visor el inicio del jugador y las apariciones
## de enemigos (peticion del usuario, 30/11/2026), y orientar los existentes.
##
## Mientras dura el modo, un fantasma sigue al cursor apoyado en la superficie
## de las piezas (o en el suelo y = 0 si no hay ninguna debajo). Clic coloca;
## pulsar y arrastrar orienta hacia donde se suelta. Mayus al soltar deja el
## modo abierto para seguir colocando. Esc o un clic derecho sin navegar lo
## cancelan; con el derecho mantenido se puede seguir volando.
##
## No hay comandos nuevos: se usan los mismos que la IA (crear_marcador,
## crear_enemigo con giro, transformar_nodo), dentro de un lote cuando son
## dos, para que deshacer quite la colocacion de una vez.

const Estilo := preload("res://ree_externo/estilo.gd")
## Arrastre minimo en metros para que el giro siga al raton.
const ARRASTRE_GIRO := 0.3
const PASO_GIRO := 15.0
const COLORES := {"inicio": Color(0.35, 0.85, 0.45, 0.55), "enemigo": Color(0.95, 0.35, 0.3, 0.55)}

var _editor: WeakRef
## {tipo: inicio|enemigo|orientar, codigo, nodo, punto, giro, fijado, frente}
var modo := {}
var _fantasma: Node3D


func _init(editor) -> void:
	_editor = weakref(editor)


func ed():
	return _editor.get_ref()


func activo() -> bool:
	return not modo.is_empty()


## tipo: "inicio", "enemigo" (con codigo del catalogo) u "orientar" (nodo).
func empezar(tipo: String, codigo := "", nodo: Node3D = null) -> void:
	var e = ed()
	cancelar()
	if e.contexto.raiz() == null:
		e.estado.text = "Crea o abre un mapa para colocar elementos de juego."
		return
	if tipo == "orientar" and not es_orientable(nodo):
		e.estado.text = "Solo se orientan el inicio del jugador y las apariciones de enemigos."
		return
	if tipo == "enemigo" and codigo == "":
		e.estado.text = "Elige primero un enemigo del catálogo en la herramienta Enemigos."
		return
	e._cancelar_movimiento()
	e._cancelar_escala()
	if e.pincel != null: e.pincel.cancelar()
	var clase := "inicio" if tipo == "inicio" or (nodo != null and _es_inicio(nodo)) else "enemigo"
	# Frente del modelo: las apariciones miran a +Z (actores.gd); el
	# marcador de inicio sigue el convenio de Godot, -Z.
	modo = {"tipo": tipo, "codigo": codigo, "nodo": nodo, "punto": null, "giro": 0.0, "fijado": false, "frente": 1.0 if clase == "enemigo" else -1.0}
	if nodo != null:
		modo.punto = nodo.global_position
		modo.fijado = true
		modo.giro = nodo.global_rotation_degrees.y
	else:
		# Sin arrastrar: el enemigo mira a la camara y el inicio, hacia donde
		# mira la camara.
		var adelante: Vector3 = -e.camara.global_basis.z
		modo.giro = _giro_hacia(Vector3(adelante.x, 0, adelante.z) * (-1.0 if clase == "enemigo" else 1.0))
	_crear_fantasma(COLORES[clase])
	var que: String = {"inicio": "INICIO DEL JUGADOR", "enemigo": "ENEMIGO " + codigo.to_upper(), "orientar": "ORIENTAR " + (str(nodo.name).to_upper() if nodo != null else "")}[tipo]
	if tipo == "orientar":
		e.estado.text = "%s  ·  Mueve el ratón hacia donde debe mirar  ·  Clic: confirmar  ·  Ctrl: giro libre  ·  Esc: cancelar" % que
	else:
		e.estado.text = "%s  ·  Clic: colocar  ·  Arrastrar: orientar  ·  Mayús al soltar: colocar otro  ·  Ctrl: sin rejilla  ·  Esc: cancelar" % que
	modo["pista"] = e.estado.text
	e._contenedor.grab_focus()
	_actualizar(e.visor.get_mouse_position(), false)


## El nodo que se orienta sigue en el mapa abierto.
func vigente() -> bool:
	if modo.is_empty() or modo.nodo == null: return true
	var e = ed()
	return is_instance_valid(modo.nodo) and modo.nodo.is_inside_tree() and e.contexto.raiz() != null and e.contexto.raiz().is_ancestor_of(modo.nodo)


func cancelar() -> void:
	if modo.is_empty(): return
	modo.clear()
	if is_instance_valid(_fantasma): _fantasma.queue_free()
	_fantasma = null
	if ed() != null and ed().estado != null: ed().estado.text = "Colocación cancelada."


static func es_orientable(n: Node) -> bool:
	return n is Node3D and (n.has_method("_es_aparicion_ree") or _es_inicio(n))


static func _es_inicio(n: Node) -> bool:
	return n is Marker3D and str(n.name) == "Inicio" and n.get_parent() != null and str(n.get_parent().name) == "Puntos"


## Entrada del visor con el modo abierto. Devuelve true si la ha consumido.
func entrada(ev: InputEvent) -> bool:
	if modo.is_empty(): return false
	if not vigente():
		cancelar()
		return false
	if ev is InputEventMouseMotion:
		_actualizar(ev.position, ev.ctrl_pressed)
		return not (ev.button_mask & MOUSE_BUTTON_MASK_RIGHT)
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		if ev.pressed:
			if modo.tipo != "orientar":
				var p: Variant = punto_en(ev.position, ev.ctrl_pressed)
				if p == null: return true
				modo.punto = p
				modo.fijado = true
			_actualizar(ev.position, ev.ctrl_pressed)
			if modo.tipo == "orientar": await confirmar(false)
		elif modo.fijado:
			_actualizar(ev.position, ev.ctrl_pressed)
			await confirmar(ev.shift_pressed)
		return true
	return false


func tecla(ev: InputEventKey) -> bool:
	if modo.is_empty(): return false
	if ev.keycode == KEY_ESCAPE:
		cancelar()
		return true
	if ev.keycode in [KEY_ENTER, KEY_KP_ENTER] and modo.fijado:
		confirmar(false)
		return true
	return false


## Punto de la superficie bajo el cursor (piezas, cualquier colision) o del
## suelo y = 0. Con rejilla se redondean X y Z; la altura es la de la superficie.
func punto_en(raton: Vector2, sin_rejilla := false) -> Variant:
	var e = ed()
	var desde: Vector3 = e.camara.project_ray_origin(raton)
	var dir: Vector3 = e.camara.project_ray_normal(raton)
	var golpe: Dictionary = e.visor.find_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(desde, desde + dir * 3000))
	var p: Variant = golpe.get("position") if not golpe.is_empty() else Plane(Vector3.UP, 0).intersects_ray(desde, dir)
	if p == null: return null
	if e._snap and not sin_rejilla:
		p.x = snappedf(p.x, e._paso)
		p.z = snappedf(p.z, e._paso)
	return p


func _giro_hacia(direccion: Vector3) -> float:
	if Vector2(direccion.x, direccion.z).length() < 0.0001: return modo.get("giro", 0.0)
	var f: float = modo.get("frente", 1.0)
	return wrapf(rad_to_deg(atan2(direccion.x * f, direccion.z * f)), -180, 180)


func _actualizar(raton: Vector2, libre: bool) -> void:
	if modo.is_empty(): return
	var e = ed()
	if not modo.fijado:
		var p: Variant = punto_en(raton, libre)
		if p != null: modo.punto = p
	else:
		var desde: Vector3 = e.camara.project_ray_origin(raton)
		var dir: Vector3 = e.camara.project_ray_normal(raton)
		var plano: Variant = Plane(Vector3.UP, modo.punto.y).intersects_ray(desde, dir)
		if plano != null:
			var d: Vector3 = plano - modo.punto
			d.y = 0
			if d.length() >= ARRASTRE_GIRO or modo.tipo == "orientar":
				var g := _giro_hacia(d)
				modo.giro = g if libre else snappedf(g, PASO_GIRO)
	if is_instance_valid(_fantasma) and modo.punto != null:
		_fantasma.visible = true
		_fantasma.global_transform = Transform3D(Basis(Vector3.UP, deg_to_rad(modo.giro)), modo.punto)
		e._seleccion_etiqueta.text = "X %.2f   Y %.2f   Z %.2f m   ·   giro %.0f°" % [modo.punto.x, modo.punto.y, modo.punto.z, modo.giro]


## Ordenes del bus para la colocacion actual. Las mismas que usaria la IA.
func ordenes() -> Array:
	var p: Vector3 = modo.punto
	var giro := snappedf(float(modo.giro), 0.01)
	match modo.tipo:
		"inicio":
			return [["lote", {"comandos": [
				{"comando": "crear_marcador", "args": {"tipo": "inicio", "posicion": [p.x, p.y, p.z]}},
				{"comando": "transformar_nodo", "args": {"nodo": "$0.id", "rotacion_grados": [0, giro, 0]}}]}]]
		"enemigo":
			return [["crear_enemigo", {"codigo": modo.codigo, "posicion": [p.x, p.y, p.z], "giro": giro}]]
		"orientar":
			var r: Vector3 = (modo.nodo as Node3D).rotation_degrees
			return [["transformar_nodo", {"nodo": ed()._referencia(modo.nodo), "rotacion_grados": [r.x, giro, r.z]}]]
	return []


func confirmar(seguir: bool) -> void:
	if modo.is_empty() or modo.punto == null: return
	if not vigente():
		cancelar()
		return
	var e = ed()
	var copia := modo.duplicate()
	var orden: Array = ordenes()[0]
	if seguir:
		modo.fijado = false
	else:
		cancelar()
	var r: Dictionary = await e._ejecutar(orden[0], orden[1])
	if not r.get("ok", false): return
	var id := ""
	if orden[0] == "lote": id = str(r.resultado.resultados[0].resultado.id)
	elif copia.tipo == "enemigo": id = str(r.resultado.id)
	if id != "": await e._ejecutar("seleccionar", {"nodos": [id]})
	var hecho: String = {"inicio": "Inicio del jugador colocado", "enemigo": "Enemigo colocado", "orientar": "Orientación aplicada"}[copia.tipo]
	e.estado.text = "✓ %s · giro %.0f°%s" % [hecho, copia.giro, "  ·  sigue colocando o Esc" if seguir else ""]
	if seguir and not modo.is_empty(): modo.pista = e.estado.text


func _crear_fantasma(color: Color) -> void:
	var e = ed()
	_fantasma = Node3D.new()
	_fantasma.name = "FantasmaColocar"
	_fantasma.visible = false
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = color
	material.no_depth_test = true
	var cuerpo := MeshInstance3D.new()
	var capsula := CapsuleMesh.new()
	capsula.radius = 0.35
	capsula.height = 1.8
	cuerpo.mesh = capsula
	cuerpo.position.y = 0.9
	cuerpo.material_override = material
	_fantasma.add_child(cuerpo)
	# Flecha en el suelo hacia el frente del elemento.
	var flecha := ImmediateMesh.new()
	var linea := material.duplicate()
	linea.albedo_color = Color(color, 1.0)
	var f: float = modo.frente
	flecha.surface_begin(Mesh.PRIMITIVE_LINES, linea)
	for par in [[Vector3(0, 0.05, 0), Vector3(0, 0.05, 1.4 * f)], [Vector3(0, 0.05, 1.4 * f), Vector3(-0.3, 0.05, 1.05 * f)], [Vector3(0, 0.05, 1.4 * f), Vector3(0.3, 0.05, 1.05 * f)]]:
		flecha.surface_add_vertex(par[0])
		flecha.surface_add_vertex(par[1])
	flecha.surface_end()
	var malla := MeshInstance3D.new()
	malla.mesh = flecha
	_fantasma.add_child(malla)
	e.visor.add_child(_fantasma)
