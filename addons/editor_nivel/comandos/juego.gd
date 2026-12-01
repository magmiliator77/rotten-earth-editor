@tool
extends RefCounted
## Comandos de jugabilidad (H4): marcadores, navegacion y comprobacion.
##
## Alcance acotado a lo que el nivel 1 ya usa (pruebas/nivel_1/construir.gd y
## nivel.gd): Puntos/Inicio, Puntos/Tienda, Puntos/Zxx, Apariciones/Zxx y la
## region Navegacion. Con estos nombres una escena hecha con el editor la
## puede cargar el mismo nivel.gd sin cambios. Puertas de pago, armas de
## pared y el jefe no tienen todavia representacion en el nivel 1: no se
## inventan aqui (ver README, "Alcance de H4").

const Ids := preload("res://addons/editor_nivel/nucleo/ids.gd")
const Valores := preload("res://addons/editor_nivel/nucleo/valores.gd")

const GRUPO_PUNTOS := "Puntos"
const GRUPO_APARICIONES := "Apariciones"
const NOMBRE_NAVEGACION := "Navegacion"

const Enlaces := preload("res://addons/editor_nivel/comandos/enlaces.gd")
var _servicio: WeakRef
var s: Object:
	get:
		return _servicio.get_ref()


func _init(servicio) -> void:
	_servicio = weakref(servicio)


func registrar() -> void:
	s.registrar("crear_marcador", {
		"descripcion": "Coloca un marcador de juego con los nombres que usa el nivel 1: inicio (Puntos/Inicio), tienda (Puntos/Tienda), zona (Puntos/Zxx) o aparicion (Apariciones/Zxx). Si ya existe, lo mueve.",
		"args": {
			"tipo": {"tipo": "texto", "requerido": true, "enum": ["inicio", "tienda", "zona", "aparicion"]},
			"zona": {"tipo": "texto", "defecto": "", "descripcion": "Para zona y aparicion: '03' o 'Z03'."},
			"posicion": {"tipo": "vector3", "requerido": true, "descripcion": "Posicion global."},
		},
		"escribe": true,
	}, _crear_marcador)

	s.registrar("listar_marcadores", {
		"descripcion": "Marcadores de juego de la escena (Puntos y Apariciones) con su posicion global.",
	}, _listar_marcadores)

	s.registrar("hornear_navegacion", {
		"descripcion": "Hornea la malla de navegacion desde los colisionadores estaticos de toda la escena (piezas incluidas). Crea la region Navegacion si falta. Se puede deshacer.",
		"args": {
			"radio_agente": {"tipo": "numero", "defecto": 1.5},
			"altura_agente": {"tipo": "numero", "defecto": 3.75},
			"escalon": {"tipo": "numero", "defecto": 0.25, "descripcion": "agent_max_climb."},
			"pendiente_grados": {"tipo": "numero", "defecto": 46.0},
			"celda": {"tipo": "numero", "defecto": 0.25},
			"mascara_colision": {"tipo": "entero", "defecto": 4, "descripcion": "4 = capa 3, la del nivel 1 (excluye la cubierta)."},
			"limite_horneado": {"tipo": "objeto", "descripcion": "{posicion: [x,y,z], tamano: [x,y,z]} con listas de tres numeros finitos y tamano mayor que 0 en cada eje: solo se hornea la geometria dentro de esa caja. Sin el argumento se conserva el limite que ya tuviera la navegacion; {} lo quita."},
		},
		"escribe": true,
	}, _hornear)

	s.registrar("comprobar_nivel", {
		"descripcion": "Revision jugable sin ejecutar el juego: piezas validas y cerradas, inicio y marcadores sobre la navegacion, y apariciones alcanzables desde el inicio.",
		"args": {"tolerancia_altura": {"tipo": "numero", "defecto": 2.0, "descripcion": "Metros entre marcador y suelo navegable."}},
	}, _comprobar)

	s.registrar("jugar_escena", {
		"descripcion": "Ejecuta la escena abierta (o otra) en el juego, como F6 en el editor.",
		"args": {"ruta": {"tipo": "texto", "defecto": ""}},
		"requiere": ["jugar"],
		"en_lote": false,
	}, func(a, _tx): return s.contexto.jugar(str(a.ruta)))


