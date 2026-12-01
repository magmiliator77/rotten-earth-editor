extends RefCounted
## Bloque A del port: zonas, mecanismos y marcadores en la aplicacion externa.
##
## Todo cambio pasa por el bus (crear_zona, crear_mecanismo, crear_marcador,
## configurar_elemento, enlazar_destinos), asi que la persona y la IA hacen lo
## mismo y cada accion es un paso de deshacer. Este modulo solo dibuja y
## monta controles: los volumenes, marcadores y enlaces se pintan en el visor
## (fuera del mapa, nunca se guardan) porque el ejecutable de REE es una
## compilacion release y no dibuja las formas de colision de depuracion.

const Formulario := preload("res://ree_externo/formulario.gd")
const Estilo := preload("res://ree_externo/estilo.gd")
const Ids := preload("res://addons/editor_nivel/nucleo/ids.gd")
const Zona := preload("res://addons/editor_nivel/juego/zona.gd")
const Zonas := preload("res://addons/editor_nivel/comandos/zonas.gd")
const PreviaEnemigos := preload("res://ree_externo/previa_enemigos.gd")

## Campos de cada tipo de zona que se muestran (Zona.CAMPOS al reves).
const CAMPOS_TIPO_ZONA := {
	"muerte": [], "danio": ["danio", "intervalo"], "checkpoint": [],
	"teletransporte": ["escena"], "ambiente": ["color_niebla", "densidad_niebla"],
	"secreto": [], "restringida": [], "evento": ["una_vez"], "fin_nivel": ["escena"],
}
const CAMPOS_TIPO_MECANISMO := {
	"puerta": ["duracion", "espera", "cerradura", "usar_con_e"],
	"plataforma": ["duracion", "espera"],
	"interruptor": ["modo", "una_vez"],
	"llave": ["llave"],
}
## Tipos de zona que apuntan a destinos (evento activa; los otros, marcador).
const EMISORES_ZONA := ["evento", "teletransporte", "checkpoint"]
const NOMBRES_ZONA := {
	"muerte": "Muerte", "danio": "Daño", "checkpoint": "Checkpoint",
	"teletransporte": "Teletransporte", "ambiente": "Ambiente", "secreto": "Secreto",
	"restringida": "Restringida", "evento": "Evento", "fin_nivel": "Fin de nivel",
}
const COLOR_INTERRUPTOR := Color(0.95, 0.75, 0.2, 0.4)
const COLOR_LLAVE := Color(0.95, 0.3, 0.5, 0.4)
const COLOR_MARCADOR := Color(0.65, 0.5, 1.0, 0.5)
const COLOR_ENLACE := Color("5fd4e8")
## Caja con la que se dibuja y se elige un marcador (no tiene geometria).
const CAJA_MARCADOR := AABB(Vector3(-0.35, 0, -0.35), Vector3(0.7, 1.8, 0.7))

var _editor: WeakRef
var volumenes: Node3D
var visibles := true
## Referencia del emisor que espera a que se elija su destino; "" = no.
var enlazando := ""
var form_zona
var form_mecanismo
var form_marcador
var problemas: VBoxContainer


func _init(editor) -> void:
	_editor = weakref(editor)


func ed():
	return _editor.get_ref()


