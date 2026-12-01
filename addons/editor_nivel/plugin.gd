@tool
extends EditorPlugin
## Editor de niveles de Rotten Earth (H0).
##
## Monta el servicio de comandos sobre la escena que se esta editando, abre el
## servidor local para la IA y añade un panel cuyos botones usan los mismos
## comandos. Lo que hace la persona y lo que hace la IA pasa por el mismo bus.

const Servicio := preload("res://addons/editor_nivel/nucleo/servicio.gd")
const Contexto := preload("res://addons/editor_nivel/nucleo/contexto_editor.gd")
const Registro := preload("res://addons/editor_nivel/nucleo/registro.gd")
const Servidor := preload("res://addons/editor_nivel/red/servidor.gd")
const Bloqueo := preload("res://addons/editor_nivel/nucleo/bloqueo.gd")
const PanelNivel := preload("res://addons/editor_nivel/ui/panel.gd")
const BarraREE := preload("res://addons/editor_nivel/ui/barra.gd")
const Enlaces := preload("res://addons/editor_nivel/comandos/enlaces.gd")
const Biblioteca := preload("res://addons/editor_nivel/comandos/biblioteca.gd")
const Manipulador := preload("res://addons/editor_nivel/ui/manipulador.gd")
const CandadoElementos := preload("res://addons/editor_nivel/ui/candado_elementos.gd")
const Relaciones := preload("res://addons/editor_nivel/ui/relaciones.gd")
const Visores := preload("res://addons/editor_nivel/ui/visores.gd")

const PUERTO := 47610

var servicio
var servidor
var panel: Control
var dock: EditorDock
var barra: HBoxContainer
## Lo que llega al visor en modo elementos (lo devuelve clic_visor).
var diag_visor := {"eventos": 0, "clics": 0, "ultimo": ""}
var _reloj := 0.0
## Flechas propias de REE en el visor (arrastre con vista previa).
var manipulador
## Oculta el gizmo nativo en modo elementos (ver ui/candado_elementos.gd).
var candado := CandadoElementos.new()
## Ultimo movimiento pendiente mientras se calcula la vista previa anterior.
var _mov_pendiente: InputEventMouseMotion = null
var _moviendo := false
## Visor (Visores.datos) donde empezo el arrastre de las flechas REE: todo el
## arrastre usa su camara aunque el raton pase a otro visor.
var _visor_arrastre := {}


func _enter_tree() -> void:
	servicio = Servicio.new(Contexto.new(self))
	Registro.registrar_todo(servicio)
	manipulador = Manipulador.new(servicio)
	servicio.previa_descartada.connect(func():
		if manipulador.arrastrando():
			manipulador.arrastre = {}
			manipulador.ultimo = "cancelado: otro comando escribio durante el arrastre")
	servidor = Servidor.new(servicio, "editor")
	var err: Error = servidor.iniciar(PUERTO)
	if err != OK:
		push_error("Editor nivel: no se pudo abrir el servidor local: %s" % error_string(err))
	panel = PanelNivel.new()
	panel.name = "Editor nivel"
	panel.configurar(servicio, servidor)
	# EditorDock (API de 4.6+) y en la ranura de abajo a la derecha: con
	# add_control_to_dock en RIGHT_UL el panel quedaba como pestana oculta
	# tras el Inspector y no se veia en ninguna ventana.
	dock = EditorDock.new()
	dock.title = "Editor nivel"
	dock.layout_key = "editor_nivel"
	dock.default_slot = EditorDock.DOCK_SLOT_RIGHT_BL
	dock.available_layouts = EditorDock.DOCK_LAYOUT_VERTICAL | EditorDock.DOCK_LAYOUT_FLOATING
	dock.add_child(panel)
	add_dock(dock)
	dock.make_visible.call_deferred()
	barra = BarraREE.new()
	barra.configurar(servicio)
	add_control_to_container(CONTAINER_SPATIAL_EDITOR_MENU, barra)
	# Abrir o crear escena cambia lo que el modo sin interfaz no debe tocar:
	# se publica al momento, sin esperar al siguiente segundo.
	servicio.ejecutado.connect(func(_o, nombre, _a, _r):
		if nombre in ["abrir_escena", "nueva_escena", "guardar"]:
			_actualizar_bloqueo())
	EditorInterface.get_selection().selection_changed.connect(_seleccion_cambiada)
	scene_changed.connect(func(_r):
		servicio.vigilar_escena()
		_actualizar_bloqueo()
		_revisar_enlaces())
	# Cualquier accion del editor (Inspector, gizmo de un padre, Ctrl+D...)
	# puede separar vertices enlazados sin pasar por el bus: se avisa al
	# momento en la barra, nunca se deja un enlace separado en silencio.
	# Diferido: al deshacer, la senal llega antes de que se apliquen los valores.
	get_undo_redo().history_changed.connect(_revisar_enlaces, CONNECT_DEFERRED)
	get_undo_redo().version_changed.connect(_revisar_enlaces, CONNECT_DEFERRED)
	_actualizar_bloqueo()
	print("Editor nivel: API en 127.0.0.1:%d" % servidor.puerto)


