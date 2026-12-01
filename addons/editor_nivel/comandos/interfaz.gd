@tool
extends RefCounted
## Comandos de la interfaz real del editor. Se registran en todos los modos
## (mismo catalogo para la IA) y el servicio los rechaza sin editor con
## ventana por sus capacidades requeridas.
##
## diagnostico_ui mide donde quedan el dock y el visor 3D en la ventana (el
## panel llego a empujar el editor fuera de una pantalla de 816 px).
## clic_visor envia un clic sintetico a la ventana del editor sobre una cara
## de la pieza: recorre la misma ruta que el raton (gui_input del visor ->
## _forward_3d_gui_input -> panel), pero es una prueba programatica; no
## sustituye a la prueba con raton fisico.

const Relaciones := preload("res://addons/editor_nivel/ui/relaciones.gd")
const Ids := preload("res://addons/editor_nivel/nucleo/ids.gd")
const Visores := preload("res://addons/editor_nivel/ui/visores.gd")

const REQUIERE := ["editor_abierto", "render"]

var _servicio: WeakRef
var s: Object:
	get:
		return _servicio.get_ref()


func _init(servicio) -> void:
	_servicio = weakref(servicio)


func registrar() -> void:
	s.registrar("diagnostico_ui", {
		"descripcion": "Rectangulos en pantalla del panel Editor nivel, su zona visible, el visor 3D y la ventana. Sirve para comprobar que el panel cabe y se ve. Con ruta_salida guarda una captura PNG de la ventana entera del editor.",
		"args": {"ruta_salida": {"tipo": "texto", "defecto": ""}, "visor": {"tipo": "entero", "defecto": 0, "descripcion": "Indice del visor 3D (0-3) con la vista de 2, 3 o 4 visores; ver diagnostico_ui.visores."}},
		"en_lote": false,
		"requiere": REQUIERE,
	}, _diagnostico_ui)
	s.registrar("tecla_visor", {
		"descripcion": "Pulsacion sintetica de una tecla (p. ej. 'J', 'Ctrl+J', 'Ctrl+Z', 'Escape') en la ventana del editor, que llega al visor 3D si tiene el foco (tras un clic_visor). Prueba los atajos por la misma ruta que el teclado; no sustituye a la prueba con teclado fisico.",
		"args": {"tecla": {"tipo": "texto", "requerido": true}, "visor": {"tipo": "entero", "defecto": 0, "descripcion": "Indice del visor 3D (0-3) con la vista de 2, 3 o 4 visores; ver diagnostico_ui.visores."}},
		"en_lote": false,
		"requiere": REQUIERE,
	}, _tecla_visor)
	s.registrar("arrastrar_visor", {
		"descripcion": "Solo pruebas: arrastre sintetico con el boton izquierdo en el visor 3D, desde la proyeccion de un punto global (mas un desfase en pixeles) y desplazandose px. Sirve para comprobar el gizmo nativo de Godot (que no pasa por el bus).",
		"args": {"desde": {"tipo": "vector3", "requerido": true}, "desfase": {"tipo": "lista", "defecto": [0, 0]}, "px": {"tipo": "lista", "defecto": [0, 0]}, "hasta": {"tipo": "vector3", "descripcion": "Si se da, el arrastre termina en la proyeccion de este punto global (px se ignora)."}, "pasos": {"tipo": "entero", "defecto": 8}, "fase": {"tipo": "texto", "defecto": "completo", "enum": ["completo", "pulsar", "soltar"], "descripcion": "pulsar: pulsa y mueve sin soltar (para probar Esc); soltar: solo suelta el boton en el punto final."}, "visor": {"tipo": "entero", "defecto": 0, "descripcion": "Indice del visor 3D (0-3) con la vista de 2, 3 o 4 visores; ver diagnostico_ui.visores."}, "visor_hasta": {"tipo": "entero", "defecto": -1, "descripcion": "Visor donde se proyecta 'hasta' (por defecto el mismo): sirve para probar un arrastre que cruza a otro visor."}},
		"en_lote": false,
		"requiere": REQUIERE,
	}, _arrastrar_visor)
	s.registrar("editar_nativo", {
		"descripcion": "Solo pruebas: cambia una propiedad como lo hace el Inspector de Godot (accion propia en el historial del editor, fuera del bus REE). Sirve para comprobar que REE detecta ediciones nativas.",
		"args": {"nodo": {"tipo": "nodo", "requerido": true}, "propiedad": {"tipo": "texto", "requerido": true}, "valor": {"tipo": "lista", "requerido": true}},
		"en_lote": false,
		"requiere": REQUIERE,
	}, _editar_nativo)
	s.registrar("clic_visor", {
		"descripcion": "Clic sintetico en la ventana del editor sobre una cara (en su centro) o junto a un vertice de una pieza (por defecto la seleccionada). Requiere modo elementos, una PiezaRoca seleccionada en el editor y que el punto se vea en el visor 3D. El clic se envia al terminar el comando (el bus atiende un comando a la vez y la eleccion entra como seleccionar_elementos): consulta estado.elementos despues.",
		"args": {"nodo": {"tipo": "nodo"}, "cara": {"tipo": "entero"}, "vertice": {"tipo": "entero"}, "punto": {"tipo": "vector3", "descripcion": "Punto global donde hacer clic (p. ej. para dibujar un contorno); no necesita pieza ni modo elementos."}, "anadir": {"tipo": "booleano", "defecto": false}, "visor": {"tipo": "entero", "defecto": 0, "descripcion": "Indice del visor 3D (0-3) con la vista de 2, 3 o 4 visores; ver diagnostico_ui.visores."}},
		"en_lote": false,
		"requiere": REQUIERE,
	}, _clic_visor)


