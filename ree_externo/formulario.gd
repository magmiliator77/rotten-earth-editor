extends VBoxContainer
## Formulario generado desde el esquema de un comando del bus REE.
##
## Base comun de los paneles de zonas, ambiente y actores: la UI no define
## campos propios, los lee de `servicio.describir(comando)`, de modo que la
## persona y la IA ven exactamente los mismos argumentos, tipos, enumerados y
## valores por defecto. Ejecutar siempre pasa por el bus (un comando, un paso
## de deshacer); el formulario nunca toca nodos del mapa.
##
## Un comando no disponible en este entorno (p. ej. marcado `port_completo`)
## se muestra desactivado con el motivo, sin ocultarlo.

signal enviado(comando: String, args: Dictionary)

const Estilo := preload("res://ree_externo/estilo.gd")
const ETIQUETAS := {"danio": "Daño", "tamano": "Tamaño", "una_vez": "Solo una vez", "color_niebla": "Color de niebla", "densidad_niebla": "Densidad de niebla", "posicion": "Posición", "duracion": "Duración (s)", "espera": "Espera (s)", "intervalo": "Intervalo (s)", "usar_con_e": "Se abre con E", "cerradura": "Llave necesaria", "llave": "Color de llave", "recorrido": "Recorrido (m)", "escena": "Escena destino"}
## Argumentos de tipo lista que se editan con un control propio. El esquema
## del bus solo dice «lista»; aqui se sabe que son un color o un vector.
const COMO_COLOR := ["color_niebla", "color_fondo", "color_ambiente", "color_sol"]
const COMO_VECTOR := ["recorrido"]

var comando := ""
var disponible := false
var motivo := ""
var _controles := {}  # argumento -> {tipo, control(es)}
var _filas := {}      # argumento -> fila visible
var _boton: Button


## servicio: el del bus. campos: argumentos a mostrar en orden (vacio = todos
## los que no sean de tipo nodo/lista). valores: iniciales que sustituyen el
## defecto del esquema. texto_boton: accion visible.
func construir(servicio, nombre: String, campos: Array = [], valores: Dictionary = {}, texto_boton: String = "Crear") -> void:
	for h in get_children():
		remove_child(h)
		h.queue_free()
	_controles.clear()
	_filas.clear()
	comando = nombre
	var d: Dictionary = servicio.describir(nombre)
	disponible = d.get("disponible", false)
	motivo = "" if disponible else "No disponible en esta aplicación todavía (%s)." % ", ".join(d.get("falta", []))
	var esquema: Dictionary = servicio._comandos[nombre].args
	var orden: Array = campos if not campos.is_empty() else esquema.keys().filter(func(k): return not esquema[k].get("tipo", "") in ["nodo", "lista"])
	for arg in orden:
		if not esquema.has(arg): continue
		_fila(arg, esquema[arg], valores.get(arg, esquema[arg].get("defecto")))
	if not disponible:
		var aviso := Label.new()
		aviso.text = motivo
		aviso.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		aviso.add_theme_color_override("font_color", Estilo.APAGADO)
		add_child(aviso)
	_boton = Button.new()
	_boton.text = texto_boton
	_boton.disabled = not disponible
	_boton.tooltip_text = motivo
	_boton.pressed.connect(_enviar)
	add_child(_boton)


func _enviar() -> void:
	if disponible:
		enviado.emit(comando, leer())