func _exit_tree() -> void:
	candado.suspender(Array(EditorInterface.get_open_scene_roots()))
	if manipulador != null and manipulador.arrastrando():
		manipulador.cancelar()
	if EditorInterface.get_selection().selection_changed.is_connected(_seleccion_cambiada):
		EditorInterface.get_selection().selection_changed.disconnect(_seleccion_cambiada)
	if servidor != null:
		servidor.detener()
	if dock != null:
		remove_dock(dock)
		dock.queue_free()
	if barra != null:
		remove_control_from_container(CONTAINER_SPATIAL_EDITOR_MENU, barra)
		barra.queue_free()
	var b := Bloqueo.leer_json("bloqueo_editor.json")
	if int(b.get("pid", 0)) == OS.get_process_id():
		Bloqueo.borrar("bloqueo_editor.json")


func _process(delta: float) -> void:
	if servidor != null:
		servidor.sondear()
	_sincronizar_candado()
	# Las flechas siguen a la camara y a la seleccion.
	update_overlays()
	_reloj += delta
	if _reloj > 1.0:
		_reloj = 0.0
		_actualizar_bloqueo()
		if panel != null:
			panel.refrescar_estado()
		# Red de seguridad del aviso de enlaces (p. ej. deshacer nativo).
		_revisar_enlaces()
		candado.limpiar_huerfanos(EditorInterface.get_edited_scene_root())


func _revisar_enlaces() -> void:
	if servicio == null or barra == null:
		return
	var d: Dictionary = Enlaces.diagnosticar(servicio)
	var aviso := ""
	if not d.separados.is_empty() or not d.rotos.is_empty():
		var nombres := []
		for f in d.separados:
			nombres.append("%s-%s" % [f.nombre, f.nombre_otra])
		for f in d.rotos:
			nombres.append("%s (roto)" % f.nombre)
		aviso = "Enlaces separados: %s" % ", ".join(nombres)
		if aviso != diag_visor.get("enlaces", ""):
			push_warning("Editor nivel: %s. Usa Reparar en la barra REE o reparar_enlaces." % aviso)
	diag_visor["enlaces"] = aviso
	barra.mostrar_aviso_enlaces(aviso)


## En modo elementos, lo seleccionado lleva el candado de Godot para que su
## gizmo no tape las flechas REE; fuera del modo, nada.
func _sincronizar_candado() -> void:
	var lista := []
	if panel != null and panel.modo_elementos:
		for n in EditorInterface.get_selection().get_selected_nodes():
			if n is Node3D:
				lista.append(n)
	candado.sincronizar(lista)


## Godot llama aqui antes de guardar la escena: el candado temporal no debe
## acabar en el .tscn. Se repone en el siguiente frame.
func _apply_changes() -> void:
	candado.suspender(Array(EditorInterface.get_open_scene_roots()))
	(func(): candado.reanudar()).call_deferred()


func _seleccion_cambiada() -> void:
	_sincronizar_candado()
	if panel != null:
		panel.seleccion_cambiada()


# Con una PiezaRoca seleccionada y el modo elementos activo, el clic en el
# visor elige caras o vertices. La eleccion pasa por seleccionar_elementos:
# la IA ve exactamente lo mismo que ha elegido la persona.
## Tambien zonas y mecanismos (R4): sin esto Godot no llama a
## _forward_3d_draw_over_viewport y no se ven sus lineas a los destinos.
func _handles(objeto: Object) -> bool:
	return objeto is Node and (objeto.has_method("_es_pieza_roca") or objeto.has_method("_es_zona_ree") or objeto.has_method("_es_mecanismo_ree") or objeto.has_method("_es_interruptor_ree") or objeto.has_method("_es_llave_ree"))


