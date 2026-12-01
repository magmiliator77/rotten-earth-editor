extends SceneTree
## Prueba el port real y su bus, sin tocar mapas del juego.

var app
const JuegoCentro := preload("res://ree_externo/juego_ui.gd")
var fallos := 0
var comprobaciones := 0


func _prueba_ambiente_enemigos() -> void:
	var archivo := "user://mapas/AmbienteEnemigos_%d.tscn" % Time.get_ticks_usec()
	await comando("nueva_escena", {"ruta": archivo, "nombre": "AmbienteEnemigos"})
	var raiz: Node = app.contexto.raiz()
	var f = app.entorno.ambiente
	f.control("hora").value = 17.0
	f.control("niebla").button_pressed = true
	f.control("densidad_niebla").value = 0.04
	f._enviar()
	await process_frame
	comprobar(raiz.get_node_or_null("Ambiente") is WorldEnvironment and raiz.get_node_or_null("Sol") is DirectionalLight3D, "Ambiente UI crea nodos persistentes")
	comprobar(app.camara.environment == null and app.visor.find_world_3d().environment == raiz.get_node("Ambiente").environment and not app._sol_autor.visible, "Visor hereda ambiente del mundo como el juego, sin duplicar luces")
	comprobar(raiz.get_node("Ambiente").environment.fog_enabled and is_equal_approx(raiz.get_node("Ambiente").environment.fog_density, 0.04), "Niebla configurada por formulario")
	await comando("deshacer")
	comprobar(raiz.get_node_or_null("Ambiente") == null and app.camara.environment == null and not app._sol_autor.visible, "Mapa sin ambiente tampoco recibe luz auxiliar ausente del juego")
	await comando("rehacer")
	await comando("configurar_ambiente", {"preajuste": "nublado"})
	comprobar(is_equal_approx(raiz.get_node("Sol").light_energy, 0.35), "Preajuste nublado cambia sol exportable")
	comprobar(is_equal_approx(raiz.get_node("Ambiente").environment.fog_density, 0.008), "Preajuste nublado deja su densidad de niebla en el recurso")
	comprobar(is_equal_approx(app.entorno.ambiente.control("densidad_niebla").value, 0.008), "Formulario conserva precision de niebla del preajuste")
	comprobar(raiz.get_meta("ree_ambiente").hora == 17, "Preajuste conserva hora elegida")
	for hora in [0, 22]:
		await comando("configurar_ambiente", {"hora": hora})
		comprobar(raiz.get_node("Sol").light_energy == 0, "Sol nocturno no ilumina desde abajo a las %d" % hora)
	await comando("configurar_ambiente", {"hora": 12})
	var meta_antes: Dictionary = raiz.get_meta("ree_ambiente")
	raiz.set_meta("ree_ambiente", {"hora": 11.0, "clave_futura": true, "color_fondo": "invalido"})
	var antiguo := await comando("consultar_ambiente")
	comprobar(antiguo.resultado.campos.hora == 11 and antiguo.resultado.campos.has("azimut") and not antiguo.resultado.campos.has("clave_futura") and antiguo.resultado.campos.color_fondo is Array, "Metadatos parciales o ajenos se normalizan sin romper UI")
	raiz.set_meta("ree_ambiente", meta_antes)
	var antes: Environment = raiz.get_node("Ambiente").environment
	var version: int = app.contexto.historial().version
	var mal: Dictionary = await app._ejecutar("configurar_ambiente", {"hora": 25, "densidad_niebla": 0.5})
	comprobar(not mal.ok and raiz.get_node("Ambiente").environment == antes and app.contexto.historial().version == version, "Ambiente invalido no deja cambios parciales")
	await comando("configurar_ambiente", {"fondo": "color", "hora": 18, "color_fondo": [0.2, 0.3, 0.4]})
	comprobar(raiz.get_node("Ambiente").environment.background_mode == Environment.BG_COLOR and is_equal_approx(raiz.get_node("Sol").rotation_degrees.x, -180), "Color de fondo y hora se aplican")
	var catalogo := await comando("catalogo_enemigos")
	comprobar(catalogo.resultado.enemigos.size() == 6 and catalogo.resultado.enemigos.any(func(d): return d.codigo == "zombi_civil" and d.vida == 80), "Catalogo original sin cambiar estadisticas")
	var ef = app.entorno.enemigo
	ef.control("al_inicio").button_pressed = false
	ef._enviar()
	await process_frame
	var actor: Node3D = app.seleccion
	comprobar(actor != null and actor.has_method("_es_aparicion_ree") and actor.get_child_count() == 0, "Enemigo UI es autor seguro sin IA")
	if actor == null: return
	var id: String = app._referencia(actor)
	var consulta := await comando("consultar_enemigos")
	comprobar(consulta.resultado.problemas.size() == 1, "Aparicion sin inicio ni trigger produce aviso")
	comprobar(not actor.activar() and actor.creados == 0, "Ni API de activar ejecuta enemigos durante autoria")
	var ins = _buscar_formulario(app.propiedades)
	comprobar(ins != null and not ins.control("al_inicio").button_pressed, "Inspector muestra parametros de aparicion")
	ins.control("cantidad").value = 2
	ins.control("intervalo").value = 0.5
	ins._enviar()
	await process_frame
	comprobar(actor.cantidad == 2 and actor.intervalo == 0.5, "Inspector configura cantidad e intervalo")
	await comando("deshacer")
	comprobar(actor.cantidad == 1, "Deshacer parametros enemigo")
	await comando("rehacer")
	await comando("transformar_nodo", {"nodo": id, "rotacion_grados": [0, 90, 0]})
	comprobar(absf(actor.global_basis.z.x) > 0.9, "Orientacion +Z cambia con el inspector compartido")
	version = app.contexto.historial().version
	mal = await app._ejecutar("configurar_enemigo", {"nodo": id, "cantidad": 0, "intervalo": 2.0})
	comprobar(not mal.ok and actor.cantidad == 2 and actor.intervalo == 0.5 and app.contexto.historial().version == version, "Parametros enemigos invalidos atomicos")
	var evento := await comando("crear_zona", {"tipo": "evento", "posicion": [4, 0, 4]})
	await comando("enlazar_destinos", {"emisor": evento.resultado.id, "destinos": [id]})
	consulta = await comando("consultar_enemigos")
	comprobar(consulta.resultado.problemas.is_empty(), "Enlazar trigger resuelve aviso de aparicion")
	await comando("enlazar_destinos", {"emisor": evento.resultado.id, "destinos": [], "accion": "fijar"})
	var tele := await comando("crear_zona", {"tipo": "teletransporte", "posicion": [8, 0, 8], "destinos": [id]})
	consulta = await comando("consultar_enemigos")
	comprobar(consulta.resultado.problemas.size() == 1, "Un teletransporte no cuenta como activador de enemigos")
	await comando("eliminar_nodo", {"nodo": tele.resultado.id})
	await comando("enlazar_destinos", {"emisor": evento.resultado.id, "destinos": [id]})
	var mecanismos := await comando("consultar_mecanismos")
	comprobar(mecanismos.resultado.problemas.is_empty(), "Evento admite aparicion activable por ID")
	await comando("crear_pieza", {"forma": "caja", "tamano": [30, 0.5, 30], "posicion": [0, -0.25, 0]})
	await comando("crear_marcador", {"tipo": "inicio", "posicion": [-5, 0, -5]})
	await comando("hornear_navegacion", {"radio_agente": 0.5, "altura_agente": 3.0, "mascara_colision": 5})
	var nav := await comando("comprobar_nivel")
	comprobar(nav.resultado.marcadores.any(func(m): return m.nombre.begins_with("Enemigos/") and m.en_navegacion and m.alcanzable_desde_inicio), "Enemigo se valida sobre navegacion y conexion al inicio")
	await comando("transformar_nodo", {"nodo": id, "posicion": [100, 0, 100]})
	nav = await comando("comprobar_nivel")
	comprobar(nav.resultado.problemas.any(func(p): return "aparicion" in p and "navegable" in p), "Enemigo fuera de navegacion produce aviso")
	await comando("deshacer")
	await comando("guardar")
	await comando("abrir_escena", {"ruta": archivo})
	var lista := await comando("consultar_enemigos")
	comprobar(lista.resultado.enemigos.size() == 1 and lista.resultado.enemigos[0].id == id and lista.resultado.enemigos[0].cantidad == 2, "Enemigo conserva ID y parametros al reabrir")
	comprobar(app.contexto.raiz().get_node("Ambiente").environment.background_mode == Environment.BG_COLOR and app.contexto.raiz().get_node("Sol").basis.is_equal_approx(Basis.from_euler(Vector3(deg_to_rad(-180), deg_to_rad(-25), 0))), "Ambiente conserva recursos y sol al reabrir")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		app.visor.get_texture().get_image().save_png("res://prueba_ambiente_enemigos.png")


