extends RefCounted
const Core := preload("res://addons/editor_nivel/comandos/avanzados.gd")
const Ids := preload("res://addons/editor_nivel/nucleo/ids.gd")
var _ed: WeakRef
var clima: OptionButton
var tipo: OptionButton
var valores := {}
var activo: CheckBox
var musica: OptionButton
var pistas: VBoxContainer
var transicion: SpinBox
var inicio: CheckBox
var ganancias := []
var eventos := []
var dialogo: FileDialog
var uv_aristas: ItemList
var uv_caras: ItemList
var uv_islas: ItemList
var uv_ajustes := {}
var uv_vista: Control
var uv_nota: Label
var _pieza := ""
var _uv := {}
var _uv_version := -1
var _sync := false
var _marcas_uv: MeshInstance3D

class LienzoUV extends Control:
	var caras := []
	func _draw() -> void:
		var ancho := minf(size.x-20,size.y-20)
		var o := Vector2(10,10)
		draw_rect(Rect2(o,Vector2.ONE*ancho),Color(.15,.17,.19))
		for i in 9:
			var f := ancho*i/8.0
			draw_line(o+Vector2(f,0),o+Vector2(f,ancho),Color(.27,.29,.31))
			draw_line(o+Vector2(0,f),o+Vector2(ancho,f),Color(.27,.29,.31))
		for c in caras:
			var pts := PackedVector2Array()
			for v in c.uv: pts.append(o+Vector2(v[0],v[1])*ancho)
			if pts.size()>2:
				pts.append(pts[0])
				draw_polyline(pts,Color(.3,.85,.85),1.2,true)

func _init(editor) -> void: _ed = weakref(editor)
func ed(): return _ed.get_ref()
func col(nombre: String) -> VBoxContainer:
	var sc := ScrollContainer.new()
	sc.name = nombre
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	ed()._panel_der.add_child(sc)
	var c := VBoxContainer.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(c)
	return c
func nota(p: Node, t: String) -> Label:
	var l := Label.new()
	l.text = t
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	p.add_child(l)
	return l
func spin(p: Node, titulo: String, minimo: float, maximo: float, v: float, paso := .1) -> SpinBox:
	var h := HBoxContainer.new()
	p.add_child(h)
	var l := Label.new()
	l.text = titulo
	l.custom_minimum_size.x = 140
	h.add_child(l)
	var b := SpinBox.new()
	b.min_value = minimo
	b.max_value = maximo
	b.step = paso
	b.value = v
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(b)
	return b
func selector(p: Node, f: Callable) -> OptionButton:
	var b := OptionButton.new()
	b.fit_to_longest_item = false
	b.item_selected.connect(func(_i): f.call())
	p.add_child(b)
	return b
func id(b: OptionButton) -> String:
	return str(b.get_item_metadata(b.selected)) if b.selected>=0 else ""

