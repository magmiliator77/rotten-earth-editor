extends Control
## Asas de movimiento en pantalla, sin colision ni nodos guardados en el mapa.

var editor: WeakRef

# El eje apuntado o en uso crece y se aclara para saber cual se va a coger.
# Solo cambia el dibujo; la zona de clic es la misma que la del hover.
const AUMENTO := 1.22


func _draw() -> void:
	if editor == null or editor.get_ref() == null: return
	var e = editor.get_ref()
	if e.vertices_ui != null: e.vertices_ui.dibujar(self)
	if e.luces_ui != null: e.luces_ui.dibujar(self)
	# Modo elementos: las flechas son las del manipulador de vertices y caras
	# (las de la pieza entera no se pueden coger en ese modo).
	if e.geometria != null and (e.geometria.activo() or e.geometria.manipulador.arrastrando()):
		e.geometria.dibujar(self, e.camara)
		return
	var asas: Dictionary = e._ejes_pantalla()
	# El resaltado se dibuja el ultimo para que quede encima si se cruzan.
	var orden := asas.keys()
	orden.sort_custom(func(a, b): return not asas[a].resaltado and asas[b].resaltado)
	for nombre in orden:
		var asa: Dictionary = asas[nombre]
		var a: Vector2 = asa.desde
		var b: Vector2 = asa.hasta
		var resaltado: bool = asa.resaltado
		var k := AUMENTO if resaltado else 1.0
		var color: Color = asa.color.lightened(0.35) if resaltado else asa.color
		draw_line(a, b, Color(0, 0, 0, 0.65), 5 * k, true)
		draw_line(a, b, color, 2.5 * k, true)
		var direccion := (b - a).normalized()
		var lateral := direccion.orthogonal()
		var punta := PackedVector2Array([b + direccion * 4 * k, b - direccion * 9 * k + lateral * 5 * k, b - direccion * 9 * k - lateral * 5 * k])
		if resaltado:
			draw_colored_polygon(PackedVector2Array([punta[0] + direccion * 2, punta[1] - direccion * 1.5 + lateral * 2, punta[2] - direccion * 1.5 - lateral * 2]), Color(0, 0, 0, 0.55))
		draw_colored_polygon(punta, color)
		var tamano := 16 if resaltado else 14
		var texto := b + Vector2(8, -7)
		if resaltado:
			draw_string(ThemeDB.fallback_font, texto + Vector2(1, 1), nombre.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, tamano, Color(0, 0, 0, 0.8))
		draw_string(ThemeDB.fallback_font, texto, nombre.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, tamano, color)