## Mapa con ambiente hecho fuera de REE (como la copia del nivel 1): sin
## metadatos ree_ambiente, niebla de profundidad, cielo propio, sombras y sol
## de tarde. Aplicar sin tocar nada no debe cambiar ningun recurso.
func _prueba_ambiente_importado() -> void:
	var archivo := "user://mapas/AmbienteImportado_%d.tscn" % Time.get_ticks_usec()
	var raiz_f := Node3D.new()
	raiz_f.name = "Importado"
	var w := WorldEnvironment.new()
	w.name = "Ambiente"
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.36, 0.43, 0.43)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.7, 0.75, 0.76)
	env.ambient_light_energy = 0.6
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = Color(0.36, 0.43, 0.43)
	env.fog_density = 1.0
	env.fog_depth_curve = 1.65
	env.fog_depth_begin = 32.0
	env.fog_depth_end = 150.0
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	var cielo := Sky.new()
	var mat := ProceduralSkyMaterial.new()
	mat.sky_top_color = Color(0.1, 0.2, 0.9)
	mat.sky_curve = 0.3
	cielo.sky_material = mat
	env.sky = cielo
	w.environment = env
	raiz_f.add_child(w)
	var sol := DirectionalLight3D.new()
	sol.name = "Sol"
	sol.rotation_degrees = Vector3(-(15.5 - 6.0) * 15.0, 40.0, 0)
	sol.light_energy = 0.12
	sol.light_color = Color(0.95, 0.92, 0.84)
	sol.shadow_enabled = true
	sol.directional_shadow_max_distance = 70.0
	raiz_f.add_child(sol)
	w.owner = raiz_f
	sol.owner = raiz_f
	var empaquetada := PackedScene.new()
	empaquetada.pack(raiz_f)
	DirAccess.make_dir_recursive_absolute("user://mapas")
	ResourceSaver.save(empaquetada, archivo)
	raiz_f.free()
	await comando("abrir_escena", {"ruta": archivo})
	var raiz: Node = app.contexto.raiz()
	var w2: WorldEnvironment = raiz.get_node("Ambiente")
	var l2: DirectionalLight3D = raiz.get_node("Sol")
	var env_antes: Environment = w2.environment
	var base_sol := l2.transform
	var c: Dictionary = (await comando("consultar_ambiente")).resultado
	comprobar(not c.configurado and c.campos.fondo == "color" and absf(c.campos.hora - 15.5) < 1e-3 and absf(c.campos.azimut - 40.0) < 1e-3, "Ambiente importado: hora de tarde y azimut leidos del sol")
	comprobar(is_equal_approx(c.campos.densidad_niebla, 1.0) and is_equal_approx(c.campos.energia_sol, 0.12) and is_equal_approx(c.campos.energia_ambiente, 0.6) and Ambiente_igual(c.campos.color_fondo, [0.36, 0.43, 0.43]), "Ambiente importado: el formulario no muestra valores BASE")
	var f = app.entorno.ambiente
	comprobar(is_equal_approx(f.control("hora").value, 15.5) and is_equal_approx(f.control("energia_sol").value, 0.12), "Formulario sincronizado con el mapa importado")
	var version: int = app.contexto.historial().version
	f._enviar()
	await process_frame
	comprobar(w2.environment == env_antes and l2.transform.is_equal_approx(base_sol) and is_equal_approx(l2.light_energy, 0.12), "Aplicar sin cambios no sustituye recursos ni gira el sol")
	comprobar(app.contexto.historial().version == version + 1 and raiz.has_meta("ree_ambiente"), "Aplicar sin cambios solo registra los metadatos")
	await comando("deshacer")
	comprobar(not raiz.has_meta("ree_ambiente") and w2.environment == env_antes, "Deshacer vuelve al mapa importado sin metadatos")
	f.control("energia_ambiente").value = 0.9
	f._enviar()
	await process_frame
	var e2: Environment = w2.environment
	comprobar(e2 != env_antes and is_equal_approx(e2.ambient_light_energy, 0.9), "Cambio de un campo desde la UI se aplica")
	comprobar(e2.fog_mode == Environment.FOG_MODE_DEPTH and e2.fog_depth_begin == 32.0 and e2.fog_depth_end == 150.0 and is_equal_approx(e2.fog_depth_curve, 1.65) and e2.fog_density == 1.0, "Niebla de profundidad intacta al cambiar otro campo")
	comprobar(e2.tonemap_mode == Environment.TONE_MAPPER_FILMIC and e2.glow_enabled and e2.background_mode == Environment.BG_COLOR and e2.background_color.is_equal_approx(Color(0.36, 0.43, 0.43)), "Tonemap, glow y fondo intactos")
	comprobar(e2.sky != null and e2.sky.sky_material is ProceduralSkyMaterial and e2.sky.sky_material.sky_top_color.is_equal_approx(Color(0.1, 0.2, 0.9)) and is_equal_approx(e2.sky.sky_material.sky_curve, 0.3) and e2.sky != env_antes.sky, "Cielo propio intacto y clonado (deshacer no comparte recurso)")
	comprobar(l2.transform.is_equal_approx(base_sol) and l2.shadow_enabled and l2.directional_shadow_max_distance == 70.0 and is_equal_approx(l2.light_energy, 0.12), "Sol y sombras intactos al cambiar el ambiente")
	comprobar(is_equal_approx(env_antes.ambient_light_energy, 0.6), "El recurso anterior no se muta (deshacer fiable)")
	await comando("configurar_ambiente", {"densidad_niebla": 0.99999})
	comprobar(absf(w2.environment.fog_density - 0.99999) < 1e-6 and w2.environment.fog_mode == Environment.FOG_MODE_DEPTH, "Cambio pequeno por API no se ignora")
	await comando("configurar_ambiente", {"energia_sol": 0.121})
	comprobar(is_equal_approx(l2.light_energy, 0.121) and l2.transform.basis.is_equal_approx(base_sol.basis), "Energia del sol por API sin girar el sol")
	await comando("configurar_ambiente", {"hora": 10})
	comprobar(absf((await comando("consultar_ambiente")).resultado.campos.hora - 10.0) < 1e-3 and l2.shadow_enabled, "Cambiar la hora gira el sol y conserva sombras")
	await comando("guardar")
	await comando("abrir_escena", {"ruta": archivo})
	var e3: Environment = app.contexto.raiz().get_node("Ambiente").environment
	comprobar(e3.fog_mode == Environment.FOG_MODE_DEPTH and e3.fog_depth_begin == 32.0 and e3.tonemap_mode == Environment.TONE_MAPPER_FILMIC and is_equal_approx(e3.ambient_light_energy, 0.9), "Ambiente importado persiste al guardar y reabrir")
	await comando("configurar_ambiente", {"preajuste": "nublado"})
	var e4: Environment = app.contexto.raiz().get_node("Ambiente").environment
	comprobar(e4.fog_mode == Environment.FOG_MODE_EXPONENTIAL and is_equal_approx(e4.fog_density, 0.008), "Preajuste explicito pasa la niebla a exponencial con su densidad")
	# Cerrar el mapa y dejar pasar fotogramas antes de seguir: si el visor
	# sigue con sus cielos al salir, GLES3 avisa de texturas sin liberar.
	await comando("nueva_escena", {"ruta": "user://mapas/TrasAmbiente_%d.tscn" % Time.get_ticks_usec(), "nombre": "TrasAmbiente"})
	for i in 5: await process_frame
	DirAccess.remove_absolute(archivo)


func Ambiente_igual(a: Array, b: Array) -> bool:
	return preload("res://addons/editor_nivel/comandos/ambiente.gd").igual(a, b)


func _initialize() -> void:
	_ejecutar.call_deferred()


func comprobar(condicion: bool, mensaje: String) -> void:
	comprobaciones += 1
	if not condicion:
		fallos += 1
		printerr("FALLO: ", mensaje)


func comando(nombre: String, args: Dictionary = {}) -> Dictionary:
	var r: Dictionary = await app._ejecutar(nombre, args)
	comprobar(r.get("ok", false), nombre + ": " + str(r.get("errores", [])))
	return r


