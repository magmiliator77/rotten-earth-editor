extends SceneTree
## Bloque recursos: importar imagenes, crear materiales, aplicarlos a piezas o
## caras, editar el material del mapa, colocar la textura (UV) y comprobar que
## el mapa guardado no depende de la imagen original ni de la biblioteca.

const Ids := preload("res://addons/editor_nivel/nucleo/ids.gd")
const Recursos := preload("res://addons/editor_nivel/comandos/recursos.gd")
const RecursosUI := preload("res://ree_externo/recursos_ui.gd")

var app
var fallos := 0
var comprobaciones := 0
var origen := ""


func _initialize() -> void:
	_ejecutar.call_deferred()


func comprobar(condicion: bool, mensaje: String) -> void:
	comprobaciones += 1
	if not condicion:
		fallos += 1
		printerr("FALLO: ", mensaje)
	else:
		print("  OK   ", mensaje)


func comando(nombre: String, args: Dictionary = {}) -> Dictionary:
	var r: Dictionary = await app._ejecutar(nombre, args)
	comprobar(r.get("ok", false), nombre + ": " + str(r.get("errores", [])))
	return r


func error(nombre: String, args: Dictionary, codigo: String, mensaje: String) -> Dictionary:
	var version: int = app.contexto.historial().get("version", 0)
	var r: Dictionary = await app._ejecutar(nombre, args)
	var cod: String = r.errores[0].codigo if not r.get("ok", false) and not r.get("errores", []).is_empty() else ""
	comprobar(cod == codigo and app.contexto.historial().get("version", 0) == version, "%s (codigo %s, recibido '%s')" % [mensaje, codigo, cod])
	return r


func _imagenes() -> void:
	origen = ProjectSettings.globalize_path("user://origen_prueba")
	DirAccess.make_dir_recursive_absolute(origen)
	var img := Image.create(64, 32, false, Image.FORMAT_RGBA8)
	for x in 64:
		for y in 32:
			img.set_pixel(x, y, Color(x / 63.0, y / 31.0, 0.5, 1.0 if x < 48 else 0.0))
	img.save_png(origen.path_join("ladrillo.png"))
	var rgb := Image.create(5000, 10, false, Image.FORMAT_RGB8)
	rgb.fill(Color(0.2, 0.6, 0.3))
	rgb.save_jpg(origen.path_join("ancha.jpg"))
	var w := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	w.fill(Color(0.9, 0.1, 0.1))
	w.save_webp(origen.path_join("roja.webp"))
	var f := FileAccess.open(origen.path_join("falsa.png"), FileAccess.WRITE)
	f.store_string("no soy una imagen")
	f.close()
	f = FileAccess.open(origen.path_join("script.gd"), FileAccess.WRITE)
	f.store_string("extends Node")
	f.close()


func _ejecutar() -> void:
	app = load("res://ree_externo/principal.tscn").instantiate()
	root.add_child(app)
	await process_frame
	# Hasta que principal.gd registre el modulo, la prueba lo registra igual
	# que el registro comun.
	if not app.servicio._comandos.has("importar_textura"):
		var m = Recursos.new(app.servicio)
		app.servicio.modulos.append(m)
		m.registrar()
	_imagenes()
	await _biblioteca()
	await _ui()
	await _mapa()
	print("RECURSOS REE: %d comprobaciones, %d fallos" % [comprobaciones, fallos])
	app.queue_free()
	await process_frame
	quit(1 if fallos else 0)


