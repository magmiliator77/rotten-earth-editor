extends SceneTree
## Boton «Probar en el juego» de REE externo: abre en ESTE proyecto (el del
## juego) un mapa guardado por la aplicacion y lo juega con el jugador real.
## La app lo lanza como proceso aparte, sin shell:
##
##   godot --path celia-godot --script res://addons/editor_nivel/probar/lanzador_ree.gd
##         -- --mapa=ABS.tscn --informe=ABS.json --lanzamiento=ID [--salir-tras=N]
##
## Nunca toca la fuente: copia el mapa a user:// con un nombre unico por
## lanzamiento. Diagnostica con la marca de autoria puesta (ninguna zona,
## aparicion ni arranque ejecuta juego mientras se revisa) y la quita justo
## antes de cambiar a la escena jugable. El informe JSON se reescribe entero
## en cada fase (preparando -> jugando -> terminado, o error) y lleva el id
## del lanzamiento, para que la app descarte informes de partidas anteriores.
##
## Vive fuera de juego/ a proposito: exportar_nivel copia esa carpeta entera
## en cada nivel exportado y esto no es codigo que un nivel necesite.

const Servicio := preload("res://addons/editor_nivel/nucleo/servicio.gd")
const Contexto := preload("res://addons/editor_nivel/nucleo/contexto_headless.gd")
const Registro := preload("res://addons/editor_nivel/nucleo/registro.gd")
const Autoria := preload("res://addons/editor_nivel/nucleo/autoria.gd")

const CARPETA := "user://editor_nivel/probar"
## Copias de lanzamientos anteriores que se conservan para poder revisarlas.
const CONSERVAR := 5
## Frames de proceso que se espera al jugador antes de dar la partida por fallida.
const ESPERA_JUGADOR := 600

var _informe := ""
var _lanzamiento := ""
var _datos := {}


func _initialize() -> void:
	_lanzar.call_deferred()


func _argumentos() -> Dictionary:
	var a := {}
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--") and "=" in arg:
			var par := arg.trim_prefix("--").split("=", true, 1)
			a[par[0]] = par[1]
	return a


## Escritura completa a un temporal y renombrado: la app sondea el archivo
## mientras se escribe y nunca debe leer un JSON a medias.
func _publicar(cambios: Dictionary) -> void:
	_datos.merge(cambios, true)
	_datos["lanzamiento"] = _lanzamiento
	_datos["pid"] = OS.get_process_id()
	if _informe == "":
		return
	var temporal := _informe + ".tmp"
	var f := FileAccess.open(temporal, FileAccess.WRITE)
	if f == null:
		push_error("REE: no se puede escribir el informe %s" % _informe)
		return
	f.store_string(JSON.stringify(_datos, "  "))
	f.close()
	if FileAccess.file_exists(_informe):
		DirAccess.remove_absolute(_informe)
	DirAccess.rename_absolute(temporal, _informe)


func _fallar(fase: String, mensaje: String) -> void:
	_publicar({"estado": "error", "fase": fase, "mensaje": mensaje})
	push_error("REE: %s (%s)" % [mensaje, fase])
	await process_frame
	quit(1)