## Por Engine y no por nombre: el script tambien se carga sin editor.
func _ei() -> Object:
	return Engine.get_singleton(&"EditorInterface")


## Visor pedido por la API, o un error si no esta visible con la distribucion
## actual (p. ej. visor 2 con la vista de 2 visores).
func _visor_pedido(a: Dictionary) -> Dictionary:
	var d := Visores.datos(int(a.get("visor", 0)))
	if d.is_empty():
		return _err("visor_no_visible", "El visor 3D %d no esta visible. Visibles: %s." % [int(a.get("visor", 0)), Visores.visibles().map(func(x): return x.indice)])
	return d


func _rect(c: Control) -> Array:
	var r := c.get_global_rect()
	return [r.position.x, r.position.y, r.size.x, r.size.y]


func _diagnostico_ui(a: Dictionary, _tx) -> Dictionary:
	var panel: Control = s.contexto.plugin.panel
	var dock: Control = s.contexto.plugin.dock
	var ventana: Window = _ei().get_base_control().get_window()
	var d := _visor_pedido(a)
	if d.has("error"):
		return d
	var vp: SubViewport = d.vp
	var contenedor: Control = d.contenedor
	var visible_rect: Rect2 = panel.get_global_rect().intersection(Rect2(Vector2.ZERO, Vector2(ventana.size)))
	var desplazamiento: ScrollContainer = panel.get_node_or_null("Desplazamiento")
	var camara: Camera3D = vp.get_camera_3d()
	if str(a.ruta_salida) != "":
		var img: Image = ventana.get_texture().get_image()
		var err: Error = img.save_png(str(a.ruta_salida))
		if err != OK:
			return _err("no_guardado", "No se pudo guardar %s: %s" % [a.ruta_salida, error_string(err)])
	return {
		"visor_indice": d.indice,
		# Todos los visores visibles: con 2 o 4, cada uno con su camara.
		"visores": Visores.visibles().map(func(x): return {"indice": x.indice, "rect": Visores.rect(x), "ortogonal": x.camara.projection == Camera3D.PROJECTION_ORTHOGONAL, "posicion": _v(x.camara.global_position), "delante": _v(-x.camara.global_basis.z)}),
		"camara_visor": {"posicion": _v(camara.global_position), "delante": _v(-camara.global_basis.z)} if camara != null else {},
		"ventana": [ventana.size.x, ventana.size.y],
		"modo_ventana": ventana.mode,
		"panel": _rect(panel),
		"visor": s.contexto.plugin.diag_visor.duplicate(),
		"aviso_enlaces": s.contexto.plugin.barra._aviso.text if s.contexto.plugin.barra != null and s.contexto.plugin.barra._aviso.visible else "",
		"visor_rect": _rect(contenedor),
		# Piezas con el candado temporal que oculta el gizmo nativo en modo elementos.
		# Lineas emisor -> destino que dibuja el visor para la seleccion (R4).
		"relaciones": Relaciones.lineas(s.contexto.seleccion(), s.contexto.raiz()).map(func(l): return l.texto),
		"candado_temporal": s.contexto.plugin.candado.puestos().map(func(n): return str(n.name)),
		"manipulador": s.contexto.plugin.manipulador.diagnostico(camara, vp.size.y if vp != null else 1.0, panel.modo_elementos) if s.contexto.plugin.manipulador != null else {},
		"barra": _rect(s.contexto.plugin.barra) if s.contexto.plugin.barra != null else [],
		"raton": [ventana.get_mouse_position().x, ventana.get_mouse_position().y],
		"ortogonal": camara != null and camara.projection == Camera3D.PROJECTION_ORTHOGONAL,
		"dock": _rect(dock) if dock != null else [],
		"dock_clase": dock.get_class() if dock != null else "",
		"ancestros_minimo": _ancestros(dock),
		"dock_padre": dock.get_parent().get_class() if dock != null and dock.get_parent() != null else "",
		"panel_visible_en_arbol": panel.is_visible_in_tree(),
		"panel_area_visible": visible_rect.get_area(),
		"panel_minimo": [panel.get_combined_minimum_size().x, panel.get_combined_minimum_size().y],
		"desplazable": desplazamiento != null,
		"contenido_alto": desplazamiento.get_child(0).size.y if desplazamiento != null and desplazamiento.get_child_count() > 0 else 0.0,
		"visor_3d": _rect(contenedor) if contenedor != null else [],
		"visor_3d_visible": contenedor != null and contenedor.is_visible_in_tree(),
		"base_minimo": [_ei().get_base_control().get_combined_minimum_size().x, _ei().get_base_control().get_combined_minimum_size().y],
	}


