extends RefCounted
## Modelos estáticos y conjuntos reutilizables; las inserciones son copias del mapa.
const Ids := preload("res://addons/editor_nivel/nucleo/ids.gd")
const Estilo := preload("res://ree_externo/estilo.gd")
var _editor: WeakRef
var modo: OptionButton
var dialogo: FileDialog
var dialogo_exportar: FileDialog
var alcance: OptionButton
var nombre: LineEdit
var filtro: LineEdit
var lista: ItemList
var aviso: Label
var previa: TextureRect
var previa_texto: Label
var prefabs := []
var _firma := ""
var _ocupado := false

func _init(editor) -> void: _editor = weakref(editor)
func ed(): return _editor.get_ref()

func montar() -> void:
	var sc := ScrollContainer.new()
	sc.name = "Recursos"
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	ed()._panel_der.add_child(sc)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(col)
	ed()._titulo(col, "MODELOS DEL EQUIPO")
	_nota(col, "Importa un GLB estático. Sus mallas y materiales se guardan dentro del mapa: no se enlaza al archivo original.")
	modo = OptionButton.new()
	modo.add_item("Geometría editable · con colisión")
	modo.add_item("Decoración estática · sin colisión")
	col.add_child(modo)
	_nota(col, "Editable convierte cada malla cerrada en una pieza con caras y vértices. Si el modelo tiene superficies abiertas, elige Decoración. No se importan comportamientos de juego ni animaciones.")
	var importar := Button.new()
	importar.text = "Importar modelo GLB…"
	importar.pressed.connect(func():
		if ed().contexto.raiz() == null:
			aviso.text = "Crea o abre un mapa primero."
			return
		dialogo.popup_centered_ratio(0.7))
	col.add_child(importar)
	dialogo = FileDialog.new()
	dialogo.access = FileDialog.ACCESS_FILESYSTEM
	dialogo.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dialogo.filters = PackedStringArray(["*.glb ; Modelo 3D GLB"])
	dialogo.title = "Importar modelo estático"
	dialogo.file_selected.connect(importar_archivo)
	ed().add_child(dialogo)
	col.add_child(HSeparator.new())
	ed()._titulo(col, "EXPORTAR A GLB")
	_nota(col, "Guarda la geometría, sus materiales y la decoración en un .glb para Blender u otro mapa.")
	alcance = OptionButton.new()
	alcance.add_item("Todo lo visible")
	alcance.add_item("Solo la selección")
	alcance.tooltip_text = "Lo oculto no se exporta. Luces, zonas, sonidos y lógica de juego no viajan en un .glb: se avisa al terminar."
	col.add_child(alcance)
	var exportar := Button.new()
	exportar.text = "Exportar GLB…"
	exportar.pressed.connect(func():
		if ed().contexto.raiz() == null:
			aviso.text = "Crea o abre un mapa primero."
			return
		if alcance.selected == 1 and ed().contexto.seleccion().is_empty():
			aviso.text = "Selecciona algo o elige «Todo lo visible»."
			return
		dialogo_exportar.current_file = "%s.glb" % ed().contexto.raiz().name
		dialogo_exportar.popup_centered_ratio(0.7))
	col.add_child(exportar)
	dialogo_exportar = FileDialog.new()
	dialogo_exportar.access = FileDialog.ACCESS_FILESYSTEM
	dialogo_exportar.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	dialogo_exportar.filters = PackedStringArray(["*.glb ; Modelo 3D GLB"])
	dialogo_exportar.title = "Exportar a GLB"
	# El dialogo ya pregunta antes de pisar un archivo: lo confirmado se
	# sobrescribe sin un segundo aviso.
	dialogo_exportar.file_selected.connect(func(ruta): exportar_archivo(ruta, true))
	ed().add_child(dialogo_exportar)
	col.add_child(HSeparator.new())
	ed()._titulo(col, "CONJUNTOS REUTILIZABLES")
	_nota(col, "Reutiliza piezas, luces, decoración, zonas y mecanismos. Los enlaces entre sus elementos se conservan dentro de cada copia. Incluye todos los destinos al guardar.")
	nombre = LineEdit.new()
	nombre.placeholder_text = "Nombre del conjunto"
	nombre.max_length = 40
	col.add_child(nombre)
	var agrupar := Button.new()
	agrupar.text = "Agrupar selección"
	agrupar.pressed.connect(agrupar_seleccion)
	col.add_child(agrupar)
	var desagrupar := Button.new()
	desagrupar.text = "Desagrupar conjunto seleccionado"
	desagrupar.pressed.connect(desagrupar_seleccion)
	col.add_child(desagrupar)
	_nota(col, "Agrupar conserva las posiciones. Puedes mover o girar el grupo completo y seleccionar sus hijos en el árbol para configurar cada zona o mecanismo.")
	var guardar := Button.new()
	guardar.text = "Guardar selección en biblioteca"
	guardar.pressed.connect(guardar_seleccion)
	col.add_child(guardar)
	_nota(col, "La biblioteca se guarda fuera del ejecutable. Guardar un recurso no modifica el mapa y no entra en Deshacer. Insertarlo sí se deshace en un paso.")
	_nota(col, "Cada copia tiene sus propios destinos y llaves/cerraduras. Los nombres de objetos y accesos de progresión global se configuran en el mapa y todavía no se guardan en conjuntos.")
	filtro = LineEdit.new()
	filtro.placeholder_text = "Buscar un conjunto…"
	filtro.text_changed.connect(func(_t): _refrescar_lista())
	col.add_child(filtro)
	# Cuadricula con miniatura, como la biblioteca de KEX: se reconoce el
	# conjunto por su forma antes que por su nombre.
	lista = ItemList.new()
	lista.custom_minimum_size.y = 190
	lista.max_columns = 0
	lista.same_column_width = true
	lista.fixed_column_width = 86
	lista.icon_mode = ItemList.ICON_MODE_TOP
	lista.fixed_icon_size = Vector2i(64, 64)
	lista.max_text_lines = 2
	lista.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	lista.item_activated.connect(func(_i): insertar())
	lista.item_selected.connect(func(_i): _mostrar_previa())
	col.add_child(lista)
	var ficha := HBoxContainer.new()
	col.add_child(ficha)
	previa = TextureRect.new()
	previa.custom_minimum_size = Vector2(112, 112)
	previa.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	previa.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ficha.add_child(previa)
	previa_texto = Label.new()
	previa_texto.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	previa_texto.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	previa_texto.add_theme_color_override("font_color", Estilo.APAGADO)
	ficha.add_child(previa_texto)
	var colocar := Button.new()
	colocar.text = "Colocar conjunto seleccionado"
	colocar.pressed.connect(insertar)
	col.add_child(colocar)
	aviso = _nota(col, "")
	sincronizar()

