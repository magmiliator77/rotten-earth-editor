extends RefCounted
## Colores de la interfaz. El entorno 3D del mapa no depende de este tema.

const CONFIG := "user://interfaz.cfg"
const NOMBRES := ["Oscuro", "Blanco", "Azul", "Arena"]
const PALETAS := {
	"Oscuro": {"fondo":"181b20", "panel":"22262d", "borde":"363d47", "texto":"e0e5eb", "apagado":"a3aebb", "acento":"efae57", "boton":"292e36", "hover":"363e49", "seleccion":"51402c", "campo":"191d23", "deshabilitado":"737d8a"},
	"Blanco": {"fondo":"e5e7ea", "panel":"f6f7f9", "borde":"b8bec7", "texto":"202731", "apagado":"536170", "acento":"245f91", "boton":"eef0f3", "hover":"dce7f1", "seleccion":"cbdfee", "campo":"ffffff", "deshabilitado":"717983"},
	"Azul": {"fondo":"111c2c", "panel":"192b40", "borde":"35516a", "texto":"e1edf9", "apagado":"a7bdd3", "acento":"77d5f3", "boton":"233a53", "hover":"304e6c", "seleccion":"244e69", "campo":"132237", "deshabilitado":"7890a6"},
	"Arena": {"fondo":"e5dfd3", "panel":"f6f0e5", "borde":"b9aa94", "texto":"352f28", "apagado":"675c4d", "acento":"8d4526", "boton":"ece3d4", "hover":"e3d3bd", "seleccion":"e6c5a6", "campo":"fffaf0", "deshabilitado":"82786c"},
}
static var actual := "Oscuro"
static var FONDO := Color("181b20")
static var PANEL := Color("22262d")
static var BORDE := Color("363d47")
static var TEXTO := Color("e0e5eb")
static var APAGADO := Color("a3aebb")
static var ACENTO := Color("efae57")
static var _iconos := {}


static func color(rol: String) -> Color:
	return Color(PALETAS[actual][rol])


static func usar(nombre: String) -> void:
	actual = nombre if PALETAS.has(nombre) else "Oscuro"
	FONDO = color("fondo")
	PANEL = color("panel")
	BORDE = color("borde")
	TEXTO = color("texto")
	APAGADO = color("apagado")
	ACENTO = color("acento")
	for ficha in _iconos.values():
		var tinta: Color = color(ficha.rol) if ficha.rol != "fijo" else ficha.color
		(ficha.textura as ImageTexture).update(_imagen_icono(ficha.nombre, tinta))


static func cargar() -> String:
	var cfg := ConfigFile.new()
	if cfg.load(CONFIG) == OK:
		var nombre := str(cfg.get_value("interfaz", "tema", "Oscuro"))
		if PALETAS.has(nombre): return nombre
	return "Oscuro"


static func guardar(nombre: String) -> Error:
	if not PALETAS.has(nombre): return ERR_INVALID_PARAMETER
	var cfg := ConfigFile.new()
	cfg.load(CONFIG)
	cfg.set_value("interfaz", "tema", nombre)
	return cfg.save(CONFIG)


static func caja(fondo: Color, borde: Color = Color.TRANSPARENT, radio: int = 5, margen: int = 8) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = fondo
	s.border_color = borde
	s.set_border_width_all(1)
	s.set_corner_radius_all(2 if actual == "Blanco" else radio)
	s.content_margin_left = margen
	s.content_margin_right = margen
	s.content_margin_top = margen
	s.content_margin_bottom = margen
	return s