func _raiz() -> Node:
	return s.contexto.raiz()


func _err(codigo: String, mensaje: String, extra: Dictionary = {}) -> Dictionary:
	var e := {"codigo": codigo, "mensaje": mensaje}
	e.merge(extra)
	return {"error": e}


func _grupo(nombre: String, tx) -> Node3D:
	var r := _raiz()
	var g := r.get_node_or_null(nombre) as Node3D
	if g == null:
		g = Node3D.new()
		g.name = nombre
		g.set_meta(Ids.META, Ids.nuevo())
		tx.crear_nodo(r, g, r)
		tx.anotar("creado", g, r)
	return g


func _crear_marcador(a: Dictionary, tx) -> Dictionary:
	var tipo := str(a.tipo)
	var nombre := ""
	var grupo_nombre := GRUPO_PUNTOS
	match tipo:
		"inicio": nombre = "Inicio"
		"tienda": nombre = "Tienda"
		"zona", "aparicion":
			var z := str(a.zona).trim_prefix("Z").trim_prefix("z")
			if not z.is_valid_int() or int(z) < 1 or int(z) > 99:
				return _err("valor_invalido", "zona debe ser un numero de 01 a 99 (p. ej. '03').")
			nombre = "Z%02d" % int(z)
			if tipo == "aparicion":
				grupo_nombre = GRUPO_APARICIONES
	var g := _grupo(grupo_nombre, tx)
	var pos := Valores.vector3(a.posicion)
	var local := g.global_transform.affine_inverse() * pos if g.is_inside_tree() else pos
	var m := g.get_node_or_null(nombre) as Node3D
	var creado := false
	if m == null:
		m = Marker3D.new()
		m.name = nombre
		m.set_meta(Ids.META, Ids.nuevo())
		m.position = local
		tx.crear_nodo(g, m, _raiz())
		tx.anotar("creado", m, _raiz(), {"marcador": tipo})
		creado = true
	else:
		tx.propiedad(m, "position", local)
		tx.anotar("modificado", m, _raiz(), {"campo": "transform", "marcador": tipo})
	return {"id": Ids.leer(m), "nombre": nombre, "ruta": Ids.ruta(m, _raiz()), "tipo": tipo, "creado": creado, "posicion_global": Valores.a_json(m.global_position if m.is_inside_tree() else pos)}


func _marcadores() -> Array:
	var lista := []
	var r := _raiz()
	for grupo in [GRUPO_PUNTOS, GRUPO_APARICIONES]:
		var g := r.get_node_or_null(grupo)
		if g == null:
			continue
		for m in g.get_children():
			if m is Node3D:
				var tipo := "zona"
				if grupo == GRUPO_APARICIONES:
					tipo = "aparicion"
				elif m.name == &"Inicio":
					tipo = "inicio"
				elif m.name == &"Tienda":
					tipo = "tienda"
				lista.append({"id": Ids.leer(m), "nombre": str(m.name), "grupo": grupo, "tipo": tipo, "nodo": m})
	var pila: Array[Node] = [r]
	while not pila.is_empty():
		var n: Node = pila.pop_back()
		if n.has_method("_es_aparicion_ree"):
			lista.append({"id": Ids.leer(n), "nombre": str(n.name), "grupo": "Enemigos", "tipo": "aparicion", "nodo": n})
		pila.append_array(n.get_children())
	return lista


func _listar_marcadores(_a: Dictionary, _tx) -> Dictionary:
	var lista := []
	for e in _marcadores():
		var m: Node3D = e.nodo
		e.erase("nodo")
		e["posicion_global"] = Valores.a_json(m.global_position)
		lista.append(e)
	return {"marcadores": lista, "total": lista.size()}


