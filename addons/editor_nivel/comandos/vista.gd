@tool
extends RefCounted
## Espacio de trabajo REE (hito R2): rejilla, dibujo de contornos, ocultar y
## aislar, y vista del editor (planta/alzado, alambre, enfocar).
##
## El contorno equivale al Draw Shape Mode de Turok (Ctrl+D en vista
## ortografica, p. 23), pero crea una pieza solida (prisma) y no un sector:
## en REE la geometria ya es la colision. El orden de los puntos no importa
## (en Turok tenia que ser horario): crear_pieza corrige la orientacion.

const Ids := preload("res://addons/editor_nivel/nucleo/ids.gd")
const META_OCULTO := &"ree_oculto"

var _servicio: WeakRef
var s: Object:
	get:
		return _servicio.get_ref()


func _init(servicio) -> void:
	_servicio = weakref(servicio)


func registrar() -> void:
	s.registrar("modo_manipulador", {
		"descripcion": "Que hace el manipulador REE del visor con los vertices o caras elegidos: mover (flechas X/Y/Z y bola de extruir), girar (anillos X/Y/Z alrededor del centro, pasos de 15 grados con rejilla) o escalar (ejes X/Y/Z y cuadrado central uniforme, pasos de 0,1 con rejilla). En el visor: W, E y R en modo elementos. Al soltar se aplica un unico mover_vertices (enlaces y validacion incluidos). Sin argumentos devuelve el estado.",
		"args": {"modo": {"tipo": "texto", "enum": ["mover", "girar", "escalar"]}},
		"en_lote": false,
	}, _modo_manipulador)
	s.registrar("rejilla", {
		"descripcion": "Rejilla REE: si esta activa, los puntos de contorno y ajustar_a_rejilla usan este paso. Sin argumentos devuelve el estado.",
		"args": {"activa": {"tipo": "booleano"}, "paso": {"tipo": "numero"}},
		"en_lote": false,
	}, _rejilla)
	s.registrar("contorno", {
		"descripcion": "Dibujo de contorno (como Draw Shape de Turok): empezar (altura de la base y de la pieza), punto ([x, y, z]; se proyecta al plano de la base y a la rejilla), cerrar (crea una pieza prisma con esa planta, o con crear=zona una zona prismatica de tipo tipo_zona y alto = altura) o cancelar. En el visor: tecla C (dibujar), clic = punto, Intro o clic en el primer punto = cerrar, Esc = cancelar.",
		"args": {
			"accion": {"tipo": "texto", "requerido": true, "enum": ["empezar", "punto", "cerrar", "cancelar", "estado"]},
			"punto": {"tipo": "vector3"},
			"base": {"tipo": "numero", "defecto": 0.0},
			"altura": {"tipo": "numero", "defecto": 3.0},
			"nombre": {"tipo": "texto", "defecto": ""},
			"etapa": {"tipo": "texto", "defecto": "blockout", "enum": ["blockout", "simple", "detallada"]},
			"crear": {"tipo": "texto", "defecto": "pieza", "enum": ["pieza", "zona"], "descripcion": "Que crea al cerrar."},
			"tipo_zona": {"tipo": "texto", "defecto": "evento", "descripcion": "Tipo de la zona si crear=zona."},
		},
		"escribe": true,
		"en_lote": false,
	}, _contorno)
	s.registrar("ocultar_nodos", {
		"descripcion": "Oculta nodos (visible=false, se puede deshacer y se guarda como el ojo del arbol de escena). Los marca para que mostrar_todo los recupere. Vacio = seleccion del editor.",
		"args": {"nodos": {"tipo": "lista", "defecto": []}},
		"escribe": true,
	}, _ocultar)
	s.registrar("aislar_nodos", {
		"descripcion": "Oculta todas las piezas y nodos de primer nivel que no contienen a los indicados (Vacio = seleccion). mostrar_todo lo deshace.",
		"args": {"nodos": {"tipo": "lista", "defecto": []}},
		"escribe": true,
	}, _aislar)
	s.registrar("mostrar_todo", {
		"descripcion": "Vuelve a mostrar lo que ocultaron ocultar_nodos y aislar_nodos.",
		"args": {},
		"escribe": true,
	}, _mostrar)
	s.registrar("vista", {
		"descripcion": "Vista del visor 3D del editor: planta, frente, lateral, perspectiva, enfocar (la seleccion) y alambre (true/false), en el visor indicado (0-3). visores cambia la distribucion (1, 2, 2_alt, 3, 3_alt o 4 visores, menu Vista de Godot). Usa las mismas entradas de menu que los atajos de Godot (teclado numerico 7/1/3/5, F, Ctrl+1..4), por eso el usuario puede hacer lo mismo a mano.",
		"args": {"modo": {"tipo": "texto", "enum": ["planta", "frente", "lateral", "perspectiva", "enfocar"]}, "alambre": {"tipo": "booleano"}, "visor": {"tipo": "entero", "defecto": 0}, "visores": {"tipo": "texto", "enum": ["1", "2", "2_alt", "3", "3_alt", "4"]}},
		"en_lote": false,
		"requiere": ["editor_abierto", "render"],
	}, _vista)