func _forward_3d_draw_over_viewport(overlay: Control) -> void:
	if manipulador == null or panel == null:
		return
	# Godot llama una vez por visor visible: cada uno dibuja con su camara.
	var d := Visores.de_capa(overlay)
	if d.is_empty():
		return
	# Relaciones de zonas y mecanismos (R4) debajo de las flechas.
	var k := overlay.size / Vector2(d.vp.size)
	Relaciones.dibujar(overlay, d.camara, Relaciones.lineas(servicio.contexto.seleccion(), servicio.contexto.raiz()), k)
	# Textos de ayuda y de arrastre solo en un visor: con cuatro se repetirian.
	manipulador.dibujar(overlay, d.camara, panel.modo_elementos, d.indice == _visor_activo())


## Visor que muestra los textos: el del arrastre, el que tiene el raton
## encima o, si no, el primero visible.
func _visor_activo() -> int:
	if manipulador.arrastrando() and not _visor_arrastre.is_empty():
		return _visor_arrastre.indice
	var d := Visores.en_punto(EditorInterface.get_base_control().get_global_mouse_position())
	if not d.is_empty():
		return d.indice
	var l := Visores.visibles()
	return l[0].indice if not l.is_empty() else 0


func _forward_3d_gui_input(camara: Camera3D, evento: InputEvent) -> int:
	if panel == null or not panel.modo_elementos:
		return EditorPlugin.AFTER_GUI_INPUT_PASS
	diag_visor.eventos += 1
	if not (evento is InputEventMouseButton) or evento.button_index != MOUSE_BUTTON_LEFT or not evento.pressed:
		return EditorPlugin.AFTER_GUI_INPUT_PASS
	diag_visor.clics += 1
	var origen := camara.project_ray_origin(evento.position)
	var dir := camara.project_ray_normal(evento.position)
	# Rayo contra TODAS las piezas de la escena, no solo la seleccionada:
	# Mayus+clic elige vertices de otra pieza para encajar o fusionar.
	var mejor := {}
	var pieza_mejor: Node = null
	for p in _piezas(EditorInterface.get_edited_scene_root()):
		var e: Dictionary = p.elegir(origen, dir)
		if not e.is_empty() and (mejor.is_empty() or origen.distance_to(e.punto) < origen.distance_to(mejor.punto)):
			mejor = e
			pieza_mejor = p
	diag_visor.ultimo = "en %s: %s" % [evento.position, mejor]
	if mejor.is_empty():
		return EditorPlugin.AFTER_GUI_INPUT_PASS
	panel.elegir_en_visor(pieza_mejor, mejor, evento.shift_pressed)
	return EditorPlugin.AFTER_GUI_INPUT_STOP


func _piezas(n: Node) -> Array:
	var lista := []
	if n == null:
		return lista
	if n.has_method("_es_pieza_roca") and n.datos != null and n.is_visible_in_tree():
		lista.append(n)
	for h in n.get_children():
		if not h.has_meta(&"editor_nivel_derivado"):
			lista.append_array(_piezas(h))
	return lista


## Atajos REE: solo con el modo elementos activo y el raton en el visor 3D
## (Godot solo reenvia aqui la entrada del visor). Sin modo, todo pasa a Godot.
const ATAJOS := {
	"J": ["encajar_piezas", {}],
	"Ctrl+J": ["fusionar_piezas", {}],
	"End": ["posar_en_suelo", {}],
	"Escape": ["deseleccionar_elementos", {}],
	"U": ["enlazar_vertices", {}],
	"C": ["contorno", {"accion": "empezar"}],
	# Como el gizmo de Godot (W/E/R), pero para el manipulador REE: en modo
	# elementos el gizmo nativo esta oculto y estas teclas no le llegan.
	"W": ["modo_manipulador", {"modo": "mover"}],
	"E": ["modo_manipulador", {"modo": "girar"}],
	"R": ["modo_manipulador", {"modo": "escalar"}],
}
## Con un contorno en curso, estas teclas lo controlan.
const ATAJOS_CONTORNO := {
	"Enter": ["contorno", {"accion": "cerrar"}],
	"Kp Enter": ["contorno", {"accion": "cerrar"}],
	"Escape": ["contorno", {"accion": "cancelar"}],
}


