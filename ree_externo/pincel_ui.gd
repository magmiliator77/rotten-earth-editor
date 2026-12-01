extends RefCounted
## Herramienta Decorar (pincel P1, 30/11/2026): pintar hojas, piedras o
## hierba arrastrando sobre el mapa, y borrarlas igual.
##
## Mientras el modo esta abierto, un circulo sigue al cursor apoyado en la
## superficie que hay debajo (verde pintar, rojo borrar). Pulsar y arrastrar
## con el izquierdo dibuja un trazo: se ve una previa y al soltar se envia UNA
## orden (pintar_decoracion o borrar_decoracion), la misma que usaria la IA
## con los mismos argumentos: un trazo es un paso de deshacer. Ctrl al pulsar
## borra aunque el modo sea pintar. El derecho sigue navegando (vuelo) y un
## clic derecho quieto o Esc cierran el modo.
##
## El trazo se queda en la planta donde empezo: un punto bajo el cursor con
## mas desnivel que salto_max (otra planta, el fondo de un hueco) no se anade.
##
## Orientacion: «Suelo» pinta en planta (como siempre); «Paredes y techos»
## toma la normal de la superficie donde se pulsa y pinta en ese plano. Al
## doblar una esquina (la normal cambia mas de ANGULO_ESQUINA) o salir del
## plano mas que el desnivel, el trazo se corta y sigue al volver.
##
## Materiales: casillas con los materiales del mapa; marcadas = solo sobre
## ellos (o nunca, en modo excluir).
##
## Mezcla: con modelos anadidos a la mezcla, cada trazo pinta todos a la vez
## (orden con fuentes), cada uno con su proporcion, separacion y pendiente.

const Estilo := preload("res://ree_externo/estilo.gd")
const Decoracion := preload("res://addons/editor_nivel/comandos/decoracion.gd")
## Cada cuanto se rehace la previa mientras se arrastra (s).
const PREVIA_CADA := 0.1
## Grados de cambio de normal a partir de los que un trazo en superficie se
## corta (esquina de dos paredes, pared y suelo).
const ANGULO_ESQUINA := 35.0

var _editor: WeakRef
var activo := false
var borrar_modo := false
## Puntos globales del trazo en curso (null = corte); vacio si no se pinta.
var trazo: Array = []
var _ultimo := Vector3.ZERO
var _borrando := false
var _previa_en := 0.0
## Ultima orden enviada (las pruebas comparan UI y API con ella).
var ultima_orden: Array = []

var fuente: OptionButton
var capa: LineEdit
var radio: SpinBox
var densidad: SpinBox
var boton_pintar: Button
var boton_borrar: Button
var avanzado: VBoxContainer
var escala_min: SpinBox
var escala_max: SpinBox
var giro: SpinBox
var alinear: SpinBox
var inclinacion: SpinBox
var hundir: SpinBox
var salto: SpinBox
var semilla: SpinBox
var solo_seleccion: CheckBox
var zona: OptionButton
var aviso: Label
## Filas de la mezcla: {ref, fila, peso, separacion, alinear}.
var mezcla: Array = []
var _mezcla_caja: VBoxContainer
var _mezcla_nota: Label
var orientacion: OptionButton
## Normal del trazo en curso con orientacion superficie.
var _normal_trazo := Vector3.UP
var materiales_modo: OptionButton
## Casillas de materiales: [{ref, casilla}].
var materiales: Array = []
var _materiales_caja: VBoxContainer
var _circulo: MeshInstance3D
var _superficies_sel: Array = []


func _init(editor) -> void:
	_editor = weakref(editor)


func ed():
	return _editor.get_ref()


func _num(col: Node, etiqueta: String, minimo: float, maximo: float, paso: float, valor: float, ayuda: String) -> SpinBox:
	var fila := HBoxContainer.new()
	col.add_child(fila)
	var l := Label.new()
	l.text = etiqueta
	l.custom_minimum_size.x = 150
	l.tooltip_text = ayuda
	fila.add_child(l)
	var s := SpinBox.new()
	s.min_value = minimo
	s.max_value = maximo
	s.step = paso
	s.value = valor
	s.tooltip_text = ayuda
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fila.add_child(s)
	return s


