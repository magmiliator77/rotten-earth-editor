@tool
extends Area3D
## Zona REE (R4): lo que en Turok son las propiedades de sector (manual
## pp. 25-47), aqui como volumen sobre la geometria. El origen esta en la base
## de la zona; la forma es el CollisionShape3D hijo.
##
## Tipos:
## - muerte: el jugador muere y reaparece en el ultimo checkpoint.
## - danio: `danio` cada `intervalo` s mientras esta dentro (lava).
## - checkpoint: reaparecer aqui (o en el marcador destinos[0]).
## - teletransporte: al marcador destinos[0], o carga `escena`.
## - ambiente: cambia la niebla mientras esta dentro.
## - secreto: cuenta una vez.
## - restringida: los enemigos no pasan (obstaculo al hornear navegacion).
## - evento: activa los destinos (puertas, plataformas...).
## - fin_nivel: termina el nivel (y carga `escena` si hay).

const Estado := preload("res://addons/editor_nivel/juego/estado_nivel.gd")
const Autoria := preload("res://addons/editor_nivel/nucleo/autoria.gd")
const TIPOS := ["muerte", "danio", "checkpoint", "teletransporte", "ambiente", "secreto", "restringida", "evento", "fin_nivel"]
## Color del volumen en el editor, por tipo.
const COLORES := {
	"muerte": Color(0.9, 0.1, 0.1, 0.45), "danio": Color(1.0, 0.45, 0.0, 0.45),
	"checkpoint": Color(0.2, 0.9, 0.3, 0.45), "teletransporte": Color(0.6, 0.3, 1.0, 0.45),
	"ambiente": Color(0.5, 0.7, 0.9, 0.35), "secreto": Color(1.0, 0.85, 0.1, 0.45),
	"restringida": Color(0.5, 0.5, 0.5, 0.45), "evento": Color(0.1, 0.8, 0.9, 0.45),
	"fin_nivel": Color(1.0, 1.0, 1.0, 0.5),
}

@export_enum("muerte", "danio", "checkpoint", "teletransporte", "ambiente", "secreto", "restringida", "evento", "fin_nivel") var tipo := "evento":
	set(v):
		tipo = v
		_colorear()
		notify_property_list_changed()
@export var danio := 4
@export var intervalo := 1.0
## Ids persistentes: evento = lo que activa; teletransporte/checkpoint = marcador.
@export var destinos := PackedStringArray()
## teletransporte/fin_nivel: escena que se carga.
@export_file("*.tscn") var escena := ""
@export var color_niebla := Color(0.32, 0.36, 0.3)
@export var densidad_niebla := 0.04
## Solo la primera vez (evento). Secreto y fin de nivel lo son siempre.
@export var una_vez := false
## Forma. Vacio = caja (CollisionShape3D «Forma» con BoxShape3D). Con puntos =
## prisma: planta en XZ relativa al origen (que esta en la base), extruida
## `alto` m hacia arriba. La colision son prismas convexos (formas «Forma»,
## «Forma2»...) que cubren justo la planta: un entrante de un contorno
## concavo queda fuera. Se guarda para poder consultar y editar la forma.
@export var contorno := PackedVector2Array()
@export var alto := 0.0

var _dentro := {}  # cuerpo -> segundos acumulados (danio)
var _usada := false


## Campos que usa cada tipo: el Inspector solo ensena los de la zona elegida
## (se siguen guardando todos).
const CAMPOS := {
	"danio": ["danio"], "intervalo": ["danio"],
	"destinos": ["evento", "teletransporte", "checkpoint"],
	"escena": ["teletransporte", "fin_nivel"],
	"color_niebla": ["ambiente"], "densidad_niebla": ["ambiente"],
	"una_vez": ["evento"],
}


## Lado minimo del contorno (1 cm) y area minima (1 cm2).
const LADO_MIN := 0.01
const AREA_MIN := 1e-4


## Quita el punto final si repite el primero (contorno cerrado a mano).
static func normalizar_contorno(pts: PackedVector2Array) -> PackedVector2Array:
	var r := pts.duplicate()
	if r.size() > 1 and r[0].distance_to(r[r.size() - 1]) < LADO_MIN:
		r.remove_at(r.size() - 1)
	return r


