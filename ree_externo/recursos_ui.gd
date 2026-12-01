extends RefCounted
## Panel Materiales: biblioteca de texturas y materiales, materiales del mapa
## y colocacion de la textura (UV). Todo pasa por los comandos de
## addons/editor_nivel/comandos/recursos.gd, los mismos que usa la IA.
##
## Compacto: una barra de iconos con ayuda emergente, un buscador, una
## rejilla de miniaturas y un panel contextual que solo aparece con un
## elemento elegido. Los formularios envian solo los campos tocados, para no
## reescribir valores que el control redondea.

const Estilo := preload("res://ree_externo/estilo.gd")
const Recursos := preload("res://addons/editor_nivel/comandos/recursos.gd")

const VISTAS := ["mapa", "materiales", "texturas"]
const NOMBRES_VISTA := ["En el mapa", "Biblioteca", "Texturas"]
const ICONOS := {
	"importar": '<path d="M12 3v12 M7 10l5 5 5-5 M4 17v4h16v-4"/>',
	"nuevo": '<circle cx="12" cy="12" r="8"/><path d="M12 8v8 M8 12h8"/>',
	"aplicar": '<path d="M4 20l6-2 10-10-4-4L6 14z M14 6l4 4"/>',
	"biblioteca": '<path d="M4 4h4v16H4z M10 4h4v16h-4z M16 5l4 1-3 14-4-1z"/>',
	"borrar": '<path d="M4 6h16 M9 6V3h6v3 M6 6l1 15h10l1-15"/>',
	"girar": '<path d="M20 12a8 8 0 1 1-3-6.2 M20 3v5h-5"/>',
	"voltear": '<path d="M12 3v18 M9 6L3 18h6z M15 6l6 12h-6z"/>',
	"mas": '<path d="M3 3h7 M3 3v7 M21 21h-7 M21 21v-7 M3 3l7 7 M21 21l-7-7"/>',
	"menos": '<path d="M10 3v7H3 M14 21v-7h7 M10 10L3 3 M14 14l7 7"/>',
	"ajustar": '<path d="M3 3h18v18H3z M7 7h10v10H7z"/>',
	"reiniciar": '<path d="M4 12a8 8 0 1 0 3-6.2 M4 3v5h5"/>',
}

var _editor: WeakRef
var raiz: VBoxContainer
var estado: Label
var lista: ItemList
var buscar: LineEdit
var vista: OptionButton
var detalle: VBoxContainer
var titulo: Label
var previa_malla: MeshInstance3D
var campos := {}
var _mostrados := {}
var nuevo_fila: HBoxContainer
var nuevo_nombre: LineEdit
var uv_valores: GridContainer
var uv := {}
var dialogo: FileDialog
var botones := {}
var _datos := {"mapa": [], "materiales": [], "texturas": []}
var _miniaturas := {}
var _elegido: Dictionary = {}
## La linea de estado muestra el aviso de lista vacia: se borra en cuanto
## la lista tiene elementos (p. ej. al reabrir un mapa con materiales).
var _aviso_vacio := false
var _fijando := false
var pbr_panel: VBoxContainer
var _texturas_previa := {}
var autoalinear: CheckBox
var envolver: CheckBox


func _init(editor) -> void:
	_editor = weakref(editor)


func ed():
	return _editor.get_ref()


static func icono(nombre: String) -> Texture2D:
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24"><g fill="none" stroke="#%s" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round">%s</g></svg>' % [Estilo.TEXTO.to_html(false), ICONOS.get(nombre, ICONOS.nuevo)]
	var img := Image.new()
	img.load_svg_from_string(svg, 1.0)
	return ImageTexture.create_from_image(img)


func _boton(nombre: String, ayuda: String, accion: Callable, padre: Node) -> Button:
	var b := Button.new()
	b.icon = icono(nombre)
	b.tooltip_text = ayuda
	b.flat = true
	b.custom_minimum_size = Vector2(32, 32)
	b.pressed.connect(accion)
	padre.add_child(b)
	botones[nombre] = b
	return b


func _nota(t: String, padre: Node) -> Label:
	var l := Label.new()
	l.text = t
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_color_override("font_color", Estilo.APAGADO)
	padre.add_child(l)
	return l


