extends SceneTree
## Bloque 2: edicion de vertices y caras en la aplicacion REE, por la
## interfaz (clics y arrastres simulados en el visor, botones de la pestana
## Geometria) y por la API, con deshacer, validacion y persistencia. Con
## --nivel1=RUTA tambien edita una pieza real del nivel 1 migrado y comprueba
## que los UV de las caras no tocadas, la capa y el modo de colision se
## conservan al guardar y reabrir.

const Ids := preload("res://addons/editor_nivel/nucleo/ids.gd")
const Manipulador := preload("res://addons/editor_nivel/ui/manipulador.gd")

var app
var fallos := 0
var comprobaciones := 0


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


func pulsar(pos: Vector2, pulsado := true, shift := false) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pulsado
	ev.position = pos
	ev.shift_pressed = shift
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pulsado else 0
	await app._entrada_visor(ev)


func mover(pos: Vector2, desde: Vector2, ctrl := false) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = pos
	ev.relative = pos - desde
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT
	ev.ctrl_pressed = ctrl
	await app._entrada_visor(ev)


func tecla(codigo: Key) -> void:
	var ev := InputEventKey.new()
	ev.keycode = codigo
	ev.pressed = true
	app._unhandled_key_input(ev)
	await process_frame
	await process_frame


func version() -> int:
	return int(app.contexto.historial().get("version", -1))


func asentar() -> void:
	await physics_frame
	await physics_frame
	await process_frame


func mirar(centro: Vector3, distancia: float, angulo := Vector2(-0.6, 0.7)) -> void:
	app._centro = centro
	app._distancia = distancia
	app._angulo = angulo
	app._camara()
	await asentar()


func pantalla(p: Vector3) -> Vector2:
	return app.camara.unproject_position(p)


func cara_hacia(pieza: Node3D, normal: Vector3) -> int:
	for i in pieza.datos.caras.size():
		if (pieza.global_basis * pieza.datos.normal_cara(i)).normalized().dot(normal) > 0.99:
			return pieza.datos.ids_caras[i]
	return -1


func centro_cara(pieza: Node3D, id: int) -> Vector3:
	var i: int = pieza.datos.indice_cara(id)
	var c := Vector3.ZERO
	for v in pieza.datos.caras[i]:
		c += pieza.datos.posicion(v)
	return pieza.global_transform * (c / pieza.datos.caras[i].size())