static func area_contorno(pts: PackedVector2Array) -> float:
	var area := 0.0
	for i in pts.size():
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		area += a.x * b.y - b.x * a.y
	return area * 0.5


## {} si vale; si no {motivo, mensaje}. Motivo: pocos_puntos, no_finito,
## alto_invalido, lado_nulo, degenerado o autocruce.
static func validar_contorno(pts: PackedVector2Array, h: float) -> Dictionary:
	if not is_finite(h) or h <= 0.0:
		return {"motivo": "alto_invalido", "mensaje": "El alto de la zona debe ser positivo (es %s)." % h}
	if pts.size() < 3:
		return {"motivo": "pocos_puntos", "mensaje": "Un contorno necesita al menos 3 puntos distintos (tiene %d)." % pts.size()}
	for p in pts:
		if not p.is_finite():
			return {"motivo": "no_finito", "mensaje": "El contorno tiene coordenadas no validas."}
	var n := pts.size()
	for i in n:
		if pts[i].distance_to(pts[(i + 1) % n]) < LADO_MIN:
			return {"motivo": "lado_nulo", "mensaje": "Los puntos %d y %d coinciden (lado de menos de 1 cm)." % [i, (i + 1) % n], "lado": i}
	# Todos en una recta: degenerado (si no, el cierre que vuelve atras se
	# confundiria con un autocruce).
	var eje := pts[1] - pts[0]
	var alineados := true
	for q in pts:
		if absf(eje.cross(q - pts[0])) > LADO_MIN * eje.length():
			alineados = false
			break
	if alineados:
		return {"motivo": "degenerado", "mensaje": "El contorno no encierra area (puntos alineados)."}
	for i in n:
		var a1 := pts[i]
		var a2 := pts[(i + 1) % n]
		# Lados contiguos que vuelven sobre si mismos (pico de grosor cero).
		var sig := pts[(i + 2) % n]
		var u := a2 - a1
		var v := sig - a2
		if absf(u.cross(v)) < 1e-9 * u.length() * v.length() + 1e-12 and u.dot(v) < 0.0:
			return {"motivo": "autocruce", "mensaje": "El contorno vuelve sobre si mismo en el punto %d." % ((i + 1) % n), "lados": [i, (i + 1) % n]}
		for j in range(i + 2, n):
			if i == 0 and j == n - 1:
				continue  # contiguos por el cierre
			var b1 := pts[j]
			var b2 := pts[(j + 1) % n]
			if Geometry2D.segment_intersects_segment(a1, a2, b1, b2) != null:
				return {"motivo": "autocruce", "mensaje": "El contorno se corta a si mismo (lados %d y %d)." % [i, j], "lados": [i, j]}
	# Despues de los cruces: una pajarita tiene area con signo nula y es un
	# autocruce, no unos puntos alineados.
	if absf(area_contorno(pts)) < AREA_MIN:
		return {"motivo": "degenerado", "mensaje": "El contorno no encierra area (puntos alineados)."}
	return {}


## Prismas convexos que cubren justo la planta: descomposicion convexa (o
## triangulos si no cuadra el area) extruida de 0 a h.
static func prismas(pts: PackedVector2Array, h: float) -> Array:
	var p := pts.duplicate()
	if area_contorno(p) < 0.0:
		p.reverse()
	var partes: Array = Geometry2D.decompose_polygon_in_convex(p)
	var suma := 0.0
	for parte in partes:
		suma += absf(area_contorno(parte))
	if partes.is_empty() or absf(suma - absf(area_contorno(p))) > 1e-4 * maxf(1.0, absf(area_contorno(p))):
		partes = []
		var tri := Geometry2D.triangulate_polygon(p)
		for k in range(0, tri.size(), 3):
			partes.append(PackedVector2Array([p[tri[k]], p[tri[k + 1]], p[tri[k + 2]]]))
	var formas := []
	for parte in partes:
		var puntos := PackedVector3Array()
		for v in parte:
			puntos.append(Vector3(v.x, 0.0, v.y))
			puntos.append(Vector3(v.x, h, v.y))
		var f := ConvexPolygonShape3D.new()
		f.points = puntos
		formas.append(f)
	return formas