func montar() -> void:
	var c := col("Clima")
	nota(c,"Lluvia o nieve en una zona. Selecciona el nodo en el árbol para moverla. Las partículas se detienen al tocar paredes o techos con colisión; no acumulan nieve.")
	clima = selector(c,_mostrar_clima)
	tipo = selector(c,func(): pass)
	tipo.add_item("Lluvia")
	tipo.add_item("Nieve")
	for eje in ["x","y","z"]: valores["tamano_"+eje] = spin(c,"Tamaño "+eje.to_upper()+" (m)",.1,200,12 if eje=="y" else 20)
	valores.cantidad = spin(c,"Partículas",0,2048,256,1)
	valores.velocidad = spin(c,"Caída (m/s)",.1,100,12)
	for eje in ["x","y","z"]: valores["viento_"+eje] = spin(c,"Viento "+eje.to_upper(),-200,200,0)
	valores.semilla = spin(c,"Semilla",0,2147483647,1,1)
	activo = CheckBox.new()
	activo.text = "Precipitación activa"
	activo.button_pressed = true
	c.add_child(activo)
	ed()._boton(c,"Crear zona en el visor",crear_clima,"nuevo","")
	ed()._boton(c,"Aplicar a la zona",aplicar_clima,"guardar","")
	ed()._boton(c,"Seleccionar zona para moverla",func(): _seleccionar(id(clima)),"","")
	c = col("Música")
	nota(c,"Importa pistas de la misma canción (stems) alineadas y de igual duración. Comparten reloj y bucle; cambiar el volumen conserva la sincronía. El audio queda dentro del mapa.")
	musica = selector(c,_mostrar_musica)
	dialogo = FileDialog.new()
	dialogo.access = FileDialog.ACCESS_FILESYSTEM
	dialogo.file_mode = FileDialog.FILE_MODE_OPEN_FILES
	dialogo.filters = PackedStringArray(["*.wav, *.ogg ; Pistas WAV / OGG Vorbis"])
	dialogo.files_selected.connect(func(rutas):
		var r: Dictionary = await ed()._ejecutar("crear_musica_capas",{"archivos":Array(rutas)})
		if r.get("ok",false): _elegir(musica,r.resultado.id); _mostrar_musica())
	ed().add_child(dialogo)
	ed()._boton(c,"Importar de 1 a 8 pistas…",func(): dialogo.popup_centered_ratio(.65),"abrir","")
	transicion = spin(c,"Transición (s)",0,30,1)
	inicio = CheckBox.new()
	inicio.text = "Reproducir al comenzar el juego"
	inicio.button_pressed = true
	c.add_child(inicio)
	nota(c,"Cada pista tiene volumen normal y volumen de evento. Una zona enlazada a este nodo alterna las mezclas. −80 dB silencia una capa sin pararla.")
	pistas = VBoxContainer.new()
	c.add_child(pistas)
	ed()._boton(c,"Aplicar mezcla",aplicar_musica,"guardar","")
	for accion in [["Escuchar","reproducir"],["Detener","detener"],["Probar mezcla de evento","alternar"]]:
		ed()._boton(c,accion[0],func(): ed()._ejecutar("escuchar_musica_capas",{"nodo":id(musica),"accion":accion[1]}),"","")
	c = col("UV")
	nota(c,"Selecciona una pieza editable. Marca las aristas que deben cortarse y despliega. Los UV se guardan por cara; la geometría conserva sus vértices. Ctrl+Z deshace cada operación.")
	uv_nota = nota(c,"")
	uv_vista = LienzoUV.new()
	uv_vista.custom_minimum_size = Vector2(280,280)
	uv_vista.clip_contents = true
	uv_vista.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.add_child(uv_vista)
	uv_aristas = ItemList.new()
	uv_aristas.select_mode = ItemList.SELECT_MULTI
	uv_aristas.custom_minimum_size.y = 140
	uv_aristas.multi_selected.connect(func(_i,_v): _dibujar_aristas())
	c.add_child(uv_aristas)
	ed()._boton(c,"Marcar aristas elegidas como costuras",func(): _costuras("anadir"),"","")
	ed()._boton(c,"Quitar costuras elegidas",func(): _costuras("quitar"),"","")
	ed()._boton(c,"Separar todas las caras",func():
		if _pieza!="": await ed()._ejecutar("marcar_costuras_uv",{"nodo":_pieza,"accion":"reemplazar","aristas":_uv.aristas.map(func(b): return b.vertices)}),"","")
	ed()._boton(c,"Desplegar y empaquetar islas",func():
		if _pieza!="": await ed()._ejecutar("desplegar_uv",{"nodo":_pieza}),"","")
	nota(c,"Elige islas completas para conservar sus uniones:")
	uv_islas = ItemList.new()
	uv_islas.select_mode = ItemList.SELECT_MULTI
	uv_islas.custom_minimum_size.y = 90
	uv_islas.multi_selected.connect(func(_i,_v):
		uv_caras.deselect_all()
		for indice in uv_islas.get_selected_items():
			for cara in uv_islas.get_item_metadata(indice):
				for j in uv_caras.item_count:
					if uv_caras.get_item_metadata(j)==cara: uv_caras.select(j,false))
	c.add_child(uv_islas)
	nota(c,"También puedes elegir caras individuales (Ctrl para varias):")
	uv_caras = ItemList.new()
	uv_caras.select_mode = ItemList.SELECT_MULTI
	uv_caras.custom_minimum_size.y = 100
	c.add_child(uv_caras)
	uv_ajustes.u = spin(c,"Desplazar U",-10,10,0,.01)
	uv_ajustes.v = spin(c,"Desplazar V",-10,10,0,.01)
	uv_ajustes.giro = spin(c,"Girar (grados)",-360,360,0,1)
	uv_ajustes.escala = spin(c,"Escala textura",.01,100,1,.05)
	ed()._boton(c,"Transformar selección UV",func(): _ajustar({"giro":uv_ajustes.giro.value,"escala":[uv_ajustes.escala.value,uv_ajustes.escala.value],"desplazamiento":[uv_ajustes.u.value,uv_ajustes.v.value]}),"guardar","")
	for a in [["Girar 90°",90.0],["Girar −90°",-90.0]]:
		ed()._boton(c,a[0],func(): _ajustar({"giro":a[1]}),"","")
	ed()._boton(c,"Reducir isla UV a la mitad",func(): _ajustar({"escala":[2,2]}),"","")
	ed()._boton(c,"Desplazar U +0.05",func(): _ajustar({"desplazamiento":[.05,0]}),"","")
	ed()._boton(c,"Desplazar V +0.05",func(): _ajustar({"desplazamiento":[0,.05]}),"","")
	_marcas_uv = MeshInstance3D.new()
	_marcas_uv.name = "CosturasUVEditor"
	ed().visor.add_child(_marcas_uv)
	c.visibility_changed.connect(func(): _dibujar_aristas())
	sincronizar()