func montar() -> void:
	var e = ed()
	var sc := ScrollContainer.new()
	sc.name = "Materiales"
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	e._panel_der.add_child(sc)
	raiz = VBoxContainer.new()
	raiz.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(raiz)
	var barra := HBoxContainer.new()
	raiz.add_child(barra)
	_boton("importar", "Importar imagen PNG, JPG o WebP a la biblioteca (máx. 32 MB, 8192 px; se conserva hasta 4096 px)", _abrir_importar, barra)
	_boton("nuevo", "Nuevo material de biblioteca (usa la textura elegida si estás en Texturas)", _mostrar_nuevo, barra)
	_boton("aplicar", "Aplicar el material elegido a la selección: caras en modo Caras o piezas enteras", _aplicar, barra)
	_boton("biblioteca", "Guardar el material del mapa en la biblioteca para otros mapas", _a_biblioteca, barra)
	_boton("borrar", "Borrar de la biblioteca (los mapas que lo usan no cambian)", _borrar, barra)
	# Vista y buscador en su propia fila: la barra de iconos no debe
	# ensanchar la columna de herramientas (340 px) ni mover el visor.
	var filtros := HBoxContainer.new()
	raiz.add_child(filtros)
	vista = OptionButton.new()
	vista.fit_to_longest_item = false
	for n in NOMBRES_VISTA: vista.add_item(n)
	vista.tooltip_text = "Qué mostrar: materiales del mapa abierto, materiales de la biblioteca o texturas importadas"
	vista.custom_minimum_size.x = 118
	vista.item_selected.connect(func(_i): _elegido = {}; _rellenar())
	filtros.add_child(vista)
	buscar = LineEdit.new()
	buscar.placeholder_text = "Buscar…"
	buscar.clear_button_enabled = true
	buscar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buscar.custom_minimum_size.x = 80
	buscar.text_changed.connect(func(_t): _rellenar())
	filtros.add_child(buscar)
	nuevo_fila = HBoxContainer.new()
	nuevo_fila.visible = false
	raiz.add_child(nuevo_fila)
	nuevo_nombre = LineEdit.new()
	nuevo_nombre.placeholder_text = "Nombre del material"
	nuevo_nombre.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nuevo_nombre.text_submitted.connect(func(_t): _crear())
	nuevo_fila.add_child(nuevo_nombre)
	var crear := Button.new()
	crear.text = "Crear"
	crear.pressed.connect(_crear)
	nuevo_fila.add_child(crear)
	lista = ItemList.new()
	lista.icon_mode = ItemList.ICON_MODE_TOP
	lista.max_columns = 0
	lista.same_column_width = true
	lista.fixed_column_width = 72
	lista.fixed_icon_size = Vector2i(56, 56)
	lista.custom_minimum_size.y = 200
	lista.max_text_lines = 1
	lista.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	lista.item_selected.connect(_elegir)
	lista.item_activated.connect(func(_i): _aplicar())
	raiz.add_child(lista)
	estado = Label.new()
	estado.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	raiz.add_child(estado)
	_montar_detalle()
	_montar_uv()
	autoalinear = CheckBox.new()
	autoalinear.text = "Alinear con superficies contiguas"
	autoalinear.button_pressed = true
	autoalinear.tooltip_text = "Al aplicar un material, iguala sus UV con las caras vecinas del mismo material. Un paso de deshacer."
	raiz.add_child(autoalinear)
	envolver = CheckBox.new()
	envolver.text = "Continuar también en esquinas"
	envolver.tooltip_text = "Despliega las caras por sus bordes. Un recorrido cerrado puede necesitar una costura."
	raiz.add_child(envolver)
	var alinear := Button.new()
	alinear.text = "Alinear textura de la selección"
	alinear.pressed.connect(func():
		var r := await _comando("alinear_texturas_contiguas", {"esquinas":envolver.button_pressed})
		if r.get("ok",false): _estado("UV alineadas en %d caras; %d costuras en ciclos." % [r.resultado.caras,r.resultado.costuras]))
	raiz.add_child(alinear)
	dialogo = FileDialog.new()
	dialogo.file_mode = FileDialog.FILE_MODE_OPEN_FILES
	dialogo.access = FileDialog.ACCESS_FILESYSTEM
	dialogo.use_native_dialog = true
	dialogo.title = "Importar imágenes"
	dialogo.filters = PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp ; Imágenes"])
	dialogo.files_selected.connect(importar)
	e.add_child(dialogo)
	sincronizar()


