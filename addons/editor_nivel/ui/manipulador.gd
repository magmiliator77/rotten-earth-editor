@tool
extends RefCounted
## Manipulador REE: flechas propias en el visor 3D para arrastrar lo elegido.
##
## En Turok se elige y se arrastra la flecha del eje (manual p. 8); al mover un
## vertice compartido se mueven todos los sectores que lo usan. Aqui:
## - Modo elementos: X/Y/Z mueven los vertices elegidos (o los de las caras
##   elegidas) y la bola amarilla de la normal extruye las caras.
## - Modo objeto: si una pieza tiene vertices enlazados, Godot bloquea su
##   gizmo (para que no los separe) y estas flechas la mueven en su lugar.
##
## - Modo elementos con modo_manipulador = girar (E): anillos X/Y/Z alrededor
##   del centro; = escalar (R): ejes con cuadrado y cuadrado central uniforme.
##   Mover (W) es lo de arriba. Girar y escalar solo existen para elementos;
##   las piezas enlazadas en modo objeto solo se mueven.
##
## El manipulador no edita nada por su cuenta: traduce el arrastre a los
## mismos comandos de la API (mover_vertices, extruir_caras, transformar_nodo).
## Mientras se arrastra se previsualiza con servicio.previsualizar (misma
## logica y validacion, enlaces incluidos, sin historial); al soltar se
## ejecuta una vez: un paso de deshacer. Esc o clic derecho lo cancelan.

const Ids := preload("res://addons/editor_nivel/nucleo/ids.gd")
const EJES := {"x": Vector3.RIGHT, "y": Vector3.UP, "z": Vector3.BACK}
const COLORES := {"x": Color(0.95, 0.3, 0.3), "y": Color(0.4, 0.9, 0.35), "z": Color(0.35, 0.55, 1.0), "n": Color(1.0, 0.85, 0.2)}
const LARGO_PX := 110.0
const TOLERANCIA_PX := 9.0
const RADIO_BOLA_PX := 9.0
const LADO_CUADRO_PX := 8.0
const SEGMENTOS_ANILLO := 48
## Pasos con rejilla activa (sin Ctrl), como Snap to Grid de Turok.
const PASO_GIRO := deg_to_rad(15.0)
const PASO_ESCALA := 0.1
const ESCALA_MINIMA := 0.05

var s
## Arrastre en curso: {asa, eje, origen, t0, d, error, objetivo}.
var arrastre := {}
## Ultimo resultado (para diagnostico_ui y pruebas).
var ultimo := ""


func _init(servicio) -> void:
	s = servicio


func arrastrando() -> bool:
	return not arrastre.is_empty()