func montar(visor: SubViewport, pestanas: TabContainer, servicio) -> void:
	volumenes = Node3D.new()
	volumenes.name = "VolumenesJuego"
	visor.add_child(volumenes)
	var scroll := ScrollContainer.new()
	scroll.name = "Juego"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	pestanas.add_child(scroll)
	pestanas.move_child(scroll, 1)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(col)
	_titulo(col, "NUEVA ZONA")
	_nota(col, "Volumen con comportamiento en el juego. Se crea en el centro de la vista, apoyado en el suelo.")
	form_zona = Formulario.new()
	col.add_child(form_zona)
	form_zona.construir(servicio, "crear_zona", ["tipo", "tamano", "danio", "intervalo", "escena", "color_niebla", "densidad_niebla", "una_vez"], {"tipo": "evento"}, "Crear zona")
	form_zona.control("tipo").item_selected.connect(func(_i): _mostrar_tipo_zona(form_zona, true))
	_mostrar_tipo_zona(form_zona, true)
	form_zona.enviado.connect(func(_c, args): _crear("crear_zona", args))
	col.add_child(HSeparator.new())
	_titulo(col, "NUEVO MECANISMO")
	_nota(col, "Puerta o plataforma que se mueven al activarse, interruptor que las activa y llave para las cerraduras.")
	form_mecanismo = Formulario.new()
	col.add_child(form_mecanismo)
	form_mecanismo.construir(servicio, "crear_mecanismo", ["tipo", "duracion", "espera", "cerradura", "usar_con_e", "llave", "modo", "una_vez"], {}, "Crear mecanismo")
	form_mecanismo.control("tipo").item_selected.connect(func(_i): _mostrar_tipo_mecanismo(form_mecanismo, true))
	_mostrar_tipo_mecanismo(form_mecanismo, true)
	form_mecanismo.enviado.connect(func(_c, args): _crear("crear_mecanismo", args))
	col.add_child(HSeparator.new())
	_titulo(col, "MARCADOR")
	_nota(col, "Punto de inicio, tienda, zona o aparición. Sirve de destino para teletransportes y checkpoints.")
	form_marcador = Formulario.new()
	col.add_child(form_marcador)
	form_marcador.construir(servicio, "crear_marcador", ["tipo", "zona"], {}, "Colocar marcador")
	form_marcador.control("tipo").item_selected.connect(func(_i): _mostrar_marcador())
	_mostrar_marcador()
	form_marcador.enviado.connect(func(_c, args): _crear("crear_marcador", args))
	col.add_child(HSeparator.new())
	_titulo(col, "COMPROBAR NIVEL")
	var comprobar := Button.new()
	comprobar.text = "Buscar problemas"
	comprobar.tooltip_text = "Destinos que no existen, puertas con cerradura sin llave, teletransportes sin destino…"
	comprobar.pressed.connect(comprobar_nivel)
	col.add_child(comprobar)
	problemas = VBoxContainer.new()
	col.add_child(problemas)


func _titulo(padre: Node, texto: String) -> void:
	ed()._titulo(padre, texto)


func _nota(padre: Node, texto: String) -> void:
	var l := Label.new()
	l.text = texto
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_color_override("font_color", Estilo.APAGADO)
	l.add_theme_font_size_override("font_size", 13)
	padre.add_child(l)


func _tipo_elegido(form) -> String:
	var c: Dictionary = form._controles.get("tipo", {})
	return str(c.valores[c.control.selected]) if not c.is_empty() else ""


func _mostrar_tipo_zona(form, con_tamano: bool) -> void:
	var campos: Array = ["tipo"] + CAMPOS_TIPO_ZONA.get(_tipo_elegido(form), [])
	if con_tamano: campos.append("tamano")
	form.mostrar_solo(campos)


func _mostrar_tipo_mecanismo(form, con_tipo: bool) -> void:
	form.mostrar_solo((["tipo"] if con_tipo else []) + CAMPOS_TIPO_MECANISMO.get(_tipo_elegido(form), []))


func _mostrar_marcador() -> void:
	form_marcador.mostrar_solo(["tipo", "zona"] if _tipo_elegido(form_marcador) in ["zona", "aparicion"] else ["tipo"])


## Crea en el centro de la vista, con la base en el suelo, y lo selecciona.
func _crear(comando: String, args: Dictionary) -> void:
	var e = ed()
	if e.contexto.raiz() == null:
		e.estado.text = "Crea o abre un mapa para colocar elementos de juego."
		return
	var pos: Vector3 = e._centro
	pos.y = 0.0
	if e._snap:
		pos.x = snappedf(pos.x, e._paso)
		pos.z = snappedf(pos.z, e._paso)
	args["posicion"] = [pos.x, pos.y, pos.z]
	var r: Dictionary = await e._ejecutar(comando, args)
	if r.get("ok", false) and str(r.resultado.get("id", "")) != "":
		await e._ejecutar("seleccionar", {"nodos": [r.resultado.id]})


func comprobar_nivel() -> void:
	var e = ed()
	for h in problemas.get_children():
		h.queue_free()
	if e.contexto.raiz() == null: return
	var r: Dictionary = await e._ejecutar("consultar_mecanismos", {})
	if not r.get("ok", false): return
	var lista: Array = r.resultado.problemas
	var actores: Dictionary = await e._ejecutar("consultar_enemigos", {})
	if actores.get("ok", false): lista.append_array(actores.resultado.problemas)
	if lista.is_empty():
		_nota(problemas, "✓ Sin problemas de enlaces. Comprueba también navegación en Enemigos.")
		return
	for p in lista:
		var b := Button.new()
		b.text = "⚠ " + str(p.mensaje)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.tooltip_text = "Seleccionar " + str(p.nombre)
		var id := str(p.id)
		b.pressed.connect(func(): e._ejecutar("seleccionar", {"nodos": [id]}))
		problemas.add_child(b)