func _elegir(b: OptionButton, identidad: String) -> void:
	for i in b.item_count:
		if b.get_item_metadata(i)==identidad: b.select(i); return
func llenar(b: OptionButton, lista: Array) -> void:
	var anterior := id(b)
	b.clear()
	for n in lista:
		b.add_item(n.nombre)
		b.set_item_metadata(b.item_count-1,n.id)
	_elegir(b,anterior)
func _seleccionar(identidad: String) -> void:
	if identidad!="": await ed()._ejecutar("seleccionar",{"nodos":[identidad]})
func _campos_clima() -> Dictionary:
	return {"tipo":"lluvia" if tipo.selected==0 else "nieve","tamano":[valores.tamano_x.value,valores.tamano_y.value,valores.tamano_z.value],"cantidad":int(valores.cantidad.value),"velocidad":valores.velocidad.value,"viento":[valores.viento_x.value,valores.viento_y.value,valores.viento_z.value],"activo":activo.button_pressed,"semilla":int(valores.semilla.value)}
func crear_clima() -> void:
	var p: Vector3 = ed()._centro
	var r: Dictionary = await ed()._ejecutar("crear_clima",{"posicion":[p.x,p.y+6,p.z],"campos":_campos_clima()})
	if r.get("ok",false): _elegir(clima,r.resultado.id); _mostrar_clima()
func aplicar_clima() -> void:
	if id(clima)!="": await ed()._ejecutar("configurar_clima",{"nodo":id(clima),"campos":_campos_clima()})
func _mostrar_clima() -> void:
	var n: Node = Ids.buscar(ed().contexto.raiz(),id(clima)) if id(clima)!="" else null
	if n==null: return
	tipo.select(0 if n.tipo=="lluvia" else 1)
	activo.button_pressed = n.activo
	for k in ["cantidad","velocidad","semilla"]: valores[k].value = n.get(k)
	for k in ["tamano","viento"]:
		for i in 3: valores[k+"_"+["x","y","z"][i]].value = n.get(k)[i]
func _mostrar_musica() -> void:
	for h in pistas.get_children(): h.free()
	ganancias.clear()
	eventos.clear()
	var n: Node = Ids.buscar(ed().contexto.raiz(),id(musica)) if id(musica)!="" else null
	if n==null: return
	transicion.value = n.transicion
	inicio.button_pressed = n.al_inicio
	for i in n.pistas.size():
		nota(pistas,n.nombres[i])
		ganancias.append(spin(pistas,"Normal (dB)",-80,0,n.niveles[i],1))
		eventos.append(spin(pistas,"Evento (dB)",-80,0,n.mezcla_evento[i],1))
func aplicar_musica() -> void:
	if id(musica)!="": await ed()._ejecutar("configurar_musica_capas",{"nodo":id(musica),"campos":{"niveles":ganancias.map(func(b): return b.value),"mezcla_evento":eventos.map(func(b): return b.value),"transicion":transicion.value,"al_inicio":inicio.button_pressed}})
