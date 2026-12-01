@tool
extends RefCounted
## El ambiente es parte del mapa: recursos clonados por accion para deshacer
## sin mutar un Environment compartido con otra escena o con el historial.
const Ids := preload("res://addons/editor_nivel/nucleo/ids.gd")
const BASE := {"fondo": "cielo", "color_fondo": [0.25, 0.35, 0.5], "color_ambiente": [0.65, 0.72, 0.8], "energia_ambiente": 0.7, "niebla": false, "color_niebla": [0.65, 0.7, 0.75], "densidad_niebla": 0.01, "hora": 12.0, "azimut": -25.0, "energia_sol": 1.15, "color_sol": [1.0, 0.94, 0.82]}
const PREAJUSTES := {
	"despejado": {"niebla": false, "energia_sol": 1.15, "energia_ambiente": 0.7},
	"nublado": {"niebla": true, "densidad_niebla": 0.008, "energia_sol": 0.35, "energia_ambiente": 0.8, "color_fondo": [0.45, 0.5, 0.55], "color_niebla": [0.55, 0.6, 0.65]},
	"niebla_densa": {"niebla": true, "densidad_niebla": 0.07, "energia_sol": 0.3, "energia_ambiente": 0.6, "color_niebla": [0.5, 0.55, 0.58]},
	"atardecer": {"hora":17.0,"color_sol":[1.0,0.55,0.25],"color_fondo":[0.24,0.25,0.38],"energia_sol":0.8,"energia_ambiente":0.45,"niebla":true,"densidad_niebla":0.008,"color_niebla":[0.42,0.31,0.3]},
	"noche": {"hora":0.0,"color_fondo":[0.015,0.025,0.06],"color_ambiente":[0.25,0.32,0.5],"energia_ambiente":0.18,"niebla":true,"densidad_niebla":0.018,"color_niebla":[0.025,0.04,0.08]},
	"interior_abandonado": {"fondo":"color","color_fondo":[0.025,0.03,0.035],"color_ambiente":[0.38,0.42,0.38],"energia_ambiente":0.3,"energia_sol":0.0,"niebla":true,"densidad_niebla":0.018,"color_niebla":[0.12,0.14,0.13]},
}
var _servicio: WeakRef
var s: Object:
	get: return _servicio.get_ref()

func _init(servicio) -> void:
	_servicio = weakref(servicio)

func registrar() -> void:
	var args := {"preajuste": {"tipo": "texto", "enum": ["personalizado"] + PREAJUSTES.keys(), "defecto": "personalizado"}}
	for k in BASE:
		var v: Variant = BASE[k]
		args[k] = {"tipo": "lista" if v is Array else ("booleano" if v is bool else ("texto" if v is String else "numero"))}
	args.fondo["enum"] = ["cielo", "color"]
	s.registrar("configurar_ambiente", {"descripcion": "Configura ambiente global persistente: WorldEnvironment Ambiente y DirectionalLight3D Sol. Hora 0..24 mueve el sol; no simula un reloj. Preajustes despejado/nublado/niebla_densa sin particulas (pasan la niebla a exponencial). Solo cambia los campos enviados que difieren del mapa; conserva niebla de profundidad, cielo, sombras y demas propiedades no expuestas. Un paso de deshacer.", "args": args, "escribe": true}, _configurar)
	s.registrar("consultar_ambiente", {"descripcion": "Parametros de ambiente del mapa: metadatos guardados o, si faltan, leidos de los nodos Ambiente y Sol (valores iniciales si no hay nodos)."}, func(_a, _tx): return consultar())

func consultar() -> Dictionary:
	var r: Node = s.contexto.raiz()
	# Sin metadatos (mapa importado o hecho a mano) se parte de los nodos
	# reales y no de BASE: si el formulario mostrara BASE, Aplicar pisaria
	# el ambiente del mapa con valores que el autor nunca eligio.
	var d := BASE.duplicate(true)
	d.merge(desde_nodos(r), true)
	var guardados: Variant = r.get_meta("ree_ambiente", {}) if r != null else {}
	if guardados is Dictionary:
		for k in BASE:
			if not guardados.has(k): continue
			var v: Variant = guardados[k]
			if BASE[k] is Array:
				if v is Array and v.size() in [3, 4] and v.all(func(c): return (c is int or c is float) and is_finite(float(c)) and c >= 0 and c <= 1): d[k] = v.duplicate()
			elif BASE[k] is float:
				if (v is int or v is float) and is_finite(float(v)): d[k] = float(v)
			elif typeof(v) == typeof(BASE[k]): d[k] = v
	if not d.fondo in ["cielo", "color"]: d.fondo = BASE.fondo
	return {"configurado": r != null and r.has_meta("ree_ambiente"), "campos": d}