func _biblioteca() -> void:
	var r := await comando("importar_textura", {"archivo": origen.path_join("ladrillo.png"), "nombre": "Ladrillo rojo"})
	comprobar(r.resultado.id == "ladrillo_rojo" and r.resultado.ancho == 64 and r.resultado.alto == 32 and not r.resultado.reducida and r.resultado.transparente, "PNG importado con su tamano y alfa")
	r = await comando("importar_textura", {"archivo": origen.path_join("ancha.jpg")})
	comprobar(r.resultado.id == "ancha" and r.resultado.ancho == 4096 and r.resultado.reducida, "JPG de 5000 px reducido a 4096 y avisado")
	r = await comando("importar_textura", {"archivo": origen.path_join("roja.webp"), "tamano_max": 64})
	comprobar(r.resultado.id == "roja" and r.resultado.ancho == 16 and not r.resultado.reducida, "WebP importado sin reducir")
	await error("importar_textura", {"archivo": origen.path_join("ladrillo.png"), "nombre": "Ladrillo rojo"}, "ya_existe", "No sobrescribe sin permiso")
	await error("importar_textura", {"archivo": "res://icon.svg"}, "ruta_no_permitida", "No importa archivos internos res://")
	await error("importar_textura", {"archivo": "imagen.png"}, "ruta_no_permitida", "Rechaza rutas relativas")
	await error("importar_textura", {"archivo": origen.path_join("script.gd")}, "formato_no_admitido", "Rechaza scripts y otros formatos")
	await error("importar_textura", {"archivo": origen.path_join("falsa.png")}, "imagen_invalida", "Rechaza un PNG falso")
	await error("importar_textura", {"archivo": origen.path_join("no_existe.png")}, "no_existe", "Avisa de imagen inexistente")
	await error("importar_textura", {"archivo": origen.path_join("roja.webp"), "nombre": "x2", "tamano_max": 9000}, "valor_invalido", "tamano_max fuera de rango")
	r = await comando("crear_material", {"nombre": "Muro de ladrillo", "textura": "ladrillo_rojo", "rugosidad": 0.7, "filtrado": "pixelado"})
	comprobar(r.resultado.id == "muro_de_ladrillo" and r.resultado.version == 1 and r.resultado.metalico == 0.0, "Material de biblioteca con valores iniciales utiles")
	await comando("crear_material", {"nombre": "Cristal", "color": [0.6, 0.8, 1.0], "transparencia": "mezcla", "alfa": 0.4, "rugosidad": 0.05})
	await error("crear_material", {"nombre": "Malo", "textura": "no_hay"}, "valor_invalido", "Textura inexistente rechazada")
	await error("crear_material", {"nombre": "Malo", "rugosidad": 2}, "valor_invalido", "Rugosidad fuera de rango rechazada")
	await error("crear_material", {"nombre": "Malo", "color": [1, 0]}, "valor_invalido", "Color mal formado rechazado")
	r = await comando("configurar_material_biblioteca", {"material": "cristal", "alfa": 0.5})
	comprobar(r.resultado.version == 2 and r.resultado.alfa == 0.5 and r.resultado.transparencia == "mezcla", "Configurar biblioteca sube version y conserva lo demas")
	var l := await comando("listar_recursos", {"buscar": "ladr"})
	comprobar(l.resultado.texturas.size() == 1 and l.resultado.materiales.size() == 1 and l.resultado.materiales[0].id == "muro_de_ladrillo", "Buscar filtra texturas y materiales")
	await error("borrar_recurso", {"tipo": "textura", "id": "ladrillo_rojo"}, "en_uso", "No borra una textura que usa un material sin forzar")