func _ejecutar() -> void:
	app = load("res://ree_externo/principal.tscn").instantiate()
	root.add_child(app)
	await process_frame
	comprobar(app.contexto.modo() == "externo", "Contexto independiente")
	comprobar(not app.contexto.capacidades().editor_abierto, "No fingir EditorInterface")
	var archivo := "res://mapas/PruebaPort_%d.tscn" % Time.get_ticks_usec()
	await comando("nueva_escena", {"ruta": archivo, "nombre": "PruebaExterna"})
	comprobar(app.contexto.raiz().get_parent() == app.mundo, "Mapa en visor propio")
	var creado := await comando("crear_pieza", {"forma": "caja", "nombre": "Caja", "posicion": [1, 2, 3]})
	var id: String = creado.resultado.id
	await comando("seleccionar", {"nodos": [id]})
	comprobar(app.seleccion != null and app.seleccion.name == "Caja", "Seleccion actualiza inspector")
	await comando("transformar_nodo", {"nodo": id, "posicion": [4, 5, 6], "rotacion_grados": [0, 45, 0], "escala": [2, 1, 1]})
	comprobar(app.seleccion.position == Vector3(4, 5, 6), "Mover pieza")
	await comando("deshacer")
	comprobar(app.seleccion.position == Vector3(1, 2, 3), "Deshacer transformacion")
	await comando("rehacer")
	comprobar(app.seleccion.position == Vector3(4, 5, 6), "Rehacer transformacion")
	await comando("guardar")
	comprobar(not app.contexto.sin_guardar(), "Guardado limpia estado")
	await comando("abrir_escena", {"ruta": archivo})
	await comando("seleccionar", {"nodos": [id]})
	comprobar(app.seleccion.position == Vector3(4, 5, 6), "Recarga conserva transformacion e ID")
	comprobar(app.seleccion.datos.validar().errores.is_empty(), "Topologia valida tras recarga")
	await comando("crear_pieza", {"forma": "rampa", "nombre": "Rampa"})
	await comando("eliminar_nodo", {"nodo": id})
	comprobar(app.contexto.seleccion().is_empty(), "Eliminar limpia seleccion")
	await comando("deshacer")
	await comando("seleccionar", {"nodos": [id]})
	comprobar(app.seleccion != null, "Deshacer recupera pieza")
	app._vista("planta")
	comprobar(app.camara.projection == Camera3D.PROJECTION_ORTHOGONAL, "Vista planta")
	app._vista("perspectiva")
	comprobar(app.camara.projection == Camera3D.PROJECTION_PERSPECTIVE, "Vista perspectiva")
	# Guardar/cerrar confirma sin descartar silenciosamente.
	app._proteger(func(): fallos += 100)
	comprobar(app.confirmar.visible, "Cambios pendientes requieren decision")
	app.confirmar.hide()
	var rechazo: Dictionary = app.contexto.abrir_escena("res://ree_externo/principal.tscn")
	comprobar(rechazo.has("error"), "No abrir interfaz como mapa")
	comprobar(app.contexto.raiz() != null, "Rechazo conserva mapa abierto")
	# Un mecanismo abierto no debe ejecutarse al cargarlo como mapa.
	var peligro := "res://mapas/MecanismoPrueba.tscn"
	var f := FileAccess.open(peligro, FileAccess.WRITE)
	f.store_string('[gd_scene load_steps=2 format=3]\n[ext_resource type="Script" path="res://addons/editor_nivel/juego/estado_nivel.gd" id="1"]\n[node name="NoEjecutar" type="Node3D"]\nscript = ExtResource("1")\n')
	f.close()
	var antes: Node = app.contexto.raiz()
	rechazo = app.contexto.abrir_escena(peligro)
	comprobar(rechazo.has("error"), "Rechazo de logica de juego antes de instanciar")
	comprobar(app.contexto.raiz() == antes, "No perder mapa ante escena no admitida")
	var no_portado: Dictionary = await app._ejecutar("hornear_navegacion", {})
	comprobar(not no_portado.ok, "API rechaza funciones no portadas")
	app.estado.text = "Port externo · Prueba de geometría, guardado e historial completada"
	# Se recorre el servidor real: misma seleccion e historial que la UI.
	app.servidor = app.Servidor.new(app.servicio, "prueba_port")
	comprobar(app.servidor.iniciar(0) == OK, "API TCP local inicia")
	var peer := StreamPeerTCP.new()
	peer.connect_to_host("127.0.0.1", app.servidor.puerto)
	for i in 120:
		peer.poll()
		if peer.get_status() == StreamPeerTCP.STATUS_CONNECTED: break
		await process_frame
	comprobar(peer.get_status() == StreamPeerTCP.STATUS_CONNECTED, "Cliente TCP conecta")
	var peticion := {"id": 1, "token": app.servidor.token, "comando": "transformar_nodo", "args": {"nodo": id, "posicion": [7, 8, 9]}}
	peer.put_data((JSON.stringify(peticion) + "\n").to_utf8_buffer())
	var datos := ""
	for i in 120:
		await process_frame
		peer.poll()
		if peer.get_available_bytes() > 0:
			datos += peer.get_utf8_string(peer.get_available_bytes())
		if datos.ends_with("\n"): break
	var respuesta: Variant = JSON.parse_string(datos)
	comprobar(respuesta is Dictionary and respuesta.get("ok", false), "Comando API responde correctamente")
	comprobar(app.seleccion.position == Vector3(7, 8, 9), "UI ve el cambio de la IA")
	await comando("deshacer")
	comprobar(app.seleccion.position == Vector3(4, 5, 6), "UI deshace el cambio de la IA")
	peer.disconnect_from_host()
	app._enfocar()
	await physics_frame
	await process_frame
	var clic := InputEventMouseButton.new()
	clic.button_index = MOUSE_BUTTON_LEFT
	clic.pressed = true
	clic.position = app.camara.unproject_position(app.seleccion.global_position)
	await app._entrada_visor(clic)
	comprobar(app.seleccion != null and app.seleccion.name == "Caja", "Rayo del visor selecciona pieza")
	comprobar(not app._bienvenida.visible, "Bienvenida desaparece al abrir mapa")
	comprobar(app._acciones.all(func(b): return not b.disabled), "Construccion habilitada con mapa")
	var original: Vector3 = app.seleccion.global_position
	var version: int = app.contexto.historial().version
	var asas: Dictionary = app._ejes_pantalla()
	comprobar(asas.has("x"), "Asa X visible")
	var agarre: Vector2 = asas.x.desde.lerp(asas.x.hasta, 0.7)
	app._iniciar_movimiento("x", true, agarre)
	comprobar(not app._movimiento.is_empty(), "Arrastre por eje inicia")
	await app._previsualizar_movimiento(agarre + (asas.x.hasta - asas.x.desde).normalized() * 65)
	var movida: Vector3 = app.seleccion.global_position
	comprobar(not movida.is_equal_approx(original), "Arrastre muestra previa")
	comprobar(is_equal_approx(movida.y, original.y) and is_equal_approx(movida.z, original.z), "Arrastre X no cambia Y/Z")
	comprobar(is_equal_approx((movida.x - original.x) / app._paso, roundf((movida.x - original.x) / app._paso)), "Arrastre encaja a rejilla")
	comprobar(app.contexto.historial().version == version, "Previa no ensucia historial")
	await app._confirmar_movimiento()
	comprobar(app.seleccion.global_position.is_equal_approx(movida), "Confirmar conserva posicion")
	await comando("deshacer")
	comprobar(app.seleccion.global_position.is_equal_approx(original), "Un deshacer revierte arrastre entero")
	app._iniciar_movimiento("x", true, agarre)
	await app._previsualizar_movimiento(agarre + Vector2(60, 0))
	app._cancelar_movimiento()
	comprobar(app.seleccion.global_position.is_equal_approx(original), "Cancelar restaura geometria")
	comprobar(not app.servicio.hay_previa(), "Cancelar limpia transaccion previa")
	app._iniciar_movimiento("x", true, agarre)
	await app._previsualizar_movimiento(agarre + Vector2(60, 0))
	await comando("transformar_nodo", {"nodo": id, "posicion": [4, 5, 6]})
	comprobar(app._movimiento.is_empty() and not app.servicio.hay_previa(), "Comando externo descarta arrastre")
	app._alternar_paneles()
	comprobar(not app._panel_izq.visible and not app._panel_der.visible, "Solo visor oculta paneles")
	app._alternar_paneles()
	comprobar(not app._panel_izq.visible and app._panel_der.visible, "Restaurar inspector conserva lista de elementos plegada")
	app._vista("lateral")
	comprobar(app.camara.projection == Camera3D.PROJECTION_ORTHOGONAL, "Vista lateral ortografica")
	app._vista("perspectiva")
	app._enfocar()
	comprobar(app._centro.distance_to(app.seleccion.global_position) < 0.1, "Enfocar centra pieza")
	for ancho in [1080, 1280]:
		root.size = Vector2i(ancho, 800)
		await process_frame
		await process_frame
		comprobar(app._panel_der.get_global_rect().end.x <= app.get_rect().end.x + 1, "Propiedades caben a %d px" % ancho)
		comprobar(app._contenedor.size.x >= 390, "Visor mantiene espacio util a %d px" % ancho)
	app._filtro = "no_coincide"
	app._actualizar()
	comprobar(app.arbol.get_root() == null, "Filtro oculta elementos no coincidentes")
	app._filtro = ""
	app._actualizar()
	await _prueba_arrastre(id)
	await _prueba_copia_encaje_inspector(id)
	await _prueba_zonas()
	await _prueba_ambiente_enemigos()
	await _prueba_ambiente_importado()
	await _prueba_previas()
	await _prueba_probar()
	# Los mapas nuevos tambien deben poder persistir en una carpeta escribible
	# cuando la aplicacion se distribuya como ejecutable con res:// empaquetado.
	var usuario := "user://mapas/PruebaUsuario_%d.tscn" % Time.get_ticks_usec()
	await comando("nueva_escena", {"ruta": usuario, "nombre": "MapaUsuario"})
	comprobar(FileAccess.file_exists(usuario), "Mapa guardado fuera de res y tmp")
	await app._crear("suelo")
	comprobar(app.seleccion != null and app.seleccion.name == "Suelo", "Biblioteca crea y selecciona suelo")
	await app._crear("muro")
	comprobar(app.seleccion != null and app.seleccion.name == "Muro", "Biblioteca crea y selecciona muro")
	await comando("guardar")
	await comando("abrir_escena", {"ruta": usuario})
	comprobar(app.contexto.raiz().get_node_or_null("Suelo") != null, "Recarga mapa de carpeta usuario")
	# Dejar una captura con arquitectura reconocible, sin escribir los mapas de uso.
	await app._crear("rampa")
	await comando("transformar_nodo", {"nodo": app._referencia(app.seleccion), "posicion": [2, 1, -2]})
	await app._crear("caja")
	await comando("transformar_nodo", {"nodo": app._referencia(app.seleccion), "posicion": [-2, 1, 1]})
	app._centro = Vector3(0, 0.7, 0)
	app._distancia = 20
	app._camara()
	await physics_frame
	await process_frame
	var raiz_previa: Node = app.contexto.raiz()
	var rechazo_raiz: Dictionary = app.contexto.nueva_escena("res://mapas/RaizInvalida.tscn", Node.new())
	comprobar(rechazo_raiz.has("error"), "Rechazar raiz no tridimensional")
	comprobar(app.contexto.raiz() == raiz_previa, "Raiz rechazada conserva mapa actual")
	if DisplayServer.get_name() != "headless":
		var captura := await comando("captura", {"ruta_salida": "res://captura_api_prueba.png"})
		comprobar(FileAccess.file_exists("res://captura_api_prueba.png"), "Captura respeta ruta de API")
		comprobar(str(captura.resultado.ruta).is_absolute_path(), "Captura devuelve ruta absoluta para puente MCP")
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://prueba_port.png")
	print("PORT EXTERNO: %d comprobaciones, %d fallos" % [comprobaciones, fallos])
	app.queue_free()
	await process_frame
	quit(0 if fallos == 0 else 1)


func pulsar(pos: Vector2, boton := MOUSE_BUTTON_LEFT, pulsado := true, shift := false, alt := false) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = boton
	ev.pressed = pulsado
	ev.position = pos
	ev.shift_pressed = shift
	ev.alt_pressed = alt
	ev.button_mask = (1 << (boton - 1)) if pulsado else 0
	await app._entrada_visor(ev)


func mover(pos: Vector2, desde: Vector2, shift := false, ctrl := false, mascara := MOUSE_BUTTON_MASK_LEFT) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = pos
	ev.relative = pos - desde
	ev.button_mask = mascara
	ev.shift_pressed = shift
	ev.ctrl_pressed = ctrl
	await app._entrada_visor(ev)


func tecla(codigo: Key, pulsada := true) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.keycode = codigo
	ev.pressed = pulsada
	return ev


## Las consultas de rayos usan la fase amplia, que se actualiza en el paso de
## fisica: tras mover una pieza hay que esperar para volver a tocarla.
func asentar() -> void:
	await physics_frame
	await physics_frame
	await process_frame


func en_rejilla(v: Vector3) -> bool:
	for i in 3:
		if not is_equal_approx(v[i] / app._paso, roundf(v[i] / app._paso)): return false
	return true


## Punto del cuerpo de la pieza alejado del origen del gizmo y fuera de sus ejes.
func punto_lateral(pieza: Node3D) -> Vector2:
	var centro: Vector2 = app.camara.unproject_position(pieza.global_transform * pieza.datos.aabb().get_center())
	for desfase in [Vector2(-26, 22), Vector2(26, 22), Vector2(-22, -26), Vector2(22, 30), Vector2(-30, 8)]:
		var p: Vector2 = centro + desfase
		if app._eje_bajo(p) == "" and app._golpe_pieza(p).get("nodo") == pieza: return p
	return Vector2.INF