func _hornear(a: Dictionary, tx) -> Dictionary:
	var r := _raiz()
	# Toda la validacion va antes de crear o tocar nada: un error deja el mapa
	# y el historial como estaban.
	for k in ["radio_agente", "altura_agente", "celda", "escalon", "pendiente_grados"]:
		if not is_finite(float(a[k])):
			return _err("valor_invalido", "%s debe ser un numero finito." % k)
	for k in ["radio_agente", "altura_agente", "celda"]:
		if float(a[k]) <= 0.0:
			return _err("valor_invalido", "%s debe ser positivo." % k)
	var limite := _leer_limite(a.get("limite_horneado"))
	if limite.has("error"):
		return _err("valor_invalido", limite.error)
	var region := r.get_node_or_null(NOMBRE_NAVEGACION) as NavigationRegion3D
	var nav := NavigationMesh.new()
	nav.agent_radius = float(a.radio_agente)
	nav.agent_height = float(a.altura_agente)
	nav.agent_max_climb = float(a.escalon)
	nav.agent_max_slope = float(a.pendiente_grados)
	nav.cell_size = float(a.celda)
	nav.cell_height = float(a.celda) * 0.5
	nav.region_min_size = 3
	nav.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nav.geometry_collision_mask = int(a.mascara_colision)
	nav.geometry_source_geometry_mode = NavigationMesh.SOURCE_GEOMETRY_ROOT_NODE_CHILDREN
	# Limite de horneado: el nivel 1 lo usa para no crear rutas sobre las
	# coronas de los muros, bajo la cubierta. Rehornear desde la UI sin
	# indicarlo conserva el que hubiera (si no, se perderia sin avisar).
	if limite.has("caja"):
		nav.filter_baking_aabb = limite.caja
	elif limite.has("conservar") and region != null:
		var previa: NavigationMesh = region.navigation_mesh
		if previa != null and previa.filter_baking_aabb.has_volume():
			nav.filter_baking_aabb = previa.filter_baking_aabb
	var fuente := NavigationMeshSourceGeometryData3D.new()
	NavigationServer3D.parse_source_geometry_data(nav, fuente, r)
	if not fuente.has_data():
		return _err("sin_geometria", "No hay colisionadores estaticos en la capa %d para hornear." % int(a.mascara_colision))
	NavigationServer3D.bake_from_source_geometry_data(nav, fuente)
	if nav.get_polygon_count() == 0:
		return _err("navegacion_vacia", "El horneado no produjo poligonos: revisa radio y altura del agente frente al tamano del suelo.")
	# La region se crea solo cuando el horneado ya ha salido bien.
	if region == null:
		region = NavigationRegion3D.new()
		region.name = NOMBRE_NAVEGACION
		region.set_meta(Ids.META, Ids.nuevo())
		tx.crear_nodo(r, region, r)
		tx.anotar("creado", region, r)
	# El mapa de navegacion exige que la celda del mapa coincida con la de la
	# malla; si no, Godot avisa y descarta la region. Despues de crear la
	# region: antes de eso no hay mapa al que pedirselo.
	NavigationServer3D.map_set_cell_size(region.get_navigation_map(), nav.cell_size)
	NavigationServer3D.map_set_cell_height(region.get_navigation_map(), nav.cell_height)
	tx.propiedad(region, "navigation_mesh", nav)
	tx.anotar("modificado", region, r, {"campo": "navigation_mesh"})
	var r_nav := {"id": Ids.leer(region), "vertices": nav.get_vertices().size(), "poligonos": nav.get_polygon_count()}
	if nav.filter_baking_aabb.has_volume():
		var f := nav.filter_baking_aabb
		r_nav["limite_horneado"] = {"posicion": [f.position.x, f.position.y, f.position.z], "tamano": [f.size.x, f.size.y, f.size.z]}
	return r_nav