func es_prisma() -> bool:
	return contorno.size() >= 3


func _validate_property(p: Dictionary) -> void:
	if CAMPOS.has(p.name) and not tipo in CAMPOS[p.name]:
		p.usage = PROPERTY_USAGE_NO_EDITOR


func _es_zona_ree() -> bool:
	return true


func _ready() -> void:
	_colorear()
	if Autoria.activa():
		return
	monitoring = true
	body_entered.connect(_entra)
	body_exited.connect(_sale)


func _colorear() -> void:
	for h in get_children():
		if h is CollisionShape3D:
			h.debug_color = COLORES.get(tipo, Color(1, 1, 1, 0.4))


func _es_jugador(b: Node) -> bool:
	return b.is_in_group("jugador")


func _entra(b: Node) -> void:
	if not _es_jugador(b):
		return
	var estado = Estado.de(self)
	if una_vez and _usada:
		return
	_usada = true
	match tipo:
		"muerte":
			matar(b)
		"danio":
			_dentro[b] = 0.0
			_danar(b)
		"checkpoint":
			estado.checkpoint(Estado._id(self), b, _punto_destino(estado))
		"teletransporte":
			if escena != "":
				estado.cambiar_escena.call_deferred(escena)
			else:
				var d := _marcador(estado)
				if d != null:
					b.global_position = d.global_position
					if "velocity" in b:
						b.velocity = Vector3.ZERO
		"ambiente":
			_niebla(true)
		"secreto":
			estado.encontrar_secreto(Estado._id(self))
		"evento":
			estado.activar(self, destinos)
		"fin_nivel":
			estado.terminar(self, escena)


func _sale(b: Node) -> void:
	if not _es_jugador(b):
		return
	_dentro.erase(b)
	if tipo == "ambiente":
		_niebla(false)


func _physics_process(delta: float) -> void:
	if Autoria.activa() or tipo != "danio" or _dentro.is_empty():
		return
	for b in _dentro.keys():
		if not is_instance_valid(b):
			_dentro.erase(b)
			continue
		_dentro[b] += delta
		while _dentro[b] >= maxf(intervalo, 0.05):
			_dentro[b] -= maxf(intervalo, 0.05)
			_danar(b)


func _danar(b: Node) -> void:
	if b.has_method("recibir_danio"):
		b.recibir_danio(danio)


## Muerte: el jugador del juego reaparece con _morir (en su posicion_inicial,
## que el checkpoint actualiza). Otro cuerpo con vida recibe danio mortal.
static func matar(b: Node) -> void:
	if b.has_method("_morir"):
		b._morir()
	elif b.has_method("recibir_danio"):
		b.recibir_danio(1000000)


func _marcador(estado) -> Node3D:
	if destinos.is_empty():
		return null
	var d = estado.buscar(destinos[0])
	return d as Node3D


func _punto_destino(estado) -> Vector3:
	var d := _marcador(estado)
	return d.global_position if d != null else global_position


## Primero el WorldEnvironment del propio nivel; si no hay, el del mundo.
func _entorno() -> Environment:
	var we := _buscar_world_env(Estado._escena_de(self))
	if we != null and we.environment != null:
		return we.environment
	var mundo := get_viewport().find_world_3d() if get_viewport() != null else null
	return mundo.environment if mundo != null else null


static func _buscar_world_env(n: Node) -> WorldEnvironment:
	if n == null:
		return null
	if n is WorldEnvironment:
		return n
	for h in n.get_children():
		var r := _buscar_world_env(h)
		if r != null:
			return r
	return null


## La niebla la arbitra el estado del nivel: con zonas de ambiente solapadas
## manda la ultima en la que se entro de las que siguen activas, y al salir
## de todas vuelve la original (revision de Codex 27/11).
func _niebla(entrar: bool) -> void:
	var env := _entorno()
	if env == null:
		return
	var estado = Estado.de(self)
	if entrar:
		estado.entrar_ambiente(self, env)
	else:
		estado.salir_ambiente(self, env)