func _prueba_arrastre(id: String) -> void:
	app._vista("perspectiva")
	await comando("transformar_nodo", {"nodo": id, "posicion": [8, 1, 0], "rotacion_grados": [0, 0, 0], "escala": [1, 1, 1]})
	await comando("seleccionar", {"nodos": [id]})
	var caja: Node3D = app.seleccion
	app._enfocar()
	await physics_frame
	await physics_frame
	await process_frame
	var p0: Vector3 = caja.global_position
	var lateral := punto_lateral(caja)
	comprobar(lateral != Vector2.INF, "Hay un punto lateral agarrable en la pieza")
	if lateral == Vector2.INF: return
	var punto: Vector3 = app._golpe_pieza(lateral).punto
	# Clic simple frente a arrastre.
	await comando("seleccionar", {"nodos": []})
	var version: int = app.contexto.historial().version
	await pulsar(lateral)
	await pulsar(lateral, MOUSE_BUTTON_LEFT, false)
	comprobar(app.seleccion == caja and app._movimiento.is_empty(), "Clic en el cuerpo selecciona sin arrastrar")
	comprobar(caja.global_position == p0 and app.contexto.historial().version == version, "Clic simple no mueve ni ensucia historial")
	await pulsar(lateral)
	await mover(lateral + Vector2(3, 0), lateral)
	comprobar(app._movimiento.is_empty() and caja.global_position == p0, "Por debajo del umbral no hay arrastre")
	# Agarre lateral libre, sin encaje: el punto tocado sigue al cursor.
	app._snap = false
	var destino := lateral + Vector2(40, -20)
	await mover(destino, lateral)
	comprobar(not app._movimiento.is_empty() and app._movimiento.asa and app._movimiento.eje == "", "Arrastrar el cuerpo inicia movimiento libre sin G")
	var agarrado: Vector2 = app.camara.unproject_position(punto + caja.global_position - p0)
	comprobar(agarrado.distance_to(destino) < 1.0, "El punto agarrado sigue al cursor sin salto (%.2f px)" % agarrado.distance_to(destino))
	comprobar(app.contexto.historial().version == version, "Previa de arrastre no ensucia historial")
	comprobar(app._seleccion_etiqueta.text.contains("Δ"), "Desplazamiento en vivo visible")
	comprobar(app.estado.text.contains("Mayús"), "Pista contextual de arrastre")
	# Mayús: solo Y mundial y alternancia continua.
	var antes_shift: Vector3 = caja.global_position
	await mover(destino + Vector2(0, -30), destino, true)
	comprobar(caja.global_position.is_equal_approx(antes_shift), "Pulsar Mayús no hace saltar la pieza")
	await mover(destino + Vector2(15, -70), destino + Vector2(0, -30), true)
	var vertical: Vector3 = caja.global_position
	comprobar(is_equal_approx(vertical.x, antes_shift.x) and is_equal_approx(vertical.z, antes_shift.z), "Mayús no cambia X ni Z")
	comprobar(vertical.y > antes_shift.y + 0.05, "Mayús sube la pieza en Y")
	await mover(destino + Vector2(15, -70), destino + Vector2(15, -70), false)
	comprobar(caja.global_position.is_equal_approx(vertical), "Soltar Mayús no hace saltar la pieza")
	await mover(destino + Vector2(60, -70), destino + Vector2(15, -70), false)
	var final: Vector3 = caja.global_position
	comprobar(not final.is_equal_approx(vertical), "Tras soltar Mayús vuelve el movimiento libre")
	app._input(tecla(KEY_SHIFT))
	comprobar(app._movimiento.get("vertical", false) and caja.global_position.is_equal_approx(final), "Tecla Mayús sin mover raton cambia a vertical sin salto")
	app._input(tecla(KEY_SHIFT, false))
	comprobar(not app._movimiento.get("vertical", true) and caja.global_position.is_equal_approx(final), "Soltar la tecla Mayús vuelve a libre sin salto")
	await pulsar(destino + Vector2(60, -70), MOUSE_BUTTON_LEFT, false)
	await process_frame
	comprobar(app._movimiento.is_empty() and caja.global_position.is_equal_approx(final), "Soltar confirma el arrastre")
	await comando("deshacer")
	comprobar(caja.global_position.is_equal_approx(p0), "Un solo deshacer revierte el gesto entero")
	await comando("rehacer")
	comprobar(caja.global_position.is_equal_approx(final), "Rehacer recupera el gesto")
	await comando("deshacer")
	await asentar()
	# Rejilla y Ctrl.
	app._snap = true
	await pulsar(lateral)
	await mover(lateral + Vector2(37, -11), lateral)
	comprobar(en_rejilla(caja.global_position - p0) and not caja.global_position.is_equal_approx(p0), "Arrastre libre encaja a la rejilla")
	await mover(lateral + Vector2(37, -11), lateral + Vector2(37, -11), false, true)
	comprobar(not en_rejilla(caja.global_position - p0), "Ctrl omite el encaje")
	# Esc cancela y la suelta posterior no aplica nada.
	version = app.contexto.historial().version
	app._unhandled_key_input(tecla(KEY_ESCAPE))
	comprobar(app._movimiento.is_empty() and caja.global_position.is_equal_approx(p0) and not app.servicio.hay_previa(), "Esc cancela y restaura")
	await mover(lateral + Vector2(90, 0), lateral)
	await pulsar(lateral + Vector2(90, 0), MOUSE_BUTTON_LEFT, false)
	comprobar(caja.global_position.is_equal_approx(p0) and app.contexto.historial().version == version, "Tras Esc soltar no aplica nada")
	# Hover y clic usan la misma deteccion de ejes.
	for eje in ["x", "y", "z"]:
		var asas: Dictionary = app._ejes_pantalla()
		if not asas.has(eje): continue
		var sobre: Vector2 = asas[eje].desde.lerp(asas[eje].hasta, 0.75)
		await mover(sobre, sobre, false, false, 0)
		comprobar(app._hover_eje == eje and app._ejes_pantalla()[eje].resaltado, "Hover resalta eje " + eje)
		var resaltados: Array = app._ejes_pantalla().values().filter(func(a): return a.resaltado)
		comprobar(resaltados.size() == 1, "Solo un eje resaltado (" + eje + ")")
		comprobar(app._contenedor.mouse_default_cursor_shape == Control.CURSOR_POINTING_HAND, "Cursor de mano sobre eje " + eje)
		await pulsar(sobre)
		comprobar(app._movimiento.get("eje", "") == eje, "Clic coge el eje resaltado " + eje)
		await mover(sobre + (asas[eje].hasta - asas[eje].desde).normalized() * 40, sobre)
		comprobar(app._ejes_pantalla().get(eje, {}).get("resaltado", false), "Eje activo sigue resaltado al arrastrar " + eje)
		app._cancelar_movimiento()
		await pulsar(sobre, MOUSE_BUTTON_LEFT, false)
	comprobar(caja.global_position.is_equal_approx(p0), "Arrastres de eje cancelados restauran")
	await asentar()
	await mover(lateral, lateral, false, false, 0)
	comprobar(app._hover_eje == "" and app._contenedor.mouse_default_cursor_shape == Control.CURSOR_MOVE, "Cursor de mover sobre el cuerpo")
	var asas_x: Dictionary = app._ejes_pantalla()
	if asas_x.has("x"):
		var sobre_x: Vector2 = asas_x.x.desde.lerp(asas_x.x.hasta, 0.75)
		await mover(sobre_x, sobre_x, false, false, 0)
		app._contenedor.mouse_exited.emit()
		comprobar(app._hover_eje == "", "Salir del visor limpia hover")
		await mover(sobre_x, sobre_x, false, false, 0)
		await comando("seleccionar", {"nodos": []})
		comprobar(app._hover_eje == "" and app._ejes_pantalla().is_empty(), "Deseleccionar limpia hover")
		await comando("seleccionar", {"nodos": [id]})
		await mover(sobre_x, sobre_x, false, false, 0)
		app._vista("perspectiva")
		comprobar(app._hover_eje == "", "Cambiar vista limpia hover")
	# Perder foco o soltar fuera no deja arrastres enganchados.
	app._vista("perspectiva")
	app._enfocar()
	await process_frame
	await pulsar(lateral)
	await mover(lateral + Vector2(30, 0), lateral)
	comprobar(not app._movimiento.is_empty(), "Arrastre activo antes de perder foco")
	app._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	comprobar(app._movimiento.is_empty() and app._pulsado.is_empty() and caja.global_position.is_equal_approx(p0), "Perder foco cancela el arrastre")
	await pulsar(lateral)
	await mover(lateral + Vector2(30, 0), lateral)
	var movida: Vector3 = caja.global_position
	if not app._contenedor.get_global_rect().has_point(app.get_global_mouse_position()):
		var suelta := InputEventMouseButton.new()
		suelta.button_index = MOUSE_BUTTON_LEFT
		suelta.pressed = false
		app._input(suelta)
		for i in 3: await process_frame
		comprobar(app._movimiento.is_empty() and caja.global_position.is_equal_approx(movida) and not movida.is_equal_approx(p0), "Soltar fuera del visor confirma")
		await comando("deshacer")
	else:
		print("AVISO: raton virtual dentro del visor; no se prueba soltar fuera")
		app._cancelar_movimiento()
	# Vistas ortograficas.
	app._vista("frente")
	await asentar()
	var frente := punto_lateral(caja)
	comprobar(frente != Vector2.INF, "Punto agarrable en vista frente")
	if frente != Vector2.INF:
		await pulsar(frente)
		await mover(frente + Vector2(40, -40), frente)
		var f: Vector3 = caja.global_position
		comprobar(is_equal_approx(f.z, p0.z) and not f.is_equal_approx(p0), "Frente arrastra en el plano XY")
		app._unhandled_key_input(tecla(KEY_ESCAPE))
		await pulsar(frente, MOUSE_BUTTON_LEFT, false)
	app._vista("planta")
	await asentar()
	var planta := punto_lateral(caja)
	comprobar(planta != Vector2.INF, "Punto agarrable en vista planta")
	if planta != Vector2.INF:
		await pulsar(planta)
		await mover(planta + Vector2(40, 30), planta)
		var pl: Vector3 = caja.global_position
		comprobar(is_equal_approx(pl.y, p0.y) and not pl.is_equal_approx(p0), "Planta arrastra en el plano XZ")
		await mover(planta + Vector2(40, -30), planta + Vector2(40, 30), true)
		await mover(planta + Vector2(40, -60), planta + Vector2(40, -30), true)
		comprobar(caja.global_position.is_equal_approx(pl), "En planta Mayús no salta ni mueve en altura")
		app._unhandled_key_input(tecla(KEY_ESCAPE))
		await pulsar(planta, MOUSE_BUTTON_LEFT, false)
	# La camara y los campos de texto siguen igual.
	app._vista("perspectiva")
	app._enfocar()
	await process_frame
	var angulo: Vector2 = app._angulo
	await pulsar(lateral, MOUSE_BUTTON_RIGHT)
	await mover(lateral + Vector2(25, 0), lateral, false, false, MOUSE_BUTTON_MASK_RIGHT)
	comprobar(app._angulo != angulo and app._movimiento.is_empty(), "Boton derecho sigue orbitando")
	var centro: Vector3 = app._centro
	angulo = app._angulo
	await mover(lateral + Vector2(50, 0), lateral + Vector2(25, 0), true, false, MOUSE_BUTTON_MASK_RIGHT)
	comprobar(app._angulo == angulo and app._centro != centro and app._movimiento.is_empty(), "Mayús+derecho sigue desplazando la camara")
	await pulsar(lateral, MOUSE_BUTTON_RIGHT, false)
	comprobar(caja.global_position.is_equal_approx(p0), "La camara no mueve la pieza")
	var campos: Array = app.propiedades.get_children().filter(func(n): return n is LineEdit)
	if not campos.is_empty():
		campos[0].grab_focus()
		app._unhandled_key_input(tecla(KEY_G))
		comprobar(app._movimiento.is_empty(), "G dentro de un campo de texto no inicia movimiento")
		app._contenedor.grab_focus()
	app._snap = true


func hijos_mapa() -> int:
	return app.contexto.raiz().get_child_count()


## Arrastre por el eje X hasta un desplazamiento bruto exacto: el cursor se
## coloca sobre la proyeccion del punto del eje correspondiente.
func arrastrar_x(metros: float, ctrl := false) -> void:
	var o: Vector3 = app._movimiento.origen
	var t0: float = float(app._movimiento.inicial)
	var pos: Vector2 = app.camara.unproject_position(o + Vector3.RIGHT * (t0 + metros))
	await mover(pos, pos, false, ctrl)


func empezar_x() -> void:
	var asas: Dictionary = app._ejes_pantalla()
	var sobre: Vector2 = asas.x.desde.lerp(asas.x.hasta, 0.6)
	await pulsar(sobre)