## limite_horneado del comando -> {conservar}, {quitar}, {caja} o {error}.
## Solo arrays explicitos de tres numeros finitos; tamano estrictamente
## positivo (no se aplica abs(): un tamano negativo es un error del autor).
static func _leer_limite(limite: Variant) -> Dictionary:
	if limite == null:
		return {"conservar": true}
	if not limite is Dictionary:
		return {"error": "limite_horneado debe ser un objeto {posicion: [x,y,z], tamano: [x,y,z]} o {}."}
	if limite.is_empty():
		return {"quitar": true}
	for k in limite:
		if not str(k) in ["posicion", "tamano"]:
			return {"error": "limite_horneado: campo desconocido '%s'." % str(k)}
	var valores := {}
	for k in ["posicion", "tamano"]:
		var v: Variant = limite.get(k)
		if not v is Array or v.size() != 3:
			return {"error": "limite_horneado.%s debe ser una lista [x, y, z]." % k}
		for x in v:
			if not (x is int or x is float) or not is_finite(float(x)):
				return {"error": "limite_horneado.%s debe tener tres numeros finitos." % k}
		valores[k] = Vector3(float(v[0]), float(v[1]), float(v[2]))
	var tam: Vector3 = valores.tamano
	if tam.x <= 0.0 or tam.y <= 0.0 or tam.z <= 0.0:
		return {"error": "limite_horneado.tamano debe ser positivo en los tres ejes."}
	return {"caja": AABB(valores.posicion, tam)}


## Grafo de poligonos de la malla de navegacion (vecinos por arista
## compartida). Se calcula aqui, sin NavigationServer: el servidor solo
## sincroniza el mapa en el siguiente fotograma de fisica y la comprobacion
## debe dar lo mismo en el editor y sin interfaz.
func _grafo(nav: NavigationMesh, base: Transform3D) -> Dictionary:
	var verts := nav.get_vertices()
	var mundo := PackedVector3Array()
	for v in verts:
		mundo.append(base * v)
	var polis := []
	var por_arista := {}
	for i in nav.get_polygon_count():
		var p := nav.get_polygon(i)
		polis.append(p)
		for k in p.size():
			var x := p[k]
			var y := p[(k + 1) % p.size()]
			var clave := Vector2i(mini(x, y), maxi(x, y))
			if not por_arista.has(clave):
				por_arista[clave] = []
			por_arista[clave].append(i)
	var vecinos := []
	vecinos.resize(polis.size())
	for i in polis.size():
		vecinos[i] = []
	for clave in por_arista:
		var l: Array = por_arista[clave]
		for i in l:
			for j in l:
				if i != j and not j in vecinos[i]:
					vecinos[i].append(j)
	# Componentes conexas.
	var comp := []
	comp.resize(polis.size())
	comp.fill(-1)
	var n_comp := 0
	for i in polis.size():
		if comp[i] >= 0:
			continue
		var pila := [i]
		comp[i] = n_comp
		while not pila.is_empty():
			var c: int = pila.pop_back()
			for j in vecinos[c]:
				if comp[j] < 0:
					comp[j] = n_comp
					pila.append(j)
		n_comp += 1
	return {"vertices": mundo, "poligonos": polis, "componente": comp, "componentes": n_comp}


## Poligono bajo el punto (contiene su proyeccion XZ y esta a menos de
## `tolerancia` en altura). Devuelve [indice, distancia_vertical] o [-1, INF].
func _poligono_bajo(g: Dictionary, p: Vector3, tolerancia: float) -> Array:
	var mejor := -1
	var dmin := INF
	for i in g.poligonos.size():
		var poli: PackedInt32Array = g.poligonos[i]
		var plano := PackedVector2Array()
		var y := 0.0
		for k in poli:
			var v: Vector3 = g.vertices[k]
			plano.append(Vector2(v.x, v.z))
			y += v.y
		if not Geometry2D.is_point_in_polygon(Vector2(p.x, p.z), plano):
			continue
		y /= poli.size()
		var dy := absf(p.y - y)
		if dy <= tolerancia and dy < dmin:
			dmin = dy
			mejor = i
	return [mejor, dmin]