## Lo que moveria el manipulador ahora mismo, o {} si nada.
## {tipo: elementos|piezas, centro, normal?, por_pieza: {id: {vertices, caras}}}
func objetivo(modo_elementos: bool) -> Dictionary:
	var raiz: Node = s.contexto.raiz()
	if raiz == null:
		return {}
	if modo_elementos:
		var suma := Vector3.ZERO
		var n := 0
		var normal := Vector3.ZERO
		var por_pieza := {}
		var solo_caras := true
		for id in s.subseleccion:
			var p: Node = s.indice.buscar(raiz, id)
			if p == null or not p.has_method("_es_pieza_roca") or p.datos == null:
				continue
			var e: Dictionary = s.subseleccion[id]
			var caras: Array = e.get("caras", [])
			var vs: Array = e.get("vertices", []).duplicate()
			if not vs.is_empty():
				solo_caras = false
			for v in p.datos.vertices_de_caras(caras):
				if not v in vs:
					vs.append(v)
			vs = vs.filter(func(v): return p.datos.indice_vertice(int(v)) >= 0)
			if vs.is_empty():
				continue
			# Posiciones globales al empezar: el arrastre las coloca en
			# inicio + delta (absoluto). Con un desplazamiento relativo por
			# pieza, el enlace de la primera ya habria movido el vertice de la
			# segunda y el segundo comando lo moveria otra vez.
			var inicio := {}
			for v in vs:
				var g: Vector3 = p.global_transform * p.datos.posicion(int(v))
				inicio[int(v)] = g
				suma += g
				n += 1
			var basis: Basis = p.global_transform.basis
			var k_comun: Variant = null
			for c in caras:
				var i: int = p.datos.indice_cara(int(c))
				if i < 0:
					continue
				var nl: Vector3 = p.datos.normal_cara(i)
				var ng: Vector3 = (basis.inverse().transposed() * nl).normalized()
				normal += ng
				# extruir_caras mueve la cara d (local) por su normal local, es
				# decir basis*nl*d en global; su plano avanza (basis*nl).ng*d.
				var k: float = (basis * nl).dot(ng)
				if k_comun == null:
					k_comun = k
				elif absf(float(k_comun) - k) > 1e-4:
					k_comun = -1.0  # escala no uniforme con caras de distinta orientacion
			var info := {"vertices": vs, "caras": caras, "inicio": inicio}
			if k_comun != null:
				info["k"] = float(k_comun)
				if caras.size() == 1 and float(k_comun) > 1e-6:
					# Con escala no uniforme basis*nl no es paralelo a la normal
					# global: se corrige la parte tangencial para que la cara
					# avance solo por su normal, como indica la bola.
					var i1: int = p.datos.indice_cara(int(caras[0]))
					var nl1: Vector3 = p.datos.normal_cara(i1)
					var ng1: Vector3 = (basis.inverse().transposed() * nl1).normalized()
					info["correccion"] = ng1 - basis * nl1 / float(k_comun)
			por_pieza[id] = info
		if n == 0:
			return {}
		var obj := {"tipo": "elementos", "centro": suma / n, "por_pieza": por_pieza}
		if solo_caras and por_pieza.size() == 1 and normal.length() > 1e-4:
			if float(por_pieza.values()[0].get("k", -1.0)) > 1e-6:
				obj["normal"] = normal.normalized()
			else:
				obj["aviso"] = "Escala no uniforme: extruye estas caras de una en una."
		return obj
	# Modo objeto: solo piezas con enlaces (las que tienen el gizmo nativo
	# bloqueado); el resto se mueve con el gizmo de Godot como siempre.
	var suma2 := Vector3.ZERO
	var ids := []
	for nodo in s.contexto.seleccion():
		if nodo is Node3D and nodo.has_meta(&"ree_enlaces") and not (nodo.get_meta(&"ree_enlaces") as Array).is_empty():
			ids.append(Ids.leer(nodo))
			suma2 += nodo.global_position
	if ids.is_empty():
		return {}
	return {"tipo": "piezas", "centro": suma2 / ids.size(), "ids": ids}


## Largo de las flechas en pixeles: LARGO_PX, salvo en visores bajos (vista
## de 2 o 4 visores), donde la bola de extruir (1,6 flechas) se salia del
## visor y no se podia agarrar.
static func largo_px(alto_px: float) -> float:
	return minf(LARGO_PX, maxf(alto_px, 1.0) * 0.2)


## Largo de las flechas en metros para que midan largo_px en pantalla.
static func largo_mundo(camara: Camera3D, centro: Vector3, alto_px: float) -> float:
	if camara.projection == Camera3D.PROJECTION_ORTHOGONAL:
		return camara.size * largo_px(alto_px) / maxf(alto_px, 1.0)
	var dist := maxf(camara.global_position.distance_to(centro), 0.1)
	var alto_mundo := 2.0 * dist * tan(deg_to_rad(camara.fov) * 0.5)
	return alto_mundo * largo_px(alto_px) / maxf(alto_px, 1.0)


## Modo efectivo: girar y escalar solo con elementos.
func modo_de(obj: Dictionary) -> String:
	if obj.get("tipo") != "elementos":
		return "mover"
	return str(s.manipulacion.get("modo", "mover"))