func _prueba_copia_encaje_inspector(id: String) -> void:
	app._vista("perspectiva")
	await comando("seleccionar", {"nodos": [id]})
	var caja: Node3D = app.seleccion
	app._enfocar()
	await asentar()
	var p0: Vector3 = caja.global_position
	var lateral := punto_lateral(caja)
	comprobar(lateral != Vector2.INF, "Punto agarrable para copiar")
	if lateral == Vector2.INF: return
	# --- Alt+arrastrar copia ---
	var antes := hijos_mapa()
	var version: int = app.contexto.historial().version
	await pulsar(lateral, MOUSE_BUTTON_LEFT, true, false, true)
	await mover(lateral + Vector2(3, 0), lateral)
	comprobar(app._movimiento.is_empty() and hijos_mapa() == antes, "Alt sin pasar el umbral no copia")
	await mover(lateral + Vector2(70, 0), lateral)
	comprobar(app._movimiento.get("copia", false), "Alt+arrastrar inicia una copia")
	comprobar(hijos_mapa() == antes + 1, "La previa muestra una sola copia")
	comprobar(caja.global_position.is_equal_approx(p0), "El original no se mueve al copiar")
	await mover(lateral + Vector2(110, 10), lateral + Vector2(70, 0))
	comprobar(hijos_mapa() == antes + 1, "Mover la previa no acumula copias")
	comprobar(app.contexto.historial().version == version, "La previa de copia no ensucia historial")
	comprobar(app._seleccion_etiqueta.text.begins_with("COPIA"), "La banda indica que es una copia")
	await pulsar(lateral + Vector2(110, 10), MOUSE_BUTTON_LEFT, false)
	await process_frame
	var copia: Node3D = app.seleccion
	comprobar(hijos_mapa() == antes + 1 and copia != caja and copia != null, "Confirmar deja una copia seleccionada")
	comprobar(copia != null and app.Ids.leer(copia) != "" and app.Ids.leer(copia) != id, "La copia tiene ID propio")
	comprobar(copia != null and not copia.global_position.is_equal_approx(p0) and caja.global_position.is_equal_approx(p0), "Copia desplazada y original intacto")
	await comando("deshacer")
	comprobar(hijos_mapa() == antes and caja.global_position.is_equal_approx(p0), "Un deshacer quita la copia entera")
	await comando("rehacer")
	comprobar(hijos_mapa() == antes + 1, "Rehacer recupera la copia")
	await comando("deshacer")
	await comando("seleccionar", {"nodos": [id]})
	await asentar()
	await pulsar(lateral, MOUSE_BUTTON_LEFT, true, false, true)
	await mover(lateral + Vector2(70, 0), lateral)
	app._unhandled_key_input(tecla(KEY_ESCAPE))
	comprobar(hijos_mapa() == antes and app.seleccion == caja and not app.servicio.hay_previa(), "Esc quita la copia temporal y conserva la seleccion")
	await pulsar(lateral, MOUSE_BUTTON_LEFT, false)
	await pulsar(lateral, MOUSE_BUTTON_LEFT, true, false, true)
	await mover(lateral + Vector2(70, 0), lateral)
	app._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	comprobar(hijos_mapa() == antes and app.seleccion == caja, "Perder foco quita la copia temporal")
	await pulsar(lateral)
	await mover(lateral + Vector2(70, 0), lateral)
	comprobar(not app._movimiento.get("copia", true) and hijos_mapa() == antes, "Sin Alt el arrastre mueve, no copia")
	app._cancelar_movimiento()
	await pulsar(lateral, MOUSE_BUTTON_LEFT, false)
	# --- Encaje a piezas vecinas (eje X, sin rejilla) ---
	app._snap = false
	var vecina_r := await comando("crear_pieza", {"forma": "caja", "nombre": "Vecina", "posicion": [p0.x + 3.3, p0.y, p0.z]})
	var vecina: Node3D = app.contexto.raiz().get_node_or_null("Vecina")
	await comando("seleccionar", {"nodos": [id]})
	app._enfocar()
	await asentar()
	await empezar_x()
	comprobar(app._movimiento.get("eje", "") == "x", "Arrastre por X para el encaje")
	await arrastrar_x(1.22)
	comprobar(absf(caja.global_position.x - (p0.x + 1.3)) < 0.001, "Pega cara contra cara de la vecina (%.3f)" % (caja.global_position.x - p0.x))
	comprobar(is_instance_valid(app._resalte_objetivo), "Destino del encaje destacado")
	comprobar(app.estado.text.contains("Vecina"), "Estado nombra la pieza destino")
	await arrastrar_x(1.22, true)
	comprobar(absf(caja.global_position.x - (p0.x + 1.22)) < 0.01 and not is_instance_valid(app._resalte_objetivo), "Ctrl omite el encaje a piezas")
	comprobar(not app.estado.text.contains("Pegado") and app.estado.text == app._movimiento.pista, "Con Ctrl la pista de encaje no queda obsoleta")
	await arrastrar_x(1.22)
	comprobar(app.estado.text.contains("Vecina"), "Vuelve la pista al reencajar")
	await arrastrar_x(0.6)
	comprobar(absf(caja.global_position.x - (p0.x + 0.6)) < 0.01, "Fuera de tolerancia no salta a la vecina")
	comprobar(not app.estado.text.contains("Pegado") and not is_instance_valid(app._resalte_objetivo), "Fuera de tolerancia se limpian pista y contorno")
	app._snap = true
	await arrastrar_x(1.22)
	comprobar(absf(caja.global_position.x - (p0.x + 1.3)) < 0.001, "El encaje a pieza manda sobre la rejilla en su eje")
	app._snap = false
	vecina.visible = false
	await arrastrar_x(1.22)
	comprobar(absf(caja.global_position.x - (p0.x + 1.22)) < 0.01, "Una pieza oculta no atrae")
	vecina.visible = true
	await arrastrar_x(1.22)
	comprobar(is_instance_valid(app._resalte_objetivo), "Encajado antes del comando externo")
	await comando("estado")
	comprobar(app._movimiento.is_empty() and not is_instance_valid(app._resalte_objetivo), "Un comando externo limpia el contorno de encaje")
	comprobar(caja.global_position.is_equal_approx(p0), "Un comando externo revierte la previa encajada")
	await empezar_x()
	app._cancelar_movimiento()
	await comando("transformar_nodo", {"nodo": vecina_r.resultado.id, "posicion": [p0.x + 3.3, p0.y, p0.z + 6]})
	await comando("seleccionar", {"nodos": [id]})
	await asentar()
	await empezar_x()
	await arrastrar_x(1.22)
	comprobar(absf(caja.global_position.x - (p0.x + 1.22)) < 0.01, "Una pieza lejana en otro eje no atrae")
	app._cancelar_movimiento()
	await pulsar(lateral, MOUSE_BUTTON_LEFT, false)
	comprobar(caja.global_position.is_equal_approx(p0), "Cancelar el encaje restaura")
	var lateral2 := punto_lateral(caja)
	if lateral2 != Vector2.INF:
		await pulsar(lateral2)
		await mover(lateral2 + Vector2(20, 0), lateral2)
		await mover(lateral2 + Vector2(20, -20), lateral2 + Vector2(20, 0), true)
		comprobar(app._ejes_de_encaje() == [1], "Con Mayús el encaje solo actua en Y")
		app._cancelar_movimiento()
		await pulsar(lateral2, MOUSE_BUTTON_LEFT, false)
	# --- Inspector en vivo ---
	await comando("seleccionar", {"nodos": [id]})
	await asentar()
	var campo_x: SpinBox = app._campos_inspector.posicion[0]
	var x0: float = campo_x.value
	version = app.contexto.historial().version
	await empezar_x()
	await arrastrar_x(1.0)
	await process_frame
	comprobar(app._campos_inspector.posicion[0] == campo_x, "El inspector no se reconstruye durante la previa")
	comprobar(is_equal_approx(campo_x.value, caja.position.x) and not is_equal_approx(campo_x.value, x0), "Inspector muestra la posicion en vivo")
	comprobar(absf(campo_x.get_line_edit().text.replace(",", ".").to_float() - caja.position.x) < 0.051, "El texto del campo tambien se actualiza (%s)" % campo_x.get_line_edit().text)
	comprobar(app.contexto.historial().version == version, "Actualizar el inspector no crea acciones")
	campo_x.get_line_edit().grab_focus()
	var escrito: float = campo_x.value
	await arrastrar_x(1.5)
	comprobar(is_equal_approx(campo_x.value, escrito), "No pisa el campo que tiene el foco")
	app._contenedor.grab_focus()
	app._cancelar_movimiento()
	await process_frame
	comprobar(is_equal_approx(campo_x.value, x0), "Cancelar devuelve el valor original al inspector")
	await pulsar(Vector2.ZERO, MOUSE_BUTTON_LEFT, false)
	app._snap = true


# --- Bloque A: zonas, mecanismos y marcadores ---------------------------------

func _elegir(form, arg: String, valor: String) -> void:
	var c: Dictionary = form._controles[arg]
	c.control.select(c.valores.find(valor))
	c.control.item_selected.emit(c.control.selected)


func _clic_en(punto: Vector3) -> void:
	await physics_frame
	await process_frame
	await pulsar(app.camara.unproject_position(punto))
	await pulsar(app.camara.unproject_position(punto), MOUSE_BUTTON_LEFT, false)