func _comprobar(a: Dictionary, _tx) -> Dictionary:
	var r := _raiz()
	if r == null:
		return _err("sin_escena", "No hay escena abierta.")
	var problemas := []
	var piezas := {"total": 0, "invalidas": [], "mallas_sueltas": 0, "ocultos": []}
	_revisar_piezas(r, piezas)
	# Arquitectura sin volumen cerrado = nivel no valido (regla del 26/11).
	for n in piezas.invalidas:
		problemas.append("Pieza invalida o sin volumen cerrado: %s" % n)
	# Ocultar con REE se guarda (como el ojo del arbol de escena), asi que una
	# pieza oculta tambien faltaria al jugar: no se da el nivel por bueno.
	# Vertices enlazados separados o rotos por ediciones fuera de REE.
	var enl: Dictionary = Enlaces.diagnosticar(s)
	for f in enl.separados:
		problemas.append("Enlace de vertice separado %.3f m: %s.v%d - %s.v%d (reparar_enlaces)." % [f.separacion, f.nombre, f.vertice, f.nombre_otra, f.vertice_otra])
	for f in enl.rotos:
		problemas.append("Enlace de vertice roto: %s.v%d -> %s.v%d (reparar_enlaces)." % [f.nombre, f.vertice, f.otra, f.vertice_otra])
	if not piezas.ocultos.is_empty():
		problemas.append("Hay nodos ocultos con REE (%s): usa mostrar_todo antes de jugar." % ", ".join(piezas.ocultos))
	var marcadores := _marcadores()
	var inicio: Variant = null
	for e in marcadores:
		if e.tipo == "inicio":
			inicio = e
	if inicio == null:
		problemas.append("Falta el marcador de inicio (crear_marcador tipo=inicio).")
	if not marcadores.any(func(e): return e.tipo == "aparicion"):
		problemas.append("No hay apariciones: las oleadas no tendrian de donde salir.")
	var region := r.get_node_or_null(NOMBRE_NAVEGACION) as NavigationRegion3D
	var informe := []
	var nav_info := {"existe": region != null, "poligonos": 0, "componentes": 0}
	if region == null or region.navigation_mesh == null or region.navigation_mesh.get_polygon_count() == 0:
		problemas.append("No hay navegacion horneada (hornear_navegacion).")
	else:
		var g := _grafo(region.navigation_mesh, region.global_transform)
		nav_info.poligonos = g.poligonos.size()
		nav_info.componentes = g.componentes
		var comp_inicio := -1
		if inicio != null:
			var pi := _poligono_bajo(g, inicio.nodo.global_position, float(a.tolerancia_altura))
			if pi[0] < 0:
				problemas.append("El inicio no esta sobre suelo navegable.")
			else:
				comp_inicio = g.componente[pi[0]]
		for e in marcadores:
			var m: Node3D = e.nodo
			var pm := _poligono_bajo(g, m.global_position, float(a.tolerancia_altura))
			var en_nav: bool = pm[0] >= 0
			var alcanzable: bool = en_nav and comp_inicio >= 0 and g.componente[pm[0]] == comp_inicio
			informe.append({"nombre": "%s/%s" % [e.grupo, e.nombre], "tipo": e.tipo, "en_navegacion": en_nav, "alcanzable_desde_inicio": alcanzable, "distancia_vertical": pm[1] if en_nav else null})
			if e.tipo == "aparicion":
				if not en_nav:
					problemas.append("La aparicion %s no esta sobre suelo navegable." % e.nombre)
				elif comp_inicio >= 0 and not alcanzable:
					problemas.append("Desde la aparicion %s no se llega al inicio: esos enemigos no alcanzarian al jugador." % e.nombre)
	return {"correcto": problemas.is_empty(), "problemas": problemas, "piezas": piezas, "navegacion": nav_info, "marcadores": informe}


func _revisar_piezas(n: Node, info: Dictionary) -> void:
	if n is MeshInstance3D or n is CSGShape3D:
		# Geometria que no es pieza (referencias, atrezo): no se certifica su volumen.
		info.mallas_sueltas += 1
	if n.has_meta(&"ree_oculto"):
		info.ocultos.append(str(n.name))
	if n.has_method("_es_pieza_roca"):
		info.total += 1
		if n.datos == null:
			info.invalidas.append("%s (sin datos)" % n.name)
		var v: Dictionary = n.ultima_validacion
		if not v.get("errores", []).is_empty():
			info.invalidas.append("%s (%s)" % [n.name, v.errores[0].mensaje])

	for h in n.get_children():
		if h.owner == _raiz():
			_revisar_piezas(h, info)