func _nota(col: Node, texto: String) -> Label:
	var l := Label.new()
	l.text = texto
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_color_override("font_color", Estilo.APAGADO)
	col.add_child(l)
	return l

func centro_suelo() -> Vector3:
	var e = ed()
	var p: Vector3 = e._centro
	var g: Dictionary = e.visor.find_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 100, p - Vector3.UP * 300, 1))
	if not g.is_empty(): p = g.position
	return p

func importar_archivo(archivo: String) -> Dictionary:
	if _ocupado: return {"ok": false}
	_ocupado = true
	aviso.text = "Importando el modelo…"
	await ed().get_tree().process_frame
	var p := centro_suelo()
	var r: Dictionary = await ed()._ejecutar("lote", {"comandos": [
		{"comando": "importar_glb", "args": {"ruta": archivo, "modo": "piezas" if modo.selected == 0 else "instancia", "conservar_uv": true, "estricto": true, "etapa": "simple", "pivote_base": true}},
		{"comando": "transformar_nodo", "args": {"nodo": "$0.id", "posicion": [p.x, p.y, p.z]}}
	]})
	_ocupado = false
	if r.get("ok", false):
		var datos: Dictionary = r.resultado.resultados[0].resultado
		await ed()._ejecutar("seleccionar", {"nodos": [datos.id]})
		ed()._enfocar()
		aviso.text = "%s importado: %d mallas. Guarda el mapa para conservarlo." % [datos.nombre, datos.piezas]
	else:
		aviso.text = "\n".join(r.get("errores", []).map(func(e): return e.mensaje))
	return r