func _prueba_zonas() -> void:
	var Autoria = load("res://addons/editor_nivel/nucleo/autoria.gd")
	comprobar(Autoria.activa() and not Engine.is_editor_hint(), "La app marca el modo autoria (is_editor_hint es false)")
	var ruta := "res://mapas/PruebaZonas_%d.tscn" % Time.get_ticks_usec()
	await comando("nueva_escena", {"ruta": ruta, "nombre": "MapaZonas"})
	await app._crear("suelo")
	var juego = app.juego
	comprobar(app._panel_der.get_node_or_null("Juego") != null, "Pestana Juego en el panel derecho")
	comprobar(juego.form_zona.disponible and juego.form_mecanismo.disponible and juego.form_marcador.disponible, "Formularios de juego disponibles (comandos admitidos)")
	# Zona de danio desde el formulario: solo se ven sus campos.
	app._centro = Vector3(6, 0, 0)
	_elegir(juego.form_zona, "tipo", "danio")
	comprobar(juego.form_zona._filas.danio.visible and not juego.form_zona._filas.escena.visible and not juego.form_zona._filas.color_niebla.visible, "El formulario solo muestra los campos del tipo")
	juego.form_zona.control("danio").value = 7
	juego.form_zona._enviar()
	await process_frame
	var zona: Node = app.seleccion
	comprobar(zona != null and zona.has_method("_es_zona_ree") and zona.tipo == "danio" and zona.danio == 7, "Crear zona de danio desde la UI y seleccionarla", )
	if zona == null: return
	comprobar(zona.position.is_equal_approx(Vector3(6, 0, 0)), "La zona se crea en el centro de la vista, en el suelo")
	comprobar(zona.body_entered.get_connections().is_empty(), "La zona no ejecuta su comportamiento en autoria")
	comprobar(juego.volumenes.get_child_count() >= 2, "El volumen de la zona se dibuja en el visor")
	comprobar(app._resalte != null and is_instance_valid(app._resalte), "Contorno de seleccion en la zona")
	comprobar(app._ejes_pantalla().has("x"), "Flechas de movimiento en la zona")
	comprobar(app.propiedades.get_children().any(func(h): return h is Label and h.text.begins_with("ZONA")), "Inspector titulado como zona")
	var id_zona: String = app._referencia(zona)
	# Seleccionar con clic sobre el volumen.
	await comando("seleccionar", {"nodos": []})
	app._vista("perspectiva")
	app._centro = Vector3(6, 1.5, 0)
	app._distancia = 18
	app._camara()
	await _clic_en(Vector3(6, 1.5, 0))
	comprobar(app.seleccion == zona, "Clic sobre el volumen selecciona la zona")
	juego.visibles = false
	app._resaltar()
	comprobar(juego.golpe(app.camara, app.camara.unproject_position(Vector3(6, 1.5, 0))).is_empty() and juego.volumenes.get_child_count() == 0, "Zonas ocultas: ni se dibujan ni se eligen")
	juego.visibles = true
	app._resaltar()
	# Editar parametros en el inspector: un paso de deshacer.
	await comando("seleccionar", {"nodos": [id_zona]})
	var form_ins = _buscar_formulario(app.propiedades)
	comprobar(form_ins != null and form_ins.comando == "crear_zona", "Formulario de parametros en el inspector")
	if form_ins != null:
		comprobar(int(form_ins.control("danio").value) == 7, "El inspector muestra el danio actual")
		form_ins.control("danio").value = 12
		form_ins._enviar()
		await process_frame
	comprobar(zona.danio == 12, "Aplicar parametros cambia la zona")
	await comando("deshacer")
	comprobar(zona.danio == 7, "Deshacer parametros")
	await comando("rehacer")
	comprobar(zona.danio == 12, "Rehacer parametros")
	var malo: Dictionary = await app._ejecutar("configurar_elemento", {"nodo": id_zona, "campos": {"script": null}})
	comprobar(not malo.ok and str(malo.errores[0].codigo) == "campo_no_admitido", "configurar_elemento rechaza campos fuera de la lista")
	malo = await app._ejecutar("configurar_elemento", {"nodo": id_zona, "campos": {"danio": 3, "intervalo": -1}})
	comprobar(not malo.ok and zona.danio == 12, "Un campo invalido no deja nada a medias")
	comprobar(not ("establecer_propiedad" in app.servicio._comandos) or not app.servicio.describir("establecer_propiedad").disponible, "establecer_propiedad sigue sin estar disponible en la app")
	await comando("configurar_elemento", {"nodo": id_zona, "campos": {"tipo": "restringida"}})
	comprobar(zona.tipo == "restringida" and zona.get_children().any(func(h): return h is NavigationObstacle3D), "Cambiar a restringida crea su obstaculo")
	await comando("deshacer")
	comprobar(zona.tipo == "danio" and not zona.get_children().any(func(h): return h is NavigationObstacle3D), "Deshacer quita el obstaculo y vuelve el tipo")
	# Mover la zona con su flecha: previa y un paso de deshacer.
	await comando("seleccionar", {"nodos": [id_zona]})
	await asentar()
	var p0: Vector3 = zona.global_position
	var asas: Dictionary = app._ejes_pantalla()
	var agarre: Vector2 = asas.x.desde.lerp(asas.x.hasta, 0.7)
	app._iniciar_movimiento("x", true, agarre)
	await app._previsualizar_movimiento(agarre + (asas.x.hasta - asas.x.desde).normalized() * 80)
	await app._confirmar_movimiento()
	comprobar(zona.global_position.x > p0.x + 0.1 and is_equal_approx(zona.global_position.z, p0.z), "Arrastrar la zona por X")
	await comando("deshacer")
	comprobar(zona.global_position.is_equal_approx(p0), "Deshacer el arrastre de la zona")
	# Prisma por contorno (API, igual que la IA).
	var prisma := await comando("crear_zona", {"tipo": "secreto", "posicion": [-8, 0, 0], "contorno": [[0, 0], [4, 0], [4, 2], [2, 2], [2, 4], [0, 4]], "alto": 2.5})
	comprobar(prisma.ok and prisma.resultado.forma.forma == "prisma", "Zona prismatica por la API")
	# Puerta + zona evento enlazada desde el inspector (modo enlazar).
	app._centro = Vector3(0, 0, 8)
	_elegir(juego.form_mecanismo, "tipo", "puerta")
	comprobar(juego.form_mecanismo._filas.cerradura.visible and not juego.form_mecanismo._filas.modo.visible, "Formulario de mecanismo por tipo")
	juego.form_mecanismo.control("cerradura").text = "roja"
	juego.form_mecanismo._enviar()
	await process_frame
	var puerta: Node = app.seleccion
	comprobar(puerta != null and puerta.has_method("_es_mecanismo_ree") and puerta.cerradura == "roja", "Crear puerta con cerradura desde la UI")
	if puerta == null: return
	comprobar(not puerta.get_children().any(func(h): return h is CollisionShape3D and h.name != "FormaEditor"), "La puerta no adopta colisiones (comportamiento parado en autoria)")
	comprobar(puerta.recorrido.is_equal_approx(Vector3(0, 3, 0)), "Crear desde la UI no deja un recorrido cero (%s)" % [puerta.recorrido])
	# Recorrido desde el inspector (revision Codex): visible, aplica, deshace, persiste.
	var form_puerta = _buscar_formulario(app.propiedades)
	comprobar(form_puerta != null and form_puerta._filas.has("recorrido") and form_puerta._filas.recorrido.visible, "El inspector de la puerta muestra el recorrido")
	if form_puerta != null and form_puerta._filas.has("recorrido"):
		comprobar(is_equal_approx(form_puerta.control("recorrido")[1].value, 3.0), "El recorrido muestra el valor actual")
		form_puerta.control("recorrido")[0].value = 1.5
		form_puerta.control("recorrido")[1].value = 4.5
		form_puerta._enviar()
		await process_frame
	comprobar(puerta.recorrido.is_equal_approx(Vector3(1.5, 4.5, 0)), "Aplicar cambia el recorrido de la puerta (%s)" % [puerta.recorrido])
	await comando("deshacer")
	comprobar(puerta.recorrido.is_equal_approx(Vector3(0, 3, 0)), "Deshacer el recorrido")
	await comando("rehacer")
	comprobar(puerta.recorrido.is_equal_approx(Vector3(1.5, 4.5, 0)), "Rehacer el recorrido")
	var id_puerta: String = app._referencia(puerta)
	var hoja: Node = puerta.get_children().filter(func(h): return h.has_method("_es_pieza_roca")).front()
	app._centro = puerta.global_position + Vector3(0, 1.5, 0)
	app._camara()
	await comando("seleccionar", {"nodos": []})
	await _clic_en((hoja.global_transform * hoja.datos.aabb().get_center()))
	comprobar(app.seleccion == puerta, "Clic en la hoja selecciona la puerta entera")
	app._centro = Vector3(0, 0, 4)
	_elegir(juego.form_zona, "tipo", "evento")
	juego.form_zona._enviar()
	await process_frame
	var evento: Node = app.seleccion
	comprobar(evento != null and evento.tipo == "evento", "Crear zona de evento")
	var id_evento: String = app._referencia(evento)
	var boton_enlazar: Button = _buscar_boton(app.propiedades, "Enlazar destino")
	comprobar(boton_enlazar != null, "Boton para enlazar destino en el inspector del emisor")
	if boton_enlazar != null:
		boton_enlazar.pressed.emit()
		await process_frame
	comprobar(juego.enlazando == id_evento, "Modo enlazar activo")
	app._centro = puerta.global_position + Vector3(0, 1.5, 0)
	app._camara()
	await _clic_en((hoja.global_transform * hoja.datos.aabb().get_center()))
	comprobar(evento.destinos.size() == 1 and evento.destinos[0] == app._referencia(puerta), "Clic en la puerta la enlaza como destino")
	comprobar(app.seleccion == evento and juego.enlazando == "", "Tras enlazar vuelve el emisor seleccionado")
	await comando("deshacer")
	comprobar(evento.destinos.is_empty(), "Deshacer el enlace")
	await comando("rehacer")
	comprobar(evento.destinos.size() == 1, "Rehacer el enlace")
	boton_enlazar = _buscar_boton(app.propiedades, "Enlazar destino")
	boton_enlazar.pressed.emit()
	app._unhandled_key_input(tecla(KEY_ESCAPE))
	await process_frame
	comprobar(juego.enlazando == "" and app.seleccion == evento, "Esc cancela el enlace sin deseleccionar")
	# Comprobar nivel: cerradura sin llave, se resuelve con la llave.
	await juego.comprobar_nivel()
	comprobar(juego.problemas.get_children().any(func(b): return b is Button and b.text.contains("roja")), "Comprobar avisa de cerradura sin llave")
	app._centro = Vector3(-3, 0, 6)
	_elegir(juego.form_mecanismo, "tipo", "llave")
	juego.form_mecanismo.control("llave").text = "roja"
	juego.form_mecanismo._enviar()
	await process_frame
	comprobar(app.seleccion != null and app.seleccion.has_method("_es_llave_ree"), "Crear llave desde la UI")
	await juego.comprobar_nivel()
	await process_frame
	comprobar(juego.problemas.get_child_count() == 1 and juego.problemas.get_child(0) is Label, "Con la llave no quedan problemas")
	# Marcador y teletransporte que apunta a el.
	app._centro = Vector3(-10, 0, 10)
	_elegir(juego.form_marcador, "tipo", "inicio")
	juego.form_marcador._enviar()
	await process_frame
	var inicio: Node = app.contexto.raiz().get_node_or_null("Puntos/Inicio")
	comprobar(inicio is Marker3D and app.seleccion == inicio, "Colocar marcador de inicio desde la UI")
	var tele := await comando("crear_zona", {"tipo": "teletransporte", "posicion": [10, 0, 10]})
	await comando("enlazar_destinos", {"emisor": tele.resultado.id, "destinos": [app._referencia(inicio)]})
	app._resaltar()
	comprobar(juego.volumenes.get_children().size() >= 11 and app.previa_jugador.datos().con_modelo, "Volumenes y enlaces dibujados; el modelo sustituye al bloque del inicio")
	# Guardar, reabrir: todo persiste y sigue sin ejecutarse.
	await comando("guardar")
	await comando("abrir_escena", {"ruta": ruta})
	var raiz: Node = app.contexto.raiz()
	var m: Dictionary = (await comando("consultar_mecanismos")).resultado
	var clases := {}
	for e in m.elementos: clases[e.clase] = clases.get(e.clase, 0) + 1
	comprobar(clases.get("zona", 0) == 4 and clases.get("puerta", 0) == 1 and clases.get("llave", 0) == 1, "Reabrir conserva zonas, puerta y llave (%s)" % [clases])
	comprobar(m.problemas.is_empty(), "Reabierto sin problemas (%s)" % [m.problemas])
	var zona2: Node = app.servicio.indice.resolver(raiz, id_zona)
	var evento2: Node = app.servicio.indice.resolver(raiz, id_evento)
	comprobar(zona2 != null and zona2.danio == 12 and zona2.body_entered.get_connections().is_empty(), "Zona reabierta con sus parametros y sin comportamiento")
	comprobar(evento2 != null and evento2.destinos.size() == 1, "Destinos persisten por id")
	var puerta2: Node = app.servicio.indice.resolver(raiz, id_puerta)
	comprobar(puerta2 != null and puerta2.recorrido.is_equal_approx(Vector3(1.5, 4.5, 0)), "El recorrido editado persiste al reabrir")
	comprobar(raiz.get_node_or_null("Puntos/Inicio") is Marker3D, "El marcador persiste")
	var prisma2: Node = app.servicio.indice.resolver(raiz, prisma.resultado.id)
	comprobar(prisma2 != null and prisma2.es_prisma() and prisma2.contorno.size() == 6, "El prisma persiste")
	comprobar(juego.volumenes.get_child_count() >= 11 and app.previa_jugador.datos().con_modelo, "Al reabrir se recuperan ayudas y modelo del inicio")
	if DisplayServer.get_name() != "headless":
		# Captura para revisar a ojo volumenes, marcador y enlaces.
		await comando("seleccionar", {"nodos": [id_evento]})
		app._vista("perspectiva")
		app._centro = Vector3(2, 0, 3)
		app._distancia = 46
		app._angulo = Vector2(-0.75, 0.55)
		app._camara()
		await asentar()
		await comando("captura", {"ruta_salida": "res://prueba_zonas.png"})
	# Un script incrustado en el mapa sigue rechazandose antes de instanciar.
	var incrustado := "res://mapas/Incrustado.tscn"
	var f := FileAccess.open(incrustado, FileAccess.WRITE)
	f.store_string('[gd_scene load_steps=2 format=3]\n[sub_resource type="GDScript" id="s"]\nscript/source = "extends Node3D\\nfunc _ready(): print(1)\\n"\n[node name="Raiz" type="Node3D"]\nscript = SubResource("s")\n')
	f.close()
	var r_inc: Dictionary = app.contexto.abrir_escena(incrustado)
	comprobar(r_inc.has("error") and app.contexto.raiz() == raiz, "Script incrustado rechazado sin perder el mapa")