func _deslizador(clave: String, texto: String, ayuda: String, maximo := 1.0, padre: Node = null) -> void:
	var fila := HBoxContainer.new()
	(padre if padre != null else detalle).add_child(fila)
	var l := Label.new()
	l.text = texto
	l.custom_minimum_size.x = 84
	l.tooltip_text = ayuda
	l.mouse_filter = Control.MOUSE_FILTER_PASS
	fila.add_child(l)
	var s := HSlider.new()
	s.min_value = 0
	s.max_value = maximo
	s.step = 0.01
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.tooltip_text = ayuda
	fila.add_child(s)
	var v := Label.new()
	v.custom_minimum_size.x = 34
	fila.add_child(v)
	s.value_changed.connect(func(x): v.text = "%.2f" % x; _previa())
	campos[clave] = s


func _opciones(clave: String, texto: String, valores: Array, nombres: Array, ayuda: String, padre: Node = null) -> void:
	var fila := HBoxContainer.new()
	(padre if padre != null else detalle).add_child(fila)
	var l := Label.new()
	l.text = texto
	l.custom_minimum_size.x = 84
	fila.add_child(l)
	var o := OptionButton.new()
	o.fit_to_longest_item = false
	o.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	o.custom_minimum_size.x = 60
	for n in nombres: o.add_item(n)
	o.set_meta("valores", valores)
	o.tooltip_text = ayuda
	o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	o.item_selected.connect(func(_i): _previa())
	fila.add_child(o)
	campos[clave] = o


