extends RefCounted
## Tema propio: jerarquia y estados consistentes en toda la herramienta.

const FONDO := Color("181b20")
const PANEL := Color("22262d")
const BORDE := Color("363d47")
const TEXTO := Color("e0e5eb")
const APAGADO := Color("8c98a6")
const ACENTO := Color("efae57")


static func caja(color: Color, borde: Color = Color.TRANSPARENT, radio: int = 5, margen: int = 8) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.border_color = borde
	s.set_border_width_all(1)
	s.set_corner_radius_all(radio)
	s.content_margin_left = margen
	s.content_margin_right = margen
	s.content_margin_top = margen
	s.content_margin_bottom = margen
	return s


static func tema() -> Theme:
	var t := Theme.new()
	t.default_font_size = 14
	for tipo in ["Label", "Button", "LineEdit", "Tree", "TabContainer", "PopupMenu", "CheckButton"]:
		t.set_color("font_color", tipo, TEXTO)
		t.set_color("font_hover_color", tipo, Color.WHITE)
	t.set_color("font_disabled_color", "Button", Color("626d7a"))
	t.set_stylebox("normal", "Button", caja(Color("292e36"), BORDE, 5, 7))
	t.set_stylebox("hover", "Button", caja(Color("363e49"), Color("657283"), 5, 7))
	t.set_stylebox("pressed", "Button", caja(Color("51402c"), ACENTO, 5, 7))
	t.set_stylebox("disabled", "Button", caja(Color("22262c"), Color("2a3038"), 5, 7))
	t.set_stylebox("focus", "Button", caja(Color(0, 0, 0, 0), ACENTO, 5, 7))
	for tipo in ["LineEdit", "SpinBox"]:
		t.set_stylebox("normal", tipo, caja(Color("191d23"), BORDE, 4, 6))
		t.set_stylebox("focus", tipo, caja(Color("20262e"), ACENTO, 4, 6))
	t.set_color("font_placeholder_color", "LineEdit", APAGADO)
	t.set_stylebox("panel", "Tree", caja(Color("1d2127"), Color("303640"), 4, 4))
	t.set_stylebox("selected", "Tree", caja(Color("55432e"), Color.TRANSPARENT, 3, 4))
	t.set_stylebox("selected_focus", "Tree", caja(Color("55432e"), ACENTO, 3, 4))
	t.set_constant("v_separation", "Tree", 7)
	t.set_stylebox("panel", "TabContainer", caja(PANEL, BORDE, 5, 10))
	t.set_stylebox("tab_selected", "TabContainer", caja(PANEL, BORDE, 4, 8))
	t.set_stylebox("tab_unselected", "TabContainer", caja(Color("1b1f25"), Color.TRANSPARENT, 4, 8))
	t.set_color("font_unselected_color", "TabContainer", APAGADO)
	t.set_stylebox("panel", "PanelContainer", caja(PANEL, BORDE))
	t.set_stylebox("panel", "PopupMenu", caja(PANEL, BORDE, 6, 8))
	t.set_stylebox("panel", "TooltipPanel", caja(Color("35302a"), Color("8e7048"), 5, 8))
	t.set_color("font_color", "TooltipLabel", TEXTO)
	t.set_constant("separation", "VBoxContainer", 9)
	t.set_constant("separation", "HBoxContainer", 7)
	t.set_constant("separation", "HSplitContainer", 9)
	return t


static func icono(nombre: String, color: Color = TEXTO) -> Texture2D:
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
	return ImageTexture.create_from_image(imagen)