func _buscar_formulario(n: Node):
	for h in n.get_children():
		if h.get_script() == app.juego.Formulario: return h
	return null


func _buscar_boton(n: Node, texto: String) -> Button:
	for h in n.get_children():
		if h is Button and h.text.begins_with(texto): return h
	return null


func _nodo(id: String) -> Node3D:
	return app.servicio.indice.resolver(app.contexto.raiz(), id) as Node3D


func _sin_scripts(n: Node) -> bool:
	if n.get_script() != null: return false
	return n.find_children("*", "", true, false).all(func(h): return h.get_script() == null)


func _prueba_previas() -> void:
	var Previa = load("res://ree_externo/previa_enemigos.gd")
	var Datos = load("res://ree_externo/enemigos_previa.gd")
	comprobar(Datos.DATOS.size() == 6 and Datos.PROBLEMAS.is_empty(), "Manifiesto con los 6 enemigos del catalogo y sin problemas")
	var archivo := "user://mapas/Previas_%d.tscn" % Time.get_ticks_usec()
	await comando("nueva_escena", {"ruta": archivo, "nombre": "Previas"})
	var previas = app.previas
	var c := await comando("crear_enemigo", {"codigo": "zombi_civil", "posicion": [0, 0, 0]})
	var r := await comando("crear_enemigo", {"codigo": "robot_fusilero", "posicion": [5, 0, 0], "giro": 90})
	var civil := _nodo(c.resultado.id)
	var robot := _nodo(r.resultado.id)
	await process_frame
	await process_frame
	var pc: Node3D = previas.previa_de(civil)
	var pr: Node3D = previas.previa_de(robot)
	comprobar(pc != null and pr != null, "Cada aparicion muestra el modelo del juego")
	if pc == null or pr == null: return
	comprobar(pc.get_parent() == previas and not app.contexto.raiz().is_ancestor_of(pc), "La vista previa vive en el visor, fuera del mapa")
	comprobar(_sin_scripts(pc) and _sin_scripts(pr), "Vista previa sin ningun script (ni IA ni escenas del juego)")
	comprobar(pc.get_child(0).transform.basis.get_scale().is_equal_approx(Vector3.ONE * 1.6) and pr.get_child(0).transform.basis.get_scale().is_equal_approx(Vector3.ONE * 0.184), "Escala del nodo Modelo de cada escena enemiga")
	comprobar(pc.global_transform.is_equal_approx(civil.global_transform) and pr.global_transform.is_equal_approx(robot.global_transform), "El modelo sigue posicion y giro de la aparicion")
	var huesos: Array = pr.find_children("*", "BoneAttachment3D", true, false).filter(func(b): return b.bone_name == "mixamorig_RightHandThumb2" and b.get_child_count() == 1)
	comprobar(huesos.size() == 1 and huesos[0].get_child(0).find_children("*", "MeshInstance3D", true, false).size() > 0, "El fusilero lleva el rifle en su hueso")
	var reproductores: Array = pc.find_children("*", "AnimationPlayer", true, false)
	comprobar(not reproductores.is_empty() and reproductores[0].assigned_animation == "Quieto" and not reproductores[0].is_playing(), "Pose de reposo del clip Quieto, detenida")
	var caja: Variant = JuegoCentro.caja_local(civil)
	comprobar(caja != null and (caja as AABB).size.y > 2.6 and (caja as AABB).size.y < 3.2, "La caja de seleccion es la del modelo a escala 1,6 (%s)" % str(caja))
	var caja_robot: Variant = JuegoCentro.caja_local(robot)
	comprobar(caja_robot != null and (caja_robot as AABB).size.y > 1.0 and (caja_robot as AABB).size.y < 4.0, "Caja del fusilero con modelo y rifle (%s)" % str(caja_robot))
	# Clic en la cabeza (por encima de la caja del marcador): elige la aparicion.
	app._vista("frente")
	app._centro = Vector3(0, 1.5, 0)
	app._distancia = 9
	app._camara()
	await process_frame
	var cabeza: Vector3 = civil.global_transform * ((caja as AABB).position + (caja as AABB).size * Vector3(0.5, 0.9, 0.5))
	var golpe: Dictionary = app.juego.golpe(app.camara, app.camara.unproject_position(cabeza))
	comprobar(golpe.get("nodo") == civil, "Clic sobre la cabeza del modelo selecciona la aparicion")
	app._vista("perspectiva")
	# Cambiar el codigo cambia el modelo; deshacer lo devuelve.
	await comando("configurar_enemigo", {"nodo": c.resultado.id, "codigo": "zombi_gordo"})
	comprobar(previas.previa_de(civil) != null and previas.previa_de(civil).name == "Previa_zombi_gordo", "Cambiar el codigo cambia el modelo")
	await comando("deshacer")
	comprobar(previas.previa_de(civil) != null and previas.previa_de(civil).name == "Previa_zombi_civil", "Deshacer devuelve el modelo anterior")
	await comando("transformar_nodo", {"nodo": c.resultado.id, "rotacion_grados": [0, 45, 0], "escala": [1.5, 1.5, 1.5]})
	previas.sincronizar()
	comprobar(previas.previa_de(civil).global_transform.is_equal_approx(civil.global_transform), "Giro y escala de la aparicion llegan al modelo")
	await comando("deshacer")
	app.juego.visibles = false
	previas.sincronizar()
	comprobar(previas.previa_de(civil).visible, "Ocultar zonas conserva los actores visibles")
	app.actores_visibles = false
	previas.sincronizar()
	comprobar(not previas.previa_de(civil).visible, "Visibilidad de actores independiente de zonas")
	app.actores_visibles = true
	app.juego.visibles = true
	previas.sincronizar()
	await comando("seleccionar", {"nodos": [c.resultado.id]})
	comprobar(app.propiedades.get_children().any(func(h): return h is Label and h.text.begins_with("Vista previa: modelo del juego")), "El inspector dice que modelo se ve")
	await comando("eliminar_nodo", {"nodo": r.resultado.id})
	previas.sincronizar()
	comprobar(previas.get_child_count() == 1 or previas.get_children().filter(func(h): return not h.is_queued_for_deletion()).size() == 1, "Eliminar la aparicion quita su modelo")
	await comando("deshacer")
	previas.sincronizar()
	robot = _nodo(r.resultado.id)
	comprobar(robot != null and previas.previa_de(robot) != null, "Deshacer la eliminacion recupera el modelo")
	await comando("guardar")
	var texto := FileAccess.get_file_as_string(archivo)
	comprobar(not texto.contains("Previa_") and not texto.contains("modelos/") and not texto.contains("BoneAttachment"), "Guardar no mete los modelos en el mapa")
	await comando("abrir_escena", {"ruta": archivo})
	await process_frame
	var vivos: Array = previas.get_children().filter(func(h): return not h.is_queued_for_deletion())
	comprobar(vivos.size() == 2 and previas.previa_de(_nodo(c.resultado.id)) != null, "Reabrir recrea los modelos y libera los anteriores")
	var lista := await comando("consultar_previas")
	comprobar(lista.resultado.previas.size() == 2 and lista.resultado.previas.all(func(x): return x.con_modelo and x.alto > 1.0 and x.aviso == ""), "consultar_previas informa del modelo de cada aparicion")
	# Sin modelo o con scripts: marcador y aviso, nunca se instancia.
	comprobar(previas.construir("no_existe") == null and previas.avisos.has("no_existe"), "Codigo sin modelo cae al marcador con aviso")
	comprobar(previas._cargar("res://modelos/no_hay.glb") is String, "Modelo ausente cae al marcador")
	var falso := Marker3D.new()
	falso.set_script(load("res://addons/editor_nivel/juego/aparicion.gd"))
	var con_script := PackedScene.new()
	con_script.pack(falso)
	falso.free()
	comprobar(Previa.revisar(con_script.get_state()) != "", "Revisar rechaza escenas con script")
	var envoltorio := Node3D.new()
	var anidada := con_script.instantiate()
	envoltorio.add_child(anidada)
	anidada.owner = envoltorio
	var exterior := PackedScene.new()
	exterior.pack(envoltorio)
	envoltorio.free()
	comprobar(Previa.revisar(exterior.get_state()) != "", "Revisar rechaza scripts en escenas anidadas")
	# Scripts escondidos en recursos anidados: una animacion dentro de la
	# biblioteca de un AnimationPlayer, un material en next_pass y un
	# material de un subrecurso de malla.
	var guion_anim := GDScript.new()
	guion_anim.source_code = "extends Animation\n"
	guion_anim.reload()
	var guion_mat := GDScript.new()
	guion_mat.source_code = "extends StandardMaterial3D\n"
	guion_mat.reload()
	var raiz_anim := Node3D.new()
	var reproductor := AnimationPlayer.new()
	raiz_anim.add_child(reproductor)
	reproductor.owner = raiz_anim
	var biblioteca := AnimationLibrary.new()
	biblioteca.add_animation(&"Limpia", Animation.new())
	reproductor.add_animation_library(&"", biblioteca)
	var escena_limpia := PackedScene.new()
	escena_limpia.pack(raiz_anim)
	comprobar(Previa.revisar(escena_limpia.get_state()) == "", "Animaciones sin script se aceptan")
	var con_guion := Animation.new()
	con_guion.set_script(guion_anim)
	biblioteca.add_animation(&"Oculta", con_guion)
	var escena_anim := PackedScene.new()
	escena_anim.pack(raiz_anim)
	raiz_anim.free()
	comprobar(Previa.revisar(escena_anim.get_state()) != "", "Revisar rechaza una animacion con script dentro de la biblioteca")
	var siguiente := StandardMaterial3D.new()
	siguiente.set_script(guion_mat)
	var material := StandardMaterial3D.new()
	material.next_pass = siguiente
	var raiz_mat := Node3D.new()
	var malla := MeshInstance3D.new()
	malla.mesh = BoxMesh.new()
	malla.material_override = material
	raiz_mat.add_child(malla)
	malla.owner = raiz_mat
	var escena_mat := PackedScene.new()
	escena_mat.pack(raiz_mat)
	raiz_mat.free()
	comprobar(Previa.revisar(escena_mat.get_state()) != "", "Revisar rechaza un material con script en next_pass")
	var en_malla := StandardMaterial3D.new()
	en_malla.set_script(guion_mat)
	var caja_malla := BoxMesh.new()
	caja_malla.material = en_malla
	var raiz_sub := Node3D.new()
	var malla2 := MeshInstance3D.new()
	malla2.mesh = caja_malla
	raiz_sub.add_child(malla2)
	malla2.owner = raiz_sub
	var escena_sub := PackedScene.new()
	escena_sub.pack(raiz_sub)
	raiz_sub.free()
	comprobar(Previa.revisar(escena_sub.get_state()) != "", "Revisar rechaza un material con script dentro de una malla")
	# Un Script guardado como dato, sin asignar: en metadata de un nodo y en la
	# metadata de un recurso anidado.
	var raiz_meta := Node3D.new()
	var malla3 := MeshInstance3D.new()
	malla3.set_meta(&"guion", guion_mat)
	raiz_meta.add_child(malla3)
	malla3.owner = raiz_meta
	var escena_meta := PackedScene.new()
	escena_meta.pack(raiz_meta)
	comprobar(Previa.revisar(escena_meta.get_state()) != "", "Revisar rechaza un Script guardado en la metadata de un nodo")
	malla3.remove_meta(&"guion")
	var malla_meta := BoxMesh.new()
	malla_meta.set_meta(&"lista", [{"guion": guion_anim}])
	malla3.mesh = malla_meta
	var escena_meta2 := PackedScene.new()
	escena_meta2.pack(raiz_meta)
	raiz_meta.free()
	comprobar(Previa.revisar(escena_meta2.get_state()) != "", "Revisar rechaza un Script dentro de Array/Dictionary en la metadata de un recurso")
	# Los modelos reales del juego pasan la revision completa (sin falsos rechazos).
	var rutas_modelo := {}
	for codigo in Datos.DATOS:
		var d: Dictionary = Datos.DATOS[codigo]
		rutas_modelo[str(d.modelo)] = true
		for adj in d.get("adjuntos", []):
			rutas_modelo[str(adj.modelo)] = true
	for ruta_glb in rutas_modelo:
		comprobar(ResourceLoader.exists(ruta_glb) and Previa.revisar((load(ruta_glb) as PackedScene).get_state()) == "", "El modelo real pasa la revision completa: " + str(ruta_glb).get_file())
	if DisplayServer.get_name() != "headless":
		app._centro = Vector3(2.5, 1.2, 0)
		app._distancia = 10
		app._camara()
		await RenderingServer.frame_post_draw
		app.visor.get_texture().get_image().save_png("res://prueba_previas.png")


