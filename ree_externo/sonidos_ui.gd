extends RefCounted
const Core := preload("res://addons/editor_nivel/comandos/sonidos.gd")
const Ids := preload("res://addons/editor_nivel/nucleo/ids.gd")
var _editor: WeakRef
var selector: OptionButton
var nombre: LineEdit
var archivo: Label
var modo: OptionButton
var bucle: CheckBox
var al_inicio: CheckBox
var numeros := {}
var aviso: Label
var dialogo: FileDialog
var _ruta := ""
var _archivo_cambiado := false
var _mostrado := {}
var _actual := ""
var _marcas: MeshInstance3D

func _init(editor) -> void: _editor = weakref(editor)
func ed(): return _editor.get_ref()

func montar() -> void:
	var sc := ScrollContainer.new()
	sc.name = "Sonidos"
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	ed()._panel_der.add_child(sc)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(col)
	ed()._titulo(col,"AMBIENTE SONORO")
	_nota(col,"Importa WAV u OGG. Ambiente se oye en todo el mapa; Posicional se atenúa con la distancia. El audio queda dentro del nivel. Solo suena en el editor al pulsar Escuchar.")
	selector = OptionButton.new()
	selector.fit_to_longest_item = false
	selector.item_selected.connect(func(_i): _mostrar())
	col.add_child(selector)
	nombre = LineEdit.new()
	nombre.placeholder_text = "Nombre de la nueva fuente"
	nombre.max_length = 60
	col.add_child(nombre)
	archivo = _nota(col,"Elige un archivo de sonido.")
	ed()._boton(col,"Elegir WAV / OGG…",func(): dialogo.popup_centered_ratio(.65),"abrir", "El archivo se incrusta al crear o aplicar; después puedes borrar el original.")
	dialogo = FileDialog.new()
	dialogo.access = FileDialog.ACCESS_FILESYSTEM
	dialogo.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dialogo.filters = PackedStringArray(["*.wav, *.ogg ; Audio WAV / OGG Vorbis"])
	dialogo.file_selected.connect(elegir_archivo)
	ed().add_child(dialogo)
	modo = OptionButton.new()
	modo.add_item("Ambiente · sin posición")
	modo.add_item("Posicional · fuente 3D")
	modo.selected = 1
	modo.item_selected.connect(func(_i): numeros.radio.editable = modo.selected == 1)
	col.add_child(modo)
	bucle = CheckBox.new()
	bucle.text = "Repetir en bucle"
	bucle.button_pressed = true
	col.add_child(bucle)
	al_inicio = CheckBox.new()
	al_inicio.text = "Reproducir al comenzar el juego"
	al_inicio.button_pressed = true
	col.add_child(al_inicio)
	for k in Core.LIMITES:
		var fila := HBoxContainer.new()
		col.add_child(fila)
		var label := Label.new()
		label.text = {"volumen_db":"Volumen (dB)","radio":"Alcance (m)","tono":"Tono / velocidad"}[k]
		label.custom_minimum_size.x = 150
		fila.add_child(label)
		var spin := SpinBox.new()
		spin.min_value = Core.LIMITES[k][0]
		spin.max_value = Core.LIMITES[k][1]
		spin.step = .05 if k == "tono" else 1.0
		spin.value = {"volumen_db":-12.0,"radio":25.0,"tono":1.0}[k]
		spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		fila.add_child(spin)
		numeros[k] = spin
	ed()._boton(col,"Crear fuente en el centro del visor",crear,"nuevo","Después puedes seleccionarla en el árbol y moverla con G o sus propiedades.")
	ed()._boton(col,"Aplicar a la fuente elegida",aplicar,"guardar","Solo cambia los campos que has modificado. Un paso de deshacer.")
	var fila := HBoxContainer.new()
	col.add_child(fila)
	ed()._boton(fila,"Escuchar",func(): _escuchar("reproducir"),"probar","Vista previa de la fuente elegida.")
	ed()._boton(fila,"Detener todas",func(): ed()._ejecutar("detener_sonidos",{}),"", "Detiene la vista previa; no cambia el mapa.")
	ed()._boton(col,"Seleccionar fuente en el árbol",func():
		if _actual != "":
			await ed()._ejecutar("seleccionar",{"nodos":[_actual]})
			ed()._enfocar(),"", "Mueve la fuente y organiza sus grupos con las herramientas del editor.")
	aviso = _nota(col,"")
	ed().visor.audio_listener_enable_3d = true
	_marcas = MeshInstance3D.new()
	_marcas.name = "FuentesSonidoEditor"
	ed().visor.add_child(_marcas)
	sincronizar()