func _costuras(accion: String) -> void:
	if _pieza=="": return
	var aristas := []
	for i in uv_aristas.get_selected_items(): aristas.append(uv_aristas.get_item_metadata(i))
	await ed()._ejecutar("marcar_costuras_uv",{"nodo":_pieza,"aristas":aristas,"accion":accion})
func _ajustar(campos: Dictionary) -> void:
	var caras := []
	for i in uv_caras.get_selected_items(): caras.append(uv_caras.get_item_metadata(i))
	if _pieza=="" or caras.is_empty(): return
	# Girar/escalar alrededor del centro de la seleccion, no del atlas entero.
	var minimo := Vector2(INF,INF)
	var maximo := -minimo
	for cara in _uv.caras:
		if not caras.has(cara.id): continue
		for v in cara.uv:
			minimo = minimo.min(Vector2(v[0],v[1]))
			maximo = maximo.max(Vector2(v[0],v[1]))
	var centro := (minimo+maximo)*.5
	var escala: Array = campos.get("escala",[1,1])
	var matriz := Core.Recursos.matriz(Vector2(escala[0],escala[1]),float(campos.get("giro",0)))
	var desplazamiento: Array = campos.get("desplazamiento",[0,0])
	var t := centro-matriz.basis_xform(centro)+Vector2(desplazamiento[0],desplazamiento[1])
	campos["desplazamiento"] = [t.x,t.y]
	await ed()._ejecutar("ajustar_uv",campos.merged({"nodo":_pieza,"caras":caras,"modo":"relativo"}))
func sincronizar() -> void:
	if _sync: return
	_sync = true
	var core := Core.new(ed().servicio)
	var d := core._consultar()
	llenar(clima,d.climas)
	llenar(musica,d.musicas)
	_mostrar_clima()
	_mostrar_musica()
	var seleccion: Array = ed().contexto.seleccion()
	var nueva := Ids.leer(seleccion[0]) if seleccion.size()==1 and seleccion[0].get("datos")!=null else ""
	var version: int = ed().contexto.historial().version
	if nueva!=_pieza or version!=_uv_version:
		_pieza = nueva
		_uv_version = version
		uv_aristas.clear()
		uv_caras.clear()
		uv_islas.clear()
		uv_vista.caras = []
		uv_nota.text = "Selecciona una pieza." if _pieza=="" else "Aristas: los números son ids de vértice; ✂ indica costura."
		if _pieza!="":
			_uv = core._consultar_uv({"nodo":_pieza},null)
			for b in _uv.aristas:
				uv_aristas.add_item(("✂ " if _uv.costuras.has(b.vertices) else "   ")+str(b.vertices))
				uv_aristas.set_item_metadata(uv_aristas.item_count-1,b.vertices)
			for cara in _uv.caras:
				uv_caras.add_item("Cara "+str(cara.id))
				uv_caras.set_item_metadata(uv_caras.item_count-1,cara.id)
			for i in _uv.islas.size():
				uv_islas.add_item("Isla %d · %d caras" % [i+1,_uv.islas[i].size()])
				uv_islas.set_item_metadata(i,_uv.islas[i])
			uv_vista.caras = _uv.caras
		uv_vista.queue_redraw()
		_dibujar_aristas()
	_sync = false

func _dibujar_aristas() -> void:
	if _marcas_uv==null: return
	_marcas_uv.visible = uv_aristas.is_visible_in_tree() and _pieza!=""
	if not _marcas_uv.visible: return
	var n: Node = Ids.buscar(ed().contexto.raiz(),_pieza)
	if n==null: return
	var mesh := ImmediateMesh.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.no_depth_test = true
	mat.vertex_color_use_as_albedo = true
	mesh.surface_begin(Mesh.PRIMITIVE_LINES,mat)
	for i in uv_aristas.item_count:
		var par: Array = uv_aristas.get_item_metadata(i)
		var color := Color(1,.55,.12) if _uv.costuras.has(par) else Color(.45,.5,.55)
		if uv_aristas.is_selected(i): color = Color(.2,1,1)
		for v in par:
			mesh.surface_set_color(color)
			mesh.surface_add_vertex(n.to_global(n.datos.posicion(v)))
	mesh.surface_end()
	_marcas_uv.mesh = mesh