## Asas visibles: {nombre: {eje, desde, hasta (globales), desde_px, hasta_px}}.
## Girar anade anillo_px (contorno en pantalla) y hasta = su punto mas alejado
## del centro en pantalla (agarre). Escalar anade "u" (uniforme) en el centro.
func asas(obj: Dictionary, camara: Camera3D, alto_px: float) -> Dictionary:
	var res := {}
	if obj.is_empty() or camara.is_position_behind(obj.centro):
		return res
	var largo := largo_mundo(camara, obj.centro, alto_px)
	var c2 := camara.unproject_position(obj.centro)
	var modo := modo_de(obj)
	if modo == "girar":
		return _anillos(obj.centro, largo * 0.85, camara, c2)
	if modo == "escalar":
		res["u"] = {"eje": Vector3.ZERO, "desde": obj.centro, "hasta": obj.centro, "desde_px": c2, "hasta_px": c2}
	for nombre in EJES:
		var fin: Vector3 = obj.centro + EJES[nombre] * largo
		# Una punta detras de la camara se proyecta al reves: ese eje no se ofrece.
		if camara.is_position_behind(fin):
			continue
		var f2 := camara.unproject_position(fin)
		# Un eje que apunta a la camara no se puede arrastrar con precision.
		if c2.distance_to(f2) < largo_px(alto_px) * 0.2:
			continue
		res[nombre] = {"eje": EJES[nombre], "desde": obj.centro, "hasta": fin, "desde_px": c2, "hasta_px": f2}
	if modo == "mover" and obj.has("normal"):
		# En un visor bajo (2 o 4 visores) la bola a 1,6 flechas se salia por
		# el borde y el clic caia en el visor vecino. Se acerca y, si aun asi
		# no cabe, va al otro lado de la cara: la extrusion se mide a lo largo
		# de la normal desde donde se agarra, asi que hacia fuera sigue
		# extruyendo hacia fuera.
		var dentro := Rect2(Vector2.ZERO, Vector2(camara.get_viewport().size)).grow(-RADIO_BOLA_PX - 4.0)
		for f in [1.6, 1.3, -1.3, -1.6]:
			var fin_n: Vector3 = obj.centro + obj.normal * largo * f
			if camara.is_position_behind(fin_n):
				continue
			var px_n := camara.unproject_position(fin_n)
			# Normal hacia la camara: como los ejes, no se puede arrastrar.
			if c2.distance_to(px_n) < largo_px(alto_px) * 0.2:
				break
			if dentro.has_point(px_n) or f == -1.6:
				res["n"] = {"eje": obj.normal, "desde": obj.centro, "hasta": fin_n, "desde_px": c2, "hasta_px": px_n}
				break
	return res


## Anillos de giro en los planos perpendiculares a X, Y y Z. Un anillo visto
## de canto es una linea y el angulo bajo el raton seria inestable: no se ofrece.
static func _anillos(centro: Vector3, radio: float, camara: Camera3D, c2: Vector2) -> Dictionary:
	var res := {}
	var vista := (centro - camara.global_position).normalized()
	if camara.projection == Camera3D.PROJECTION_ORTHOGONAL:
		vista = -camara.global_transform.basis.z
	for nombre in EJES:
		var eje: Vector3 = EJES[nombre]
		if absf(eje.dot(vista)) < 0.15:
			continue
		var u := eje.cross(Vector3.UP if absf(eje.y) < 0.9 else Vector3.RIGHT).normalized()
		var v := eje.cross(u)
		var px := PackedVector2Array()
		var detras := false
		var agarre := centro
		var dmax := -1.0
		for i in SEGMENTOS_ANILLO + 1:
			var a := TAU * i / SEGMENTOS_ANILLO
			var p := centro + (u * cos(a) + v * sin(a)) * radio
			if camara.is_position_behind(p):
				detras = true
				break
			var q := camara.unproject_position(p)
			px.append(q)
			if q.distance_to(c2) > dmax:
				dmax = q.distance_to(c2)
				agarre = p
		if detras:
			continue
		res[nombre] = {"eje": eje, "desde": centro, "hasta": agarre, "desde_px": c2, "hasta_px": camara.unproject_position(agarre), "anillo_px": px}
	return res


## Asa bajo el raton: primero la bola de extruir y el cuadro uniforme, luego
## anillos o flechas.
static func asa_en(lista: Dictionary, raton: Vector2) -> String:
	if lista.has("n") and raton.distance_to(lista.n.hasta_px) <= RADIO_BOLA_PX + 3.0:
		return "n"
	if lista.has("u") and raton.distance_to(lista.u.desde_px) <= LADO_CUADRO_PX + 4.0:
		return "u"
	var mejor := ""
	var dmin := TOLERANCIA_PX
	for nombre in lista:
		if nombre == "n" or nombre == "u":
			continue
		if lista[nombre].has("anillo_px"):
			var pts: PackedVector2Array = lista[nombre].anillo_px
			for i in pts.size() - 1:
				var dd2 := raton.distance_to(Geometry2D.get_closest_point_to_segment(raton, pts[i], pts[i + 1]))
				if dd2 < dmin:
					dmin = dd2
					mejor = nombre
			continue
		var a: Vector2 = lista[nombre].desde_px
		var b: Vector2 = lista[nombre].hasta_px
		var cerca := Geometry2D.get_closest_point_to_segment(raton, a, b)
		# Junto al centro las flechas se tocan: se exige salir un poco de el.
		if cerca.distance_to(a) < 12.0:
			continue
		var dd := raton.distance_to(cerca)
		if dd < dmin:
			dmin = dd
			mejor = nombre
	return mejor