func _nota(col: Node, t: String) -> Label:
	var l := Label.new()
	l.text = t
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_color_override("font_color", Estilo.APAGADO)
	col.add_child(l)
	return l


func montar() -> void:
	var e = ed()
	var sc := ScrollContainer.new()
	sc.name = "Decorar"
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	e._panel_der.add_child(sc)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(col)
	e._titulo(col, "PINTAR DECORACIÓN")
	var intro := _nota(col, "Elige un modelo (o una mezcla) y arrastra: en el suelo o, con Orientación, en paredes y techos. Cada trazo se deshace de una vez.")
	# Lo demas va en la ayuda emergente: el texto largo empujaba Orientacion
	# fuera de la vista en el panel estrecho.
	intro.mouse_filter = Control.MOUSE_FILTER_PASS
	intro.tooltip_text = "Los modelos pueden ser importados (Recursos > Decoración), prefabs o piezas. Las copias no tienen colisión ni cambian la navegación, y se guardan dentro del mapa: puedes borrar el modelo original."
	fuente = OptionButton.new()
	fuente.fit_to_longest_item = false
	fuente.tooltip_text = "Qué se pinta: modelos importados del mapa y decoración ya pintada."
	col.add_child(fuente)
	e._boton(col, "Usar la selección como modelo", usar_seleccion, "", "Pinta copias del objeto seleccionado (sus mallas y materiales).")
	e._boton(col, "Añadir a la mezcla", func(): anadir_mezcla(), "nuevo", "Pinta varios modelos en el mismo trazo: hojas, piedras y hierba a la vez, cada uno en su proporción.")
	_mezcla_caja = VBoxContainer.new()
	_mezcla_caja.name = "Mezcla"
	col.add_child(_mezcla_caja)
	_mezcla_nota = _nota(_mezcla_caja, "")
	var fila_capa := HBoxContainer.new()
	col.add_child(fila_capa)
	var lc := Label.new()
	lc.text = "Capa"
	lc.custom_minimum_size.x = 150
	fila_capa.add_child(lc)
	capa = LineEdit.new()
	capa.text = "Hojas"
	capa.max_length = 64
	capa.tooltip_text = "Grupo de decoración. Las copias de una capa respetan la separación entre sí; Borrar solo quita la capa escrita aquí."
	capa.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fila_capa.add_child(capa)
	radio = _num(col, "Radio del pincel (m)", 0.05, 50, 0.05, 1.5, "Tamaño del círculo.")
	densidad = _num(col, "Densidad (por m²)", 0.01, 200, 0.5, 4.0, "Copias por metro cuadrado antes de descartar las que no caben.")
	orientacion = OptionButton.new()
	orientacion.fit_to_longest_item = false
	orientacion.add_item("Orientación: suelo")
	orientacion.set_item_metadata(0, "suelo")
	orientacion.add_item("Orientación: paredes y techos")
	orientacion.set_item_metadata(1, "superficie")
	orientacion.tooltip_text = "Suelo: pinta en planta, de pie. Paredes y techos: usa la cara donde pulsas; las copias salen perpendiculares a ella y el trazo se corta al doblar una esquina."
	col.add_child(orientacion)
	var modos := HBoxContainer.new()
	col.add_child(modos)
	boton_pintar = e._boton(modos, "Pintar", func(): empezar(false), "nuevo", "Abre el pincel en el visor. Ctrl al pulsar borra.")
	boton_borrar = e._boton(modos, "Borrar", func(): empezar(true), "borrar", "Borra decoración de la capa con el pincel. Nunca toca piezas ni objetos de juego.")
	for b in [boton_pintar, boton_borrar]:
		b.toggle_mode = true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var mas := Button.new()
	mas.text = "▸ Opciones avanzadas"
	mas.flat = true
	mas.alignment = HORIZONTAL_ALIGNMENT_LEFT
	col.add_child(mas)
	avanzado = VBoxContainer.new()
	avanzado.visible = false
	col.add_child(avanzado)
	mas.pressed.connect(func():
		avanzado.visible = not avanzado.visible
		mas.text = ("▾" if avanzado.visible else "▸") + " Opciones avanzadas")
	escala_min = _num(avanzado, "Escala mínima", 0.01, 100, 0.05, 0.8, "Tamaño más pequeño de una copia (1 = el del modelo).")
	escala_max = _num(avanzado, "Escala máxima", 0.01, 100, 0.05, 1.2, "Tamaño más grande de una copia.")
	giro = _num(avanzado, "Giro al azar (°)", 0, 360, 5, 360, "Cuánto puede girar cada copia sobre la vertical. 0 = todas igual.")
	alinear = _num(avanzado, "Seguir la pendiente", 0, 1, 0.05, 0.0, "0 = de pie; 1 = tumbadas sobre la superficie.")
	inclinacion = _num(avanzado, "Pendiente máxima (°)", 0, 90, 1, 45, "No pinta en superficies más empinadas.")
	hundir = _num(avanzado, "Hundir (m)", -2, 2, 0.01, 0.0, "Entierra cada copia; negativo la levanta.")
	salto = _num(avanzado, "Desnivel máximo (m)", 0.05, 20, 0.05, 1.0, "Hasta qué altura sobre o bajo el trazo busca suelo. Evita saltar a otra planta o al fondo de un hueco.")
	semilla = _num(avanzado, "Semilla", 0, 2147483647, 1, 1, "El mismo trazo con la misma semilla da las mismas copias.")
	e._boton(avanzado, "Nueva semilla", func(): semilla.value = randi() % 100000, "", "Otro reparto al azar para el próximo trazo.")
	solo_seleccion = CheckBox.new()
	solo_seleccion.text = "Solo sobre la selección"
	solo_seleccion.tooltip_text = "Pinta únicamente sobre las piezas o grupos seleccionados al empezar el trazo."
	avanzado.add_child(solo_seleccion)
	zona = OptionButton.new()
	zona.fit_to_longest_item = false
	zona.tooltip_text = "Limita el pincel al interior de una zona del mapa."
	avanzado.add_child(zona)
	var tit_mat := Label.new()
	tit_mat.text = "Solo sobre materiales"
	tit_mat.tooltip_text = "Sin marcar ninguno, pinta sobre cualquier material."
	col.add_child(tit_mat)
	materiales_modo = OptionButton.new()
	materiales_modo.add_item("Marcados: solo sobre ellos")
	materiales_modo.set_item_metadata(0, "incluir")
	materiales_modo.add_item("Marcados: nunca sobre ellos")
	materiales_modo.set_item_metadata(1, "excluir")
	materiales_modo.tooltip_text = "Una cara que no pasa no deja pintar lo que haya detrás."
	col.add_child(materiales_modo)
	_materiales_caja = VBoxContainer.new()
	_materiales_caja.name = "Materiales"
	col.add_child(_materiales_caja)
	aviso = _nota(col, "")
	_nota_mezcla()
	sincronizar()