## Los atajos se leen en _input y no en _forward_3d_gui_input porque este
## ultimo solo recibe teclas si el visor tiene el foco, y el clic en modo
## elementos lo consume el plugin antes de que el visor lo tome. Se exige el
## raton encima del visor 3D y que no se este escribiendo en un campo de texto.
func _input(evento: InputEvent) -> void:
	if servicio == null:
		return
	var dibujando: bool = servicio.contorno.get("activo", false)
	var insertando: bool = servicio.insercion.get("activa", false)
	if manipulador.arrastrando():
		_seguir_arrastre(evento)
		return
	# Mayus+clic siempre anade a la seleccion: nunca agarra una flecha.
	if not dibujando and not insertando and evento is InputEventMouseButton and evento.button_index == MOUSE_BUTTON_LEFT and evento.pressed and not evento.shift_pressed:
		if _empezar_arrastre(evento):
			return
	if not dibujando and not insertando and (panel == null or not panel.modo_elementos):
		return
	# El visor bajo el raton (con 2 o 4 visores, no siempre el primero).
	var d := Visores.en_punto(EditorInterface.get_base_control().get_global_mouse_position())
	if d.is_empty():
		return
	var contenedor: Control = d.contenedor
	if insertando and evento is InputEventMouseButton and evento.button_index == MOUSE_BUTTON_LEFT and evento.pressed:
		get_viewport().set_input_as_handled()
		_insertar_en(d, evento.position)
		return
	if insertando and evento is InputEventKey and evento.pressed and evento.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		await servicio.ejecutar("insercion", {"accion": "cancelar"}, "ui")
		return
	if evento is InputEventMouseButton and dibujando:
		if evento.button_index == MOUSE_BUTTON_LEFT and evento.pressed:
			get_viewport().set_input_as_handled()
			_punto_contorno(d, evento.position)
		return
	if not (evento is InputEventKey) or not evento.pressed or evento.echo:
		return
	var nombre := OS.get_keycode_string(evento.get_keycode_with_modifiers())
	var tabla: Dictionary = ATAJOS_CONTORNO if dibujando and ATAJOS_CONTORNO.has(nombre) else ATAJOS
	if not tabla.has(nombre):
		return
	var foco := contenedor.get_viewport().gui_get_focus_owner()
	if foco is LineEdit or foco is TextEdit or foco is SpinBox:
		return
	get_viewport().set_input_as_handled()
	var args: Dictionary = tabla[nombre][1].duplicate()
	if args.get("accion") == "empezar" and barra != null:
		args["altura"] = barra._altura.value
	var r: Dictionary = await servicio.ejecutar(tabla[nombre][0], args, "ui")
	diag_visor.ultimo = "atajo %s: %s" % [nombre, "ok" if r.ok else r.errores]


## --- arrastre con las flechas REE -------------------------------------------

## Rayo del raton (coordenadas de ventana) con la camara del visor d.
static func _rayo(d: Dictionary, en_ventana: Vector2) -> Array:
	var local := Visores.local(d, en_ventana)
	return [d.camara.project_ray_origin(local), d.camara.project_ray_normal(local), local]


func _empezar_arrastre(evento: InputEventMouseButton) -> bool:
	# Las asas se buscan en el visor donde se pulsa, con su camara.
	var d := Visores.en_punto(evento.position)
	if d.is_empty():
		return false
	var obj: Dictionary = manipulador.objetivo(panel != null and panel.modo_elementos)
	if obj.is_empty():
		return false
	var r := _rayo(d, evento.position)
	var lista: Dictionary = manipulador.asas(obj, d.camara, d.vp.size.y)
	var asa: String = Manipulador.asa_en(lista, r[2])
	var px := {}
	for nombre in lista:
		px[nombre] = [lista[nombre].desde_px, lista[nombre].hasta_px]
	diag_visor["manipulador"] = {"raton": r[2], "asa": asa, "asas_px": px, "visor": d.indice}
	if asa == "" or not manipulador.empezar(asa, lista, obj, r[0], r[1]):
		return false
	_visor_arrastre = d
	diag_visor["fuera_del_visor"] = false
	get_viewport().set_input_as_handled()
	diag_visor.ultimo = "arrastre %s en visor %d" % [asa, d.indice]
	return true