## Parametro t del punto del eje (origen + eje*t) mas cercano al rayo del raton.
static func parametro_en_eje(origen_rayo: Vector3, dir_rayo: Vector3, origen: Vector3, eje: Vector3) -> Variant:
	var u := eje.normalized()
	var w0 := origen - origen_rayo
	var b := u.dot(dir_rayo)
	var den := 1.0 - b * b
	if den < 1e-5:
		return null
	return (b * dir_rayo.dot(w0) - u.dot(w0)) / den


static func corte_plano(origen_rayo: Vector3, dir_rayo: Vector3, punto: Vector3, normal: Vector3) -> Variant:
	return Plane(normal.normalized(), punto).intersects_ray(origen_rayo, dir_rayo)


## d es el valor del arrastre: metros (mover), radianes (girar) o factor
## (escalar, 1 = sin cambio).
func empezar(asa: String, lista: Dictionary, obj: Dictionary, origen_rayo: Vector3, dir_rayo: Vector3) -> bool:
	var modo := modo_de(obj) if asa != "n" else "mover"
	var c: Vector3 = obj.centro
	var eje: Vector3 = lista[asa].eje
	arrastre = {"asa": asa, "eje": eje, "origen": c, "modo": modo, "d": 1.0 if modo == "escalar" else 0.0, "error": "", "objetivo": obj}
	if modo == "girar":
		var p0: Variant = corte_plano(origen_rayo, dir_rayo, c, eje)
		if p0 == null or (p0 - c).length() < 1e-4:
			arrastre = {}
			return false
		arrastre["v0"] = p0 - c
	elif modo == "escalar" and asa == "u":
		# Uniforme: distancia al centro en el plano que mira a la camara.
		# Se agarra en el centro: el factor es lineal con el desplazamiento
		# horizontal en pantalla, derecha agranda e izquierda encoge; media
		# flecha a la derecha = x2.
		var p0u: Variant = corte_plano(origen_rayo, dir_rayo, c, -dir_rayo)
		if p0u == null:
			arrastre = {}
			return false
		var largo := 0.0
		for n in lista:
			largo = maxf(largo, (lista[n].hasta - lista[n].desde).length())
		var derecha := dir_rayo.cross(Vector3.UP)
		arrastre["plano"] = -dir_rayo
		arrastre["p0"] = p0u
		arrastre["derecha"] = derecha.normalized() if derecha.length() > 1e-3 else Vector3.RIGHT
		arrastre["r0"] = maxf(largo * 0.5, 1e-3)
	else:
		var t0: Variant = parametro_en_eje(origen_rayo, dir_rayo, c, eje)
		if t0 == null or (modo == "escalar" and absf(t0) < 1e-3):
			arrastre = {}
			return false
		arrastre["t0"] = t0
	return true


## Valor del arrastre (metros, radianes o factor), ya ajustado a la rejilla.
func distancia(origen_rayo: Vector3, dir_rayo: Vector3, sin_rejilla: bool) -> float:
	# Como Snap to Grid de Turok: pasos de rejilla salvo con Ctrl pulsado.
	var con_rejilla: bool = s.rejilla.get("activa", false) and not sin_rejilla
	var c: Vector3 = arrastre.origen
	match arrastre.get("modo", "mover"):
		"girar":
			var p: Variant = corte_plano(origen_rayo, dir_rayo, c, arrastre.eje)
			if p == null or (p - c).length() < 1e-4:
				return arrastre.d
			var v0: Vector3 = arrastre.v0
			var v: Vector3 = p - c
			var ang := atan2(arrastre.eje.normalized().dot(v0.cross(v)), v0.dot(v))
			return roundf(ang / PASO_GIRO) * PASO_GIRO if con_rejilla else ang
		"escalar":
			var f := 1.0
			if arrastre.asa == "u":
				var pu: Variant = corte_plano(origen_rayo, dir_rayo, c, arrastre.plano)
				if pu == null:
					return arrastre.d
				f = 1.0 + (pu - arrastre.p0).dot(arrastre.derecha) / float(arrastre.r0)
			else:
				var te: Variant = parametro_en_eje(origen_rayo, dir_rayo, c, arrastre.eje)
				if te == null:
					return arrastre.d
				f = float(te) / float(arrastre.t0)
			if con_rejilla:
				f = roundf(f / PASO_ESCALA) * PASO_ESCALA
			return maxf(f, ESCALA_MINIMA)
	var t: Variant = parametro_en_eje(origen_rayo, dir_rayo, c, arrastre.eje)
	if t == null:
		return arrastre.d
	var d: float = t - arrastre.t0
	if con_rejilla:
		var paso: float = s.rejilla.get("paso", 0.5)
		d = roundf(d / paso) * paso
	return d