## Listas de modelos y zonas del mapa abierto.
func sincronizar() -> void:
	# Tras cualquier orden las mallas pueden ser otras: el rayo las rehace.
	Decoracion._cache_triangulos.clear()
	if fuente == null: return
	var e = ed()
	var antes: String = str(fuente.get_item_metadata(fuente.selected)) if fuente.selected >= 0 else ""
	var antes_zona: String = str(zona.get_item_metadata(zona.selected)) if zona.selected > 0 else ""
	fuente.clear()
	zona.clear()
	zona.add_item("Sin límite de zona")
	zona.set_item_metadata(0, "")
	var raiz: Node = e.contexto.raiz()
	if raiz == null:
		for m in mezcla.duplicate(): quitar_mezcla(m.ref)
		_sincronizar_materiales(null)
		return
	# Un modelo de la mezcla que ya no existe (mapa nuevo, borrado) se quita:
	# si no, cada trazo fallaria por el.
	for m in mezcla.duplicate():
		if e.servicio.indice.resolver(raiz, m.ref) == null: quitar_mezcla(m.ref)
	_sincronizar_materiales(raiz)
	var pila: Array[Node] = [raiz]
	while not pila.is_empty():
		var n: Node = pila.pop_back()
		if n.has_meta(Decoracion.META_RECURSO):
			_anadir(fuente, "Pintado · %s / %s" % [n.get_parent().name, n.name], e._referencia(n), antes)
			continue
		if n.has_method("_es_decoracion_ree"): continue
		if n.has_meta("origen_glb") and n.get_meta("ree_modelo_modo", "") == "instancia":
			_anadir(fuente, "Modelo · %s" % n.name, e._referencia(n), antes)
			continue
		if n.has_method("_es_zona_ree"):
			_anadir(zona, "Zona · %s" % n.name, e._referencia(n), antes_zona)
		pila.append_array(n.get_children())
	# Un modelo elegido con la seleccion (una pieza, un grupo) no sale en la
	# lista: si sigue en el mapa se conserva tras cada orden. No basta mirar
	# selected: OptionButton elige solo el primer elemento que se anade.
	var en_lista := false
	for i in fuente.item_count: en_lista = en_lista or str(fuente.get_item_metadata(i)) == antes
	if antes != "" and not en_lista:
		var elegido: Node = e.servicio.indice.resolver(raiz, antes)
		if elegido is Node3D: _anadir(fuente, "Selección · %s" % elegido.name, antes, antes)