func _raiz() -> Node:
	return s.contexto.raiz()


func _err(codigo: String, mensaje: String, extra: Dictionary = {}) -> Dictionary:
	var e := {"codigo": codigo, "mensaje": mensaje}
	e.merge(extra)
	return {"error": e}


# --- rejilla y contorno -------------------------------------------------------

func _modo_manipulador(a: Dictionary, _tx) -> Dictionary:
	if a.get("modo") != null:
		s.manipulacion.modo = str(a.modo)
	return s.manipulacion.duplicate()


func _rejilla(a: Dictionary, _tx) -> Dictionary:
	if a.get("activa") != null:
		s.rejilla.activa = bool(a.activa)
	if a.get("paso") != null:
		if float(a.paso) <= 0.0:
			return _err("valor_invalido", "El paso debe ser positivo.")
		s.rejilla.paso = float(a.paso)
	return s.rejilla.duplicate()


func _ajustar(p: Vector3) -> Vector3:
	if s.rejilla.activa:
		var paso: float = s.rejilla.paso
		return Vector3(snappedf(p.x, paso), p.y, snappedf(p.z, paso))
	return p


func _contorno(a: Dictionary, tx) -> Dictionary:
	var c: Dictionary = s.contorno
	match str(a.accion):
		"empezar":
			if float(a.altura) <= 0.0:
				return _err("valor_invalido", "La altura debe ser positiva.")
			s.contorno = {"activo": true, "puntos": [], "base": float(a.base), "altura": float(a.altura), "nombre": str(a.nombre), "etapa": str(a.etapa), "crear": str(a.crear), "tipo_zona": str(a.tipo_zona)}
		"punto":
			if not c.get("activo", false):
				return _err("sin_contorno", "Empieza un contorno antes (contorno accion=empezar o tecla C).")
			if a.get("punto") == null:
				return _err("valor_invalido", "Falta punto [x, y, z].")
			var p := _ajustar(Vector3(a.punto[0], c.base, a.punto[2]))
			var pts: Array = c.puntos
			if pts.size() >= 3 and p.distance_to(pts[0]) < maxf(s.rejilla.paso * 0.5, 0.05):
				return await _contorno({"accion": "cerrar"}, tx)
			if not pts.is_empty() and p.distance_to(pts[-1]) < 1e-4:
				return _err("punto_repetido", "El punto coincide con el anterior.")
			pts.append(p)
		"cerrar":
			if not c.get("activo", false):
				return _err("sin_contorno", "No hay contorno en curso en esta escena.")
			if c.puntos.size() < 3:
				return _err("pocos_puntos", "Un contorno necesita al menos 3 puntos.")
			var origen: Vector3 = c.puntos[0]
			var planta := []
			for p in c.puntos:
				planta.append([p.x - origen.x, p.z - origen.z])
			if c.get("crear", "pieza") == "zona":
				# Mismo comando que la API: valida el contorno (autocruces...) y
				# si falla el dibujo sigue abierto para corregirlo o cancelarlo.
				var rz: Dictionary = await s._ejecutar_uno("crear_zona", {
					"tipo": c.tipo_zona, "contorno": planta, "alto": c.altura,
					"posicion": [origen.x, c.base, origen.z], "nombre": c.nombre,
				}, tx)
				if not rz.ok:
					return {"error": rz.errores[0]}
				s.contorno = {}
				_actualizar_vista_previa()
				return {"cerrado": true, "zona": rz.resultado}
			var r: Dictionary = await s._ejecutar_uno("crear_pieza", {
				"forma": "poligono", "puntos": planta, "altura": c.altura,
				"posicion": [origen.x, c.base, origen.z],
				"nombre": c.nombre if c.nombre != "" else "Contorno", "etapa": c.etapa,
			}, tx)
			if not r.ok:
				return {"error": r.errores[0]}
			s.contorno = {}
			_actualizar_vista_previa()
			return {"cerrado": true, "pieza": r.resultado}
		"cancelar":
			s.contorno = {}
	_actualizar_vista_previa()
	return _estado_contorno()


