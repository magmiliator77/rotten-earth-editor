extends VBoxContainer
## Consola al pie de la ventana, como la de KEX: la linea de estado de siempre
## y, al desplegarla, el registro de lo que ha pasado y una entrada para
## escribir ordenes del bus (las mismas que usa la IA). La linea de estado
## sigue siendo app.estado: la consola la observa, no la sustituye.

const Estilo := preload("res://ree_externo/estilo.gd")
const MAX_LINEAS := 400
## Ordenes de solo lectura que la interfaz lanza a menudo: llenarian el
## registro sin contar nada. Desde la consola o si fallan, si se anotan.
const SILENCIOSAS := ["consultar", "listar", "estado", "obtener", "describir", "catalogo"]

var _editor: WeakRef
var estado: Label
var boton: Button
var cuerpo: VBoxContainer
var registro: RichTextLabel
var entrada: LineEdit
var lineas: Array[String] = []
var _entradas: Array[Dictionary] = []
var _ultimo_estado := ""
var _historial: Array[String] = []
var _pos_historial := -1


func _init(editor, linea_estado: Label) -> void:
	_editor = weakref(editor)
	estado = linea_estado
	name = "Consola"
	add_theme_constant_override("separation", 4)
	var fila := HBoxContainer.new()
	add_child(fila)
	estado.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fila.add_child(estado)
	boton = Button.new()
	boton.text = "Consola"
	boton.toggle_mode = true
	boton.custom_minimum_size.y = 28
	boton.tooltip_text = "Registro de órdenes y mensajes; escribe órdenes del bus · º (o F12)"
	boton.toggled.connect(func(v): mostrar(v))
	fila.add_child(boton)
	cuerpo = VBoxContainer.new()
	cuerpo.visible = false
	cuerpo.add_theme_constant_override("separation", 4)
	add_child(cuerpo)
	registro = RichTextLabel.new()
	registro.custom_minimum_size.y = 140
	registro.scroll_following = true
	registro.selection_enabled = true
	registro.bbcode_enabled = true

	cuerpo.add_child(registro)
	entrada = LineEdit.new()
	entrada.placeholder_text = "orden {\"arg\": valor} · Intro ejecuta · ↑↓ historial · «ayuda» lista órdenes"
	entrada.text_submitted.connect(func(t): ejecutar(t))
	entrada.gui_input.connect(_teclas_entrada)
	cuerpo.add_child(entrada)


func ed():
	return _editor.get_ref()


func conectar(servicio) -> void:
	servicio.ejecutado.connect(_orden_terminada)


func mostrar(v: bool) -> void:
	boton.set_pressed_no_signal(v)
	cuerpo.visible = v
	if v:
		entrada.grab_focus.call_deferred()


func alternar() -> void:
	mostrar(not cuerpo.visible)


func _process(_delta: float) -> void:
	if estado.text == _ultimo_estado:
		return
	_ultimo_estado = estado.text
	# Las pistas que cambian en cada fotograma de un arrastre no se anotan.
	var e = ed()
	if e == null or not e._movimiento.is_empty() or not e._escala.is_empty() or estado.text.strip_edges() == "":
		return
	anotar(estado.text, "estado")


func anotar(texto: String, tipo := "info") -> void:
	var hora := Time.get_time_string_from_system()
	lineas.append("%s  %s" % [hora, texto])
	_entradas.append({"hora":hora,"texto":texto,"tipo":tipo})
	_escribir_entrada(_entradas[-1])
	if lineas.size() > MAX_LINEAS:
		lineas = lineas.slice(lineas.size() - MAX_LINEAS)
		_entradas = _entradas.slice(_entradas.size() - MAX_LINEAS)
		actualizar_tema()


func _escribir_entrada(e: Dictionary) -> void:
	var error_color := Color("a32922") if Estilo.actual in ["Blanco", "Arena"] else Color("f18d86")
	var colores := {"info":Estilo.TEXTO,"estado":Estilo.APAGADO,"error":error_color,"orden":Estilo.ACENTO}
	registro.push_color(Estilo.APAGADO)
	registro.add_text(e.hora + "  ")
	registro.pop()
	registro.push_color(colores.get(e.tipo, Estilo.TEXTO))
	registro.add_text(e.texto + "\n")
	registro.pop()


func actualizar_tema() -> void:
	registro.clear()
	for e in _entradas: _escribir_entrada(e)