func exportar_archivo(archivo: String, sobrescribir := false) -> Dictionary:
	if _ocupado: return {"ok": false}
	if not archivo.to_lower().ends_with(".glb"): archivo += ".glb"
	_ocupado = true
	aviso.text = "Exportando…"
	await ed().get_tree().process_frame
	var r: Dictionary = await ed()._ejecutar("exportar_glb", {"ruta": archivo, "sobrescribir": sobrescribir, "alcance": "seleccion" if alcance.selected == 1 else "visible"})
	_ocupado = false
	if r.get("ok", false):
		var d: Dictionary = r.resultado
		var texto := "Exportado %s: %d mallas, %d triángulos" % [archivo.get_file(), d.mallas, d.triangulos]
		if d.decoracion > 0: texto += ", %d copias de decoración" % d.decoracion
		texto += "."
		if not (d.avisos as Array).is_empty(): texto += "\n" + "\n".join(d.avisos)
		aviso.text = texto
	else:
		aviso.text = "\n".join(r.get("errores", []).map(func(e): return e.mensaje))
	return r

func guardar_seleccion() -> Dictionary:
	var r: Dictionary = await ed()._ejecutar("guardar_prefab", {"nombre": nombre.text.strip_edges()})
	if r.get("ok", false):
		_firma = ""
		sincronizar()
		aviso.text = "Conjunto guardado en la biblioteca. Ya puedes colocarlo en otro mapa."
	else: aviso.text = "\n".join(r.get("errores", []).map(func(e): return e.mensaje))
	return r

func agrupar_seleccion() -> Dictionary:
	var r: Dictionary = await ed()._ejecutar("agrupar_conjunto", {"nombre": nombre.text.strip_edges() if nombre.text.strip_edges() != "" else "Conjunto"})
	if r.get("ok", false):
		await ed()._ejecutar("seleccionar", {"nodos": [r.resultado.id]})
		aviso.text = "Conjunto agrupado. Mueve el grupo o edita sus hijos desde el árbol."
	else: aviso.text = "\n".join(r.get("errores", []).map(func(e): return e.mensaje))
	return r

func desagrupar_seleccion() -> Dictionary:
	var seleccion: Array = ed().contexto.seleccion()
	if seleccion.size() != 1:
		aviso.text = "Selecciona un solo grupo de conjunto."
		return {"ok": false}
	var r: Dictionary = await ed()._ejecutar("desagrupar_conjunto", {"nodo": Ids.leer(seleccion[0])})
	if r.get("ok", false):
		await ed()._ejecutar("seleccionar", {"nodos": r.resultado.ids})
		aviso.text = "Elementos separados sin moverlos. Puedes deshacer."
	else: aviso.text = "\n".join(r.get("errores", []).map(func(e): return e.mensaje))
	return r

func insertar() -> Dictionary:
	if lista.get_selected_items().is_empty():
		aviso.text = "Elige un conjunto de la biblioteca."
		return {"ok": false}
	var p := centro_suelo()
	var ruta: String = lista.get_item_metadata(lista.get_selected_items()[0])
	var r: Dictionary = await ed()._ejecutar("insertar_prefab", {"prefab": ruta, "posicion": [p.x, p.y, p.z]})
	if r.get("ok", false):
		await ed()._ejecutar("seleccionar", {"nodos": [r.resultado.id]})
		ed()._enfocar()
		aviso.text = "Conjunto colocado. Su copia se guarda dentro del mapa."
	else: aviso.text = "\n".join(r.get("errores", []).map(func(e): return e.mensaje))
	return r

func sincronizar() -> void:
	if lista == null: return
	var mod = null
	for m in ed().servicio.modulos:
		if m.has_method("_carpeta_prefabs"): mod = m
	if mod == null: return
	var datos: Dictionary = mod._listar({}, null)
	var firma := JSON.stringify(datos.prefabs)
	if firma == _firma: return
	_firma = firma
	prefabs = datos.prefabs
	_refrescar_lista()