func _seguir_arrastre(evento: InputEvent) -> void:
	if evento is InputEventMouse or evento is InputEventKey:
		get_viewport().set_input_as_handled()
	if (evento is InputEventKey and evento.pressed and evento.keycode == KEY_ESCAPE) or (evento is InputEventMouseButton and evento.pressed and evento.button_index == MOUSE_BUTTON_RIGHT):
		manipulador.cancelar()
		return
	# Si su visor desaparece a medio arrastre (cambio a 1 visor), no hay
	# camara con la que seguir: se cancela sin cambios en vez de saltar a otra.
	if Visores.datos(int(_visor_arrastre.get("indice", -1))).is_empty():
		manipulador.cancelar()
		diag_visor.ultimo = "arrastre cancelado: su visor ya no esta visible"
		return
	if evento is InputEventMouseMotion:
		_mov_pendiente = evento
		if _moviendo:
			return
		_moviendo = true
		while _mov_pendiente != null and manipulador.arrastrando():
			var m := _mov_pendiente
			_mov_pendiente = null
			# Al cruzar a otro visor sigue la camara del visor de origen (como
			# el gizmo de Godot): el otro visor no recibe el raton (el evento
			# ya esta consumido) y la proyeccion no cambia de golpe.
			diag_visor["fuera_del_visor"] = not _visor_arrastre.contenedor.get_global_rect().has_point(m.position)
			var r := _rayo(_visor_arrastre, m.position)
			await manipulador.mover_a(manipulador.distancia(r[0], r[1], m.ctrl_pressed))
		_moviendo = false
		return
	if evento is InputEventMouseButton and evento.button_index == MOUSE_BUTTON_LEFT and not evento.pressed:
		while _moviendo:
			await get_tree().process_frame
		if manipulador.arrastrando():
			await manipulador.terminar()


## Clic con una insercion de la biblioteca en curso: el punto es la pieza mas
## cercana bajo el cursor o, si no hay, el suelo y=0. Se inserta por el bus
## (un paso de deshacer) y la insercion termina.
func _insertar_en(d: Dictionary, en_ventana: Vector2) -> void:
	var camara: Camera3D = d.camara
	var local := Visores.local(d, en_ventana)
	var origen := camara.project_ray_origin(local)
	var dir := camara.project_ray_normal(local)
	var mejor := INF
	var punto: Variant = null
	for p in _piezas(EditorInterface.get_edited_scene_root()):
		var tris: PackedVector3Array = p.datos.todos_los_triangulos()
		for k in range(0, tris.size(), 3):
			var hit: Variant = Geometry3D.ray_intersects_triangle(origen, dir, p.global_transform * tris[k], p.global_transform * tris[k + 1], p.global_transform * tris[k + 2])
			if hit != null and origen.distance_to(hit) < mejor:
				mejor = origen.distance_to(hit)
				punto = hit
	if punto == null:
		punto = Plane(Vector3.UP, 0.0).intersects_ray(origen, dir)
	if punto == null:
		diag_visor.ultimo = "insercion: el rayo no toca ninguna pieza ni el suelo"
		return
	var orden: Array = Biblioteca.comando_para(servicio.insercion, punto)
	var r: Dictionary = await servicio.ejecutar(orden[0], orden[1], "ui")
	diag_visor.ultimo = "insercion en %s: %s" % [punto, "ok" if r.ok else r.errores]
	await servicio.ejecutar("insercion", {"accion": "cancelar"}, "ui")


## Clic con un contorno en curso: punto donde el rayo corta el plano de la base.
func _punto_contorno(d: Dictionary, en_ventana: Vector2) -> void:
	var camara: Camera3D = d.camara
	var local := Visores.local(d, en_ventana)
	var origen := camara.project_ray_origin(local)
	var dir := camara.project_ray_normal(local)
	var plano := Plane(Vector3.UP, float(servicio.contorno.base))
	var hit: Variant = plano.intersects_ray(origen, dir)
	if hit == null:
		diag_visor.ultimo = "contorno: el rayo no corta el plano de la base"
		return
	var r: Dictionary = await servicio.ejecutar("contorno", {"accion": "punto", "punto": [hit.x, hit.y, hit.z]}, "ui")
	diag_visor.ultimo = "contorno punto %s: %s" % [hit, "ok" if r.ok else r.errores]


## Las escenas abiertas aqui no las escribe el modo sin interfaz.
func _actualizar_bloqueo() -> void:
	Bloqueo.escribir_json("bloqueo_editor.json", {
		"pid": OS.get_process_id(),
		"escenas": Array(EditorInterface.get_open_scenes()).filter(func(e): return e != ""),
		"actualizado": Time.get_unix_time_from_system(),
	})