static func tema() -> Theme:
	var t := Theme.new()
	t.default_font_size = 14
	for tipo in ["Label", "Button", "OptionButton", "MenuButton", "LineEdit", "TextEdit", "Tree", "ItemList", "TabContainer", "TabBar", "PopupMenu", "CheckButton", "CheckBox", "SpinBox", "RichTextLabel", "TooltipLabel"]:
		for clave in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color", "font_selected_color", "default_color"]:
			t.set_color(clave, tipo, TEXTO)
		t.set_color("font_disabled_color", tipo, color("deshabilitado"))
		t.set_color("font_outline_color", tipo, Color.TRANSPARENT)
		t.set_color("font_unselected_color", tipo, APAGADO)
		t.set_color("font_placeholder_color", tipo, APAGADO)
		t.set_color("selection_color", tipo, color("seleccion"))
		t.set_color("caret_color", tipo, TEXTO)
	for tipo in ["Button", "OptionButton", "MenuButton", "CheckButton", "CheckBox"]:
		t.set_stylebox("normal", tipo, caja(color("boton"), BORDE, 5, 7))
		t.set_stylebox("hover", tipo, caja(color("hover"), ACENTO, 5, 7))
		t.set_stylebox("pressed", tipo, caja(color("seleccion"), ACENTO, 5, 7))
		t.set_stylebox("hover_pressed", tipo, caja(color("seleccion"), ACENTO, 5, 7))
		t.set_stylebox("disabled", tipo, caja(PANEL, BORDE, 5, 7))
		t.set_stylebox("focus", tipo, caja(Color.TRANSPARENT, ACENTO, 5, 7))
		t.set_color("icon_normal_color", tipo, TEXTO)
		t.set_color("icon_hover_color", tipo, TEXTO)
		t.set_color("icon_pressed_color", tipo, TEXTO)
	for tipo in ["LineEdit", "TextEdit", "SpinBox", "RichTextLabel"]:
		t.set_stylebox("normal", tipo, caja(color("campo"), BORDE, 4, 6))
		t.set_stylebox("read_only", tipo, caja(PANEL, BORDE, 4, 6))
		t.set_stylebox("focus", tipo, caja(Color.TRANSPARENT, ACENTO, 4, 6))
	for tipo in ["Tree", "ItemList"]:
		t.set_stylebox("panel", tipo, caja(color("campo"), BORDE, 4, 4))
		for estado in ["selected", "selected_focus", "cursor", "cursor_unfocused"]:
			t.set_stylebox(estado, tipo, caja(color("seleccion"), ACENTO, 3, 4))
		t.set_stylebox("hovered", tipo, caja(color("hover"), Color.TRANSPARENT, 3, 4))
		t.set_color("guide_color", tipo, BORDE)
		t.set_color("drop_position_color", tipo, ACENTO)
	t.set_constant("v_separation", "Tree", 7)
	t.set_constant("modulate_arrow", "OptionButton", 1)
	for tipo in ["TabContainer", "TabBar"]:
		t.set_stylebox("panel", tipo, caja(PANEL, BORDE, 5, 10))
		t.set_stylebox("tab_selected", tipo, caja(PANEL, BORDE, 4, 8))
		t.set_stylebox("tab_unselected", tipo, caja(color("boton"), Color.TRANSPARENT, 4, 8))
		t.set_stylebox("tab_hovered", tipo, caja(color("hover"), BORDE, 4, 8))
	t.set_stylebox("panel", "PanelContainer", caja(PANEL, BORDE))
	t.set_stylebox("panel", "Panel", caja(PANEL, BORDE))
	t.set_stylebox("embedded_border", "Window", caja(PANEL, BORDE, 5, 12))
	t.set_color("title_color", "Window", TEXTO)
	t.set_stylebox("panel", "PopupMenu", caja(PANEL, BORDE, 6, 8))
	t.set_stylebox("hover", "PopupMenu", caja(color("seleccion"), ACENTO, 3, 4))
	t.set_stylebox("panel", "PopupPanel", caja(PANEL, BORDE))
	t.set_stylebox("panel", "TooltipPanel", caja(PANEL, BORDE, 5, 8))
	for tipo in ["HSeparator", "VSeparator"]:
		t.set_stylebox("separator", tipo, caja(BORDE, Color.TRANSPARENT, 0, 0))
	for tipo in ["HScrollBar", "VScrollBar"]:
		t.set_stylebox("scroll", tipo, caja(FONDO, Color.TRANSPARENT, 3, 2))
		t.set_stylebox("grabber", tipo, caja(BORDE, Color.TRANSPARENT, 3, 2))
		t.set_stylebox("grabber_highlight", tipo, caja(APAGADO, Color.TRANSPARENT, 3, 2))
		t.set_stylebox("grabber_pressed", tipo, caja(ACENTO, Color.TRANSPARENT, 3, 2))
	t.set_constant("separation", "VBoxContainer", 9)
	t.set_constant("separation", "HBoxContainer", 7)
	t.set_constant("separation", "HSplitContainer", 9)
	return t


## Actualiza los colores asignados por los inspectores sin reconstruir el
## árbol, perder el foco ni tocar el mapa o su historial.
static func recolorear(nodo: Node, anterior: Dictionary, nuevo: Theme) -> void:
	if nodo is Control:
		for propiedad in nodo.get_property_list():
			var ruta := str(propiedad.name)
			if ruta.begins_with("theme_override_colors/"):
				var tinta: Variant = nodo.get(ruta)
				if tinta is Color:
					for rol in ["fondo", "panel", "borde", "texto", "apagado", "acento"]:
						if tinta.is_equal_approx(Color(anterior[rol])):
							nodo.set(ruta, color(rol))
							break
	if nodo is Window: nodo.theme = nuevo
	for hijo in nodo.get_children(): recolorear(hijo, anterior, nuevo)