func _estado_contorno() -> Dictionary:
	var c: Dictionary = s.contorno
	return {"activo": c.get("activo", false), "puntos": c.get("puntos", []).map(func(p): return [p.x, p.y, p.z]), "base": c.get("base", 0.0), "altura": c.get("altura", 0.0)}


## Linea del contorno en curso dentro de la escena editada, como hijo
## derivado: no se guarda ni sale en consultar_escena.
func _actualizar_vista_previa() -> void:
	var raiz := _raiz()
	if raiz == null:
		return
	var previa: MeshInstance3D = raiz.get_node_or_null("_ContornoREE")
	var pts: Array = s.contorno.get("puntos", [])
	if pts.is_empty():
		if previa != null:
			raiz.remove_child(previa)
			previa.queue_free()
		return
	if previa == null:
		previa = MeshInstance3D.new()
		previa.name = "_ContornoREE"
		previa.set_meta(&"editor_nivel_derivado", "contorno")
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(1, 0.45, 0.05)
		mat.no_depth_test = true
		previa.material_override = mat
		raiz.add_child(previa)
	var im := ImmediateMesh.new()
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	for i in pts.size():
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[(i + 1) % pts.size()] if pts.size() > 2 or i + 1 < pts.size() else pts[i]
		im.surface_add_vertex(a)
		im.surface_add_vertex(b)
		im.surface_add_vertex(a)
		im.surface_add_vertex(a + Vector3.UP * float(s.contorno.altura))
	im.surface_end()
	previa.mesh = im
	previa.global_transform = Transform3D.IDENTITY


# --- ocultar y aislar ----------------------------------------------------------

func _nodos(refs: Array) -> Variant:
	var lista := []
	if refs.is_empty():
		for n in s.contexto.seleccion():
			lista.append(n)
	for r in refs:
		var n: Node = s.indice.resolver(_raiz(), r)
		if n == null:
			return _err("nodo_no_encontrado", "No hay nodo para %s." % JSON.stringify(r))
		lista.append(n)
	if lista.is_empty():
		return _err("sin_seleccion", "No hay nodos (selecciona alguno o pasalos en nodos).")
	return lista


func _ocultar_uno(n: Node, tx) -> bool:
	if not (n is Node3D) or not n.visible or n == _raiz():
		return false
	tx.propiedad(n, "visible", false)
	tx.meta(n, META_OCULTO, true)
	return true


func _ocultar(a: Dictionary, tx) -> Dictionary:
	var lista: Variant = _nodos(a.nodos)
	if lista is Dictionary:
		return lista
	var ocultos := []
	for n in lista:
		if _ocultar_uno(n, tx):
			ocultos.append(Ids.leer(n))
	return {"ocultos": ocultos}


func _aislar(a: Dictionary, tx) -> Dictionary:
	var lista: Variant = _nodos(a.nodos)
	if lista is Dictionary:
		return lista
	var ocultos := []
	for h in _raiz().get_children():
		if h.has_meta(&"editor_nivel_derivado"):
			continue
		var contiene := false
		for n in lista:
			if n == h or h.is_ancestor_of(n):
				contiene = true
		if contiene:
			# Dentro de un grupo que contiene la seleccion, se aisla un nivel mas.
			for nieto in h.get_children():
				var dentro := false
				for n in lista:
					if n == nieto or nieto.is_ancestor_of(n) or n.is_ancestor_of(nieto):
						dentro = true
				if not dentro and nieto.get_parent() != null and not lista.has(h) and _ocultar_uno(nieto, tx):
					ocultos.append(Ids.leer(nieto))
		elif _ocultar_uno(h, tx):
			ocultos.append(Ids.leer(h))
	return {"ocultos": ocultos}


func _mostrar(_a: Dictionary, tx) -> Dictionary:
	var mostrados := []
	var pila: Array = [_raiz()]
	while not pila.is_empty():
		var n: Node = pila.pop_back()
		if n.has_meta(META_OCULTO):
			tx.propiedad(n, "visible", true)
			tx.meta(n, META_OCULTO, null)
			mostrados.append(Ids.leer(n))
		for h in n.get_children():
			if not h.has_meta(&"editor_nivel_derivado"):
				pila.append(h)
	return {"mostrados": mostrados}


# --- vista del editor ------------------------------------------------------