# --- Consulta de elementos -------------------------------------------------

static func es_elemento(n: Node) -> bool:
	return n != null and (n.has_method("_es_zona_ree") or n.has_method("_es_mecanismo_ree") or n.has_method("_es_interruptor_ree") or n.has_method("_es_llave_ree") or n.has_method("_es_objeto_progresion_ree") or n.has_method("_es_entrada_acceso_ree"))


static func es_marcador(n: Node) -> bool:
	return n is Marker3D and n.owner != null


static func clase(n: Node) -> String:
	if n.has_method("_es_aparicion_ree"): return "aparicion"
	if n.has_method("_es_zona_ree"): return "zona"
	if n.has_method("_es_mecanismo_ree"): return str(n.tipo)
	if n.has_method("_es_interruptor_ree"): return "interruptor"
	if n.has_method("_es_llave_ree"): return "llave"
	if n.has_method("_es_objeto_progresion_ree"): return "objeto_progresion"
	if n.has_method("_es_entrada_acceso_ree"): return "entrada_acceso"
	return "marcador" if n is Marker3D else ""


static func titulo(n: Node) -> String:
	match clase(n):
		"aparicion": return "APARICIÓN  ·  " + str(n.codigo).to_upper()
		"zona": return "ZONA  ·  " + str(NOMBRES_ZONA.get(n.tipo, n.tipo)).to_upper()
		"puerta": return "MECANISMO  ·  PUERTA"
		"plataforma": return "MECANISMO  ·  PLATAFORMA"
		"interruptor": return "INTERRUPTOR"
		"llave": return "LLAVE  ·  " + str(n.llave).to_upper()
		"marcador": return "MARCADOR  ·  " + str(n.name).to_upper()
		"objeto_progresion": return "OBJETO  ·  " + str(n.objeto).to_upper()
		"entrada_acceso": return "ENTRADA DE ACCESO"
	return ""


## Primer antepasado que es un elemento de juego (al pulsar la hoja de una
## puerta se elige la puerta), o el propio nodo.
func ancestro_elemento(n: Node) -> Node:
	var raiz: Node = ed().contexto.raiz()
	var m := n
	while m != null and m != raiz:
		if es_elemento(m): return m
		m = m.get_parent()
	return n


func elementos() -> Array:
	var lista := []
	var raiz: Node = ed().contexto.raiz()
	if raiz == null: return lista
	var pila: Array[Node] = [raiz]
	while not pila.is_empty():
		var n: Node = pila.pop_back()
		if n != raiz and (es_elemento(n) or es_marcador(n)):
			lista.append(n)
		for h in n.get_children():
			if h.owner != null: pila.append(h)
	return lista


## Caja local (espacio del nodo) de lo que ocupa: formas de las areas, piezas
## de los mecanismos o la caja fija de un marcador. null si no hay nada.
static func caja_local(n: Node) -> Variant:
	if es_marcador(n):
		# Con modelo del enemigo se elige y se enfoca por lo que se ve.
		var modelo: Variant = PreviaEnemigos.caja(n)
		return CAJA_MARCADOR.merge(modelo) if modelo != null else CAJA_MARCADOR
	# Progresion: la pieza y el pedestal, o el bloque de la entrada (sus
	# formas y mallas son hijos internos, no salen en get_children()).
	if n.has_method("_es_objeto_progresion_ree"):
		return AABB(Vector3(-0.65, 0, -0.65), Vector3(1.3, 1.35, 1.3))
	if n.has_method("_es_entrada_acceso_ree"):
		return AABB(-n.tamano * 0.5, n.tamano)
	var caja: Variant = null
	for h in n.get_children():
		var parte: Variant = null
		if h is CollisionShape3D and h.shape != null and not h.disabled:
			parte = h.transform * _caja_forma(h.shape)
		elif h.has_method("_es_pieza_roca"):
			parte = h.transform * h.datos.aabb()
		if parte != null:
			caja = parte if caja == null else (caja as AABB).merge(parte)
	return caja


static func _caja_forma(forma: Shape3D) -> AABB:
	if forma is BoxShape3D:
		return AABB(-forma.size * 0.5, forma.size)
	if forma is ConvexPolygonShape3D and forma.points.size() > 0:
		var c := AABB(forma.points[0], Vector3.ZERO)
		for p in forma.points: c = c.expand(p)
		return c
	return AABB(Vector3(-0.5, -0.5, -0.5), Vector3.ONE)


