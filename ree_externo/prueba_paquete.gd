extends SceneTree
## Exportar nivel jugable desde la app REE: errores claros antes de lanzar
## (sin configurar, ruta, ya existe, dentro del proyecto), proyecto .zip y
## ejecutable .exe construidos con el Godot y el proyecto del juego de
## Probar, cancelacion sin dejar archivos y API = boton. prueba_paquete.py
## arranca despues el .exe exportado y revisa el .zip.
##
## Argumentos: -- --sin-api --godot=ABS --juego=ABS --salida=ABS

var app
var fallos := 0
var comprobaciones := 0


func _initialize() -> void:
	create_timer(2400.0).timeout.connect(func():
		printerr("FALLO: prueba colgada (40 min)")
		print("PRUEBA PAQUETE: %d comprobaciones, %d fallos" % [comprobaciones, fallos + 1])
		quit(1))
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


func api(nombre: String, args: Dictionary = {}) -> Dictionary:
	return await app.servicio.ejecutar(nombre, args, "api")


func codigo(r: Dictionary) -> String:
	return str(r.get("errores", [{}])[0].get("codigo", "")) if not r.get("ok", false) else "ok"


## Espera a un estado final y devuelve el estado; imprime cada fase nueva.
func esperar(limite: float, hasta: Array = ["terminado", "error", "fallo", "cancelado"]) -> Dictionary:
	var inicio := Time.get_ticks_msec()
	var visto := ""
	while Time.get_ticks_msec() - inicio < limite * 1000.0:
		await create_timer(1.0).timeout
		var e: Dictionary = app.paquete.estado()
		if e.estado != visto:
			visto = e.estado
			print("  ... %s (%d s): %s" % [e.estado, (Time.get_ticks_msec() - inicio) / 1000, e.get("mensaje", "")])
		if e.estado in hasta:
			return e
	return app.paquete.estado()