## Panel Materiales con los mismos comandos: elegir, aplicar, editar enviando
## solo lo tocado, importar y colocar la textura con los botones.
func _ui() -> void:
	var panel = app.get("recursos")
	if panel == null:
		panel = RecursosUI.new(app)
		panel.montar()
	await comando("nueva_escena", {"ruta": "user://mapas/RecursosUI_%d.tscn" % Time.get_ticks_usec(), "nombre": "RecursosUI"})
	var c := await comando("crear_pieza", {"forma": "caja", "tamano": [2, 2, 2], "posicion": [0, 1, 0]})
	var id: String = c.resultado.id
	var pieza: Node = _nodo(id)
	panel.vista.select(0)
	panel.sincronizar()
	comprobar(panel.estado.text.contains("aún no tiene"), "Mapa nuevo avisa de que no tiene materiales")
	panel.vista.select(1)
	panel._rellenar()
	var i := -1
	for k in panel.lista.item_count:
		if panel.lista.get_item_metadata(k).id == "muro_de_ladrillo": i = k
	comprobar(i >= 0 and panel.lista.get_item_icon(i) != null and panel.lista.get_item_tooltip(i).contains("ladrillo_rojo"), "Rejilla muestra el material con miniatura y ayuda")
	panel.lista.select(i)
	panel._elegir(i)
	comprobar(panel.detalle.visible and panel.tocados().is_empty(), "Detalle visible y sin cambios al elegir")
	await comando("seleccionar", {"nodos": []})
	await panel._aplicar()
	comprobar(panel.estado.text.contains("Selecciona"), "Aplicar sin seleccion explica que hacer: " + panel.estado.text)
	await comando("seleccionar", {"nodos": [id]})
	var version: int = app.contexto.historial().version
	await panel._aplicar()
	comprobar(pieza.datos.materiales.size() == 1 and app.contexto.historial().version == version + 1, "Pincel aplica el material de biblioteca en un paso")
	panel.sincronizar()
	panel.vista.select(0)
	panel._rellenar()
	comprobar(panel.lista.item_count == 1 and panel.lista.get_item_metadata(0).caras == 6, "En el mapa lista el material aplicado")
	comprobar(not panel.estado.text.contains("aún no tiene"), "Aviso de mapa vacio desaparece al haber materiales: " + panel.estado.text)
	panel.lista.select(0)
	panel._elegir(0)
	var m: StandardMaterial3D = pieza.datos.materiales[0]
	var rug := m.roughness
	panel.campos.metalico.value = 0.5
	comprobar(panel.tocados().keys() == ["metalico"], "Solo se envia el campo tocado: %s" % panel.tocados())
	await panel._guardar_detalle()
	var m2: StandardMaterial3D = pieza.datos.materiales[0]
	comprobar(m2 != m and is_equal_approx(m2.metallic, 0.5) and m2.roughness == rug and m2.albedo_color == m.albedo_color and m2.albedo_texture == m.albedo_texture, "Editar desde UI cambia solo metalico y conserva lo demas exacto")
	await panel._guardar_detalle()
	comprobar(panel.estado.text.contains("No has cambiado"), "Guardar sin cambios no crea paso de deshacer")
	await panel._uv("relativo", [1, 1], 90, [0, 0])
	var u := await comando("consultar_uv", {"nodo": id, "cara": pieza.datos.ids_caras[0]})
	comprobar(u.resultado.propio and absf(absf(u.resultado.giro) - 90) < 1e-3, "Boton girar 90 coloca la textura en la pieza seleccionada")
	await panel.importar(PackedStringArray([origen.path_join("roja.webp")]))
	comprobar(panel.estado.text.contains("Ya hay"), "Importar duplicado muestra el error concreto: " + panel.estado.text)
	await panel.importar(PackedStringArray([origen.path_join("ladrillo.png").replace("/", "\\")]))
	comprobar(panel.vista.selected == 0 or panel.estado.text != "", "Importar con ruta de Windows no rompe la UI")
	panel.vista.select(2)
	panel._rellenar()
	comprobar(panel.lista.item_count >= 3 and panel.botones.aplicar.disabled and not panel.botones.borrar.disabled, "Vista Texturas: miniaturas y botones coherentes")
	panel.buscar.text = "anch"
	panel._rellenar()
	comprobar(panel.lista.item_count == 1, "Buscador filtra la rejilla")
	panel.buscar.text = ""
	if DisplayServer.get_name() != "headless":
		var pd: TabContainer = app._panel_der
		for k in pd.get_tab_count():
			if pd.get_tab_title(k) == "Materiales": pd.current_tab = k
		panel.vista.select(1)
		panel._rellenar()
		for k in panel.lista.item_count:
			if panel.lista.get_item_metadata(k).id == "muro_de_ladrillo":
				panel.lista.select(k)
				panel._elegir(k)
		for f in 8: await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("user://captura_materiales.png")
		print("CAPTURA ", ProjectSettings.globalize_path("user://captura_materiales.png"))
	if app.get("recursos") == null:
		panel.raiz.get_parent().queue_free()
		panel.dialogo.queue_free()