## Comandos de la API que equivalen al arrastre. mover: d metros; girar: d
## radianes alrededor de eje por el centro; escalar: factor d sobre eje (o
## uniforme con asa "u"). Girar y escalar colocan cada vertice en posicion
## global absoluta calculada desde su inicio, como mover: con enlaces, un
## desplazamiento relativo moveria dos veces el vertice compartido.
static func ordenes(obj: Dictionary, asa: String, eje: Vector3, d: float, modo := "mover") -> Array:
	var lista := []
	if modo == "girar" or modo == "escalar":
		if (modo == "girar" and is_zero_approx(d)) or (modo == "escalar" and is_equal_approx(d, 1.0)):
			return lista
		var c: Vector3 = obj.centro
		var giro := Basis(eje.normalized(), d) if modo == "girar" else Basis.IDENTITY
		var ax := eje.normalized() if eje.length() > 1e-6 else Vector3.ZERO
		for id in obj.por_pieza:
			var e: Dictionary = obj.por_pieza[id]
			var pos2 := {}
			for v in e.vertices:
				var rel: Vector3 = e.inicio[int(v)] - c
				var g: Vector3
				if modo == "girar":
					g = c + giro * rel
				elif asa == "u":
					g = c + rel * d
				else:
					g = c + rel + ax * rel.dot(ax) * (d - 1.0)
				pos2[str(v)] = [g.x, g.y, g.z]
			lista.append(["mover_vertices", {"nodo": id, "vertices": e.vertices, "posiciones": pos2, "espacio": "global"}])
		return lista
	if is_zero_approx(d):
		return lista
	var delta := eje * d
	var dv := [delta.x, delta.y, delta.z]
	if obj.tipo == "piezas":
		# Un solo comando para todas: si se movieran una a una, el enlace de
		# la primera deformaria a la segunda antes de que esta se moviera.
		lista.append(["mover_nodos", {"nodos": obj.ids, "desplazamiento": dv}])
		return lista
	for id in obj.por_pieza:
		var e: Dictionary = obj.por_pieza[id]
		if asa == "n":
			# d son metros globales del arrastre; extruir_caras usa distancia
			# local (escala de la pieza y de sus padres).
			var k: float = e.get("k", 1.0)
			if k <= 1e-6:
				continue
			lista.append(["extruir_caras", {"nodo": id, "caras": e.caras, "distancia": d / k}])
			var corr: Vector3 = e.get("correccion", Vector3.ZERO) * d
			if corr.length() > 1e-6:
				lista.append(["mover_caras", {"nodo": id, "caras": e.caras, "desplazamiento": [corr.x, corr.y, corr.z], "espacio": "global"}])
		else:
			var pos := {}
			for v in e.vertices:
				var g: Vector3 = e.inicio[int(v)] + delta
				pos[str(v)] = [g.x, g.y, g.z]
			lista.append(["mover_vertices", {"nodo": id, "vertices": e.vertices, "posiciones": pos, "espacio": "global"}])
	return lista


## Previsualiza d. Si la geometria no es valida se queda la ultima valida y
## se muestra el motivo.
func mover_a(d: float) -> void:
	if is_equal_approx(d, arrastre.d) and arrastre.error == "":
		return
	var modo: String = arrastre.get("modo", "mover")
	var r: Dictionary = await s.previsualizar(ordenes(arrastre.objetivo, arrastre.asa, arrastre.eje, d, modo))
	if arrastre.is_empty():
		return
	if r.ok:
		arrastre.d = d
		arrastre.error = ""
	else:
		arrastre.error = str(r.errores[0].mensaje) if not r.errores.is_empty() else "no valido"
		# Volver a la ultima posicion valida.
		await s.previsualizar(ordenes(arrastre.objetivo, arrastre.asa, arrastre.eje, arrastre.d, modo))