## Area, llave o marcador bajo el cursor (no tienen colision para el rayo de
## fisicas). Si el rayo empieza dentro de un volumen, no lo elige: asi se
## pueden pulsar las piezas que hay dentro de una zona grande.
func golpe(camara: Camera3D, raton: Vector2) -> Dictionary:
	var desde := camara.project_ray_origin(raton)
	var dir := camara.project_ray_normal(raton)
	var mejor := {}
	for n in elementos():
		var actor: bool = es_marcador(n) and (n.has_method("_es_aparicion_ree") or str(n.name)=="Inicio")
		if actor and not ed().actores_visibles: continue
		if not visibles and (n.has_method("_es_zona_ree") or (es_marcador(n) and not actor)): continue
		if ed().filtro_seleccion == "zonas" and not n.has_method("_es_zona_ree"): continue
		if ed().filtro_seleccion == "actores" and not es_marcador(n): continue
		if n.has_method("_es_mecanismo_ree"): continue  # se eligen por sus piezas
		var cajas := []
		if n.has_method("_es_entrada_acceso_ree"): continue  # las elige el rayo de fisicas
		if es_marcador(n) or n.has_method("_es_objeto_progresion_ree"):
			cajas.append([n.global_transform, caja_local(n)])
		else:
			for h in n.get_children():
				if h is CollisionShape3D and h.shape != null:
					cajas.append([h.global_transform, _caja_forma(h.shape)])
		for par in cajas:
			var inv: Transform3D = (par[0] as Transform3D).affine_inverse()
			var o: Vector3 = inv * desde
			var d: Vector3 = (inv.basis * dir)
			var caja: AABB = par[1]
			if caja.has_point(o) and ed().filtro_seleccion != "zonas": continue
			var punto: Variant = caja.intersects_ray(o, d)
			if caja.has_point(o):
				# Desde dentro, tomar la salida del rayo (no el origen).
				punto = caja.intersects_ray(o+d*10000,-d)
			if punto == null: continue
			var global: Vector3 = par[0] * punto
			var dist := desde.distance_to(global)
			if dist < mejor.get("distancia", INF):
				mejor = {"nodo": n, "punto": global, "distancia": dist}
	return mejor


# --- Dibujo en el visor ----------------------------------------------------

func dibujar() -> void:
	if volumenes == null: return
	for h in volumenes.get_children():
		volumenes.remove_child(h)
		h.free()
	if not visibles or ed().contexto.raiz() == null: return
	var raiz: Node = ed().contexto.raiz()
	var enlaces := []
	for n in elementos():
		match clase(n):
			"zona":
				var color: Color = Zona.COLORES.get(n.tipo, Color(1, 1, 1, 0.4))
				if n.es_prisma():
					_prisma(n.contorno, 0.0, n.alto, n.global_transform, color)
				else:
					for h in n.get_children():
						if h is CollisionShape3D and h.shape is BoxShape3D:
							var s: Vector3 = h.shape.size
							_prisma(_rectangulo(s), -s.y * 0.5, s.y, h.global_transform, color)
			"interruptor", "llave":
				for h in n.get_children():
					if h is CollisionShape3D and h.shape is BoxShape3D:
						var s: Vector3 = h.shape.size
						_prisma(_rectangulo(s), -s.y * 0.5, s.y, h.global_transform, COLOR_INTERRUPTOR if clase(n) == "interruptor" else COLOR_LLAVE)
			"marcador", "aparicion":
				var c := CAJA_MARCADOR
				# Con modelo real no superponer el bloque morado de sustitucion.
				# La seleccion sigue mostrando su caja y sus asas habituales.
				if PreviaEnemigos.caja(n) == null:
					_prisma(_rectangulo(c.size), 0.0, c.size.y, n.global_transform, COLOR_MARCADOR)
				if n.has_method("_es_aparicion_ree"):
					enlaces.append([n.global_position + Vector3.UP, n.global_position + Vector3.UP + n.global_basis.z.normalized() * 2.0])
		if "destinos" in n:
			for id in n.destinos:
				var d: Node = Ids.buscar(raiz, id)
				if d is Node3D:
					enlaces.append([centro(n), centro(d)])
	if not enlaces.is_empty():
		_lineas(enlaces)


## Centro global de lo que ocupa un nodo (para lineas de enlace y gizmo).
static func centro(n: Node3D) -> Vector3:
	var c: Variant = caja_local(n)
	return n.global_transform * (c as AABB).get_center() if c != null else n.global_position