func _montar_detalle() -> void:
	detalle = VBoxContainer.new()
	detalle.visible = false
	raiz.add_child(detalle)
	var cab := HBoxContainer.new()
	detalle.add_child(cab)
	var vp := SubViewportContainer.new()
	vp.custom_minimum_size = Vector2(72, 72)
	vp.stretch = true
	cab.add_child(vp)
	var sub := SubViewport.new()
	sub.own_world_3d = true
	sub.transparent_bg = true
	sub.size = Vector2i(72, 72)
	sub.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	vp.add_child(sub)
	previa_malla = MeshInstance3D.new()
	var esfera := SphereMesh.new()
	esfera.radial_segments = 32
	esfera.rings = 16
	previa_malla.mesh = esfera
	sub.add_child(previa_malla)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 0, 2.6)
	cam.fov = 40
	sub.add_child(cam)
	var luz := DirectionalLight3D.new()
	luz.rotation_degrees = Vector3(-40, 35, 0)
	sub.add_child(luz)
	var amb := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.5, 0.52, 0.55)
	amb.environment = env
	sub.add_child(amb)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cab.add_child(info)
	titulo = Label.new()
	titulo.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_child(titulo)
	var color := ColorPickerButton.new()
	color.custom_minimum_size.y = 26
	color.edit_alpha = false
	color.tooltip_text = "Color: tiñe la textura (blanco = sin teñir)"
	color.color_changed.connect(func(_c): _previa())
	info.add_child(color)
	campos.color = color
	_opciones("textura", "Textura", [], [], "Imagen de la biblioteca. Importa más con el primer botón.")
	_deslizador("rugosidad", "Rugosidad", "0 brillante, 1 mate")
	_deslizador("metalico", "Metálico", "0 piedra, madera, plástico; 1 metal")
	_opciones("transparencia", "Transparencia", Recursos.TRANSPARENCIAS, ["Opaco", "Cristal (mezcla)", "Recorte (rejillas, hojas)"], "Recorte usa la transparencia de la imagen; mezcla usa Alfa")
	_deslizador("alfa", "Alfa", "Opacidad en modo cristal")
	_opciones("filtrado", "Filtrado", Recursos.FILTRADOS, ["Suave", "Pixelado (retro)"], "Cómo se ve la textura de cerca")
	var avanzado := Button.new()
	avanzado.text = "Relieve, rugosidad y emisión"
	avanzado.toggle_mode = true
	avanzado.tooltip_text = "Mapas adicionales opcionales. Usa las mismas texturas de la biblioteca."
	detalle.add_child(avanzado)
	pbr_panel = VBoxContainer.new()
	pbr_panel.visible = false
	detalle.add_child(pbr_panel)
	avanzado.toggled.connect(func(v): pbr_panel.visible = v)
	_opciones("textura_normal", "Relieve", [], [], "Mapa normal OpenGL (Y+). Simula detalle de luz, sin cambiar forma ni colisión.", pbr_panel)
	_deslizador("fuerza_normal", "Intensidad", "Relieve del mapa normal: 0 lo apaga; 1 conserva la intensidad original.", 8.0, pbr_panel)
	_opciones("textura_rugosidad", "Rugosidad", [], [], "Imagen de rugosidad: blanco mate, negro brillante. Se multiplica por el valor Rugosidad.", pbr_panel)
	_opciones("canal_rugosidad", "Canal", Recursos.CANALES, ["Rojo", "Verde (ORM)", "Azul", "Alfa", "Gris"], "Canal que contiene la rugosidad. Permite usar imágenes empaquetadas.", pbr_panel)
	_opciones("textura_emision", "Emisión", [], [], "Imagen de zonas luminosas. La emisión no ilumina objetos cercanos: usa una luz para ello.", pbr_panel)
	_opciones("modo_emision", "Combinar", Recursos.MODOS_EMISION, ["Color + mapa", "Color × mapa"], "Sumar añade el color. Multiplicar tiñe la imagen (blanco conserva sus colores).", pbr_panel)
	var fila_emision := HBoxContainer.new()
	pbr_panel.add_child(fila_emision)
	var etiqueta_emision := _nota("Color emisión", fila_emision)
	etiqueta_emision.custom_minimum_size.x = 84
	var emisivo := ColorPickerButton.new()
	emisivo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	emisivo.custom_minimum_size.y = 26
	emisivo.edit_alpha = false
	emisivo.color_changed.connect(func(_c): _previa())
	fila_emision.add_child(emisivo)
	campos.color_emision = emisivo
	_deslizador("energia_emision", "Energía", "Intensidad emisiva. Cero la apaga. El brillo de pantalla depende del entorno y del renderer.", 16.0, pbr_panel)
	var guardar := Button.new()
	guardar.text = "Guardar cambios"
	guardar.tooltip_text = "Mapa: cambia todas las caras con este material (un paso de deshacer). Biblioteca: no altera mapas que ya lo usan."
	guardar.pressed.connect(_guardar_detalle)
	detalle.add_child(guardar)


func _montar_uv() -> void:
	var t := Label.new()
	t.text = "Colocar textura en la selección"
	t.add_theme_color_override("font_color", Estilo.ACENTO)
	raiz.add_child(t)
	var fila := HBoxContainer.new()
	raiz.add_child(fila)
	_boton("girar", "Girar 90°", func(): _uv("relativo", [1, 1], 90, [0, 0]), fila)
	_boton("voltear", "Voltear horizontal", func(): _uv("relativo", [-1, 1], 0, [0, 0]), fila)
	_boton("mas", "Textura el doble de grande", func(): _uv("relativo", [2, 2], 0, [0, 0]), fila)
	_boton("menos", "Textura la mitad de grande (más repeticiones)", func(): _uv("relativo", [0.5, 0.5], 0, [0, 0]), fila)
	_boton("ajustar", "Ajustar: una copia de la textura cubre cada cara", func(): _uv("ajustar", [1, 1], 0, [0, 0]), fila)
	_boton("reiniciar", "Volver a la proyección por defecto (2 m por repetición)", func(): _uv("reiniciar", [1, 1], 0, [0, 0]), fila)
	var valores := Button.new()
	valores.text = "Valores exactos"
	valores.toggle_mode = true
	valores.flat = true
	valores.alignment = HORIZONTAL_ALIGNMENT_LEFT
	raiz.add_child(valores)
	uv_valores = GridContainer.new()
	uv_valores.columns = 3
	uv_valores.visible = false
	raiz.add_child(uv_valores)
	valores.toggled.connect(func(on): uv_valores.visible = on; if on: _leer_uv())
	for d in [["escala_x", "Escala X", 1.0], ["escala_y", "Escala Y", 1.0], ["giro", "Giro °", 0.0], ["desp_x", "Desplaz. X", 0.0], ["desp_y", "Desplaz. Y", 0.0]]:
		var l := Label.new()
		l.text = d[1]
		uv_valores.add_child(l)
		var s := SpinBox.new()
		s.min_value = -1000
		s.max_value = 1000
		s.step = 0.01
		s.value = d[2]
		s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		uv_valores.add_child(s)
		uv_valores.add_child(Control.new())
		uv[d[0]] = s
	var aplicar := Button.new()
	aplicar.text = "Aplicar valores"
	aplicar.tooltip_text = "Escala 2 = textura el doble de grande; desplazamiento en repeticiones"
	aplicar.pressed.connect(func(): _uv("absoluto", [uv.escala_x.value, uv.escala_y.value], uv.giro.value, [uv.desp_x.value, uv.desp_y.value]))
	uv_valores.add_child(aplicar)