func _ejecutar() -> void:
	app = load("res://ree_externo/principal.tscn").instantiate()
	root.add_child(app)
	await process_frame
	var g = app.geometria
	comprobar(g != null and app._panel_der.get_node_or_null("Geometría") != null, "Pestana Geometria montada")
	for c in ["modo_elementos", "seleccionar_elementos", "mover_vertices", "mover_caras", "extruir_caras", "soldar_vertices", "subdividir_arista", "dividir_cara", "asignar_material", "fijar_etapa", "configurar_colision", "modo_manipulador", "deseleccionar_elementos"]:
		comprobar(not "port_completo" in app.servicio._comandos[c].requiere, "Comando %s disponible en la app (UI y API)" % c)
	for c in ["establecer_propiedad", "crear_nodo", "editar_nativo"]:
		comprobar("port_completo" in app.servicio._comandos[c].requiere, "%s sigue cerrado (sin propiedades ni scripts arbitrarios)" % c)
	await comando("nueva_escena", {"ruta": "user://mapas/Geometria_%d.tscn" % Time.get_ticks_usec(), "nombre": "Geometria"})
	var caja_r: Dictionary = await comando("crear_pieza", {"forma": "caja", "nombre": "Bloque", "posicion": [0, 2, 0], "tamano": [4, 4, 4]})
	var id: String = caja_r.resultado.id
	var bloque: Node3D = app.servicio.indice.buscar(app.contexto.raiz(), id)
	await mirar(Vector3(0, 2, 0), 16)

	# --- modo y eleccion con el raton -------------------------------------
	g._botones_modo.caras.pressed.emit()
	await process_frame
	comprobar(g.activo() and app.servicio.modo_elementos.elige == "caras", "Boton Caras activa el modo elementos")
	var arriba := cara_hacia(bloque, Vector3.UP)
	var p_arriba := pantalla(centro_cara(bloque, arriba) + Vector3(0.6, 0, 0.6))
	await pulsar(p_arriba)
	await pulsar(p_arriba, false)
	comprobar(g.elegidos().get(id, {}).get("caras", []) == [arriba], "Clic en el visor elige la cara de arriba")
	comprobar(app.seleccion == null or app.seleccion == bloque, "En modo elementos el clic no cambia la seleccion de objetos")
	comprobar("1 caras" in g._resumen.text, "Resumen de la pestana: %s" % g._resumen.text)

	# --- extruir arrastrando la bola amarilla -----------------------------
	var vol0: float = bloque.datos.volumen()
	var v_antes := version()
	var obj: Dictionary = g.manipulador.objetivo(true)
	var asas: Dictionary = g.manipulador.asas(obj, app.camara, app.visor.size.y)
	comprobar(asas.has("n"), "Cara elegida: el manipulador ofrece la bola de extruir")
	if asas.has("n"):
		var desde: Vector2 = asas.n.hasta_px
		await pulsar(desde)
		comprobar(g.manipulador.arrastrando(), "Pulsar la bola empieza el arrastre")
		# Hacia fuera desde la bola: 1 m mas alla de donde esta dibujada.
		var hasta: Vector2 = pantalla(asas.n.hasta + Vector3.UP * 1.0)
		var paso := desde
		for k in range(1, 9):
			var q: Vector2 = desde.lerp(hasta, k / 8.0)
			await mover(q, paso)
			paso = q
		comprobar(version() == v_antes, "La vista previa del arrastre no entra en el historial")
		await pulsar(hasta, false)
		await process_frame
		comprobar(not g.manipulador.arrastrando() and version() == v_antes + 1, "Soltar aplica un solo paso de deshacer (%s)" % g.ultimo)
		comprobar(bloque.datos.caras.size() == 10 and bloque.datos.volumen() > vol0 + 15.9, "Extruir por arrastre hacia fuera: 10 caras, volumen %.2f de %.2f" % [bloque.datos.volumen(), vol0])
		await comando("deshacer")
		comprobar(bloque.datos.caras.size() == 6 and is_equal_approx(bloque.datos.volumen(), vol0), "Deshacer el arrastre devuelve la caja")
	# --- botones con la cara elegida --------------------------------------
	await comando("seleccionar_elementos", {"nodo": id, "caras": [arriba]})
	g._distancia.value = 1.0
	await g._por_pieza("extruir_caras", func(i, e): return {"nodo": i, "caras": e.caras, "distancia": g._distancia.value})
	comprobar(bloque.datos.caras.size() == 10 and is_equal_approx(bloque.datos.volumen(), vol0 + 16.0), "Boton Extruir: +1 m sobre 16 m2")
	await comando("deshacer")
	g._distancia.value = 0.5
	await g._por_pieza("mover_caras", func(i, e): return {"nodo": i, "caras": e.caras, "distancia": g._distancia.value})
	comprobar(is_equal_approx(bloque.datos.volumen(), vol0 + 8.0), "Boton Mover por normal")
	await comando("deshacer")

	# --- escalar con el cuadro central (R) --------------------------------
	await tecla(KEY_R)
	comprobar(app.servicio.manipulacion.modo == "escalar" and g._botones_manip.escalar.button_pressed, "Tecla R: escalar")
	obj = g.manipulador.objetivo(true)
	asas = g.manipulador.asas(obj, app.camara, app.visor.size.y)
	if asas.has("u"):
		var c2: Vector2 = asas.u.hasta_px
		await pulsar(c2)
		await mover(c2 + Vector2(40, 0), c2)
		await mover(c2 + Vector2(80, 0), c2 + Vector2(40, 0))
		await pulsar(c2 + Vector2(80, 0), false)
		await process_frame
		var i_arriba: int = bloque.datos.indice_cara(arriba)
		comprobar(bloque.datos.area_cara(i_arriba) > 16.5 and bloque.datos.validar().errores.is_empty(), "Escalar la cara de arriba la agranda (%.2f m2)" % bloque.datos.area_cara(i_arriba))
		await comando("deshacer")
	else:
		comprobar(false, "Escalar ofrece el cuadro uniforme")
	# --- girar por la API del manipulador (E) -----------------------------
	await tecla(KEY_E)
	comprobar(app.servicio.manipulacion.modo == "girar", "Tecla E: girar")
	obj = g.manipulador.objetivo(true)
	# Inclinar la cara de arriba 20 grados sobre X: los lados siguen planos.
	var ordenes: Array = Manipulador.ordenes(obj, "x", Vector3.RIGHT, deg_to_rad(20), "girar")
	var giro: Dictionary = await comando(ordenes[0][0], ordenes[0][1]) if not ordenes.is_empty() else {"ok": false}
	comprobar(giro.ok and bloque.datos.validar().errores.is_empty() and version() > 0, "Girar 20 grados la cara de arriba deja una pieza valida")
	await comando("deshacer")
	# Girarla 45 grados sobre Y retuerce los lados: el nucleo lo admite con
	# aviso de alabeo (las caras se triangulan y la pieza sigue cerrada).
	var v_giro := version()
	ordenes = Manipulador.ordenes(obj, "y", Vector3.UP, deg_to_rad(45), "girar")
	var torcido: Dictionary = await app._ejecutar(ordenes[0][0], ordenes[0][1]) if not ordenes.is_empty() else {"ok": true}
	comprobar(torcido.ok and bloque.datos.validar().errores.is_empty() and version() == v_giro + 1, "Un giro que alabea los lados queda cerrado y valido (con aviso)")
	if torcido.ok:
		await comando("deshacer")
	await tecla(KEY_W)

	# --- vertices: elegir con Mayus, cortar arista, soldar ----------------
	await tecla(KEY_2)
	comprobar(app.servicio.modo_elementos.elige == "vertices", "Tecla 2: modo vertices")
	var i_a: int = bloque.datos.indice_cara(arriba)
	var va: int = bloque.datos.caras[i_a][0]
	var vb: int = bloque.datos.caras[i_a][1]
	# Un poco hacia dentro de la cara: justo en la esquina el rayo puede no
	# tocar ninguna cara; el clic elige el vertice de la cara mas cercano.
	var cc := centro_cara(bloque, arriba)
	var pa := pantalla((bloque.global_transform * bloque.datos.posicion(va)).lerp(cc, 0.1))
	var pb := pantalla((bloque.global_transform * bloque.datos.posicion(vb)).lerp(cc, 0.1))
	# Sin elementos elegidos: si no, el clic podria caer en una flecha del
	# manipulador (tienen prioridad, como en el plugin).
	await comando("deseleccionar_elementos")
	await pulsar(pa)
	await pulsar(pa, false)
	await pulsar(pb, true, true)
	await pulsar(pb, false, true)
	var ev: Array = g.elegidos().get(id, {}).get("vertices", [])
	comprobar(va in ev and vb in ev and ev.size() == 2, "Clic y Mayus+clic eligen los dos vertices de una arista (%s)" % [ev])
	await g._por_pieza("subdividir_arista", func(i, e): return {"nodo": i, "a": e.vertices[0], "b": e.vertices[1]} if e.vertices.size() == 2 else null)
	comprobar(bloque.datos.vertices.size() == 9 and bloque.datos.validar().errores.is_empty(), "Boton Cortar arista anade un vertice y sigue cerrada")
	await comando("deshacer")
	var v_mal := version()
	await comando("seleccionar_elementos", {"nodo": id, "vertices": [va, vb]})
	await g._por_pieza("soldar_vertices", func(i, e): return {"nodo": i, "vertices": e.vertices})
	comprobar(bloque.datos.validar().errores.is_empty(), "Soldar dos vertices deja una pieza valida o se rechaza sin cambios")
	if version() != v_mal:
		await comando("deshacer")
	comprobar(bloque.datos.vertices.size() == 8, "Tras deshacer vuelve la caja de 8 vertices")
	# Mover vertices con un vector que cruza la pieza: invalido, sin cambios.
	await comando("seleccionar_elementos", {"nodo": id, "vertices": [va]})
	var v_inv := version()
	g._vector[0].value = 0
	g._vector[1].value = -30
	g._vector[2].value = 0
	var r_inv: Dictionary = await g._mover_vector()
	comprobar((not r_inv.get("ok", true) and version() == v_inv) or bloque.datos.validar().errores.is_empty(), "Un movimiento que rompe la pieza se rechaza o deja una pieza valida")
	if version() != v_inv:
		await comando("deshacer")
	g._vector[1].value = 0

	# --- dividir cara con la cara y dos vertices opuestos -----------------
	var vc: int = bloque.datos.caras[i_a][2]
	await comando("seleccionar_elementos", {"nodo": id, "caras": [arriba], "vertices": [va, vc]})
	await g._por_pieza("dividir_cara", func(i, e): return {"nodo": i, "cara": e.caras[0], "a": e.vertices[0], "b": e.vertices[1]} if e.caras.size() == 1 and e.vertices.size() == 2 else null)
	comprobar(bloque.datos.caras.size() == 7 and bloque.datos.validar().errores.is_empty(), "Boton Dividir cara: 7 caras")
	await comando("deshacer")

	# --- material de otra pieza -------------------------------------------
	var otra: Dictionary = await comando("crear_pieza", {"forma": "caja", "nombre": "Otra", "posicion": [8, 1, 0], "tamano": [2, 2, 2], "material": {"nuevo": "StandardMaterial3D", "propiedades": {"albedo_color": [0.8, 0.2, 0.1, 1], "resource_name": "Roca roja"}}})
	var otra_p: Node3D = app.servicio.indice.buscar(app.contexto.raiz(), otra.resultado.id)
	await comando("seleccionar_elementos", {"nodo": id, "caras": [arriba]})
	var k_mat: int = g._lista_materiales.map(func(m): return m.nombre).find("Roca roja")
	comprobar(k_mat >= 0, "La lista de materiales muestra los materiales del mapa (%s)" % [g._lista_materiales.map(func(m): return m.nombre)])
	if k_mat >= 0:
		g._materiales.select(k_mat)
		await g._aplicar_material()
		var i2: int = bloque.datos.indice_cara(arriba)
		comprobar(bloque.datos.materiales[bloque.datos.material_caras[i2]] == otra_p.datos.materiales[0], "Aplicar material reutiliza el mismo recurso en la cara elegida")
	var mal_mat: Dictionary = await app._ejecutar("asignar_material", {"nodo": id, "caras": [arriba], "copiar_de": {"nodo": otra.resultado.id, "ranura": 9}})
	comprobar(not mal_mat.ok, "copiar_de con ranura inexistente se rechaza")
	mal_mat = await app._ejecutar("asignar_material", {"nodo": id, "copiar_de": {"nodo": otra.resultado.id, "cara": 1, "ranura": 0}})
	comprobar(not mal_mat.ok, "copiar_de con cara y ranura a la vez se rechaza")

	# --- etapa y colision -------------------------------------------------
	await comando("deseleccionar_elementos")
	await comando("seleccionar", {"nodos": [id]})
	g._etapa.select(g.ETAPAS.find("simple"))
	await g._accion("fijar_etapa", {"nodos": g.piezas_objetivo(), "etapa": "simple"})
	comprobar(bloque.datos.etapa == "simple", "Fijar etapa desde la pestana")
	var v_col := version()
	g._colision.select(g.COLISIONES.find("sin_verticales"))
	g._capa.value = 4
	await g._accion("configurar_colision", {"nodos": g.piezas_objetivo(), "activa": true, "modo": "sin_verticales", "capa": 4})
	comprobar(bloque.modo_colision == "sin_verticales" and bloque.capa_colision == 4 and bloque.cuerpo_derivado().collision_layer == 4 and version() == v_col + 1, "Aplicar colision: modo y capa en un paso")
	var mala: Dictionary = await app._ejecutar("configurar_colision", {"nodos": [id, "NoExiste"], "modo": "malla"})
	comprobar(not mala.ok and bloque.modo_colision == "sin_verticales" and version() == v_col + 1, "Colision con una pieza inexistente no cambia ninguna")
	mala = await app._ejecutar("configurar_colision", {"nodos": [id], "capa": 0})
	comprobar(not mala.ok and bloque.capa_colision == 4, "Capa 0 se rechaza")
	await comando("deshacer")
	comprobar(bloque.modo_colision == "auto" and bloque.capa_colision == 5, "Deshacer devuelve la colision anterior")

	# --- guardar y reabrir conserva lo editado ----------------------------
	await comando("seleccionar_elementos", {"nodo": id, "caras": [arriba]})
	await g._por_pieza("extruir_caras", func(i, e): return {"nodo": i, "caras": e.caras, "distancia": 1.5})
	var ruta: String = app.contexto.ruta_escena()
	await comando("guardar")
	await comando("abrir_escena", {"ruta": ruta})
	var tras: Node3D = app.servicio.indice.buscar(app.contexto.raiz(), id)
	comprobar(tras != null and tras.datos.caras.size() == 10 and is_equal_approx(tras.datos.volumen(), vol0 + 24.0) and tras.datos.etapa == "simple", "Guardar y reabrir conserva extrusion y etapa")
	var i_tras: int = tras.datos.indice_cara(arriba) if tras != null else -1
	var m_tras: Material = tras.datos.materiales[tras.datos.material_caras[i_tras]] if i_tras >= 0 and tras.datos.material_caras[i_tras] >= 0 else null
	comprobar(m_tras != null and m_tras.resource_name == "Roca roja", "Guardar y reabrir conserva el material reutilizado en la cara")
	await tecla(KEY_ESCAPE)
	await tecla(KEY_ESCAPE)
	comprobar(not g.activo(), "Esc dos veces vuelve al modo objeto")
	await _prueba_revision(g, id, otra.resultado.id)

	var nivel1 := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--nivel1="):
			nivel1 = arg.substr(9)
	if nivel1 != "":
		await _prueba_nivel1(nivel1)
	print("GEOMETRIA REE: %d comprobaciones, %d fallos" % [comprobaciones, fallos])
	app.queue_free()
	await process_frame
	quit(0 if fallos == 0 else 1)