## Suelta: un solo comando (o lote) con la ultima distancia valida.
func terminar() -> Dictionary:
	var a := arrastre
	arrastre = {}
	s.cancelar_previa()
	var lista := ordenes(a.objetivo, a.asa, a.eje, a.d, a.get("modo", "mover"))
	if lista.is_empty():
		ultimo = "sin cambios"
		return {"ok": true, "sin_cambios": true}
	var r: Dictionary
	if lista.size() == 1:
		r = await s.ejecutar(lista[0][0], lista[0][1], "ui")
	else:
		var cmds := []
		for o in lista:
			cmds.append({"comando": o[0], "args": o[1]})
		r = await s.ejecutar("lote", {"comandos": cmds}, "ui")
	ultimo = "%s %s %s %.3f: %s" % [a.get("modo", "mover"), a.asa, lista[0][0], a.d, "ok" if r.ok else r.errores]
	return r


func cancelar() -> void:
	arrastre = {}
	s.cancelar_previa()
	ultimo = "cancelado"


## Dibujo sobre el visor (EditorPlugin._forward_3d_draw_over_viewport).
## con_textos: solo un visor (el del arrastre o el del raton) escribe la
## ayuda y la medida; con 2 o 4 visores se repetirian en todos.
func dibujar(overlay: Control, camara: Camera3D, modo_elementos: bool, con_textos := true) -> void:
	var obj: Dictionary = arrastre.objetivo if arrastrando() else objetivo(modo_elementos)
	if obj.is_empty():
		return
	var centro: Vector3 = obj.centro
	var modo: String = arrastre.get("modo", "mover") if arrastrando() else modo_de(obj)
	if arrastrando() and modo == "mover":
		# Las flechas acompanan a lo que se arrastra (girar y escalar no
		# mueven el centro).
		centro = arrastre.origen + arrastre.eje * arrastre.d
		obj = obj.duplicate()
		obj.centro = centro
	# El visor puede renderizar a otra resolucion que el control que lo muestra.
	var k := overlay.size / Vector2(camara.get_viewport().size)
	var lista := asas(obj, camara, camara.get_viewport().size.y)
	for nombre in lista:
		var a: Dictionary = lista[nombre].duplicate()
		a.desde_px *= k
		a.hasta_px *= k
		var activo: bool = arrastrando() and arrastre.asa == nombre
		if arrastrando() and not activo:
			continue
		var col: Color = (COLORES[nombre] if COLORES.has(nombre) else Color.WHITE)
		col = col.lightened(0.35) if activo else col
		if a.has("anillo_px"):
			var pts: PackedVector2Array = a.anillo_px
			for i in pts.size():
				pts[i] *= k
			overlay.draw_polyline(pts, Color(0, 0, 0, 0.75), 6.0, true)
			overlay.draw_polyline(pts, col, 3.0 if not activo else 4.0, true)
			if activo:
				# Radio desde el centro hasta donde va el giro.
				var c_px := camara.unproject_position(centro) * k
				var hacia: Vector3 = centro + Basis(arrastre.eje.normalized(), arrastre.d) * arrastre.v0
				overlay.draw_line(c_px, camara.unproject_position(hacia) * k, col, 2.0, true)
			continue
		if nombre == "u":
			var r := Rect2(a.desde_px - Vector2.ONE * LADO_CUADRO_PX, Vector2.ONE * LADO_CUADRO_PX * 2.0)
			overlay.draw_rect(r.grow(2.0), Color(0, 0, 0, 0.75))
			overlay.draw_rect(r, col.lightened(0.2) if activo else Color(0.92, 0.92, 0.92))
			continue
		if modo == "escalar":
			# Ejes de escala: cuadrado en la punta en vez de flecha.
			overlay.draw_line(a.desde_px, a.hasta_px, Color(0, 0, 0, 0.75), 7.0, true)
			overlay.draw_line(a.desde_px, a.hasta_px, col, 4.0, true)
			var q := Rect2(a.hasta_px - Vector2.ONE * 6.0, Vector2.ONE * 12.0)
			overlay.draw_rect(q.grow(2.0), Color(0, 0, 0, 0.75))
			overlay.draw_rect(q, col)
			continue
		if nombre == "n":
			overlay.draw_dashed_line(a.desde_px, a.hasta_px, col, 2.0, 6.0)
			overlay.draw_circle(a.hasta_px, RADIO_BOLA_PX + 2.0, Color(0, 0, 0, 0.75))
			overlay.draw_circle(a.hasta_px, RADIO_BOLA_PX, col)
		else:
			# Contorno oscuro: se distinguen del gizmo de Godot y de la geometria.
			var dir: Vector2 = (a.hasta_px - a.desde_px).normalized()
			var lado := Vector2(-dir.y, dir.x) * 7.0
			var punta := PackedVector2Array([a.hasta_px + dir * 14.0, a.hasta_px + lado, a.hasta_px - lado])
			overlay.draw_line(a.desde_px, a.hasta_px, Color(0, 0, 0, 0.75), 7.0, true)
			overlay.draw_polyline(PackedVector2Array([punta[0], punta[1], punta[2], punta[0]]), Color(0, 0, 0, 0.75), 3.0, true)
			overlay.draw_line(a.desde_px, a.hasta_px, col, 4.0, true)
			overlay.draw_colored_polygon(punta, col)
	if modo != "escalar":
		overlay.draw_circle(camara.unproject_position(centro) * k, 6.0, Color(0, 0, 0, 0.75))
		overlay.draw_circle(camara.unproject_position(centro) * k, 4.0, Color.WHITE)
	if not con_textos:
		return
	var fuente := overlay.get_theme_default_font()
	if arrastrando():
		var txt := "%s %+.2f m" % ["extruir" if arrastre.asa == "n" else arrastre.asa.to_upper(), arrastre.d]
		if modo == "girar":
			txt = "giro %s %+.1f°" % [arrastre.asa.to_upper(), rad_to_deg(arrastre.d)]
		elif modo == "escalar":
			txt = "escala %s×%.2f" % ["" if arrastre.asa == "u" else arrastre.asa.to_upper() + " ", arrastre.d]
		if arrastre.error != "":
			txt += "  NO VALIDO: " + arrastre.error
		var col_t := Color(1, 0.45, 0.4) if arrastre.error != "" else Color.WHITE
		overlay.draw_string(fuente, camara.unproject_position(centro) * k + Vector2(14, -14), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, col_t)
		overlay.draw_string(fuente, Vector2(12, overlay.size.y - 14), "Suelta para aplicar · Esc o clic derecho cancela · Ctrl: sin rejilla", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1, 1, 1, 0.8))
	elif modo_elementos:
		var ayuda: String = {"mover": "Arrastra una flecha para mover" + (" · bola amarilla: extruir" if obj.has("normal") else ""),
			"girar": "Arrastra un anillo para girar (15° con rejilla)",
			"escalar": "Arrastra un eje para escalar · cuadro central: uniforme (derecha agranda)"}[modo]
		ayuda += " · W mover · E girar · R escalar"
		if obj.has("aviso"):
			ayuda += " · " + str(obj.aviso)
		overlay.draw_string(fuente, Vector2(12, overlay.size.y - 14), ayuda, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1, 1, 1, 0.7))


## Estado para diagnostico_ui: asas en coordenadas globales para poder
## arrastrarlas en pruebas con arrastrar_visor.
func diagnostico(camara: Camera3D, alto_px: float, modo_elementos: bool) -> Dictionary:
	var obj := objetivo(modo_elementos)
	var res := {"arrastrando": arrastrando(), "ultimo": ultimo, "objetivo": obj.get("tipo", ""), "modo": modo_de(obj), "asas": {}}
	if obj.is_empty() or camara == null:
		return res
	res["centro"] = [obj.centro.x, obj.centro.y, obj.centro.z]
	var lista := asas(obj, camara, alto_px)
	for nombre in lista:
		var a: Dictionary = lista[nombre]
		# Punto de agarre: a tres cuartos de la flecha (o la bola) y el eje.
		# Anillos: su punto mas alejado en pantalla; cuadro uniforme: el centro.
		var agarre: Vector3 = a.hasta if nombre == "n" or a.has("anillo_px") or nombre == "u" else a.desde.lerp(a.hasta, 0.75)
		res.asas[nombre] = {"agarre": [agarre.x, agarre.y, agarre.z], "eje": [a.eje.x, a.eje.y, a.eje.z]}
	return res