# --- datos -------------------------------------------------------------------

func _servicio():
	return ed().servicio


func _comando(nombre: String, args: Dictionary) -> Dictionary:
	var r: Dictionary = await ed()._ejecutar(nombre, args)
	if not r.get("ok", false):
		var e: Array = r.get("errores", [])
		_estado(str(e[0].get("mensaje", "Error")) if not e.is_empty() else "No se pudo completar.", true)
	return r


func _estado(t: String, error := false) -> void:
	if estado == null: return
	_aviso_vacio = false
	estado.text = t
	estado.add_theme_color_override("font_color", Color("e06c6c") if error else Estilo.APAGADO)


func sincronizar() -> void:
	if raiz == null or ed() == null: return
	_datos = _listar_directo()
	_rellenar()


## Lectura sin pasar por el bus: sincronizar se llama tras cada comando y
## un comando de lectura dentro de otro daria "ocupado".
func _listar_directo() -> Dictionary:
	var m = _modulo()
	return m._listar({"buscar": ""}, null) if m != null else {"mapa": [], "materiales": [], "texturas": []}


func _modulo():
	for m in _servicio().modulos:
		if m.get_script() == Recursos: return m
	return null


func _ruta_textura(id: String) -> String:
	var m = _modulo()
	return m._ruta_textura(id) if m != null else ""


func _rellenar() -> void:
	if lista == null: return
	var clave: String = VISTAS[vista.selected]
	var filtro := buscar.text.strip_edges().to_lower()
	lista.clear()
	for d in _datos.get(clave, []):
		var nombre := str(d.get("nombre", d.get("id", "")))
		if filtro != "" and not nombre.to_lower().contains(filtro) and not str(d.get("id", "")).contains(filtro): continue
		var i := lista.add_item(nombre, _miniatura(clave, d))
		lista.set_item_metadata(i, d)
		lista.set_item_tooltip(i, _ayuda(clave, d))
		if not _elegido.is_empty() and _misma(_elegido, d): lista.select(i)
	var vacio := lista.item_count == 0
	if vacio:
		_estado({"mapa": "El mapa aún no tiene materiales: aplica uno de la Biblioteca.", "materiales": "Biblioteca vacía: importa una imagen y crea un material.", "texturas": "Sin texturas: usa el primer botón para importar PNG, JPG o WebP."}[clave])
		_aviso_vacio = true
	elif _aviso_vacio:
		_estado("")
	botones.biblioteca.disabled = clave != "mapa"
	botones.borrar.disabled = clave == "mapa"
	botones.aplicar.disabled = clave == "texturas"
	if lista.get_selected_items().is_empty():
		_elegido = {}
		detalle.visible = false


static func _misma(a: Dictionary, b: Dictionary) -> bool:
	if a.has("referencia") and b.has("referencia"): return a.referencia == b.referencia
	return a.get("id", "_a") == b.get("id", "_b")


func _ayuda(clave: String, d: Dictionary) -> String:
	match clave:
		"mapa": return "%s\n%d caras en %d piezas%s" % [d.nombre, d.caras, d.piezas, "" if d.biblioteca == "" else "\nDe la biblioteca: " + d.biblioteca]
		"materiales": return "%s\nTextura: %s · rugosidad %.2f · %s" % [d.nombre, d.textura if d.textura != "" else "ninguna", d.rugosidad, d.transparencia]
	return "%s\n%d×%d px" % [d.nombre, d.get("ancho", 0), d.get("alto", 0)]