## Pieza real del nivel 1 migrado: UV, colision y validez tras editar.
func _prueba_nivel1(origen: String) -> void:
	var destino := "user://mapas/Nivel1_Geometria.tscn"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://mapas"))
	comprobar(DirAccess.copy_absolute(origen, ProjectSettings.globalize_path(destino)) == OK, "Copia del nivel 1 al perfil de prueba")
	var t0 := Time.get_ticks_msec()
	await comando("abrir_escena", {"ruta": destino})
	print("  abrir nivel 1: %d ms" % (Time.get_ticks_msec() - t0))
	for nombre in ["Mapa/Z01_Techo", "Mapa/Enlace_07_08"]:
		var p: Node3D = app.contexto.raiz().get_node_or_null(nombre)
		comprobar(p != null and p.has_method("_es_pieza_roca"), "%s es una pieza editable" % nombre)
		if p == null:
			continue
		var id := Ids.leer(p)
		var d0: Resource = p.datos.copiar()
		var modo0: String = p.modo_colision
		var capa0: int = p.capa_colision
		# La cara con UV propio de mayor area: la que se extruye.
		var mejor := -1
		for i in d0.caras.size():
			if not d0.uv_cara(i).is_empty() and (mejor < 0 or d0.area_cara(i) > d0.area_cara(mejor)):
				mejor = i
		comprobar(mejor >= 0, "%s tiene caras con UV de la fuente" % nombre)
		if mejor < 0:
			continue
		var cara: int = d0.ids_caras[mejor]
		await comando("seleccionar_elementos", {"nodo": id, "caras": [cara]})
		t0 = Time.get_ticks_msec()
		var r: Dictionary = await app.geometria._por_pieza("extruir_caras", func(i, e): return {"nodo": i, "caras": e.caras, "distancia": 0.5})
		print("  extruir en %s (%d caras): %d ms" % [nombre, d0.caras.size(), Time.get_ticks_msec() - t0])
		comprobar(r.get("ok", false) and p.datos.validar().errores.is_empty(), "%s: extruir una cara deja la pieza valida" % nombre)
		# UV: las caras no tocadas conservan su mapa; la extruida sigue con el suyo.
		var iguales := true
		for i in d0.caras.size():
			var j: int = p.datos.indice_cara(d0.ids_caras[i])
			if j < 0 or p.datos.uv_cara(j) != d0.uv_cara(i):
				iguales = false
		comprobar(iguales, "%s: las %d caras originales conservan su UV" % [nombre, d0.caras.size()])
		comprobar(p.datos.uv_caras.size() == p.datos.caras.size(), "%s: un UV por cara tras extruir" % nombre)
		comprobar(p.modo_colision == modo0 and p.capa_colision == capa0 and p.cuerpo_derivado().collision_layer == capa0, "%s: colision %s capa %d sin cambios" % [nombre, modo0, capa0])
		var caras_tras: int = p.datos.caras.size()
		await comando("guardar")
		await comando("abrir_escena", {"ruta": destino})
		var p2: Node3D = app.contexto.raiz().get_node_or_null(nombre)
		comprobar(p2 != null and p2.datos.caras.size() == caras_tras and p2.datos.uv_caras.size() == caras_tras and p2.modo_colision == modo0, "%s: guardar y reabrir conserva caras, UV y colision" % nombre)
		var j2: int = p2.datos.indice_cara(cara) if p2 != null else -1
		comprobar(j2 >= 0 and p2.datos.uv_cara(j2) == d0.uv_cara(mejor), "%s: la cara extruida conserva su UV tras reabrir" % nombre)