## Campos que se pueden leer de Ambiente y Sol. Se acotan al rango que
## acepta configurar_ambiente para que el formulario los pueda reenviar; el
## recurso no se toca mientras el campo no cambie, asi que acotar no pierde.
static func desde_nodos(r: Node) -> Dictionary:
	var d := {}
	if r == null: return d
	var w: Node = r.get_node_or_null("Ambiente")
	var env: Environment = w.environment if w is WorldEnvironment else null
	if env != null:
		if env.background_mode == Environment.BG_SKY: d["fondo"] = "cielo"
		elif env.background_mode == Environment.BG_COLOR: d["fondo"] = "color"
		var cielo: Material = env.sky.sky_material if env.sky != null else null
		var fondo := env.background_color
		if env.background_mode == Environment.BG_SKY and cielo is ProceduralSkyMaterial: fondo = cielo.sky_top_color
		d["color_fondo"] = _lista(fondo)
		d["color_ambiente"] = _lista(env.ambient_light_color)
		d["energia_ambiente"] = clampf(env.ambient_light_energy, 0.0, 16.0)
		d["niebla"] = env.fog_enabled
		d["color_niebla"] = _lista(env.fog_light_color)
		d["densidad_niebla"] = clampf(env.fog_density, 0.0, 1.0)
	var l: Node = r.get_node_or_null("Sol")
	if l is DirectionalLight3D:
		var o := orientacion(l.basis)
		d["hora"] = o.hora
		d["azimut"] = o.azimut
		# De noche light_energy es 0 a proposito; la energia elegida solo
		# vive en los metadatos, que consultar superpone despues.
		if l.light_energy > 0.0: d["energia_sol"] = clampf(l.light_energy, 0.0, 16.0)
		d["color_sol"] = _lista(l.light_color)
	return d


## Inversa de rotation_degrees = (-(hora - 6) * 15, azimut, 0). Godot lee la
## base en YXZ con x en [-90, 90]: las horas de tarde llegan como
## (x, y, 180) y equivalen a (180 - x, y + 180, 0).
static func orientacion(b: Basis) -> Dictionary:
	var e := b.orthonormalized().get_euler(EULER_ORDER_YXZ)
	var x := rad_to_deg(e.x)
	var y := rad_to_deg(e.y)
	if absf(absf(rad_to_deg(e.z)) - 180.0) < 0.01:
		x = 180.0 - x
		y += 180.0
	var hora := fposmod(6.0 - x / 15.0, 24.0)
	if is_equal_approx(hora, 24.0): hora = 0.0
	return {"hora": hora, "azimut": wrapf(y, -180.0, 180.0)}


static func _lista(c: Color) -> Array:
	var v := [clampf(c.r, 0, 1), clampf(c.g, 0, 1), clampf(c.b, 0, 1)]
	if not is_equal_approx(c.a, 1.0): v.append(clampf(c.a, 0, 1))
	return v


## Igualdad salvo el ruido de float32 de los recursos: un cambio pequeno
## pedido por la API debe aplicarse. Los redondeos del formulario los
## filtra la UI, que solo envia los campos que el usuario toca.
## is_equal_approx tolera 1e-5 relativo y se tragaria esos cambios; 1e-6
## sigue cubriendo la precision de float32 (~6e-8).
static func igual(a: Variant, b: Variant) -> bool:
	if a is Array and b is Array:
		var ca := color(a)
		var cb := color(b)
		return _cerca(ca.r, cb.r) and _cerca(ca.g, cb.g) and _cerca(ca.b, cb.b) and _cerca(ca.a, cb.a)
	if (a is float or a is int) and (b is float or b is int):
		return _cerca(float(a), float(b))
	return typeof(a) == typeof(b) and a == b


static func _cerca(a: float, b: float) -> bool:
	return absf(a - b) <= 1e-6 * maxf(1.0, maxf(absf(a), absf(b)))


func _error(m: String) -> Dictionary:
	return {"error": {"codigo": "valor_invalido", "mensaje": m}}