func _fila(arg: String, esquema: Dictionary, valor: Variant) -> void:
	var fila := VBoxContainer.new()
	fila.add_theme_constant_override("separation", 2)
	add_child(fila)
	_filas[arg] = fila
	var titulo := Label.new()
	titulo.text = ETIQUETAS.get(arg, arg.capitalize())
	titulo.tooltip_text = str(esquema.get("descripcion", ""))
	titulo.add_theme_color_override("font_color", Estilo.APAGADO)
	fila.add_child(titulo)
	var tipo: String = esquema.get("tipo", "texto")
	if arg in COMO_COLOR: tipo = "color"
	elif arg in COMO_VECTOR: tipo = "vector3"
	var ctrl: Variant
	if esquema.has("enum"):
		var opciones := OptionButton.new()
		for v in esquema.enum: opciones.add_item(str(v))
		var i: int = esquema.enum.find(valor)
		opciones.select(maxi(i, 0))
		ctrl = opciones
		fila.add_child(opciones)
		_controles[arg] = {"tipo": "enum", "control": opciones, "valores": esquema.enum}
		return
	match tipo:
		"booleano":
			var caja := CheckBox.new()
			caja.button_pressed = bool(valor) if valor != null else false
			fila.add_child(caja)
			ctrl = caja
		"numero", "entero":
			var numero := SpinBox.new()
			numero.min_value = -100000
			numero.max_value = 100000
			numero.step = 1.0 if tipo == "entero" else (0.0001 if arg == "densidad_niebla" else 0.01)
			numero.value = float(valor) if valor != null else 0.0
			fila.add_child(numero)
			ctrl = numero
		"color":
			var color := ColorPickerButton.new()
			color.custom_minimum_size.y = 30
			color.color = Color(float(valor[0]), float(valor[1]), float(valor[2]), float(valor[3]) if valor.size() > 3 else 1.0) if valor is Array and valor.size() >= 3 else (valor if valor is Color else Color.WHITE)
			fila.add_child(color)
			ctrl = color
		"vector3":
			var linea := HBoxContainer.new()
			fila.add_child(linea)
			var tres := []
			for i in 3:
				var s := SpinBox.new()
				s.min_value = -100000
				s.max_value = 100000
				s.step = 0.1
				s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				s.value = float(valor[i]) if (valor is Array and valor.size() == 3) or valor is Vector3 else 0.0
				linea.add_child(s)
				tres.append(s)
			ctrl = tres
		_:
			var texto := LineEdit.new()
			texto.text = str(valor) if valor != null else ""
			fila.add_child(texto)
			ctrl = texto
	_controles[arg] = {"tipo": tipo, "control": ctrl}


## Valores actuales con los tipos que espera el validador del bus.
func leer() -> Dictionary:
	var salida := {}
	for arg in _controles:
		if _filas.has(arg) and not _filas[arg].visible: continue
		var c: Dictionary = _controles[arg]
		match c.tipo:
			"enum": salida[arg] = c.valores[c.control.selected]
			"booleano": salida[arg] = c.control.button_pressed
			"entero": salida[arg] = int(c.control.value)
			"numero": salida[arg] = float(c.control.value)
			"vector3": salida[arg] = c.control.map(func(s): return s.value)
			"color": salida[arg] = [c.control.color.r, c.control.color.g, c.control.color.b, c.control.color.a]
			_: salida[arg] = c.control.text
	return salida


## Muestra solo los campos indicados (p. ej. los que usa el tipo de zona
## elegido); los ocultos no se envian, asi el bus aplica su defecto.
func mostrar_solo(campos: Array) -> void:
	for arg in _filas:
		_filas[arg].visible = arg in campos


## Pone valores sin emitir senales (p. ej. los actuales de un elemento).
func fijar(valores: Dictionary) -> void:
	for arg in valores:
		if not _controles.has(arg): continue
		var c: Dictionary = _controles[arg]
		var v: Variant = valores[arg]
		match c.tipo:
			"enum": c.control.select(maxi(c.valores.find(v), 0))
			"booleano": c.control.set_pressed_no_signal(bool(v))
			"entero", "numero": c.control.set_value_no_signal(float(v))
			"vector3":
				for i in 3: c.control[i].set_value_no_signal(float(v[i]))
			"color": c.control.color = v if v is Color else Color(float(v[0]), float(v[1]), float(v[2]), float(v[3]) if v.size() > 3 else 1.0)
			_: c.control.text = str(v)


func control(arg: String) -> Variant:
	return _controles.get(arg, {}).get("control")