func _mapa() -> void:
	await comando("nueva_escena", {"ruta": "user://mapas/Recursos_%d.tscn" % Time.get_ticks_usec(), "nombre": "Recursos"})
	var archivo: String = app.contexto.ruta_escena()
	var a := await comando("crear_pieza", {"forma": "caja", "tamano": [4, 2, 4], "posicion": [0, 1, 0]})
	var b := await comando("crear_pieza", {"forma": "caja", "tamano": [2, 2, 2], "posicion": [6, 1, 0]})
	var id_a: String = a.resultado.id
	var id_b: String = b.resultado.id
	var pa: Node = app.contexto.raiz().find_child(a.resultado.nombre, true, false) if a.resultado.has("nombre") else null
	pa = _nodo(id_a)
	var pb: Node = _nodo(id_b)
	await error("aplicar_material_recurso", {"material": "no_hay", "nodo": id_a}, "no_existe", "Material inexistente no toca el mapa")
	await comando("seleccionar", {"nodos": []})
	await error("aplicar_material_recurso", {"material": "muro_de_ladrillo"}, "sin_seleccion", "Sin seleccion explica que elegir")
	var version: int = app.contexto.historial().version
	var r := await comando("aplicar_material_recurso", {"material": "muro_de_ladrillo", "nodo": id_a})
	comprobar(r.resultado.caras == 6 and app.contexto.historial().version == version + 1, "Aplicar a toda la pieza en un paso")
	var m: StandardMaterial3D = pa.datos.materiales[0]
	comprobar(m.albedo_texture is ImageTexture and m.albedo_texture.get_width() == 64 and m.texture_filter == BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS and is_equal_approx(m.roughness, 0.7), "Material construido con textura, filtrado y rugosidad")
	comprobar(m.albedo_texture.resource_path == "" and m.resource_path == "", "Textura y material sin ruta externa (se incrustan)")
	await comando("deshacer")
	comprobar(pa.datos.materiales.is_empty() or pa.datos.material_caras.count(-1) == 6, "Deshacer quita el material")
	await comando("rehacer")
	# Caras seleccionadas en modo elementos.
	await comando("seleccionar", {"nodos": [id_b]})
	await comando("modo_elementos", {"activo": true, "elige": "caras"})
	var cara_b: int = pb.datos.ids_caras[0]
	await comando("seleccionar_elementos", {"nodo": id_b, "caras": [cara_b]})
	r = await comando("aplicar_material_recurso", {"material": "muro_de_ladrillo"})
	comprobar(r.resultado.caras == 1 and pb.datos.materiales[0] == pa.datos.materiales[0], "Aplicar a caras seleccionadas reutiliza la misma instancia")
	await comando("modo_elementos", {"activo": false})
	var l := await comando("listar_recursos")
	comprobar(l.resultado.mapa.size() == 1 and l.resultado.mapa[0].caras == 7 and l.resultado.mapa[0].piezas == 2 and l.resultado.mapa[0].biblioteca == "muro_de_ladrillo", "Listado del mapa cuenta caras y piezas")
	var ref: Dictionary = l.resultado.mapa[0].referencia
	version = app.contexto.historial().version
	r = await comando("editar_material_mapa", {"referencia": ref, "color": [1, 0.5, 0.5], "metalico": 0.3, "nombre": "Ladrillo sucio"})
	var nuevo: StandardMaterial3D = pa.datos.materiales[0]
	comprobar(nuevo != m and pb.datos.materiales[0] == nuevo and is_equal_approx(nuevo.metallic, 0.3) and nuevo.albedo_texture == m.albedo_texture and app.contexto.historial().version == version + 1, "Editar material del mapa cambia todas sus caras en un paso y conserva la textura")
	comprobar(is_equal_approx(m.metallic, 0.0), "El material anterior queda intacto para deshacer")
	await comando("deshacer")
	comprobar(pa.datos.materiales[0] == m and pb.datos.materiales[0] == m, "Deshacer la edicion devuelve el material en ambas piezas")
	await comando("rehacer")
	await error("editar_material_mapa", {"referencia": {"nodo": id_a, "ranura": 0}, "rugosidad": -1}, "valor_invalido", "Edicion invalida atomica")
	r = await comando("aplicar_material_recurso", {"material": "muro_de_ladrillo", "nodo": id_b})
	var cara0: int = pb.datos.ids_caras[0]
	comprobar(pb.datos.materiales[pb.datos.material_caras[0]] != nuevo, "Volver a aplicar la version de biblioteca no reutiliza el material editado")
	r = await comando("aplicar_material_recurso", {"referencia": {"nodo": id_a, "ranura": 0}, "nodo": id_b, "caras": [cara0]})
	comprobar(pb.datos.materiales[pb.datos.material_caras[0]] == nuevo, "Aplicar un material del mapa por referencia")
	await error("aplicar_material_recurso", {"nodo": id_b}, "valor_invalido", "Sin material ni referencia se explica")
	await error("aplicar_material_recurso", {"material": "cristal", "referencia": {"nodo": id_a, "ranura": 0}, "nodo": id_b}, "valor_invalido", "Material y referencia a la vez se rechaza")
	# UV.
	var cara: int = pa.datos.ids_caras[2]
	r = await comando("ajustar_uv", {"nodo": id_a, "caras": [cara], "modo": "absoluto", "escala": [2, 0.5], "giro": 30, "desplazamiento": [0.25, -0.5]})
	var c := await comando("consultar_uv", {"nodo": id_a, "cara": cara})
	var u: Dictionary = c.resultado
	comprobar(u.propio and absf(u.escala[0] - 2) < 1e-4 and absf(u.escala[1] - 0.5) < 1e-4 and absf(u.giro - 30) < 1e-3 and absf(u.desplazamiento[0] - 0.25) < 1e-4 and absf(u.desplazamiento[1] + 0.5) < 1e-4, "Consultar UV devuelve lo aplicado en absoluto (%s)" % u)
	await comando("ajustar_uv", {"nodo": id_a, "caras": [cara], "modo": "relativo", "escala": [2, 2]})
	u = (await comando("consultar_uv", {"nodo": id_a, "cara": cara})).resultado
	comprobar(absf(u.escala[0] - 4) < 1e-3 and absf(u.escala[1] - 1) < 1e-3 and absf(u.giro - 30) < 1e-3, "Relativo compone sobre lo actual")
	await comando("ajustar_uv", {"nodo": id_a, "caras": [cara], "modo": "ajustar"})
	var i: int = pa.datos.indice_cara(cara)
	var co: PackedFloat32Array = pa.datos.uv_cara(i)
	var lo := Vector2(INF, INF)
	var hi := -lo
	for p in pa.datos.posiciones_cara(i):
		var uv := Recursos._eval(co, p)
		lo = lo.min(uv)
		hi = hi.max(uv)
	comprobar(lo.is_equal_approx(Vector2.ZERO) and hi.is_equal_approx(Vector2.ONE), "Ajustar estira la textura una vez sobre la cara")
	await comando("ajustar_uv", {"nodo": id_a, "caras": [cara], "modo": "reiniciar"})
	comprobar(not (await comando("consultar_uv", {"nodo": id_a, "cara": cara})).resultado.propio, "Reiniciar vuelve a la proyeccion por defecto")
	await error("ajustar_uv", {"nodo": id_a, "escala": [0, 1]}, "valor_invalido", "Escala cero rechazada")
	await comando("ajustar_uv", {"nodo": id_a, "modo": "absoluto", "escala": [1.5, 1.5]})
	comprobar((await comando("consultar_uv", {"nodo": id_a, "cara": pa.datos.ids_caras[5]})).resultado.propio, "Sin caras ajusta todas las de la pieza")
	var antes_uv: Array = pa.datos.uv_caras.duplicate()
	# Guardar a otro material: biblioteca desde el mapa.
	r = await comando("guardar_en_biblioteca", {"referencia": ref if _nodo(ref.nodo).datos.materiales.size() > ref.ranura else {"nodo": id_a, "ranura": 0}, "nombre": "Ladrillo sucio"})
	comprobar(r.resultado.textura == "ladrillo_sucio" and FileAccess.file_exists("user://ree_biblioteca/texturas/ladrillo_sucio.png"), "Guardar en biblioteca exporta textura y material del mapa")
	# Portabilidad: borrar original y biblioteca, reabrir.
	await comando("guardar")
	_borrar_carpeta("user://ree_biblioteca")
	_borrar_carpeta("user://origen_prueba")
	comprobar(not DirAccess.dir_exists_absolute("user://ree_biblioteca") and not FileAccess.file_exists(origen.path_join("ladrillo.png")), "Biblioteca e imagen original borradas")
	await comando("abrir_escena", {"ruta": archivo})
	var ra: Node = _nodo(id_a)
	var mm: StandardMaterial3D = ra.datos.materiales[0]
	comprobar(mm.albedo_texture != null and mm.albedo_texture.get_image() != null and mm.albedo_texture.get_width() == 64 and is_equal_approx(mm.metallic, 0.3), "El mapa reabierto conserva textura y material sin biblioteca")
	comprobar(ra.datos.uv_caras.size() == antes_uv.size() and ra.datos.uv_caras[5] == antes_uv[5], "UV ajustados persisten")
	var texto := FileAccess.get_file_as_string(archivo)
	comprobar(not texto.contains("ree_biblioteca") and not texto.contains("origen_prueba") and not texto.contains("ext_resource type=\"Texture"), "La escena no referencia archivos externos de textura")
	var listado := await comando("listar_recursos")
	comprobar(listado.resultado.texturas.is_empty() and listado.resultado.mapa.size() >= 1, "Sin biblioteca, el listado sigue mostrando los materiales del mapa")


func _nodo(id: String) -> Node:
	return app.servicio.indice.buscar(app.contexto.raiz(), id)


func _borrar_carpeta(ruta: String) -> void:
	var dir := DirAccess.open(ruta)
	if dir == null: return
	for d in dir.get_directories(): _borrar_carpeta(ruta.path_join(d))
	for f in dir.get_files(): DirAccess.remove_absolute(ruta.path_join(f))
	DirAccess.remove_absolute(ruta)