func _configurar(a: Dictionary, tx) -> Dictionary:
	var r: Node = s.contexto.raiz()
	if r == null: return _error("Crea o abre un mapa primero.")
	var antes: Dictionary = consultar().campos
	var d: Dictionary = antes.duplicate(true)
	if a.preajuste != "personalizado":
		var orientacion := {"hora": d.hora, "azimut": d.azimut, "color_sol": d.color_sol}
		d = BASE.duplicate(true)
		d.merge(PREAJUSTES[a.preajuste], true)
		for k in orientacion:
			if not PREAJUSTES[a.preajuste].has(k): d[k] = orientacion[k]
	for k in BASE:
		if a.has(k): d[k] = a[k]
	for k in d:
		var v: Variant = d[k]
		if BASE[k] is Array:
			if not (v is Array and v.size() in [3, 4] and v.all(func(c): return (c is int or c is float) and is_finite(float(c)) and c >= 0 and c <= 1)):
				return _error("%s debe ser un color RGB/RGBA entre 0 y 1." % k)
		elif BASE[k] is float:
			if not is_finite(float(v)): return _error("%s debe ser finito." % k)
			if k in ["energia_sol", "energia_ambiente", "densidad_niebla"] and float(v) < 0: return _error("%s no puede ser negativo." % k)
	if d.hora < 0 or d.hora > 24: return _error("hora debe estar entre 0 y 24.")
	if absf(d.azimut) > 360: return _error("azimut debe estar entre -360 y 360.")
	if d.densidad_niebla > 1: return _error("densidad_niebla no puede superar 1.")
	if d.energia_sol > 16 or d.energia_ambiente > 16: return _error("La energia debe estar entre 0 y 16.")
	var w: Node = r.get_node_or_null("Ambiente")
	var l: Node = r.get_node_or_null("Sol")
	if (w != null and not w is WorldEnvironment) or (l != null and not l is DirectionalLight3D): return _error("Ambiente o Sol ya existen con otra clase; renombra ese nodo.")
	var sol_nuevo := l == null
	if w == null:
		w = WorldEnvironment.new()
		w.name = "Ambiente"
		w.set_meta(Ids.META, Ids.nuevo())
		tx.crear_nodo(r, w, r)
	if l == null:
		l = DirectionalLight3D.new()
		l.name = "Sol"
		l.set_meta(Ids.META, Ids.nuevo())
		tx.crear_nodo(r, l, r)
	# Solo se escribe lo que cambia, sobre una copia profunda del recurso
	# existente: niebla de profundidad, cielo, tonemap, sombras y demas
	# propiedades que el formulario no expone se conservan tal cual.
	var previo: Environment = w.environment
	var env_nuevo := previo == null
	var cambia := func(k: String) -> bool: return env_nuevo or not igual(d[k], antes[k])
	# Las densidades de los preajustes son exponenciales; en modo
	# profundidad la misma cifra apenas deja niebla.
	var a_exponencial: bool = a.preajuste != "personalizado" and d.niebla and not env_nuevo and previo.fog_mode != Environment.FOG_MODE_EXPONENTIAL
	var campos_env := ["fondo", "color_fondo", "color_ambiente", "energia_ambiente", "niebla", "color_niebla", "densidad_niebla"]
	# Si solo cambia el sol no se clona el recurso: ni paso de deshacer
	# superfluo ni riesgo de alterar el cielo o la niebla.
	if env_nuevo or a_exponencial or campos_env.any(cambia):
		var env: Environment = Environment.new() if env_nuevo else previo.duplicate(true)
		var mat: ProceduralSkyMaterial = env.sky.sky_material if env.sky != null and env.sky.sky_material is ProceduralSkyMaterial else null
		if env.sky == null and (env_nuevo or (d.fondo == "cielo" and cambia.call("fondo"))):
			var cielo := Sky.new()
			mat = ProceduralSkyMaterial.new()
			mat.sky_top_color = color(d.color_fondo)
			mat.sky_horizon_color = color(d.color_niebla)
			mat.ground_horizon_color = color(d.color_niebla)
			cielo.sky_material = mat
			env.sky = cielo
		if cambia.call("fondo"): env.background_mode = Environment.BG_SKY if d.fondo == "cielo" else Environment.BG_COLOR
		if cambia.call("color_fondo"):
			env.background_color = color(d.color_fondo)
			if mat != null: mat.sky_top_color = color(d.color_fondo)
		if cambia.call("color_ambiente"):
			env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
			env.ambient_light_color = color(d.color_ambiente)
		if cambia.call("energia_ambiente"): env.ambient_light_energy = d.energia_ambiente
		if cambia.call("niebla"): env.fog_enabled = d.niebla
		if cambia.call("color_niebla"):
			env.fog_light_color = color(d.color_niebla)
			if mat != null:
				mat.sky_horizon_color = color(d.color_niebla)
				mat.ground_horizon_color = color(d.color_niebla)
		# Godot reinicia fog_density al asignar fog_mode: el modo va antes y
		# la densidad se reescribe siempre que el modo cambie.
		if a_exponencial: env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
		if a_exponencial or cambia.call("densidad_niebla"): env.fog_density = d.densidad_niebla
		tx.propiedad(w, "environment", env)
	var sol_cambia := func(k: String) -> bool: return sol_nuevo or not igual(d[k], antes[k])
	if sol_cambia.call("hora") or sol_cambia.call("azimut"):
		tx.propiedad(l, "rotation_degrees", Vector3(-(float(d.hora) - 6.0) * 15.0, d.azimut, 0))
	# Debajo del horizonte no debe iluminar el suelo desde abajo. El valor
	# configurado se conserva para recuperar el sol al volver al dia.
	if sol_cambia.call("hora") or sol_cambia.call("energia_sol"):
		tx.propiedad(l, "light_energy", float(d.energia_sol) if d.hora > 6.0 and d.hora < 18.0 else 0.0)
	if sol_cambia.call("color_sol"):
		tx.propiedad(l, "light_color", color(d.color_sol))
	tx.meta(r, "ree_ambiente", d)
	tx.anotar("modificado", w, r)
	return {"campos": d, "id": Ids.leer(w)}


static func color(v: Array) -> Color:
	return Color(v[0], v[1], v[2], v[3] if v.size() == 4 else 1.0)