## Casillas de materiales; conserva las marcadas que siguen en el mapa.
func _sincronizar_materiales(raiz: Node) -> void:
	var marcados := {}
	for m in materiales:
		if (m.casilla as CheckBox).button_pressed: marcados[JSON.stringify(m.ref)] = true
		(m.casilla as Node).queue_free()
	materiales.clear()
	if raiz == null: return
	var lista := Decoracion.materiales_mapa(raiz)
	# Dos materiales distintos pueden llamarse igual: se distinguen por la
	# pieza o modelo donde aparecen primero (ranura/superficie desde 1).
	var veces := {}
	for m in lista: veces[m.nombre] = veces.get(m.nombre, 0) + 1
	for m in lista:
		var ref: Variant = m.ref
		if ref is Dictionary and str(ref.nodo) == "": continue
		var donde := ""
		if ref is Dictionary:
			donde = "%s, %s %d" % [m.origen, "ranura" if ref.has("ranura") else "superficie", int(ref.get("ranura", ref.get("superficie", 0))) + 1]
		var casilla := CheckBox.new()
		# Nombres largos (duplicados con origen) se recortan con elipsis: el
		# panel no se ensancha y el origen completo esta en la ayuda.
		casilla.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		casilla.clip_text = true
		casilla.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		casilla.custom_minimum_size.x = 0
		casilla.text = "%s  (%d caras)" % [m.nombre, m.caras] if veces[m.nombre] == 1 or donde == "" else "%s · %s  (%d caras)" % [m.nombre, donde, m.caras]
		casilla.tooltip_text = "%s\n%s" % [m.nombre, "Biblioteca: %s" % m.biblioteca if m.biblioteca != "" else "Material del mapa"] + ("\nEn: %s · %d piezas o modelos" % [donde, m.nodos] if donde != "" else "")
		casilla.button_pressed = marcados.has(JSON.stringify(ref))
		_materiales_caja.add_child(casilla)
		materiales.append({"ref": ref, "casilla": casilla, "nombre": m.nombre})


## Marca (o desmarca) un material por nombre. Para pruebas y atajos.
func marcar_material(nombre: String, si := true) -> bool:
	for m in materiales:
		if m.nombre == nombre:
			(m.casilla as CheckBox).button_pressed = si
			return true
	return false


func _en_superficie() -> bool:
	return orientacion != null and str(orientacion.get_item_metadata(orientacion.selected)) == "superficie"


func _anadir(lista: OptionButton, texto: String, ref: String, elegido: String) -> void:
	lista.add_item(texto)
	lista.set_item_metadata(lista.item_count - 1, ref)
	if ref == elegido: lista.select(lista.item_count - 1)


func usar_seleccion() -> void:
	var e = ed()
	if not is_instance_valid(e.seleccion) or e.seleccion == e.contexto.raiz():
		aviso.text = "Selecciona primero el modelo que quieres pintar."
		return
	var ref: String = e._referencia(e.seleccion)
	for i in fuente.item_count:
		if fuente.get_item_metadata(i) == ref:
			fuente.select(i)
			return
	_anadir(fuente, "Selección · %s" % e.seleccion.name, ref, ref)
	aviso.text = "Modelo: %s" % e.seleccion.name


