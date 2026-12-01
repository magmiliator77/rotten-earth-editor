extends SceneTree
const Ids := preload("res://addons/editor_nivel/nucleo/ids.gd")
var app
var fallos := 0
var total := 0
func _initialize():
	create_timer(160).timeout.connect(func(): push_error("Tiempo agotado"); quit(1))
	ejecutar.call_deferred()
func comprobar(v: bool,t: String):
	total += 1
	if not v:
		fallos += 1
		print("FALLO ",t)
func cmd(n: String,a := {}) -> Dictionary:
	var r: Dictionary = await app._ejecutar(n,a)
	if not r.get("ok",false):
		fallos += 1
		print("FALLO ",n," ",r)
	return r.get("resultado",{})
func pieza(id: String) -> Node:
	return app.servicio.indice.resolver(app.contexto.raiz(),id)
func cara(p: Node,n: Vector3) -> int:
	for i in p.datos.caras.size():
		if p.datos.normal_cara(i).dot(n)>0.99: return p.datos.ids_caras[i]
	return -1
func uv(p: Node,id: int,pos: Vector3) -> Vector2:
	var i: int = p.datos.indice_cara(id)
	var c: PackedFloat32Array = p.datos.uv_cara(i)
	var local: Vector3 = p.global_transform.affine_inverse()*pos
	return Vector2(c[0]*local.x+c[1]*local.y+c[2]*local.z+c[3],c[4]*local.x+c[5]*local.y+c[6]*local.z+c[7])