func _lanzar() -> void:
	var a := _argumentos()
	_informe = str(a.get("informe", ""))
	_lanzamiento = str(a.get("lanzamiento", ""))
	var origen := str(a.get("mapa", ""))
	var salir_tras := int(a.get("salir-tras", "0"))
	if _informe == "" or not _informe.is_absolute_path() or _lanzamiento == "" or not _lanzamiento.is_valid_identifier():
		push_error("REE: faltan --informe absoluto y --lanzamiento valido.")
		quit(2)
		return
	_publicar({"estado": "preparando", "mapa": origen, "avisos": []})
	if not (origen.is_absolute_path() and origen.get_extension() == "tscn" and FileAccess.file_exists(origen)):
		await _fallar("mapa", "No existe el mapa guardado %s." % origen)
		return
	var carpeta := CARPETA.path_join(_lanzamiento)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(carpeta))
	_podar()
	var copia := carpeta.path_join("Mapa.tscn")
	var f := FileAccess.open(copia, FileAccess.WRITE)
	if f == null:
		await _fallar("copia", "No se pudo copiar el mapa a %s." % ProjectSettings.globalize_path(copia))
		return
	f.store_buffer(FileAccess.get_file_as_bytes(origen))
	f.close()
	var avisos := []
	# Autoria puesta: abrir el mapa no ejecuta zonas, apariciones ni arranque.
	Autoria.marcar()
	var s = Servicio.new(Contexto.new(self))
	Registro.registrar_todo(s)
	var r: Dictionary = await s.ejecutar("abrir_escena", {"ruta": copia}, "lanzador")
	if not r.ok:
		s.contexto.liberar()
		Autoria.marcar(false)
		await _fallar("abrir", "El juego no pudo abrir el mapa: %s" % _mensajes(r))
		return
	for comando in ["consultar_mecanismos", "consultar_enemigos"]:
		r = await s.ejecutar(comando, {}, "lanzador")
		if r.ok:
			for p in r.resultado.get("problemas", []):
				avisos.append(str(p.get("mensaje", p)) if p is Dictionary else str(p))
	# Solo en la copia: anade ArranqueREE si el mapa no lo trae.
	r = await s.ejecutar("preparar_arranque", {}, "lanzador")
	if not r.ok:
		s.contexto.liberar()
		Autoria.marcar(false)
		await _fallar("arranque", "No se pudo preparar el jugador: %s" % _mensajes(r))
		return
	avisos.append_array(r.get("avisos", []))
	r = await s.ejecutar("guardar", {}, "lanzador")
	s.contexto.liberar()
	s = null
	Autoria.marcar(false)
	if not r.ok:
		await _fallar("guardar", "No se pudo preparar la copia jugable: %s" % _mensajes(r))
		return
	_publicar({"estado": "preparando", "copia": ProjectSettings.globalize_path(copia), "avisos": avisos})
	var error := change_scene_to_file(copia)
	if error != OK:
		await _fallar("escena", "No se pudo cargar la copia jugable: %s" % error_string(error))
		return
	var jugador: Node3D = null
	for i in ESPERA_JUGADOR:
		await process_frame
		jugador = get_first_node_in_group("jugador") as Node3D
		if jugador != null and jugador.is_inside_tree():
			break
	if jugador == null:
		await _fallar("jugador", "El mapa se cargo pero no aparecio el jugador.")
		return
	var inicio: Node3D = current_scene.get_node_or_null("Puntos/Inicio") if current_scene != null else null
	_publicar({"estado": "jugando", "jugador": true, "escena_jugador": jugador.scene_file_path, "posicion": _vector(jugador.global_position), "inicio": _vector(inicio.global_position) if inicio != null else null})
	if salir_tras > 0:
		# Con progresion, la salida automatica (pruebas) espera a que este
		# lista (navegacion con los cierres), para poder informar de ella.
		var prog: Node = current_scene.get_node_or_null("Progresion") if current_scene != null else null
		if prog != null and prog.has_method("_es_progresion_ree"):
			var limite := Time.get_ticks_msec() + 120000
			while not (prog.lista and not prog._horneando and not prog.preparando_combate) and Time.get_ticks_msec() < limite:
				await process_frame
		for i in salir_tras:
			await physics_frame
		_publicar({"estado": "terminado", "posicion": _vector(jugador.global_position) if is_instance_valid(jugador) else null, "enemigos": _enemigos(), "progresion": _progresion()})
		await process_frame
		quit(0)


func _mensajes(r: Dictionary) -> String:
	return "; ".join(r.get("errores", []).map(func(e): return str(e.get("mensaje", e))))


func _vector(v: Vector3) -> Array:
	return [snappedf(v.x, 0.001), snappedf(v.y, 0.001), snappedf(v.z, 0.001)]


## Enemigos vivos creados por las apariciones, por codigo.
func _enemigos() -> Dictionary:
	var cuenta := {}
	if current_scene == null:
		return cuenta
	var pila: Array[Node] = [current_scene]
	while not pila.is_empty():
		var n: Node = pila.pop_back()
		if n is CharacterBody3D and not n.is_in_group("jugador") and n.get("codigo") is String:
			cuenta[n.codigo] = int(cuenta.get(n.codigo, 0)) + 1
		pila.append_array(n.get_children())
	return cuenta


## Estado de la progresion REE de la partida (vacio si el mapa no tiene).
func _progresion() -> Dictionary:
	var prog: Node = current_scene.get_node_or_null("Progresion") if current_scene != null else null
	if prog == null or not prog.has_method("_es_progresion_ree"):
		return {}
	var cerradas: int = prog.puertas.filter(func(p): return is_instance_valid(p.nodo) and p.nodo.visible).size()
	return {"lista": prog.lista, "objetos": prog.piezas.size(), "accesos": prog.accesos.size(), "entradas": prog.puertas.size(), "entradas_cerradas": cerradas, "oleadas": prog.oleadas != null, "oleada": int(prog.oleadas.oleada) if prog.oleadas != null else 0, "arma": String(prog.jugador.get("arma").datos.get("codigo", "")) if prog.jugador != null and prog.jugador.get("arma") != null else ""}


func _podar() -> void:
	var dir := DirAccess.open(CARPETA)
	if dir == null:
		return
	var lista := Array(dir.get_directories())
	lista.sort()
	while lista.size() > CONSERVAR:
		var viejo: String = CARPETA.path_join(lista.pop_front())
		if viejo.ends_with(_lanzamiento):
			continue
		for archivo in DirAccess.get_files_at(viejo):
			DirAccess.remove_absolute(viejo.path_join(archivo))
		DirAccess.remove_absolute(viejo)