## Entradas del menu de vista del propio visor 3D, reconocidas por el nombre
## de su atajo, que Godot guarda sin traducir (el texto del menu si cambia con
## el idioma del editor). Comprobado en 4.7.2.
const ATAJOS_VISTA := {
	"planta": ["Top View"],
	"frente": ["Front View"],
	"lateral": ["Right View"],
	"perspectiva": ["Switch Perspective/Orthogonal View"],
	"enfocar": ["Focus Selection"],
}
## Distribucion de visores: menu Vista del editor 3D (no del visor).
const ATAJOS_VISORES := {
	"1": ["1 Viewport"],
	"2": ["2 Viewports"],
	"2_alt": ["2 Viewports (Alt)"],
	"3": ["3 Viewports"],
	"3_alt": ["3 Viewports (Alt)"],
	"4": ["4 Viewports"],
}


## Se activa la entrada del menu de vista del visor en vez de simular la
## tecla: asi la API no mueve el cursor del usuario ni depende de donde este.
func _vista(a: Dictionary, _tx) -> Dictionary:
	var ei: Object = Engine.get_singleton(&"EditorInterface")
	if a.get("visores") != null:
		# El menu de distribucion cuelga del editor 3D, antecesor de los visores.
		var editor3d: Node = ei.get_editor_viewport_3d(0)
		while editor3d != null and editor3d.get_class() != "Node3DEditor":
			editor3d = editor3d.get_parent()
		var entrada := _entrada_menu_en(editor3d, ATAJOS_VISORES[str(a.visores)]) if editor3d != null else {}
		if entrada.is_empty():
			return _err("no_disponible", "No se encontro la distribucion '%s' en el menu Vista del editor 3D." % a.visores, {"atajos_menu": _atajos_en(editor3d) if editor3d != null else []})
		entrada.menu.id_pressed.emit(entrada.id)
		# Los visores nuevos toman tamano en el siguiente frame.
		await ei.get_base_control().get_tree().process_frame
		await ei.get_base_control().get_tree().process_frame
	var i_visor := int(a.get("visor", 0))
	var vp: SubViewport = ei.get_editor_viewport_3d(i_visor) if i_visor >= 0 and i_visor < 4 else null
	if vp == null or not (vp.get_parent() as Control).is_visible_in_tree():
		return _err("visor_no_visible", "El visor 3D %d no esta visible con la distribucion actual." % i_visor)
	if a.get("alambre") != null:
		vp.debug_draw = Viewport.DEBUG_DRAW_WIREFRAME if bool(a.alambre) else Viewport.DEBUG_DRAW_DISABLED
	if a.get("modo") != null:
		var modo := str(a.modo)
		var camara := vp.get_camera_3d()
		var ya_perspectiva: bool = modo == "perspectiva" and camara.projection == Camera3D.PROJECTION_PERSPECTIVE
		if not ya_perspectiva:
			var entrada := _entrada_menu(vp, ATAJOS_VISTA[modo])
			if entrada.is_empty():
				return _err("no_disponible", "No se encontro la opcion '%s' en el menu de vista del visor 3D de esta version de Godot." % modo, {"atajos_menu": _atajos_menu(vp)})
			entrada.menu.id_pressed.emit(entrada.id)
	return {"alambre": vp.debug_draw == Viewport.DEBUG_DRAW_WIREFRAME, "modo": a.get("modo"), "visor": i_visor, "visores": a.get("visores")}


func _entrada_menu(vp: SubViewport, nombres: Array) -> Dictionary:
	# El visor (Node3DEditorViewport) es el padre del contenedor del SubViewport.
	return _entrada_menu_en(vp.get_parent().get_parent(), nombres)


func _entrada_menu_en(raiz_menu: Node, nombres: Array) -> Dictionary:
	var pila: Array = [raiz_menu]
	while not pila.is_empty():
		var n: Node = pila.pop_back()
		if n is PopupMenu:
			for i in n.item_count:
				var atajo: Shortcut = n.get_item_shortcut(i)
				if atajo != null and atajo.resource_name in nombres:
					return {"menu": n, "id": n.get_item_id(i)}
		for h in n.get_children(true):
			pila.append(h)
	return {}


func _atajos_menu(vp: SubViewport) -> Array:
	return _atajos_en(vp.get_parent().get_parent())


func _atajos_en(raiz_menu: Node) -> Array:
	var nombres := []
	var pila: Array = [raiz_menu]
	while not pila.is_empty():
		var n: Node = pila.pop_back()
		if n is PopupMenu:
			for i in n.item_count:
				var atajo: Shortcut = n.get_item_shortcut(i)
				if atajo != null:
					nombres.append(atajo.resource_name)
		for h in n.get_children(true):
			pila.append(h)
	return nombres