func _miniatura(clave: String, d: Dictionary) -> Texture2D:
	var img: Image = null
	var color := Color.WHITE
	var llave := ""
	match clave:
		"texturas":
			llave = "t:" + str(d.id) + FileAccess.get_md5(str(d.ruta))
			if not _miniaturas.has(llave): img = _png(str(d.ruta))
		"materiales":
			color = Color(d.color[0], d.color[1], d.color[2])
			var ruta: String = _ruta_textura(str(d.textura)) if str(d.textura) != "" else ""
			llave = "m:%s:%s:%s" % [d.id, d.version, FileAccess.get_md5(ruta) if ruta != "" else ""]
			if not _miniaturas.has(llave) and ruta != "": img = _png(ruta)
		"mapa":
			var m: Material = _material_mapa(d.referencia)
			if m is BaseMaterial3D:
				color = m.albedo_color
				llave = "p:%d" % m.get_instance_id()
				if not _miniaturas.has(llave) and m.albedo_texture != null: img = m.albedo_texture.get_image()
	if _miniaturas.has(llave): return _miniaturas[llave]
	if img == null:
		img = Image.create(8, 8, false, Image.FORMAT_RGBA8)
		img.fill(Color.WHITE)
	else:
		img = img.duplicate()
		if img.is_compressed(): img.decompress()
		img.clear_mipmaps()
		img.convert(Image.FORMAT_RGBA8)
	img.resize(56, 56, Image.INTERPOLATE_BILINEAR)
	if color != Color.WHITE:
		for x in 56:
			for y in 56:
				img.set_pixel(x, y, img.get_pixel(x, y) * Color(color.r, color.g, color.b, 1))
	var t := ImageTexture.create_from_image(img)
	if llave != "": _miniaturas[llave] = t
	return t


static func _png(ruta: String) -> Image:
	var img := Image.new()
	var b := FileAccess.get_file_as_bytes(ruta)
	return img if not b.is_empty() and img.load_png_from_buffer(b) == OK else null


func _material_mapa(ref: Dictionary) -> Material:
	var n: Node = _servicio().indice.buscar(ed().contexto.raiz(), str(ref.nodo))
	if n == null or not "datos" in n or n.datos == null: return null
	var r: int = int(ref.ranura)
	return n.datos.materiales[r] if r >= 0 and r < n.datos.materiales.size() else null


# --- detalle -----------------------------------------------------------------

func _elegir(i: int) -> void:
	# Solo conservar las imagenes de esta ficha, no todas las de la biblioteca.
	_texturas_previa.clear()
	_elegido = lista.get_item_metadata(i)
	nuevo_fila.visible = false
	var clave: String = VISTAS[vista.selected]
	if clave == "texturas":
		detalle.visible = false
		_estado("Textura %s. Pulsa + para crear un material con ella." % _elegido.nombre)
		return
	var d: Dictionary = _elegido
	if clave == "mapa" and not d.get("estandar", false):
		detalle.visible = false
		_estado("Material %s (%s): se puede aplicar pero no editar aquí." % [d.nombre, d.clase])
		return
	detalle.visible = true
	titulo.text = d.nombre + ("\nEn el mapa: %d caras" % d.caras if clave == "mapa" else "\nBiblioteca")
	var valores := Recursos.POR_DEFECTO.duplicate(true)
	for k in valores: valores[k] = d.get(k, valores[k])
	for k in Recursos.TEXTURAS:
		var tex: OptionButton = campos[k]
		tex.clear()
		var ids := [""]
		if clave == "mapa" and d.get(k, false):
			ids = [null, ""]
			tex.add_item("(la actual)")
		tex.add_item("(sin textura)")
		for t in _datos.texturas:
			tex.add_item(str(t.nombre))
			ids.append(t.id)
		tex.set_meta("valores", ids)
		valores[k] = (null if d.get(k, false) else "") if clave == "mapa" else d.get(k, "")
	_fijar(valores)
	_mostrados = _leer()
	_previa()
	_estado("Elegido. Doble clic o el pincel lo aplica a la selección.")