func _orden_terminada(origen: String, nombre: String, _args: Dictionary, respuesta: Dictionary) -> void:
	var ok: bool = respuesta.get("ok", false)
	if ok and origen != "consola" and SILENCIOSAS.any(func(p): return nombre.begins_with(p)):
		return
	if ok:
		anotar("%s · %s ✓" % [origen, nombre], "orden")
	else:
		var errores: Array = respuesta.get("errores", []).map(func(x): return str(x.get("mensaje", x)) if x is Dictionary else str(x))
		anotar("%s · %s ✗ %s" % [origen, nombre, " · ".join(errores)], "error")
	if origen == "consola" and ok:
		var texto := JSON.stringify(respuesta.get("resultado", {}))
		anotar(texto if texto.length() <= 600 else texto.substr(0, 600) + "…", "info")


## «nombre {json}», «nombre» sin argumentos, «ayuda» o «ayuda nombre».
func ejecutar(texto: String) -> Dictionary:
	texto = texto.strip_edges()
	entrada.clear()
	if texto == "":
		return {"ok": false}
	_historial.append(texto)
	_pos_historial = -1
	var corte := texto.find(" ")
	var nombre := texto if corte < 0 else texto.substr(0, corte)
	var resto := "" if corte < 0 else texto.substr(corte + 1).strip_edges()
	var e = ed()
	anotar("> " + texto, "info")
	if nombre == "ayuda":
		_ayuda(resto)
		return {"ok": true}
	if not e.servicio._comandos.has(nombre):
		anotar("No existe la orden «%s». Escribe «ayuda» para ver la lista." % nombre, "error")
		return {"ok": false}
	var args := {}
	if resto != "":
		# JSON.new().parse no escribe ERROR en el log por un texto mal tecleado.
		var json := JSON.new()
		var leido: Variant = json.get_data() if json.parse(resto) == OK else null
		if not leido is Dictionary:
			anotar("Los argumentos deben ser un objeto JSON, p. ej. {\"forma\": \"caja\"}.", "error")
			return {"ok": false}
		args = leido
	if e._ocupado:
		anotar("El editor está ocupado con otra orden; vuelve a intentarlo.", "error")
		return {"ok": false}
	e._ocupado = true
	var r: Dictionary = await e.servicio.ejecutar(nombre, args, "consola")
	e._ocupado = false
	return r


func _ayuda(nombre: String) -> void:
	# La disponibilidad la decide el servicio con las capacidades reales del
	# contexto (p. ej. captura necesita render: hay con ventana, no sin ella).
	var servicio = ed().servicio
	if nombre == "":
		var disponibles: Array = servicio._comandos.keys().filter(func(c): return servicio.describir(c).disponible)
		disponibles.sort()
		anotar("Órdenes disponibles (%d): %s" % [disponibles.size(), ", ".join(disponibles)], "info")
		return
	if not servicio._comandos.has(nombre):
		anotar("No existe la orden «%s»." % nombre, "error")
		return
	var d: Dictionary = servicio.describir(nombre)
	anotar("%s: %s" % [nombre, d.descripcion], "info")
	if not d.disponible:
		anotar("No disponible aquí: falta %s." % ", ".join(d.falta), "error")
	if not servicio._comandos[nombre].args.is_empty():
		anotar("Argumentos: " + JSON.stringify(d.esquema), "info")


func _teclas_entrada(ev: InputEvent) -> void:
	if not (ev is InputEventKey and ev.pressed):
		return
	# Con el foco en la entrada el editor no ve las teclas: Esc y F12 cierran.
	if ev.keycode in [KEY_ESCAPE, KEY_F12]:
		mostrar(false)
		entrada.release_focus()
		entrada.accept_event()
		return
	if _historial.is_empty():
		return
	if ev.keycode == KEY_UP:
		_pos_historial = _historial.size() - 1 if _pos_historial < 0 else maxi(_pos_historial - 1, 0)
	elif ev.keycode == KEY_DOWN and _pos_historial >= 0:
		_pos_historial += 1
		if _pos_historial >= _historial.size():
			_pos_historial = -1
			entrada.clear()
			entrada.accept_event()
			return
	else:
		return
	entrada.text = _historial[_pos_historial]
	entrada.caret_column = entrada.text.length()
	entrada.accept_event()