## Anade a la mezcla el modelo elegido arriba (o ref). Devuelve la fila.
func anadir_mezcla(ref := "") -> Dictionary:
	if ref == "":
		if fuente.selected < 0:
			aviso.text = "Elige primero un modelo para añadirlo a la mezcla."
			return {}
		ref = str(fuente.get_item_metadata(fuente.selected))
	for m in mezcla:
		if m.ref == ref:
			aviso.text = "Ese modelo ya está en la mezcla."
			return m
	if mezcla.size() >= Decoracion.MAX_FUENTES:
		aviso.text = "Como mucho %d modelos en la mezcla." % Decoracion.MAX_FUENTES
		return {}
	var e = ed()
	var nodo: Node = e.servicio.indice.resolver(e.contexto.raiz(), ref)
	var nombre: String = str(nodo.name) if nodo != null else ref
	var caja := VBoxContainer.new()
	_mezcla_caja.add_child(caja)
	var cab := HBoxContainer.new()
	caja.add_child(cab)
	var l := Label.new()
	l.text = "● " + nombre
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.clip_text = true
	cab.add_child(l)
	var fila := {"ref": ref, "fila": caja}
	var quitar := Button.new()
	quitar.text = "✕"
	quitar.flat = true
	quitar.tooltip_text = "Quitar de la mezcla"
	quitar.pressed.connect(func(): quitar_mezcla(ref))
	cab.add_child(quitar)
	fila["peso"] = _num(caja, "   Proporción", 0.05, 1000, 0.05, 1.0, "Peso relativo: con 3 y 1, tres de cada cuatro copias son de este modelo.")
	fila["separacion"] = _num(caja, "   Separación (m)", -1, 20, 0.05, -1, "Distancia mínima a otras copias de la capa. -1 = automática según la densidad. Entre dos modelos manda la mayor.")
	fila["alinear"] = _num(caja, "   Seguir la pendiente", 0, 1, 0.05, alinear.value if alinear != null else 0.0, "0 = de pie; 1 = tumbado sobre la superficie.")
	mezcla.append(fila)
	_nota_mezcla()
	return fila


func quitar_mezcla(ref: String) -> void:
	for i in mezcla.size():
		if mezcla[i].ref == ref:
			(mezcla[i].fila as Node).queue_free()
			mezcla.remove_at(i)
			break
	_nota_mezcla()


func _nota_mezcla() -> void:
	_mezcla_nota.text = "" if mezcla.is_empty() else "MEZCLA · %d modelos en cada trazo (el modelo de arriba solo sirve para añadir)." % mezcla.size()
	_mezcla_nota.visible = not mezcla.is_empty()


## Abre el pincel (pintar o borrar) en el visor.
func empezar(borrar: bool) -> void:
	var e = ed()
	if e.contexto.raiz() == null:
		aviso.text = "Crea o abre un mapa antes de decorar."
		_botones()
		return
	if not borrar and fuente.selected < 0 and mezcla.is_empty():
		aviso.text = "Elige un modelo para pintar (o usa la selección)."
		_botones()
		return
	if e.colocar != null: e.colocar.cancelar()
	e._cancelar_movimiento()
	e._cancelar_escala()
	cancelar_trazo()
	activo = true
	borrar_modo = borrar
	_botones()
	_crear_circulo()
	e._contenedor.grab_focus()
	e.estado.text = "%s  ·  Arrastra con el izquierdo  ·  Ctrl: borrar  ·  derecho: navegar  ·  Esc o clic derecho: salir" % ("BORRAR DECORACIÓN" if borrar else "PINTAR DECORACIÓN")


func cancelar() -> void:
	cancelar_trazo()
	if not activo: return
	activo = false
	if is_instance_valid(_circulo): _circulo.queue_free()
	_circulo = null
	_botones()
	if ed() != null and ed().estado != null: ed().estado.text = "Pincel cerrado."


func cancelar_trazo() -> void:
	if trazo.is_empty(): return
	trazo.clear()
	var e = ed()
	if e != null: e.servicio.cancelar_previa()


func _botones() -> void:
	if boton_pintar == null: return
	boton_pintar.set_pressed_no_signal(activo and not borrar_modo)
	boton_borrar.set_pressed_no_signal(activo and borrar_modo)