func _nota(padre: Node, texto: String) -> Label:
	var l := Label.new()
	l.text = texto
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	padre.add_child(l)
	return l

func elegir_archivo(ruta: String) -> void:
	_ruta = ruta
	_archivo_cambiado = true
	archivo.text = ruta.get_file()

func _leer() -> Dictionary:
	var d := {"modo":"ambiente" if modo.selected == 0 else "posicional","bucle":bucle.button_pressed,"al_inicio":al_inicio.button_pressed}
	for k in numeros: d[k] = numeros[k].value
	return d

func _mostrar() -> void:
	_actual = str(selector.get_item_metadata(selector.selected)) if selector.selected >= 0 else ""
	var n: Node = Ids.resolver(ed().contexto.raiz(),_actual) if _actual != "" else null
	if n == null: return
	modo.select(0 if n.modo == "ambiente" else 1)
	bucle.button_pressed = n.bucle
	al_inicio.button_pressed = n.al_inicio
	for k in numeros: numeros[k].value = n.get(k)
	numeros.radio.editable = modo.selected == 1
	_mostrado = _leer()
	archivo.text = "%s · %.1f s · incrustado" % [n.archivo_nombre,n.audio.get_length() if n.audio != null else 0.0]
	_archivo_cambiado = false

func sincronizar() -> void:
	if selector == null: return
	var previo := _actual
	selector.clear()
	var sonidos: Array = Core.new(ed().servicio)._todos()
	for n in sonidos:
		selector.add_item(str(n.name))
		selector.set_item_metadata(selector.item_count-1,Ids.leer(n))
		if Ids.leer(n) == previo: selector.select(selector.item_count-1)
	if sonidos.is_empty():
		_actual = ""
		_mostrado = {}
		archivo.text = _ruta.get_file() if _ruta != "" else "Elige un archivo de sonido."
	else: _mostrar()
	var mesh := ImmediateMesh.new()
	var locales: Array = sonidos.filter(func(n): return n.modo == "posicional")
	if not locales.is_empty():
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(.25,.85,1)
		mesh.surface_begin(Mesh.PRIMITIVE_LINES,mat)
		for n in locales:
			for eje in [Vector3.RIGHT,Vector3.UP,Vector3.BACK]:
				mesh.surface_add_vertex(n.global_position-eje*.3)
				mesh.surface_add_vertex(n.global_position+eje*.3)
		mesh.surface_end()
	_marcas.mesh = mesh

func crear() -> Dictionary:
	var a := _leer()
	var p: Vector3 = ed()._centro
	a.merge({"archivo":_ruta,"nombre":nombre.text if nombre.text != "" else "Sonido","posicion":[p.x,p.y,p.z]})
	var r: Dictionary = await ed()._ejecutar("crear_sonido",a)
	if r.get("ok",false):
		_actual = str(r.resultado.id)
		sincronizar()
		await ed()._ejecutar("seleccionar",{"nodos":[_actual]})
	_resultado(r)
	return r

func aplicar() -> Dictionary:
	if _actual == "": return {"ok":false}
	var cambios := {}
	var d := _leer()
	for k in d:
		if not _mostrado.has(k) or d[k] != _mostrado[k]: cambios[k] = d[k]
	if _archivo_cambiado: cambios["archivo"] = _ruta
	var r: Dictionary = await ed()._ejecutar("configurar_sonido",{"nodo":_actual,"campos":cambios})
	_resultado(r)
	return r

func _escuchar(accion: String) -> void:
	if _actual == "": return
	_resultado(await ed()._ejecutar("escuchar_sonido",{"nodo":_actual,"accion":accion}))

func _resultado(r: Dictionary) -> void:
	aviso.text = "Sonido listo." if r.get("ok",false) else str(r.get("errores",[]))