func _fijar(v: Dictionary) -> void:
	_fijando = true
	campos.color.color = Color(v.color[0], v.color[1], v.color[2])
	campos.color_emision.color = Color(v.color_emision[0], v.color_emision[1], v.color_emision[2])
	for k in ["rugosidad", "metalico", "alfa", "fuerza_normal", "energia_emision"]: campos[k].set_value_no_signal(float(v[k])); campos[k].value_changed.emit(float(v[k]))
	for k in ["transparencia", "filtrado", "canal_rugosidad", "modo_emision"] + Recursos.TEXTURAS.keys():
		var o: OptionButton = campos[k]
		o.select(maxi(0, (o.get_meta("valores") as Array).find(v[k])))
	_fijando = false


func _leer() -> Dictionary:
	var c: Color = campos.color.color
	var d := {"color": [c.r, c.g, c.b]}
	var em: Color = campos.color_emision.color
	d.color_emision = [em.r, em.g, em.b]
	for k in ["rugosidad", "metalico", "alfa", "fuerza_normal", "energia_emision"]: d[k] = campos[k].value
	for k in ["transparencia", "filtrado", "canal_rugosidad", "modo_emision"] + Recursos.TEXTURAS.keys():
		var o: OptionButton = campos[k]
		d[k] = (o.get_meta("valores") as Array)[o.selected] if o.selected >= 0 else null
	return d


## Solo lo que el usuario cambio respecto a lo mostrado.
func tocados() -> Dictionary:
	var actual := _leer()
	var salida := {}
	for k in actual:
		if actual[k] != _mostrados.get(k) and actual[k] != null: salida[k] = actual[k]
	return salida


func _previa() -> void:
	if _fijando or previa_malla == null or _elegido.is_empty(): return
	var actual: Material = _material_mapa(_elegido.referencia) if VISTAS[vista.selected] == "mapa" else null
	var m: BaseMaterial3D = actual.duplicate() if actual is BaseMaterial3D else StandardMaterial3D.new()
	var d := tocados() if actual is BaseMaterial3D else _leer()
	for k in d.keys():
		if d[k] == null: d.erase(k)
	var error: Variant = _modulo()._aplicar_campos(m, d, _textura_previa)
	if error != null: return
	previa_malla.material_override = m


func _textura_previa(id: String, normal: bool) -> Variant:
	var clave := id + (":normal" if normal else ":color")
	if _texturas_previa.has(clave): return _texturas_previa[clave]
	var tex: Variant = _modulo()._textura_mapa(id, normal)
	if tex is Dictionary: return tex
	# Cuatro canales: acotar tambien al cambiar de imagen dentro de una ficha.
	if _texturas_previa.size() >= 4: _texturas_previa.erase(_texturas_previa.keys()[0])
	_texturas_previa[clave] = tex
	return tex


func _guardar_detalle() -> void:
	var cambios := tocados()
	if cambios.is_empty():
		_estado("No has cambiado nada.")
		return
	var r: Dictionary
	if VISTAS[vista.selected] == "mapa":
		var args := {"referencia": _elegido.referencia}
		args.merge(cambios)
		r = await _comando("editar_material_mapa", args)
		if r.get("ok", false):
			# El material del mapa es otra instancia: se sigue por su referencia
			# y lo mostrado pasa a ser lo guardado.
			_mostrados = _leer()
			sincronizar()
			_estado("Material cambiado en %d piezas. Ctrl+Z lo deshace." % r.resultado.piezas)
	else:
		var args := {"material": _elegido.id}
		args.merge(cambios)
		r = await _comando("configurar_material_biblioteca", args)
		if r.get("ok", false):
			_mostrados = _leer()
			_elegido = r.resultado
			sincronizar()
			_estado("Guardado en la biblioteca (versión %d). Los mapas que ya lo usan no cambian." % r.resultado.version)


# --- acciones ----------------------------------------------------------------

func _abrir_importar() -> void:
	dialogo.popup_centered_ratio(0.6)