func boton(texto: String) -> Button:
	var pila: Array = [app._panel_der]
	while not pila.is_empty():
		var n: Node = pila.pop_back()
		if n is Button and n.text == texto:
			return n
		pila.append_array(n.get_children())
	return null


func pulsados(botones: Dictionary) -> Array:
	return botones.keys().filter(func(k): return botones[k].button_pressed)


func pulsar_boton(texto: String) -> void:
	var b := boton(texto)
	comprobar(b != null, "Existe el boton %s" % texto)
	if b != null:
		b.pressed.emit()
	for i in 6:
		await process_frame


func material_cara(p: Node3D, i: int) -> Material:
	var k: int = p.datos.material_caras[i]
	return p.datos.materiales[k] if k >= 0 else null


## Regresiones de la revision de Codex del bloque 2.
func _prueba_revision(g, id: String, id_otra: String) -> void:
	var raiz: Node = app.contexto.raiz()
	var a: Node3D = app.servicio.indice.buscar(raiz, id)
	var roja: Material = app.servicio.indice.buscar(raiz, id_otra).datos.materiales[0]
	var tercera_r: Dictionary = await comando("crear_pieza", {"forma": "caja", "nombre": "Tercera", "posicion": [-8, 1, 0], "tamano": [2, 2, 2]})
	var id_c: String = tercera_r.resultado.id
	var c: Node3D = app.servicio.indice.buscar(raiz, id_c)

	# 1) Botones de modo y manipulador: uno solo pulsado tras API y teclas.
	await comando("modo_elementos", {"activo": true, "elige": "vertices"})
	comprobar(pulsados(g._botones_modo) == ["vertices"], "API vertices: solo Vertices pulsado %s" % [pulsados(g._botones_modo)])
	await comando("modo_elementos", {"activo": true, "elige": "caras"})
	comprobar(pulsados(g._botones_modo) == ["caras"], "API vertices->caras: solo Caras pulsado %s" % [pulsados(g._botones_modo)])
	await tecla(KEY_2)
	comprobar(pulsados(g._botones_modo) == ["vertices"], "Tecla 2: solo Vertices pulsado %s" % [pulsados(g._botones_modo)])
	await comando("modo_elementos", {"activo": false})
	comprobar(pulsados(g._botones_modo) == ["objeto"], "API objeto: solo Objeto pulsado %s" % [pulsados(g._botones_modo)])
	await comando("modo_elementos", {"activo": true, "elige": "caras"})
	await comando("modo_manipulador", {"modo": "escalar"})
	comprobar(pulsados(g._botones_manip) == ["escalar"], "API escalar: solo Escalar pulsado %s" % [pulsados(g._botones_manip)])
	await tecla(KEY_E)
	comprobar(pulsados(g._botones_manip) == ["girar"], "Tecla E: solo Girar pulsado %s" % [pulsados(g._botones_manip)])
	await tecla(KEY_W)
	comprobar(pulsados(g._botones_manip) == ["mover"], "Tecla W: solo Mover pulsado %s" % [pulsados(g._botones_manip)])

	# 2) Material con solo vertices elegidos: pieza entera.
	var k_roja: int = g._lista_materiales.map(func(m): return m.nombre).find("Roca roja")
	comprobar(k_roja >= 0, "Roca roja sigue en la lista")
	var vc: int = c.datos.caras[0][0]
	await comando("seleccionar_elementos", {"nodo": id_c, "vertices": [vc]})
	g._materiales.select(k_roja)
	var v0 := version()
	await pulsar_boton("Aplicar material")
	var todas := true
	for i in c.datos.caras.size():
		if material_cara(c, i) != roja: todas = false
	comprobar(todas and version() == v0 + 1, "Solo vertices elegidos: el boton pinta la pieza entera en un paso (%s)" % g.ultimo)
	await comando("deshacer")
	comprobar(material_cara(c, 0) != roja, "Deshacer quita el material de la pieza entera")
	# Seleccion mixta: caras en una pieza, solo vertices en otra.
	var cara_a: int = a.datos.ids_caras[0]
	await comando("seleccionar_elementos", {"nodo": id, "caras": [cara_a]})
	await comando("seleccionar_elementos", {"nodo": id_c, "vertices": [vc], "anadir": true})
	var antes_a: Array = []
	for i in a.datos.caras.size(): antes_a.append(material_cara(a, i))
	g._materiales.select(k_roja)
	v0 = version()
	await pulsar_boton("Aplicar material")
	var solo_cara := material_cara(a, a.datos.indice_cara(cara_a)) == roja
	for i in a.datos.caras.size():
		if a.datos.ids_caras[i] != cara_a and material_cara(a, i) != antes_a[i]: solo_cara = false
	todas = true
	for i in c.datos.caras.size():
		if material_cara(c, i) != roja: todas = false
	comprobar(solo_cara and todas and version() == v0 + 1, "Seleccion mixta: caras en una pieza, pieza entera en la otra, un paso (%s)" % g.ultimo)
	await comando("deshacer")
	comprobar(material_cara(c, 0) != roja and material_cara(a, a.datos.indice_cara(cara_a)) == antes_a[a.datos.indice_cara(cara_a)], "Deshacer la seleccion mixta restaura las dos piezas")

	# 3) Mascara de colision de 32 bits por la interfaz.
	await comando("deseleccionar_elementos")
	await comando("modo_elementos", {"activo": false})
	await comando("seleccionar", {"nodos": [id]})
	await comando("configurar_colision", {"nodos": [id], "capa": 2147483648})
	comprobar(int(g._capa.value) == 2147483648, "La UI muestra la capa 32 sin recortar (%d)" % int(g._capa.value))
	v0 = version()
	await pulsar_boton("Aplicar colisión")
	comprobar(a.capa_colision == 2147483648 and a.cuerpo_derivado().collision_layer == 2147483648, "Aplicar sin cambios conserva la capa 32 (%d)" % a.capa_colision)
	g._capa.value = 4294967295.0
	await pulsar_boton("Aplicar colisión")
	comprobar(a.capa_colision == 4294967295 and a.cuerpo_derivado().collision_layer == 4294967295, "Mascara con las 32 capas desde la UI (%d)" % a.capa_colision)
	await comando("deshacer")
	comprobar(a.capa_colision == 2147483648 and int(g._capa.value) == 2147483648, "Deshacer devuelve la capa 32 y la UI la muestra")
	await comando("rehacer")
	comprobar(a.capa_colision == 4294967295, "Rehacer vuelve a las 32 capas")
	# Varias piezas con mascaras distintas: solo se envia lo cambiado.
	await comando("seleccionar", {"nodos": [id, id_c]})
	var capa_c: int = c.capa_colision
	v0 = version()
	await pulsar_boton("Aplicar colisión")
	comprobar(version() == v0 and a.capa_colision == 4294967295 and c.capa_colision == capa_c, "Varias piezas sin cambios en la UI: no se aplica nada")
	g._colision.select(g.COLISIONES.find("malla"))
	g._colision.item_selected.emit(g._colision.selected)
	await pulsar_boton("Aplicar colisión")
	comprobar(a.modo_colision == "malla" and c.modo_colision == "malla" and a.capa_colision == 4294967295 and c.capa_colision == capa_c and version() == v0 + 1, "Cambiar solo el modo en varias piezas conserva cada mascara (%d, %d)" % [a.capa_colision, c.capa_colision])
	var ruta: String = app.contexto.ruta_escena()
	await comando("guardar")
	await comando("abrir_escena", {"ruta": ruta})
	var a2: Node3D = app.servicio.indice.buscar(app.contexto.raiz(), id)
	var c2: Node3D = app.servicio.indice.buscar(app.contexto.raiz(), id_c)
	comprobar(a2 != null and a2.capa_colision == 4294967295 and a2.cuerpo_derivado().collision_layer == 4294967295 and a2.modo_colision == "malla", "Guardar y reabrir conserva la mascara de 32 capas")
	comprobar(c2 != null and c2.capa_colision == capa_c and c2.modo_colision == "malla", "Guardar y reabrir conserva la mascara de la otra pieza")