func _refrescar_lista() -> void:
	if lista == null: return
	lista.clear()
	var generico := Estilo.icono("caja", Estilo.APAGADO)
	for p in prefabs:
		if filtro.text != "" and not str(p.nombre).to_lower().contains(filtro.text.to_lower()): continue
		var i := lista.add_item(p.nombre, generico)
		lista.set_item_metadata(i, p.ruta)
		lista.set_item_tooltip(i, "%s · doble clic para colocarlo" % p.nombre)
		var ruta: String = p.ruta
		var mini = ed().get("miniaturas")
		if mini != null:
			# La fecha entra en la clave: si se vuelve a guardar el conjunto
			# con el mismo nombre, la miniatura se rehace.
			mini.pedir(clave_previa(ruta), func(): return instanciar_para_previa(ruta), func(t): _poner_icono(ruta, t))
	_mostrar_previa()


func _poner_icono(ruta: String, textura: Texture2D) -> void:
	if textura == null or not is_instance_valid(lista): return
	for i in lista.item_count:
		if lista.get_item_metadata(i) == ruta:
			lista.set_item_icon(i, textura)
	_mostrar_previa()


func _mostrar_previa() -> void:
	if previa == null: return
	var elegidos := lista.get_selected_items()
	if elegidos.is_empty():
		previa.texture = null
		previa_texto.text = "Elige un conjunto para verlo aquí." if lista.item_count > 0 else "La biblioteca está vacía. Selecciona piezas y guárdalas como conjunto."
		return
	var i: int = elegidos[0]
	previa.texture = lista.get_item_icon(i)
	var ruta: String = lista.get_item_metadata(i)
	var tam: Variant = _tamano(ruta)
	previa_texto.text = "%s
%s
Doble clic o «Colocar» lo pone en el centro de la vista." % [lista.get_item_text(i), ("%.2f × %.2f × %.2f m" % [tam.x, tam.y, tam.z]) if tam is Vector3 else ""]


static func clave_previa(ruta: String) -> String:
	return "prefab:%s:%d" % [ruta, FileAccess.get_modified_time(ruta)]


func _tamano(ruta: String) -> Variant:
	var mini = ed().get("miniaturas")
	return mini.medidas.get(clave_previa(ruta)) if mini != null else null


## Copia suelta del conjunto para dibujar su miniatura: fuera del mapa, sin
## ids ni historial. Se valida igual que al insertarlo.
func instanciar_para_previa(ruta: String) -> Node3D:
	# La miniatura puede estar en cola cuando se borra el recurso de biblioteca.
	if ruta.begins_with("user://") and not FileAccess.file_exists(ruta): return null
	var paquete := ResourceLoader.load(ruta, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	if paquete == null: return null
	var ctx = ed().contexto
	if ctx.modo() == "externo" and ctx._validar_estado(paquete.get_state()) != "": return null
	var n := paquete.instantiate()
	if n is Node3D: return n
	n.free()
	return null

static func caja(n: Node3D) -> Variant:
	if n is MeshInstance3D and n.mesh != null: return n.get_aabb()
	var caja_total := AABB()
	var primera := true
	var inversa := n.global_transform.affine_inverse()
	var pila: Array[Node] = [n]
	while not pila.is_empty():
		var h: Node = pila.pop_back()
		if h is MeshInstance3D and h.mesh != null:
			var c: AABB = inversa * h.global_transform * h.get_aabb()
			caja_total = c if primera else caja_total.merge(c)
			primera = false
		pila.append_array(h.get_children())
	return null if primera else caja_total

func golpe(camara: Camera3D, raton: Vector2) -> Dictionary:
	var raiz: Node = ed().contexto.raiz()
	if raiz == null: return {}
	var origen := camara.project_ray_origin(raton)
	var direccion := camara.project_ray_normal(raton)
	var mejor := {}
	var distancia := INF
	var pila: Array[Node] = [raiz]
	while not pila.is_empty():
		var n: Node = pila.pop_back()
		if n is Node3D and n.get_meta("ree_modelo_modo", "") == "instancia":
			var c: Variant = caja(n)
			if c == null: continue
			var inv: Transform3D = n.global_transform.affine_inverse()
			var local: Variant = c.intersects_ray(inv * origen, inv.basis * direccion)
			if local is Vector3:
				var global: Vector3 = n.global_transform * local
				var d := origen.distance_to(global)
				if d < distancia:
					distancia = d
					mejor = {"nodo": n, "punto": global, "distancia": d}
		else: pila.append_array(n.get_children())
	return mejor