## Superficie bajo el cursor: {posicion, normal} o {} (sin y = 0 de reserva:
## fuera de la geometria no hay pincel). Misma geometria que la orden:
## piezas y modelos aunque no tengan colision (decoracion importada).
func golpe(raton: Vector2) -> Dictionary:
	var e = ed()
	var raiz: Node = e.contexto.raiz()
	if raiz == null: return {}
	var desde: Vector3 = e.camara.project_ray_origin(raton)
	var dir: Vector3 = e.camara.project_ray_normal(raton)
	# Las fuentes no son suelo: el rayo las atraviesa.
	var f: Array = []
	if not borrar_modo:
		var refs: Array = mezcla.map(func(m): return m.ref)
		if refs.is_empty() and fuente.selected >= 0: refs = [str(fuente.get_item_metadata(fuente.selected))]
		for ref in refs: f.append(e.servicio.indice.resolver(raiz, ref))
	return Decoracion.rayo(raiz, desde, desde + dir * 3000, f)


## Argumentos de la orden para un trazo. Los mismos que puede enviar la IA.
func orden(puntos: Array, borrar: bool) -> Array:
	var lista := []
	for p in puntos: lista.append(null if p == null else [snappedf(p.x, 0.001), snappedf(p.y, 0.001), snappedf(p.z, 0.001)])
	var nombre_capa := capa.text.strip_edges()
	var plano := {}
	if _en_superficie():
		plano = {"proyeccion": "superficie", "normal_trazo": [snappedf(_normal_trazo.x, 0.0001), snappedf(_normal_trazo.y, 0.0001), snappedf(_normal_trazo.z, 0.0001)]}
	if borrar:
		return ["borrar_decoracion", {"trazo": lista, "radio": radio.value, "salto_max": salto.value, "capa": nombre_capa}.merged(plano)]
	var a := {"trazo": lista, "capa": nombre_capa, "radio": radio.value, "densidad": densidad.value, "semilla": int(semilla.value), "escala": [escala_min.value, maxf(escala_min.value, escala_max.value)], "giro_aleatorio": giro.value, "alinear_normal": alinear.value, "inclinacion_max": inclinacion.value, "hundir": hundir.value, "salto_max": salto.value}
	if mezcla.is_empty():
		# Sin modelo (borrado mientras el pincel estaba abierto) la orden
		# falla con un mensaje claro en vez de leer un indice -1.
		a["fuente"] = str(fuente.get_item_metadata(fuente.selected)) if fuente.selected >= 0 else null
	else:
		var lista_f := []
		for m in mezcla: lista_f.append({"fuente": m.ref, "peso": m.peso.value, "separacion": m.separacion.value, "alinear_normal": m.alinear.value})
		a["fuentes"] = lista_f
	if not _superficies_sel.is_empty(): a["superficies"] = _superficies_sel.duplicate()
	if zona.selected > 0: a["zona"] = str(zona.get_item_metadata(zona.selected))
	var refs := []
	for m in materiales:
		if (m.casilla as CheckBox).button_pressed: refs.append(m.ref)
	if not refs.is_empty():
		a["materiales"] = refs
		a["materiales_modo"] = str(materiales_modo.get_item_metadata(materiales_modo.selected))
	a.merge(plano)
	return ["pintar_decoracion", a]