static func icono(nombre: String, tinta: Color = Color.TRANSPARENT) -> Texture2D:
	var rol := "fijo"
	if tinta == Color.TRANSPARENT or tinta.is_equal_approx(TEXTO): rol = "texto"
	elif tinta.is_equal_approx(APAGADO): rol = "apagado"
	elif tinta.is_equal_approx(ACENTO): rol = "acento"
	var clave := nombre + ":" + (tinta.to_html() if rol == "fijo" else rol)
	if not _iconos.has(clave):
		var c := tinta if rol == "fijo" else color(rol)
		_iconos[clave] = {"nombre":nombre, "rol":rol, "color":tinta, "textura":ImageTexture.create_from_image(_imagen_icono(nombre, c))}
	return _iconos[clave].textura


static func _imagen_icono(nombre: String, color: Color) -> Image:
	var formas := {
		"nuevo": '<path d="M6 3h9l4 4v14H6z M14 3v5h5 M9 14h7 M12.5 10.5v7"/>',
		"abrir": '<path d="M3 7V4h7l2 3h9v13H3z M3 11h18"/>',
		"guardar": '<path d="M4 3h14l3 3v15H4z M8 3v7h9V3 M8 21v-7h9v7"/>',
		"deshacer": '<path d="M8 5L3 10l5 5 M3 10h10a6 6 0 0 1 0 12"/>',
		"rehacer": '<path d="M16 5l5 5-5 5 M21 10h-10a6 6 0 0 0 0 12"/>',
		"caja": '<path d="M12 2L2 7v11l10 5 10-5V7z M2 7l10 5 10-5 M12 12v11"/>',
		"rampa": '<path d="M3 18l16-14v14l-7 4z M3 18h16 M19 4l4 3v14l-4-3"/>',
		"suelo": '<path d="M2 13l13-7 8 5-13 7z M2 13v3l8 5 13-7v-3 M10 18v3"/>',
		"muro": '<path d="M4 5l13-3v17L4 22z M17 2l5 3v17l-5-3 M4 22l5 2 13-2"/>',
		"mover": '<path d="M12 2v20 M2 12h20 M9 5l3-3 3 3 M9 19l3 3 3-3 M5 9l-3 3 3 3 M19 9l3 3-3 3"/>',
		"centrar": '<path d="M3 8V3h5 M16 3h5v5 M3 16v5h5 M16 21h5v-5"/><circle cx="12" cy="12" r="4"/>',
		"rejilla": '<path d="M3 3h18v18H3z M9 3v18 M15 3v18 M3 9h18 M3 15h18"/>',
		"borrar": '<path d="M4 6h16 M9 6V3h6v3 M6 6l1 16h10l1-16 M10 10v8 M14 10v8"/>',
		"maximizar": '<path d="M3 9V3h6 M15 3h6v6 M3 15v6h6 M15 21h6v-6"/>',
		"flecha": '<path d="M5 3l14 10-7 1-3 7z"/>',
		"jugar": '<path d="M7 4l13 8-13 8z"/>',
		"exportar": '<path d="M12 3v12 M7 10l5 5 5-5 M4 17v4h16v-4"/>',
		"ajustes": '<circle cx="12" cy="12" r="3.5"/><path d="M12 2v4 M12 18v4 M2 12h4 M18 12h4 M5 5l3 3 M16 16l3 3 M5 19l3-3 M16 8l3-3"/>',
		"material": '<path d="M4 4h16v16H4z M4 12h16 M12 4v16 M4 4l16 16"/><circle cx="8" cy="8" r="1"/>',
		"luz": '<circle cx="12" cy="10" r="5"/><path d="M9 14v5h6v-5 M10 22h4 M12 1v2 M3 10H1 M23 10h-2 M4 3l2 2 M20 3l-2 2"/>',
		"actor": '<circle cx="12" cy="5" r="3"/><path d="M5 22v-5a7 7 0 0 1 14 0v5 M8 14l4 4 4-4"/>',
		"enemigo": '<path d="M7 17H5v-5a7 7 0 0 1 14 0v5h-2v5H7z M10 22v-3 M14 22v-3"/><circle cx="9" cy="12" r="1.5"/><circle cx="15" cy="12" r="1.5"/><path d="M11 16h2"/>',
		"propiedades": '<path d="M3 6h18 M3 12h18 M3 18h18"/><path d="M8 3v6 M16 9v6 M10 15v6"/>',
		"enlaces": '<circle cx="5" cy="6" r="3"/><circle cx="19" cy="6" r="3"/><circle cx="12" cy="20" r="3"/><path d="M8 6h8 M6 9l5 8 M18 9l-5 8"/>',
		"ambiente": '<path d="M2 17h21 M4 21h17 M3 13l6-8 6 8 M13 13l4-5 5 5"/><circle cx="19" cy="4" r="2"/>',
	}
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 25 25"><g fill="none" stroke="#%s" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round">%s</g></svg>' % [color.to_html(false), formas.get(nombre, formas.caja)]
	var imagen := Image.new()
	imagen.load_svg_from_string(svg)
	return imagen
