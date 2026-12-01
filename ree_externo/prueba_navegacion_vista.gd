extends SceneTree
var app
var comprobaciones := 0
func _initialize():
	create_timer(50).timeout.connect(func(): quit(1))
	ejecutar.call_deferred()
func comprobar(valor: bool, mensaje: String):
	if not valor:
		push_error(mensaje)
		quit(1)
		return
	comprobaciones += 1
func orden(args: Dictionary) -> Dictionary:
	return await app._ejecutar("vista_navegacion", args)
func ejecutar():
	app = load("res://ree_externo/principal.tscn").instantiate()
	root.add_child(app)
	await process_frame
	var r = await app._ejecutar("abrir_escena", {"ruta":"user://mapas/Mapa.tscn"})
	comprobar(r.ok,"Abrir mapa real")
	var mapa: Node = app.contexto.raiz()
	var version: int = app.contexto.historial().version
	var antes = FileAccess.get_file_as_bytes("user://mapas/Mapa.tscn")
	app._boton_navegacion.button_pressed = true
	comprobar(app.navegacion_vista.activa and app.navegacion_vista.visible,"Casilla activa la ayuda")
	var datos: Dictionary = (await orden({})).resultado
	comprobar(datos.regiones > 0 and datos.triangulos > 0,"Dibuja poligonos de navegacion reales")
	comprobar(app.navegacion_vista.get_child_count() == datos.regiones*2,"Relleno y aristas por region")
	comprobar(not mapa.is_ancestor_of(app.navegacion_vista),"Ayuda fuera del mapa")
	var region: NavigationRegion3D = mapa.find_children("*","NavigationRegion3D",true,false)[0]
	var base := region.transform
	region.position += Vector3(3,0,2)
	app._actualizar()
	comprobar(app.navegacion_vista.get_child(0).global_position.is_equal_approx(region.global_position+Vector3.UP*0.035),"Ayuda respeta transformacion de region")
	region.transform = base
	region.enabled = false
	app._actualizar()
	comprobar(app.navegacion_vista.regiones == 0,"Region desactivada no se dibuja")
	region.enabled = true
	app._actualizar()
	comprobar(app.navegacion_vista.triangulos > 0,"Region reactivada vuelve a verse")
	app.contexto.liberar()
	app.queue_free()
	await process_frame
	app = load("res://ree_externo/principal.tscn").instantiate()
	root.add_child(app)
	await process_frame
	comprobar(app._boton_navegacion.button_pressed,"Preferencia conservada al reiniciar")
	await app._ejecutar("abrir_escena", {"ruta":"user://mapas/Mapa.tscn"})
	comprobar(app.navegacion_vista.triangulos > 0,"Reabrir mapa muestra su navegacion")
	version = app.contexto.historial().version
	r = await orden({"visible":false})
	comprobar(r.ok and not app._boton_navegacion.button_pressed and not app.navegacion_vista.visible,"API y casilla sincronizadas al ocultar")
	comprobar(app.navegacion_vista.get_child_count() == 0,"Ocultar libera las mallas auxiliares")
	comprobar(not app.contexto.sin_guardar() and app.contexto.historial().version == version,"Alternar no ensucia mapa ni historial")
	comprobar(antes == FileAccess.get_file_as_bytes("user://mapas/Mapa.tscn"),"Archivo intacto")
	await app._ejecutar("nueva_escena", {"ruta":"user://mapas/Vacio.tscn"})
	await orden({"visible":true})
	comprobar(app.navegacion_vista.triangulos == 0,"Cambio de mapa elimina datos anteriores")
	await orden({"visible":false})
	app.contexto.liberar()
	app.queue_free()
	await process_frame
	print("NAVEGACION VISTA: %d comprobaciones, 0 fallos" % comprobaciones)
	quit()