static func _rectangulo(s: Vector3) -> PackedVector2Array:
	return PackedVector2Array([Vector2(-s.x, -s.z) * 0.5, Vector2(s.x, -s.z) * 0.5, Vector2(s.x, s.z) * 0.5, Vector2(-s.x, s.z) * 0.5])


func _material(color: Color, relleno: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = Color(color.r, color.g, color.b, 0.16 if relleno else 0.95)
	if relleno:
		m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	return m


## Prisma de planta pts (XZ) desde y0 con alto h: relleno translucido y aristas.
func _prisma(pts: PackedVector2Array, y0: float, h: float, xf: Transform3D, color: Color) -> void:
	var p := pts.duplicate()
	if Zona.area_contorno(p) < 0.0: p.reverse()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tri := Geometry2D.triangulate_polygon(p)
	for y in [y0, y0 + h]:
		for k in tri:
			st.add_vertex(Vector3(p[k].x, y, p[k].y))
	for i in p.size():
		var a := p[i]
		var b := p[(i + 1) % p.size()]
		for v in [Vector3(a.x, y0, a.y), Vector3(b.x, y0, b.y), Vector3(b.x, y0 + h, b.y), Vector3(a.x, y0, a.y), Vector3(b.x, y0 + h, b.y), Vector3(a.x, y0 + h, a.y)]:
			st.add_vertex(v)
	var relleno := MeshInstance3D.new()
	relleno.mesh = st.commit()
	relleno.material_override = _material(color, true)
	relleno.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	volumenes.add_child(relleno)
	relleno.global_transform = xf
	var im := ImmediateMesh.new()
	im.surface_begin(Mesh.PRIMITIVE_LINES, _material(color, false))
	for i in p.size():
		var a := p[i]
		var b := p[(i + 1) % p.size()]
		for y in [y0, y0 + h]:
			im.surface_add_vertex(Vector3(a.x, y, a.y))
			im.surface_add_vertex(Vector3(b.x, y, b.y))
		im.surface_add_vertex(Vector3(a.x, y0, a.y))
		im.surface_add_vertex(Vector3(a.x, y0 + h, a.y))
	im.surface_end()
	var aristas := MeshInstance3D.new()
	aristas.mesh = im
	aristas.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	volumenes.add_child(aristas)
	aristas.global_transform = xf


func _lineas(pares: Array) -> void:
	var im := ImmediateMesh.new()
	var m := _material(COLOR_ENLACE, false)
	m.no_depth_test = true
	im.surface_begin(Mesh.PRIMITIVE_LINES, m)
	for par in pares:
		var a: Vector3 = par[0]
		var b: Vector3 = par[1]
		im.surface_add_vertex(a)
		im.surface_add_vertex(b)
		# Punta de flecha a 3/4 del recorrido: se lee la direccion del enlace.
		var t := a.lerp(b, 0.75)
		var dir := (b - a).normalized()
		var lado := dir.cross(Vector3.UP if absf(dir.y) < 0.9 else Vector3.RIGHT).normalized() * 0.3
		for s in [lado, -lado]:
			im.surface_add_vertex(t)
			im.surface_add_vertex(t - dir * 0.5 + s)
	im.surface_end()
	var mi := MeshInstance3D.new()
	mi.mesh = im
	volumenes.add_child(mi)


# --- Inspector -------------------------------------------------------------

func inspector(padre: VBoxContainer, n: Node) -> void:
	var e = ed()
	var c := clase(n)
	if c == "aparicion": return  # Su esquema y editor pertenecen a entorno_ui.
	if c in ["objeto_progresion", "entrada_acceso"]: return  # Los edita progresion_ui.
	if c == "marcador":
		_nota(padre, "Destino de teletransportes y checkpoints. El nombre lo usa el juego: no lo cambies si es Inicio, Tienda o Zxx.")
		return
	padre.add_child(HSeparator.new())
	_titulo(padre, "PARÁMETROS DE JUEGO")
	var form = Formulario.new()
	padre.add_child(form)
	var campos: Array = Zonas.CAMPOS_CLASE[c]
	var actuales := {}
	for k in campos: actuales[k] = n.get(k)
	if c == "zona":
		form.construir(e.servicio, "crear_zona", campos, {}, "Aplicar parámetros")
		form.fijar(actuales)
		form.control("tipo").item_selected.connect(func(_i): _mostrar_tipo_zona(form, false))
		_mostrar_tipo_zona(form, false)
	else:
		form.construir(e.servicio, "crear_mecanismo", campos, {}, "Aplicar parámetros")
		form.fijar(actuales)
		# El recorrido solo se edita aqui, con el valor real del mecanismo. Al
		# crear se deja fuera: el esquema lo trae como lista vacia y el bus
		# calcula el de cada tipo (puerta: su alto; plataforma: 3 m); enviarlo
		# desde el formulario lo convertiria en un recorrido cero.
		form.mostrar_solo(CAMPOS_TIPO_MECANISMO.get(c, campos) + (["recorrido"] if c in ["puerta", "plataforma"] else []))
	var ref: String = e._referencia(n)
	if c == "zona":
		_titulo(padre,"FORMA Y TAMAÑO")
		var caja: AABB = caja_local(n)
		var forma = Formulario.new()
		padre.add_child(forma)
		forma.construir(e.servicio,"forma_zona",["alto"] if n.es_prisma() else ["tamano"],{"alto":n.alto,"tamano":[caja.size.x,caja.size.y,caja.size.z]},"Aplicar tamaño")
		forma.enviado.connect(func(_cmd,args):
			args.nodo = ref
			if n.es_prisma(): args.contorno = Array(n.contorno).map(func(p): return [p.x,p.y])
			e._ejecutar("forma_zona",args))
		_nota(padre,"R escala el volumen en el visor; G mueve. Filtro Solo zonas permite elegirlo incluso desde dentro.")
	form.enviado.connect(func(_cmd, args):
		var cambios := {}
		for k in args:
			if k in campos: cambios[k] = args[k]
		e._ejecutar("configurar_elemento", {"nodo": ref, "campos": cambios}))
	if "destinos" in n and (c == "interruptor" or (c == "zona" and n.tipo in EMISORES_ZONA)):
		_destinos(padre, n, ref)


func _destinos(padre: VBoxContainer, n: Node, ref: String) -> void:
	var e = ed()
	padre.add_child(HSeparator.new())
	_titulo(padre, "ACTIVA" if clase(n) == "interruptor" or n.tipo == "evento" else "DESTINO")
	var raiz: Node = e.contexto.raiz()
	if n.destinos.is_empty():
		_nota(padre, "Sin destinos. " + ("Enlaza una puerta o plataforma." if clase(n) == "interruptor" or n.tipo == "evento" else "Enlaza un marcador."))
	for id in n.destinos:
		var fila := HBoxContainer.new()
		padre.add_child(fila)
		var d: Node = Ids.buscar(raiz, id)
		var etiqueta := Label.new()
		etiqueta.text = str(d.name) if d != null else "⚠ %s (no existe)" % id
		etiqueta.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		etiqueta.add_theme_color_override("font_color", COLOR_ENLACE if d != null else Estilo.ACENTO)
		fila.add_child(etiqueta)
		var quitar := Button.new()
		quitar.text = "Quitar"
		quitar.tooltip_text = "Quitar este destino"
		var destino_id := str(id)
		quitar.pressed.connect(func(): e._ejecutar("enlazar_destinos", {"emisor": ref, "destinos": [destino_id], "accion": "quitar"}))
		fila.add_child(quitar)
	var enlazar := Button.new()
	enlazar.text = "Enlazar destino…" if enlazando != ref else "Elige el destino en el visor o la lista · Esc cancela"
	enlazar.tooltip_text = "Después pulsa la puerta, plataforma o marcador en el visor o en la lista de elementos."
	enlazar.pressed.connect(func():
		enlazando = ref
		e.estado.text = "ENLAZAR  ·  Pulsa el destino en el visor o en la lista de elementos  ·  Esc: cancelar"
		e._inspector())
	padre.add_child(enlazar)


## Cierra el modo enlazar con el nodo elegido. Devuelve true si lo consumio.
func completar_enlace(destino: Node) -> bool:
	if enlazando == "": return false
	var e = ed()
	var emisor := enlazando
	enlazando = ""
	if destino == null or destino == e.contexto.raiz():
		e.estado.text = "Enlace cancelado: no había ningún elemento ahí."
		e._inspector()
		return true
	destino = ancestro_elemento(destino)
	await e._ejecutar("enlazar_destinos", {"emisor": emisor, "destinos": [e._referencia(destino)], "accion": "anadir"})
	await e._ejecutar("seleccionar", {"nodos": [emisor]})
	return true


func cancelar_enlace() -> bool:
	if enlazando == "": return false
	enlazando = ""
	ed().estado.text = "Enlace cancelado."
	ed()._inspector()
	return true