func _ejecutar() -> void:
	var a := {}
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--") and "=" in arg:
			var par := arg.trim_prefix("--").split("=", true, 1)
			a[par[0]] = par[1]
	app = load("res://ree_externo/principal.tscn").instantiate()
	root.add_child(app)
	await process_frame
	var cmd: Dictionary = app.servicio._comandos
	comprobar(["exportar_paquete", "estado_paquete", "cancelar_paquete"].all(func(c): return cmd.has(c) and cmd[c].requiere.is_empty()), "Órdenes del paquete disponibles en la app (UI y API)")
	var salida := str(a.salida)
	DirAccess.make_dir_recursive_absolute(salida)
	await comando("nueva_escena", {"ruta": "user://mapas/NivelJugable.tscn", "nombre": "NivelJugable"})
	await comando("crear_pieza", {"forma": "caja", "nombre": "Suelo", "posicion": [0, -0.5, 0], "tamano": [30, 1, 30]})
	await comando("crear_pieza", {"forma": "caja", "nombre": "Muro", "posicion": [0, 1.5, -8], "tamano": [10, 3, 0.5]})
	await comando("crear_marcador", {"tipo": "inicio", "posicion": [0, 0, 4]})

	# --- Antes de configurar el juego ---------------------------------------------
	app.probar.godot = ""
	app.probar.proyecto = ""
	var r := await api("exportar_paquete", {"ruta": salida.path_join("a.zip"), "formato": "proyecto"})
	comprobar(codigo(r) == "sin_configurar", "Sin Godot ni proyecto: sin_configurar con instrucciones")
	app.menu_juego.get_popup().id_pressed.emit(1)
	comprobar(app._config_juego.visible and not app._dialogo_paquete.visible, "El botón abre la configuración de Probar si falta")
	app._config_juego.hide()
	await comando("configurar_juego", {"godot": str(a.godot), "proyecto": str(a.juego)})
	app.menu_juego.get_popup().id_pressed.emit(1)
	comprobar(app._dialogo_paquete.visible, "El menú Exportar nivel jugable abre el diálogo de formato")
	app._dialogo_paquete.hide()

	# --- Errores sin lanzar nada ------------------------------------------------------
	var malas := [
		[{"ruta": "relativa.zip", "formato": "proyecto"}, "valor_invalido"],
		[{"ruta": salida.path_join("x.exe"), "formato": "proyecto"}, "valor_invalido"],
		[{"ruta": "user://x.zip", "formato": "proyecto"}, "valor_invalido"],
		[{"ruta": str(a.juego).path_join("dentro.zip"), "formato": "proyecto"}, "valor_invalido"],
	]
	for m in malas:
		r = await api("exportar_paquete", m[0])
		comprobar(codigo(r) == m[1] and app.paquete.trabajo.is_empty(), "%s → %s" % [m[0].ruta.get_file(), m[1]])
	var ocupado := salida.path_join("ocupado.zip")
	var f := FileAccess.open(ocupado, FileAccess.WRITE)
	f.store_string("no tocar")
	f.close()
	r = await api("exportar_paquete", {"ruta": ocupado, "formato": "proyecto"})
	comprobar(codigo(r) == "ya_existe" and FileAccess.get_file_as_string(ocupado) == "no tocar", "No pisa un archivo sin sobrescribir")
	comprobar(app.paquete.plantilla(str(a.godot)) != "", "Encuentra las plantillas de exportación del Godot configurado")

	# --- Proyecto .zip por el boton ------------------------------------------------------
	var v: int = app.contexto.historial().version
	await comando("crear_pieza", {"forma": "caja", "nombre": "SinGuardar", "posicion": [5, 0.5, 5], "tamano": [1, 1, 1]})
	var zip := salida.path_join("NivelJugable.zip")
	r = await app.exportar_jugable(salida.path_join("NivelJugable"), "proyecto")
	comprobar(r.get("ok", false) and r.resultado.guardado_antes and not app.contexto.sin_guardar(), "Botón .zip: guarda el mapa antes (como Probar)")
	r = await api("exportar_paquete", {"ruta": salida.path_join("otro.zip"), "formato": "proyecto"})
	comprobar(codigo(r) == "paquete_en_curso", "Solo un paquete a la vez")
	var e := await esperar(600.0)
	comprobar(e.estado == "terminado" and FileAccess.file_exists(zip), "Proyecto .zip terminado: " + str(e.get("mensaje", "")))
	comprobar("✓" in app.estado.text and "NivelJugable.zip" in app.estado.text, "La barra de estado lo dice: " + app.estado.text)
	print("SALIDA_ZIP=" + zip)

	# --- Ejecutable por la API -------------------------------------------------------------
	var exe := salida.path_join("NivelJugable.exe")
	r = await api("exportar_paquete", {"ruta": exe, "formato": "ejecutable"})
	comprobar(r.get("ok", false), "exportar_paquete ejecutable lanzado: " + str(r.get("errores", "")))
	e = await esperar(1800.0)
	comprobar(e.estado == "terminado" and FileAccess.file_exists(exe) and int(e.get("bytes", 0)) > 20 * 1048576, "Ejecutable terminado (%.1f MB): %s" % [float(e.get("bytes", 0)) / 1048576.0, str(e.get("mensaje", ""))])
	comprobar(not FileAccess.file_exists(exe + ".tmp"), "Sin temporales junto a la salida")
	print("SALIDA_EXE=" + exe)

	# --- Cancelar a mitad -------------------------------------------------------------------
	var cancelado := salida.path_join("Cancelado.exe")
	r = await api("exportar_paquete", {"ruta": cancelado, "formato": "ejecutable"})
	e = await esperar(600.0, ["importando", "exportando", "terminado", "error", "fallo"])
	comprobar(e.estado in ["importando", "exportando"], "Llega a importar antes de cancelar (%s)" % e.estado)
	r = await api("cancelar_paquete")
	comprobar(r.get("ok", false) and r.resultado.estado == "cancelado", "cancelar_paquete")
	await create_timer(3.0).timeout
	var hijo := int(app.paquete.trabajo.datos.get("pid_paso", 0))
	comprobar(not OS.is_process_running(int(app.paquete.trabajo.pid)) and (hijo == 0 or not OS.is_process_running(hijo)), "Cancelar cierra el proceso y su paso")
	comprobar(not FileAccess.file_exists(cancelado) and not FileAccess.file_exists(cancelado + ".tmp"), "Cancelar no deja archivo de salida")
	r = await api("cancelar_paquete")
	comprobar(codigo(r) == "sin_paquete", "Sin nada en curso: sin_paquete")

	# --- Cerrar REE con un paquete en curso lo cancela ------------------------------
	var huerfano := salida.path_join("Huerfano.zip")
	r = await api("exportar_paquete", {"ruta": huerfano, "formato": "proyecto"})
	comprobar(r.get("ok", false), "Paquete lanzado antes de cerrar")
	var pid_huerfano := int(r.get("resultado", {}).get("pid", 0))

	print("PRUEBA PAQUETE: %d comprobaciones, %d fallos" % [comprobaciones, fallos])
	root.remove_child(app)
	app.free()
	await create_timer(3.0).timeout
	comprobar(pid_huerfano > 0 and not OS.is_process_running(pid_huerfano) and not FileAccess.file_exists(huerfano), "Cerrar REE cancela el paquete en curso")
	print("PRUEBA PAQUETE (cierre): %d comprobaciones, %d fallos" % [comprobaciones, fallos])
	quit(1 if fallos else 0)