func importar(rutas: PackedStringArray) -> void:
	var hechas := []
	for ruta in rutas:
		var r := await _comando("importar_textura", {"archivo": ruta.replace("\\", "/")})
		if not r.get("ok", false): return
		hechas.append(r.resultado.nombre + (" (reducida a %d px)" % maxi(r.resultado.ancho, r.resultado.alto) if r.resultado.reducida else ""))
	vista.select(VISTAS.find("texturas"))
	sincronizar()
	_estado("Importadas: %s. Elige una y pulsa + para crear su material." % ", ".join(hechas))


func _mostrar_nuevo() -> void:
	nuevo_fila.visible = true
	nuevo_nombre.text = str(_elegido.get("nombre", "")) if VISTAS[vista.selected] == "texturas" else ""
	nuevo_nombre.grab_focus()


func _crear() -> void:
	var nombre := nuevo_nombre.text.strip_edges()
	if nombre == "":
		_estado("Escribe un nombre para el material.", true)
		return
	var args := {"nombre": nombre}
	if VISTAS[vista.selected] == "texturas" and not _elegido.is_empty():
		args.textura = _elegido.id
		args.color = [1.0, 1.0, 1.0]
	var r := await _comando("crear_material", args)
	if not r.get("ok", false): return
	nuevo_fila.visible = false
	vista.select(VISTAS.find("materiales"))
	_elegido = r.resultado
	sincronizar()
	for i in lista.item_count:
		if lista.get_item_metadata(i).get("id", "") == r.resultado.id:
			lista.select(i)
			_elegir(i)
	_estado("Material %s creado. Selecciona piezas o caras y pulsa el pincel." % nombre)


func _aplicar() -> void:
	if _elegido.is_empty():
		_estado("Elige primero un material de la lista.", true)
		return
	var clave: String = VISTAS[vista.selected]
	if clave == "texturas":
		_estado("Las texturas se usan dentro de un material: pulsa + para crearlo.", true)
		return
	var args := {"material": _elegido.id} if clave == "materiales" else {"referencia": _elegido.referencia}
	args.alinear_contiguas = autoalinear.button_pressed
	args.esquinas = envolver.button_pressed
	var r := await _comando("aplicar_material_recurso", args)
	if r.get("ok", false): _estado("Aplicado a %d caras. Ctrl+Z lo deshace." % r.resultado.caras)


func _a_biblioteca() -> void:
	if _elegido.is_empty() or VISTAS[vista.selected] != "mapa":
		_estado("Elige un material de En el mapa.", true)
		return
	var r := await _comando("guardar_en_biblioteca", {"referencia": _elegido.referencia, "nombre": str(_elegido.nombre)})
	if r.get("ok", false):
		sincronizar()
		_estado("Guardado en la biblioteca como %s." % r.resultado.nombre)


func _borrar() -> void:
	if _elegido.is_empty() or VISTAS[vista.selected] == "mapa":
		_estado("Elige un material o una textura de la biblioteca.", true)
		return
	var tipo := "textura" if VISTAS[vista.selected] == "texturas" else "material"
	var r := await _comando("borrar_recurso", {"tipo": tipo, "id": _elegido.id})
	if r.get("ok", false):
		_elegido = {}
		sincronizar()
		_estado("Borrado de la biblioteca. Los mapas que lo usaban lo conservan.")


func _uv(modo: String, escala: Array, giro: float, desp: Array) -> void:
	var r := await _comando("ajustar_uv", {"modo": modo, "escala": escala, "giro": giro, "desplazamiento": desp})
	if r.get("ok", false):
		_estado("Textura colocada en %d caras. Ctrl+Z lo deshace." % r.resultado.caras)
		if uv_valores.visible: _leer_uv()


## Rellena los valores exactos con la primera cara seleccionada.
func _leer_uv() -> void:
	var s = _servicio()
	var m = _modulo()
	if m == null: return
	for id in s.subseleccion:
		var caras: Array = s.subseleccion[id].caras
		if caras.is_empty(): continue
		var r: Dictionary = m._consultar_uv({"nodo": id, "cara": caras[0]}, null)
		if r.has("error"): return
		uv.escala_x.value = r.escala[0]
		uv.escala_y.value = r.escala[1]
		uv.giro.value = r.giro
		uv.desp_x.value = r.desplazamiento[0]
		uv.desp_y.value = r.desplazamiento[1]
		return