func ejecutar():
	app = load("res://ree_externo/principal.tscn").instantiate()
	root.add_child(app)
	await process_frame
	await cmd("nueva_escena",{"ruta":"user://mapas/Autoria010.tscn","sobrescribir":true})
	var a: String = (await cmd("crear_pieza",{"forma":"caja","posicion":[-2,0,0],"tamano":[4,1,4],"nombre":"Referencia"})).id
	var b: String = (await cmd("crear_pieza",{"forma":"caja","posicion":[2,0,0],"tamano":[4,1,4],"nombre":"Vecina"})).id
	var pa: Node = pieza(a)
	var pb: Node = pieza(b)
	var ca := cara(pa,Vector3.UP)
	var cb := cara(pb,Vector3.UP)
	var imagen := Image.create(64,64,false,Image.FORMAT_RGB8)
	for y in 64:
		for x in 64: imagen.set_pixel(x,y,Color(0.75,0.8,0.85) if (x/16+y/16)%2==0 else Color(0.16,0.25,0.32))
	imagen.save_png("user://Patron010.png")
	var textura: String = (await cmd("importar_textura",{"archivo":ProjectSettings.globalize_path("user://Patron010.png"),"nombre":"Patron010","sobrescribir":true})).id
	var mat: String = (await cmd("crear_material",{"nombre":"PruebaContinuidad010","textura":textura,"sobrescribir":true})).id
	await cmd("aplicar_material_recurso",{"material":mat,"nodo":a,"caras":[ca]})
	await cmd("ajustar_uv",{"nodo":a,"caras":[ca],"modo":"absoluto","escala":[1.3,1.3],"giro":25,"desplazamiento":[0.2,0.3]})
	var antes: PackedFloat32Array = pa.datos.uv_cara(pa.datos.indice_cara(ca)).duplicate()
	var r := await cmd("aplicar_material_recurso",{"material":mat,"nodo":b,"caras":[cb],"alinear_contiguas":true})
	comprobar(r.get("alineacion",{}).get("caras",0)==2,"Alineacion identifica dos caras contiguas")
	for z in [-2.0,0.0,2.0]: comprobar(uv(pa,ca,Vector3(0,0.5,z)).distance_to(uv(pb,cb,Vector3(0,0.5,z)))<0.0001,"Continuidad UV en borde")
	comprobar(pa.datos.uv_cara(pa.datos.indice_cara(ca))==antes,"Referencia conserva escala, giro y fase")
	await cmd("deshacer")
	comprobar(pb.datos.uv_cara(pb.datos.indice_cara(cb)).is_empty(),"Deshacer asignacion y alineacion juntas")
	await cmd("rehacer")
	# Malla girada/escalada: la continuidad se mide en metros globales.
	var rotada: String = (await cmd("crear_pieza",{"forma":"caja","posicion":[-2,0,-6],"tamano":[4,1,4],"nombre":"Girado"})).id
	await cmd("transformar_nodo",{"nodo":rotada,"rotacion_grados":[0,90,0],"escala":[2,1,1]})
	var pr: Node = pieza(rotada)
	var cr := cara(pr,Vector3.UP)
	await cmd("aplicar_material_recurso",{"material":mat,"nodo":rotada,"caras":[cr],"alinear_contiguas":true})
	comprobar(uv(pa,ca,Vector3(-2,0.5,-2)).distance_to(uv(pr,cr,Vector3(-2,0.5,-2)))<0.0001,"UV respetan giro y escala del objeto")
	await cmd("eliminar_nodo",{"nodo":rotada})
	# Esquina entre un suelo y la cara interior de un muro.
	var muro: String = (await cmd("crear_pieza",{"forma":"caja","posicion":[4.5,2.5,0],"tamano":[1,4,4],"nombre":"Muro"})).id
	var pm: Node = pieza(muro)
	var cm := cara(pm,Vector3.LEFT)
	await cmd("aplicar_material_recurso",{"material":mat,"nodo":muro,"caras":[cm],"alinear_contiguas":true,"esquinas":true})
	for z in [-2.0,0.0,2.0]: comprobar(uv(pb,cb,Vector3(4,0.5,z)).distance_to(uv(pm,cm,Vector3(4,0.5,z)))<0.0001,"Despliegue UV en esquina")
	await cmd("guardar")
	await cmd("abrir_escena",{"ruta":"user://mapas/Autoria010.tscn"})
	pa = pieza(a); pb = pieza(b)
	comprobar(uv(pa,ca,Vector3(0,0.5,1)).distance_to(uv(pb,cb,Vector3(0,0.5,1)))<0.0001,"UV persisten al reabrir")
	# Actores: modelo completo en spawn y enemigo, sin controlador.
	await cmd("crear_marcador",{"tipo":"inicio","posicion":[-2,0.5,0]})
	await cmd("crear_enemigo",{"codigo":"zombi_civil","posicion":[2,0.5,0],"al_inicio":false})
	await process_frame
	var pj := await cmd("consultar_inicio_jugador")
	comprobar(pj.get("con_modelo",false),"Modelo completo del jugador disponible")
	var enemigos := await cmd("consultar_previas")
	comprobar(enemigos.previas.size()==1 and enemigos.previas[0].con_modelo,"Enemigo usa modelo real")
	comprobar(get_first_node_in_group("jugador")==null,"Vista del spawn no instancia controlador FPS")
	comprobar(app.contexto.raiz().get_node("Puntos/Inicio").get_child_count()==0,"Modelo derivado no se guarda en marcador")
	# Zonas: seleccion interior, forma editable y escalado transaccional.
	var z: String = (await cmd("crear_zona",{"tipo":"secreto","posicion":[0,0,0],"tamano":[8,6,8]})).id
	await cmd("vista",{"posicion":[0,2,0],"mirar":[0,2,-3]})
	await cmd("filtro_seleccion",{"tipo":"zonas"})
	var golpe: Dictionary = app._golpe_pieza(Vector2(app.visor.size)*0.5)
	comprobar(golpe.get("nodo")==pieza(z),"Zona elegible desde dentro usando filtro")
	await cmd("seleccionar",{"nodos":[z]})
	comprobar(app._escalable(pieza(z)),"Zona admite R")
	await cmd("vista",{"posicion":[12,10,15],"mirar":[0,2,0]})
	app._iniciar_escala()
	app._escala.eje = "x"
	await app._previsualizar_escala(app._escala.centro_px+Vector2(app._escala.d0*2,0),true)
	await app._confirmar_escala()
	comprobar(is_equal_approx(pieza(z).get_node("Forma").shape.size.x,16),"R cambia la forma de zona")
	comprobar(pieza(z).scale.is_equal_approx(Vector3.ONE),"Zona mantiene escala fisica normalizada")
	await cmd("deshacer")
	comprobar(is_equal_approx(pieza(z).get_node("Forma").shape.size.x,8),"Undo de R restaura volumen")
	await cmd("filtro_seleccion",{"tipo":"todo"})
	# Puntos al seleccionar objeto; click exacto entra en modo vertices.
	await cmd("seleccionar",{"nodos":[a]})
	await cmd("modo_elementos",{"activo":false})
	var puntos: Array = app.vertices_ui.puntos()
	comprobar(puntos.size()>0,"Esquinas visibles al elegir objeto")
	var ev := InputEventMouseButton.new()
	ev.button_index=MOUSE_BUTTON_LEFT; ev.pressed=true; ev.position=puntos[0].px
	comprobar(await app.vertices_ui.entrada(ev),"Clic en punto activa seleccion de vertices")
	comprobar(app.vertices_ui.activo(),"Modo vertices activado directamente")
	var lista: Array = app.geometria.elegidos()[a].vertices
	comprobar(lista.size()==1,"Primer punto seleccionado")
	# Uniones entre dos piezas, con destino activo y seguimiento al mover.
	var va := -1
	var vb := -1
	for i in pa.datos.vertices.size():
		for j in pb.datos.vertices.size():
			if (pa.global_transform*pa.datos.vertices[i]).distance_to(pb.global_transform*pb.datos.vertices[j])<0.001:
				va = pa.datos.ids_vertices[i]; vb = pb.datos.ids_vertices[j]
	await cmd("seleccionar_elementos",{"nodo":a,"vertices":[va]})
	await cmd("seleccionar_elementos",{"nodo":b,"vertices":[vb],"anadir":true})
	var acciones: Array = app.vertices_ui.acciones()
	comprobar(acciones.any(func(x): return x[1]=="enlazar_vertices"),"Menu ofrece unir vertices entre piezas")
	var enlace := await cmd("enlazar_vertices")
	comprobar(enlace.has("vertice_destino"),"Union entre piezas ejecutada")
	await cmd("deshacer")
	await cmd("seleccionar_elementos",{"nodo":a,"vertices":[pa.datos.ids_vertices[0],pa.datos.ids_vertices[1]]})
	comprobar(app.vertices_ui.acciones().any(func(x): return x[1]=="soldar_vertices"),"Menu ofrece soldadura dentro de pieza")
	# Soldar un punto anadido a una arista conserva el solido y es reversible.
	var arista: PackedInt32Array = pa.datos.caras[0]
	var v0: int = arista[0]
	var v1: int = arista[1]
	var num: int = pa.datos.vertices.size()
	await cmd("subdividir_arista",{"nodo":a,"a":v0,"b":v1})
	var nuevo: int = pa.datos.ids_vertices[-1]
	await cmd("soldar_vertices",{"nodo":a,"vertices":[v0,nuevo]})
	comprobar(pa.datos.vertices.size()==num,"Soldar reduce la topologia real")
	await cmd("deshacer")
	comprobar(pa.datos.vertices.size()==num+1,"Undo recupera punto soldado")
	await cmd("deshacer")
	await cmd("seleccionar_elementos",{"nodo":a,"vertices":[va]})
	var coincidente := InputEventMouseButton.new()
	coincidente.button_index=MOUSE_BUTTON_LEFT; coincidente.pressed=true; coincidente.shift_pressed=true
	coincidente.position = app.camara.unproject_position(pa.global_transform*pa.datos.posicion(va))
	await app.vertices_ui.entrada(coincidente)
	comprobar(app.geometria.elegidos().size()==2,"Mayus elige el otro vertice en una union coincidente")
	# Recuadro en el visor: selecciona varios vertices de manera directa.
	await cmd("vista",{"posicion":[0,7,14],"mirar":[0,0,0]})
	await cmd("deseleccionar_elementos")
	var inicio_rect := InputEventMouseButton.new()
	inicio_rect.button_index=MOUSE_BUTTON_LEFT; inicio_rect.pressed=true; inicio_rect.position=Vector2(2,2)
	await app.vertices_ui.entrada(inicio_rect)
	var mover_rect := InputEventMouseMotion.new()
	mover_rect.position=Vector2(app.visor.size)-Vector2(2,2)
	await app.vertices_ui.entrada(mover_rect)
	var soltar_rect := InputEventMouseButton.new()
	soltar_rect.button_index=MOUSE_BUTTON_LEFT; soltar_rect.pressed=false; soltar_rect.position=mover_rect.position
	await app.vertices_ui.entrada(soltar_rect)
	comprobar(app.geometria.elegidos().size()>=2,"Recuadro selecciona vertices en varias piezas")
	# Recorte y distribucion, incluso en ventana minima.
	comprobar(app._contenedor.clip_contents and app._overlay.clip_contents,"Ayudas recortadas al visor")
	root.size=Vector2i(1080,700)
	for i in 3: await process_frame
	comprobar(app._contenedor.get_global_rect().end.x<=root.size.x,"Visor dentro de ventana minima")
	comprobar(not app._panel_izq.visible,"Visor amplio de inicio")
	if DisplayServer.get_name()!="headless":
		await cmd("modo_elementos",{"activo":false})
		await cmd("seleccionar",{"nodos":[a]})
		await cmd("vista",{"posicion":[10,7,12],"mirar":[0,1,0]})
		for i in 8:
			await process_frame
			await RenderingServer.frame_post_draw
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--capturas="):
				root.get_texture().get_image().save_png(arg.trim_prefix("--capturas=").path_join("interfaz_010.png"))
		app.juego.visibles=false
		app.juego.dibujar()
		await cmd("seleccionar",{"nodos":[]})
		await cmd("configurar_ambiente",{"preajuste":"nublado"})
		await cmd("vista",{"posicion":[0,2.5,6],"mirar":[-1,1.6,0]})
		for i in 8:
			await process_frame
			await RenderingServer.frame_post_draw
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--capturas="): root.get_texture().get_image().save_png(arg.trim_prefix("--capturas=").path_join("actores_010.png"))
	app.contexto.liberar()
	app.queue_free()
	await process_frame
	print("AUTORIA 010: %d comprobaciones, %d fallos" % [total,fallos])
	quit(0 if fallos==0 else 1)