## Entrada del visor con el pincel abierto. true si la consume.
func entrada(ev: InputEvent) -> bool:
	if not activo: return false
	var e = ed()
	if ev is InputEventMouseMotion:
		var g := golpe(ev.position)
		_mover_circulo(g)
		if ev.button_mask & MOUSE_BUTTON_MASK_RIGHT: return false
		# Sin el izquierdo pulsado no se anade nada: si se perdio la suelta
		# (fuera de la ventana) no se sigue pintando. No se descarta aqui
		# porque el sistema tambien manda movimientos sueltos; lo descartan
		# perder el foco, Esc o la siguiente pulsacion.
		if not (ev.button_mask & MOUSE_BUTTON_MASK_LEFT): return true
		if not trazo.is_empty():
			# Fuera de la planta del trazo (otra planta, el fondo de un hueco,
			# el cielo) el trazo se corta: al volver empieza un tramo nuevo y
			# no se pinta lo que hay entre medias.
			var fuera := g.is_empty()
			if not fuera and _en_superficie():
				# Otra cara (esquina) o fuera del plano del trazo.
				fuera = (g.normal as Vector3).angle_to(_normal_trazo) > deg_to_rad(ANGULO_ESQUINA) or absf(((g.posicion as Vector3) - _ultimo).dot(_normal_trazo)) > salto.value
			elif not fuera:
				fuera = absf((g.posicion as Vector3).y - _ultimo.y) > salto.value
			if fuera:
				if trazo[-1] != null: trazo.append(null)
			else:
				var q: Vector3 = g.posicion
				if trazo[-1] == null or q.distance_to(_ultimo) >= maxf(radio.value * 0.25, 0.05):
					trazo.append(q)
					_ultimo = q
					await _previa(false)
		return true
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		if ev.pressed:
			# Un trazo que quedo abierto (suelta perdida) no se aplica.
			cancelar_trazo()
			var g := golpe(ev.position)
			if g.is_empty():
				e.estado.text = "No hay superficie bajo el pincel."
				return true
			_borrando = borrar_modo or ev.ctrl_pressed
			_superficies_sel = []
			if solo_seleccion.button_pressed and not _borrando:
				for n in e.contexto.seleccion(): _superficies_sel.append(e._referencia(n))
			_normal_trazo = (g.normal as Vector3).normalized() if _en_superficie() else Vector3.UP
			trazo = [g.posicion]
			_ultimo = g.posicion
			await _previa(true)
		elif not trazo.is_empty():
			await terminar()
		return true
	return false


func tecla(ev: InputEventKey) -> bool:
	if not activo: return false
	if ev.keycode == KEY_ESCAPE:
		if not trazo.is_empty(): cancelar_trazo()
		else: cancelar()
		return true
	return false


func _previa(forzar: bool) -> void:
	var ahora := Time.get_ticks_msec() / 1000.0
	if not forzar and ahora - _previa_en < PREVIA_CADA: return
	_previa_en = ahora
	var o := orden(trazo, _borrando)
	await ed().servicio.previsualizar([o])


## Suelta: una orden con todo el trazo.
func terminar() -> void:
	if trazo.is_empty(): return
	var e = ed()
	var o := orden(trazo, _borrando)
	trazo.clear()
	e.servicio.cancelar_previa()
	ultima_orden = o
	var r: Dictionary = await e._ejecutar(o[0], o[1])
	if r.get("ok", false):
		var res: Dictionary = r.resultado
		if o[0] == "borrar_decoracion":
			e.estado.text = "✓ %d copias borradas  ·  Ctrl+Z deshace el trazo" % res.borradas
		else:
			e.estado.text = "✓ %d copias pintadas (%d descartadas: %d sin superficie, %d por pendiente, %d por separación, %d fuera de zona, %d por material)  ·  Ctrl+Z deshace el trazo" % [res.creadas, res.muestras - res.creadas, res.rechazadas.sin_apoyo, res.rechazadas.pendiente, res.rechazadas.separacion, res.rechazadas.zona, res.rechazadas.get("material", 0)]
	else:
		var errores: Array = r.get("errores", [])
		e.estado.text = "No se pudo: %s" % (errores[0].mensaje if not errores.is_empty() else "error")


func _crear_circulo() -> void:
	if is_instance_valid(_circulo): _circulo.queue_free()
	_circulo = MeshInstance3D.new()
	_circulo.name = "CirculoPincel"
	_circulo.visible = false
	ed().visor.add_child(_circulo)


func _mover_circulo(g: Dictionary) -> void:
	if not is_instance_valid(_circulo): return
	_circulo.visible = not g.is_empty()
	if g.is_empty(): return
	var m := ImmediateMesh.new()
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.no_depth_test = true
	material.albedo_color = Color(0.95, 0.35, 0.3) if (borrar_modo or Input.is_key_pressed(KEY_CTRL)) else Color(0.4, 0.9, 0.45)
	m.surface_begin(Mesh.PRIMITIVE_LINE_STRIP, material)
	var r: float = radio.value
	for i in 49:
		var a := TAU * i / 48.0
		m.surface_add_vertex(Vector3(cos(a) * r, 0.03, sin(a) * r))
	m.surface_end()
	_circulo.mesh = m
	var n: Vector3 = g.normal
	_circulo.global_transform = Transform3D(Basis(Quaternion(Vector3.UP, n.normalized())), g.posicion)