## Ancho minimo de cada contenedor desde el dock hasta la raiz: dice quien
## obliga al editor a ser mas ancho que la ventana.
func _ancestros(c: Node) -> Array:
	var lista := []
	while c != null and c is Control:
		var hijos_min := []
		for h in c.get_children():
			if h is Control and h.visible:
				hijos_min.append([h.get_class(), str(h.name).left(24), int(h.get_combined_minimum_size().x)])
		lista.append({"clase": c.get_class(), "min_x": int(c.get_combined_minimum_size().x), "ancho": int(c.size.x), "hijos": hijos_min})
		c = c.get_parent()
	return lista


func _v(v: Vector3) -> Array:
	return [v.x, v.y, v.z]


func _clic_visor(a: Dictionary, _tx) -> Dictionary:
	if a.get("punto") != null:
		return _clic_en(Vector3(a.punto[0], a.punto[1], a.punto[2]), bool(a.anadir), int(a.visor))
	if not s.modo_elementos.activo:
		return _err("modo_inactivo", "Activa el modo elementos (comando modo_elementos) antes de clic_visor.")
	var sel: Array = _ei().get_selection().get_selected_nodes()
	if sel.size() != 1 or not sel[0].has_method("_es_pieza_roca"):
		return _err("sin_pieza", "Selecciona exactamente una PiezaRoca en el editor (el visor solo atiende al modo elementos con una pieza seleccionada).")
	var pieza: Node3D = sel[0]
	if a.get("nodo") != null:
		pieza = s.indice.resolver(s.contexto.raiz(), a.nodo)
		if pieza == null or not pieza.has_method("_es_pieza_roca"):
			return _err("nodo_no_encontrado", "No hay pieza %s." % JSON.stringify(a.nodo))
	var dv := _visor_pedido(a)
	if dv.has("error"):
		return dv
	var camara: Camera3D = dv.camara
	var i := -1
	if a.get("cara") != null:
		i = pieza.datos.indice_cara(int(a.cara))
	elif a.get("vertice") != null and camara != null:
		# La cara del vertice que mas mira a la camara.
		var mejor := -INF
		for k in pieza.datos.caras.size():
			if int(a.vertice) in pieza.datos.caras[k]:
				var n: Vector3 = (pieza.global_transform.basis * pieza.datos.normal_cara(k)).normalized()
				var hacia: Vector3 = (camara.global_position - pieza.global_transform * pieza.datos.centro_cara(k)).normalized()
				if n.dot(hacia) > mejor:
					mejor = n.dot(hacia)
					i = k
	if i < 0:
		return _err("elemento_no_encontrado", "Indica una cara existente o un vertice existente de la pieza.")
	# Centro de area de la cara: en una cara concava el promedio de vertices
	# puede caer fuera de ella.
	var tris: PackedVector3Array = pieza.datos.triangulos_cara(i)
	var centro := Vector3.ZERO
	var peso := 0.0
	for k in range(0, tris.size(), 3):
		var ar := (tris[k + 1] - tris[k]).cross(tris[k + 2] - tris[k]).length()
		centro += (tris[k] + tris[k + 1] + tris[k + 2]) / 3.0 * ar
		peso += ar
	centro = centro / maxf(peso, 1e-9)
	if a.get("vertice") != null:
		# Cerca del vertice pero dentro de la cara, para que el rayo la toque.
		centro = pieza.datos.posicion(int(a.vertice)).lerp(centro, 0.15)
	centro = pieza.global_transform * centro
	return _clic_en(centro, bool(a.anadir), int(a.visor))