func _estado_partida() -> Dictionary:
	var r: Dictionary = await app._ejecutar("estado_partida", {})
	return r.get("resultado", {})


func _esperar_partida(estados: Array, segundos := 120.0) -> Dictionary:
	var limite := Time.get_ticks_msec() + int(segundos * 1000)
	var e := {}
	while Time.get_ticks_msec() < limite:
		await create_timer(0.25).timeout
		e = await _estado_partida()
		if e.get("estado") in estados: break
	return e


func _prueba_probar() -> void:
	var probar = app.probar
	var mal: Dictionary = await app._ejecutar("configurar_juego", {"godot": "C:/no/existe/godot.exe"})
	comprobar(not mal.ok, "Godot inexistente se rechaza")
	mal = await app._ejecutar("configurar_juego", {"godot": "C:/Windows/System32/notepad.exe"})
	comprobar(not mal.ok and "Godot" in str(mal.errores), "Otro ejecutable que no es Godot se rechaza")
	mal = await app._ejecutar("configurar_juego", {"godot": OS.get_executable_path(), "proyecto": ProjectSettings.globalize_path("res://")})
	comprobar(not mal.ok and "propio editor" in str(mal.errores), "El proyecto del editor no vale como proyecto del juego")
	var origen: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://origen_ree.json"))
	var juego := str(origen.fuente).replace("\\", "/").path_join("celia-godot")
	await comando("configurar_juego", {"godot": OS.get_executable_path(), "proyecto": juego})
	comprobar(probar.configurado() and FileAccess.file_exists("user://ree_juego.json"), "Configuracion valida guardada en el perfil")
	var archivo := "user://mapas/Probar_%d.tscn" % Time.get_ticks_usec()
	await comando("nueva_escena", {"ruta": archivo, "nombre": "Probar"})
	await comando("crear_pieza", {"forma": "caja", "tamano": [30, 0.5, 30], "posicion": [0, -0.25, 0]})
	await comando("crear_marcador", {"tipo": "inicio", "posicion": [2, 0, -3]})
	await comando("crear_enemigo", {"codigo": "zombi_civil", "posicion": [8, 0, 8]})
	var caja: Dictionary = await comando("crear_pieza", {"forma": "caja", "nombre": "CajaProbar", "posicion": [0, 1, 0]})
	var nodo_caja: Node3D = _nodo(caja.resultado.id)
	comprobar(app.contexto.sin_guardar(), "Hay cambios sin guardar antes de probar")
	# Arrastre a medias (vista previa) cuando la API pide probar: no se guarda.
	await app.servicio.previsualizar([["transformar_nodo", {"nodo": caja.resultado.id, "posicion": [10, 1, 0]}]])
	app._movimiento = {"pista": "Revision"}
	comprobar(app.servicio.hay_previa() and is_equal_approx(nodo_caja.position.x, 10), "Vista previa de arrastre activa antes de probar")
	var r: Dictionary = await app.servicio.ejecutar("probar_en_juego", {"ventana": false}, "api")
	comprobar(r.ok and r.resultado.guardado_antes and not app.contexto.sin_guardar(), "Probar guarda antes y juega lo guardado")
	var copia_archivo := FileAccess.get_file_as_string(archivo)
	comprobar(not app.servicio.hay_previa() and is_equal_approx(nodo_caja.position.x, 0) and app._movimiento.is_empty(), "Probar descarta el arrastre a medias: el visor vuelve a la posicion real")
	comprobar(copia_archivo.contains("CajaProbar") and not copia_archivo.contains("10, 1, 0)"), "El archivo guardado no contiene la posicion del arrastre cancelado")
	var otra: Dictionary = await app._ejecutar("probar_en_juego", {"ventana": false})
	comprobar(not otra.ok and otra.errores[0].codigo == "partida_abierta", "No se abre una segunda partida a la vez")
	var e := await _esperar_partida(["jugando", "error", "fallo", "cerrado", "sin_respuesta"])
	comprobar(e.get("estado") == "jugando" and e.informe.get("jugador", false) and e.informe.get("lanzamiento") == r.resultado.get("lanzamiento"), "Jugando solo con jugador confirmado en el informe de este lanzamiento: %s" % str(e))
	comprobar(e.informe.get("escena_jugador") == "res://escenas/JugadorPrueba.tscn", "El juego usa el jugador real")
	var inicio: Array = e.informe.get("inicio", [])
	comprobar(inicio.size() == 3 and Vector2(inicio[0], inicio[2]).distance_to(Vector2(2, -3)) < 0.01, "El jugador aparece en el inicio del mapa")
	comprobar(not FileAccess.get_file_as_string(archivo).contains("ArranqueREE"), "El mapa fuente no cambia: el arranque solo va en la copia")
	await comando("cerrar_partida")
	await create_timer(0.5).timeout
	comprobar(not probar.abierta() and (await _estado_partida()).estado == "cerrado", "Cerrar partida termina el proceso")
	r = await comando("probar_en_juego", {"ventana": false, "salir_tras": 150})
	e = await _esperar_partida(["terminado", "error", "fallo", "cerrado", "sin_respuesta"])
	comprobar(e.get("estado") == "terminado" and e.informe.get("enemigos", {}).get("zombi_civil", 0) == 1, "Prueba automatica: la aparicion crea su caminante en el juego: %s" % str(e))
	comprobar(FileAccess.file_exists(str(e.registro)), "Cada lanzamiento deja su registro")
	# Informes: uno de otra partida se ignora; uno de error se muestra.
	var informe := ProjectSettings.globalize_path("user://probar_falso.json")
	var f := FileAccess.open(informe, FileAccess.WRITE)
	f.store_string(JSON.stringify({"lanzamiento": "potro", "estado": "jugando", "jugador": true}))
	f.close()
	probar.partida = {"lanzamiento": "pfalso", "pid": OS.get_process_id(), "mapa": "", "informe": informe, "registro": ProjectSettings.globalize_path("user://no_hay.log"), "estado": "lanzando", "mensaje": "", "avisos": [], "datos": {}, "desde": Time.get_ticks_msec()}
	probar.sondear()
	comprobar(probar.partida.estado == "lanzando", "Un informe antiguo de otro lanzamiento se ignora")
	f = FileAccess.open(informe, FileAccess.WRITE)
	f.store_string(JSON.stringify({"lanzamiento": "pfalso", "estado": "error", "fase": "abrir", "mensaje": "mapa roto"}))
	f.close()
	probar.sondear()
	comprobar(probar.partida.estado == "error" and "mapa roto" in probar.partida.mensaje and "mapa roto" in app.estado.text, "El error del juego se ve en la barra de estado")
	DirAccess.remove_absolute(informe)
	var muerto := 999999
	while OS.is_process_running(muerto): muerto += 1
	probar.partida = {"lanzamiento": "pfalso2", "pid": muerto, "mapa": "", "informe": informe, "registro": ProjectSettings.globalize_path("user://no_hay.log"), "estado": "lanzando", "mensaje": "", "avisos": [], "datos": {}, "desde": Time.get_ticks_msec()}
	probar.sondear()
	comprobar(probar.partida.estado == "fallo" and "antes de cargar" in probar.partida.mensaje, "Proceso que muere sin informe se avisa")
	probar.partida = {}