func _clic_en(centro: Vector3, anadir: bool, visor := 0) -> Dictionary:
	var d := _visor_pedido({"visor": visor})
	if d.has("error"):
		return d
	var vp: SubViewport = d.vp
	var camara: Camera3D = d.camara
	var contenedor: Control = d.contenedor
	if camara.is_position_behind(centro):
		return _err("fuera_de_vista", "La cara queda detras de la camara del editor.")
	var en_vp: Vector2 = camara.unproject_position(centro)
	if not Rect2(Vector2.ZERO, Vector2(vp.size)).has_point(en_vp):
		return _err("fuera_de_vista", "La cara queda fuera del visor 3D.", {"punto": [en_vp.x, en_vp.y]})
	var en_ventana: Vector2 = Visores.a_ventana(d, en_vp)
	var ventana: Window = contenedor.get_window()
	# Diferido: con el bus ocupado por este comando, la eleccion que dispara el
	# clic (seleccionar_elementos) se rechazaria como "ocupado".
	ventana.warp_mouse(en_ventana)
	_empujar.call_deferred(ventana, en_ventana, anadir)
	return {"punto_ventana": [en_ventana.x, en_ventana.y], "sintetico": true, "visor_antes": s.contexto.plugin.diag_visor.duplicate()}


func _tecla_visor(a: Dictionary, _tx) -> Dictionary:
	var partes := str(a.tecla).split("+")
	var ev := InputEventKey.new()
	ev.keycode = OS.find_keycode_from_string(partes[-1])
	if ev.keycode == KEY_NONE:
		return _err("valor_invalido", "Tecla desconocida: %s." % a.tecla)
	ev.ctrl_pressed = "Ctrl" in partes
	ev.shift_pressed = "Shift" in partes
	ev.alt_pressed = "Alt" in partes
	var ventana: Window = _ei().get_base_control().get_window()
	# El raton (sintetico) sobre el centro del visor, como al pulsar con la
	# mano encima: los atajos REE solo responden ahi.
	var d := _visor_pedido(a)
	if d.has("error"):
		return d
	var centro: Vector2 = d.contenedor.get_global_rect().get_center()
	ventana.warp_mouse(centro)
	# Un movimiento sintetico fija la posicion del raton que ve Godot (warp
	# no siempre se refleja antes de la tecla y el atajo se ignoraba).
	var mov := InputEventMouseMotion.new()
	mov.position = centro
	mov.global_position = centro
	ventana.push_input(mov)
	_pulsar.call_deferred(ventana, ev)
	return {"tecla": a.tecla, "sintetico": true}


func _pulsar(ventana: Window, ev: InputEventKey) -> void:
	ev.pressed = true
	ventana.push_input(ev)
	var suelta: InputEventKey = ev.duplicate()
	suelta.pressed = false
	ventana.push_input(suelta)


func _arrastrar_visor(a: Dictionary, _tx) -> Dictionary:
	var d := _visor_pedido(a)
	if d.has("error"):
		return d
	var d_fin := d
	if int(a.visor_hasta) >= 0:
		d_fin = _visor_pedido({"visor": int(a.visor_hasta)})
		if d_fin.has("error"):
			return d_fin
	var p := Vector3(a.desde[0], a.desde[1], a.desde[2])
	if d.camara.is_position_behind(p):
		return _err("fuera_de_vista", "El punto queda detras de la camara.")
	var inicio: Vector2 = Visores.a_ventana(d, d.camara.unproject_position(p)) + Vector2(a.desfase[0], a.desfase[1])
	var fin: Vector2 = inicio + Vector2(a.px[0], a.px[1])
	if a.get("hasta") != null:
		var h := Vector3(a.hasta[0], a.hasta[1], a.hasta[2])
		fin = Visores.a_ventana(d_fin, d_fin.camara.unproject_position(h))
	var ventana: Window = d.contenedor.get_window()
	_arrastre.call_deferred(ventana, inicio, fin, int(a.pasos), str(a.fase))
	return {"inicio": [inicio.x, inicio.y], "fin": [fin.x, fin.y], "sintetico": true, "visor": d.indice, "fin_en_visor": Visores.en_punto(fin).get("indice", -1)}


func _arrastre(ventana: Window, inicio: Vector2, fin: Vector2, pasos: int, fase := "completo") -> void:
	if fase == "soltar":
		var solo := InputEventMouseButton.new()
		solo.button_index = MOUSE_BUTTON_LEFT
		solo.pressed = false
		solo.position = fin
		solo.global_position = fin
		ventana.push_input(solo)
		return
	ventana.warp_mouse(inicio)
	var mov0 := InputEventMouseMotion.new()
	mov0.position = inicio
	mov0.global_position = inicio
	ventana.push_input(mov0)
	await ventana.get_tree().process_frame
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT
	ev.position = inicio
	ev.global_position = inicio
	ventana.push_input(ev)
	await ventana.get_tree().process_frame
	var anterior := inicio
	for i in range(1, pasos + 1):
		var p := inicio.lerp(fin, float(i) / pasos)
		var m := InputEventMouseMotion.new()
		m.position = p
		m.global_position = p
		m.relative = p - anterior
		m.button_mask = MOUSE_BUTTON_MASK_LEFT
		anterior = p
		ventana.warp_mouse(p)
		ventana.push_input(m)
		await ventana.get_tree().process_frame
	if fase == "pulsar":
		return
	var suelta := InputEventMouseButton.new()
	suelta.button_index = MOUSE_BUTTON_LEFT
	suelta.pressed = false
	suelta.position = fin
	suelta.global_position = fin
	ventana.push_input(suelta)


func _editar_nativo(a: Dictionary, _tx) -> Dictionary:
	var n: Node = s.indice.resolver(s.contexto.raiz(), a.nodo)
	if n == null:
		return _err("nodo_no_encontrado", "No hay nodo %s." % JSON.stringify(a.nodo))
	var antes: Variant = n.get(str(a.propiedad))
	var valor: Variant = a.valor
	if antes is Vector3:
		valor = Vector3(a.valor[0], a.valor[1], a.valor[2])
	var ur: Object = _ei().get_editor_undo_redo()
	ur.create_action("Set %s" % a.propiedad)
	ur.add_do_property(n, str(a.propiedad), valor)
	ur.add_undo_property(n, str(a.propiedad), antes)
	ur.commit_action()
	return {"nativo": true}


func _empujar(ventana: Window, punto: Vector2, anadir: bool) -> void:
	for pulsado in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pulsado
		ev.shift_pressed = anadir
		ev.position = punto
		ev.global_position = punto
		ventana.push_input(ev)


func _err(codigo: String, mensaje: String, extra: Dictionary = {}) -> Dictionary:
	var e := {"codigo": codigo, "mensaje": mensaje}
	e.merge(extra)
	return {"error": e}
