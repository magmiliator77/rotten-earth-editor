@tool
extends RefCounted
## R5: sacar el nivel del editor.
## - exportar_glb: la geometria visible (piezas, tambien las de mecanismos, y
##   cualquier MeshInstance3D visible, p. ej. modelos de la biblioteca) a un
##   .glb con sus transformaciones globales. Devuelve mallas, triangulos y
##   volumen para compararlos al reimportar. Todo el mapa, la seleccion o una
##   lista de nodos; lo que no viaja (luces, zonas, logica, materiales sin
##   equivalente glTF) se dice en avisos en vez de perderse en silencio.
## - exportar_nivel: un .zip con la escena guardada y su cierre de
##   dependencias (declaradas y rutas res:// escritas en scripts y recursos de
##   texto, con sus .uid y .import). Nunca la cache .godot.
##   modo "recursos": para descomprimir en un proyecto que ya tiene el juego;
##   el jugador (ArranqueREE.escena_jugador) queda fuera y declarado.
##   modo "autonomo": proyecto jugable por si solo: incluye jugador y
##   autoloads con su cierre y un project.godot reducido (solo secciones que
##   afectan al juego) que arranca en la escena.

const TEXTO := ["tscn", "tres", "gd", "gdshader", "cfg", "json", "godot"]
## Lo minimo de REE que un nivel necesita para jugarse; se anade entero
## aunque el nivel no use todo, para poder seguir editandolo en destino.
const BASE_REE := ["res://addons/editor_nivel/juego", "res://addons/editor_nivel/piezas", "res://addons/editor_nivel/nucleo/ids.gd"]
const JUGADOR := "res://escenas/JugadorPrueba.tscn"
## Secciones de project.godot que cambian como se juega. Fuera: plugins de
## editor, filesystem y demas cosas propias del proyecto de origen.
const SECCIONES := ["autoload", "input", "physics", "layer_names", "navigation", "rendering", "display", "gui", "audio", "internationalization"]

var _servicio: WeakRef
var s: Object:
	get:
		return _servicio.get_ref()


func _init(servicio) -> void:
	_servicio = weakref(servicio)


func registrar() -> void:
	s.registrar("exportar_glb", {
		"descripcion": "Exporta la geometria visible de la escena (piezas, incluidas las de mecanismos, y MeshInstance3D visibles como modelos de la biblioteca) a un .glb. Devuelve mallas, triangulos y volumen total (m3) para comprobar la reimportacion.",
		"args": {
			"ruta": {"tipo": "texto", "requerido": true, "descripcion": "res://, user:// o ruta absoluta acabada en .glb"},
			"sobrescribir": {"tipo": "booleano", "defecto": false},
			"alcance": {"tipo": "texto", "enum": ALCANCES, "defecto": "visible", "descripcion": "visible: todo lo visible del mapa. seleccion: los nodos seleccionados con sus descendientes visibles."},
			"nodos": {"tipo": "lista", "defecto": [], "descripcion": "Referencias de nodo a exportar (con sus descendientes). Si se da, manda sobre alcance."},
		},
		"en_lote": false,
	}, _exportar_glb)
	s.registrar("exportar_nivel", {
		"descripcion": "Empaqueta la escena guardada en un .zip con su cierre de dependencias y los scripts de juego de REE. modo=recursos: para descomprimir en un proyecto que ya tiene el juego (sin project.godot ni jugador). modo=autonomo: proyecto Godot 4.7 jugable tal cual, con jugador, autoloads y project.godot reducido que arranca en la escena. Rechaza cambios sin guardar y dependencias que no existen. Nunca incluye la cache .godot.",
		"args": {
			"ruta": {"tipo": "texto", "requerido": true, "descripcion": "Ruta del .zip (user:// o absoluta), fuera de res://."},
			"modo": {"tipo": "texto", "enum": ["recursos", "autonomo"], "defecto": "recursos"},
			"sobrescribir": {"tipo": "booleano", "defecto": false},
		},
		"en_lote": false,
	}, _exportar_nivel)


func _raiz() -> Node:
	return s.contexto.raiz()


func _err(codigo: String, mensaje: String) -> Dictionary:
	return {"error": {"codigo": codigo, "mensaje": mensaje}}


static func _ruta_disco(ruta: String) -> String:
	return ProjectSettings.globalize_path(ruta) if ruta.begins_with("res://") or ruta.begins_with("user://") else ruta


## Comun a las dos salidas: no pisar sin permiso ni escribir sobre una fuente.
func _comprobar_salida(ruta: String, sobrescribir: bool, extension: String) -> Dictionary:
	if not ruta.to_lower().ends_with(extension) or ruta.get_file().length() <= extension.length():
		return _err("valor_invalido", "La ruta debe acabar en %s." % extension)
	# En un ejecutable exportado res:// esta dentro del .pck: no se puede
	# escribir y el error de Godot no lo explica.
	if ruta.begins_with("res://") and OS.has_feature("template"):
		return _err("valor_invalido", "En la aplicacion res:// es de solo lectura; elige una carpeta del disco o user://.")
	var disco := _ruta_disco(ruta).simplify_path()
	var res := ProjectSettings.globalize_path("res://").simplify_path()
	if extension == ".zip" and disco.to_lower().begins_with(res.to_lower()):
		return _err("valor_invalido", "El zip no puede ir dentro del proyecto: se empaquetaria a si mismo o pisaria una fuente.")
	if FileAccess.file_exists(disco) and not sobrescribir:
		return _err("ya_existe", "Ya existe %s. Usa sobrescribir=true." % ruta)
	return {}


## Copias de decoracion pintada que caben en un .glb: cada una es un nodo.
const MAX_DECORACION_GLB := 20000
const ALCANCES := ["visible", "seleccion"]


## Lo que se ve: piezas por su malla derivada; otras MeshInstance3D tal cual.
## Las celdas de decoracion (pincel) no entran aqui: ver _decoracion.
static func _visibles(n: Node, l: Array) -> Array:
	if n is Node3D and not (n as Node3D).visible:
		return l
	if n.has_method("_es_decoracion_ree"):
		return l
	if n.has_method("_es_pieza_roca"):
		l.append([n, n.malla_derivada()])
	elif n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		l.append([n, (n as MeshInstance3D).mesh])
	for h in n.get_children():
		if not h.has_meta(&"editor_nivel_derivado"):
			_visibles(h, l)
	return l


## Volumen encerrado por los triangulos (teorema de la divergencia), con la
## transformacion aplicada. Solo tiene sentido en mallas cerradas.
static func volumen_malla(malla: Mesh, x: Transform3D) -> float:
	var v := 0.0
	for si in malla.get_surface_count():
		var arr := malla.surface_get_arrays(si)
		var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var ind: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		var n := ind.size() if not ind.is_empty() else vs.size()
		for i in range(0, n - 2, 3):
			var a := x * vs[ind[i] if not ind.is_empty() else i]
			var b := x * vs[ind[i + 1] if not ind.is_empty() else i + 1]
			var c := x * vs[ind[i + 2] if not ind.is_empty() else i + 2]
			v += a.dot(b.cross(c)) / 6.0
	return absf(v)


static func triangulos(malla: Mesh) -> int:
	var t := 0
	for si in malla.get_surface_count():
		var arr := malla.surface_get_arrays(si)
		t += (arr[Mesh.ARRAY_INDEX].size() if arr[Mesh.ARRAY_INDEX] != null else arr[Mesh.ARRAY_VERTEX].size()) / 3
	return t


func _exportar_glb(a: Dictionary, _tx) -> Dictionary:
	var raiz := _raiz()
	if raiz == null:
		return _err("sin_escena", "No hay escena abierta.")
	var ruta := str(a.ruta)
	var mal := _comprobar_salida(ruta, bool(a.sobrescribir), ".glb")
	if not mal.is_empty():
		return mal
	var raices: Variant = _raices_export(a, raiz)
	if raices is Dictionary:
		return raices
	var visibles := []
	var copias := []
	var avisos := []
	for r in raices:
		if r != raiz and r is Node3D and not (r as Node3D).is_visible_in_tree():
			avisos.append("%s está oculto: no se exporta." % r.name)
			continue
		_visibles(r, visibles)
		_decoracion(r, copias)
		_avisos_no_viajan(r, avisos)
	if copias.size() > MAX_DECORACION_GLB:
		return _err("demasiada_decoracion", "La decoracion pintada visible tiene %d copias; un .glb admite hasta %d (cada copia es un nodo). Oculta o borra capas antes de exportar." % [copias.size(), MAX_DECORACION_GLB])
	if visibles.is_empty() and copias.is_empty():
		return _err("sin_geometria", "No hay geometria visible que exportar%s." % ("" if raices.size() == 1 and raices[0] == raiz else " en lo elegido"))
	# Copia plana con transformaciones globales: no viajan scripts, areas ni
	# colisiones, solo lo que se ve.
	var tmp := Node3D.new()
	tmp.name = str(raiz.name)
	var vol := 0.0
	var tri := 0
	for par in visibles:
		var m: Mesh = par[1]
		if m == null:
			continue
		var mi := MeshInstance3D.new()
		mi.name = str(par[0].name)
		# El glb solo lleva los materiales de las superficies de la malla: los
		# de material_override o surface_override del nodo se perderian
		# (revision de Codex R5b). Se hornea el material activo en una copia.
		var visual: MeshInstance3D = par[0] if par[0] is MeshInstance3D else par[0].get("_malla")
		m = _con_materiales(m, visual)
		_avisos_materiales(m, str(par[0].name), avisos)
		if par[0] is MeshInstance3D and (par[0] as MeshInstance3D).skin != null:
			avisos.append("%s es un modelo con esqueleto: se exporta en su pose de reposo, sin huesos ni animaciones." % par[0].name)
		mi.mesh = m
		mi.transform = (par[0] as Node3D).global_transform
		tmp.add_child(mi)
		mi.owner = tmp
		vol += volumen_malla(m, mi.transform)
		tri += triangulos(m)
	# Decoracion: mallas abiertas (hojas), fuera del volumen. Comparten la
	# malla de su parte; sus materiales ya van horneados en ella.
	for c in copias:
		var mi := MeshInstance3D.new()
		mi.name = c[0]
		mi.mesh = c[1]
		mi.transform = c[2]
		tmp.add_child(mi)
		mi.owner = tmp
		tri += triangulos(c[1])
	var doc := GLTFDocument.new()
	var estado := GLTFState.new()
	var disco := _ruta_disco(ruta)
	var temporal := disco + ".tmp.glb"
	var err := doc.append_from_scene(tmp, estado)
	if err == OK:
		DirAccess.make_dir_recursive_absolute(disco.get_base_dir())
		err = doc.write_to_filesystem(estado, temporal)
	var mallas := tmp.get_child_count()
	tmp.free()
	if err == OK:
		err = _publicar(temporal, disco)
	if err != OK:
		DirAccess.remove_absolute(temporal)
		return _err("exportar", "No se pudo escribir el .glb: %s" % error_string(err))
	return {"ruta": ruta, "mallas": mallas, "triangulos": tri, "volumen": vol, "decoracion": copias.size(), "avisos": avisos}


## Nodos de los que sale la exportacion: el mapa entero, la seleccion o la
## lista dada, sin repetir los que ya cuelgan de otro elegido.
func _raices_export(a: Dictionary, raiz: Node) -> Variant:
	var nodos: Array = a.get("nodos", [])
	var elegidos := []
	if not nodos.is_empty():
		for ref in nodos:
			var n: Node = s.indice.resolver(raiz, ref)
			if n == null:
				return _err("nodo_no_encontrado", "No se encuentra el nodo %s." % JSON.stringify(ref))
			if not elegidos.has(n):
				elegidos.append(n)
	elif str(a.get("alcance", "visible")) == "seleccion":
		elegidos = s.contexto.seleccion().filter(func(n): return n == raiz or raiz.is_ancestor_of(n))
		if elegidos.is_empty():
			return _err("seleccion_vacia", "No hay nada seleccionado; selecciona piezas o modelos, o exporta todo lo visible.")
	else:
		return [raiz]
	return elegidos.filter(func(n): return not elegidos.any(func(o): return o != n and o.is_ancestor_of(n)))


## Lo que hay en el mapa y un .glb no lleva: se cuenta para avisar.
static func _avisos_no_viajan(r: Node, avisos: Array) -> void:
	var cuenta := {}
	var pila: Array[Node] = [r]
	while not pila.is_empty():
		var n: Node = pila.pop_back()
		var tipo := ""
		if n is Light3D: tipo = "luces"
		elif n.has_method("_es_zona_ree"): tipo = "zonas"
		elif n.has_method("_es_mecanismo_ree"): tipo = "mecanismos (su geometría sí, en la posición actual y sin movimiento)"
		elif n.has_method("_es_aparicion_ree"): tipo = "apariciones de enemigos"
		elif n.has_method("_es_sonido_ree"): tipo = "sonidos"
		elif n.has_method("_es_objeto_progresion_ree") or n.has_method("_es_llave_ree") or n.has_method("_es_interruptor_ree") or n.has_method("_es_acceso_ree") or n.has_method("_es_entrada_acceso_ree") or n.has_method("_es_arranque_ree"):
			tipo = "elementos de juego"
		if tipo != "":
			cuenta[tipo] = cuenta.get(tipo, 0) + 1
		if n.has_method("_es_decoracion_ree"):
			continue
		for h in n.get_children():
			if not h.has_meta(&"editor_nivel_derivado"):
				pila.append(h)
	for t in cuenta:
		avisos.append("No viaja en el .glb: %s (%d)." % [t, cuenta[t]])


## glTF solo describe materiales PBR estandar: un ShaderMaterial u otro tipo
## llega sin su aspecto. Avisar, no fallar.
static func _avisos_materiales(m: Mesh, nombre: String, avisos: Array) -> void:
	for i in m.get_surface_count():
		var mat := m.surface_get_material(i)
		if mat != null and not mat is BaseMaterial3D:
			var aviso := "%s usa %s (%s), que glTF no describe: llega sin ese aspecto." % [nombre, mat.get_class(), mat.resource_name if mat.resource_name != "" else "sin nombre"]
			if not avisos.has(aviso):
				avisos.append(aviso)


## [[nombre, malla, transformacion global], ...] de cada copia visible de
## decoracion pintada, por parte.
static func _decoracion(n: Node, l: Array) -> Array:
	if n is Node3D and not (n as Node3D).visible:
		return l
	if n.has_method("_es_decoracion_ree"):
		var xf: Transform3D = (n as Node3D).global_transform
		for i in n.numero():
			var t: Transform3D = xf * n.transformacion(i)
			for k in n.partes.size():
				var malla: Mesh = n.partes[k].get("malla")
				if malla != null:
					l.append(["%s_%d_%d" % [n.name, i, k], malla, t * (n.partes[k].get("local", Transform3D.IDENTITY) as Transform3D)])
		return l
	for h in n.get_children():
		if not h.has_meta(&"editor_nivel_derivado"):
			_decoracion(h, l)
	return l


## Copia de la malla con el material que de verdad se ve en cada superficie:
## get_active_material ya aplica la prioridad de Godot (material_override >
## surface_override > material de la malla). No toca la malla original.
static func _con_materiales(m: Mesh, visual: MeshInstance3D) -> Mesh:
	var am := ArrayMesh.new()
	for i in m.get_surface_count():
		# surface_get_primitive_type solo existe en ArrayMesh; las
		# PrimitiveMesh (BoxMesh...) son siempre triangulos.
		var tipo := (m as ArrayMesh).surface_get_primitive_type(i) if m is ArrayMesh else Mesh.PRIMITIVE_TRIANGLES
		am.add_surface_from_arrays(tipo, m.surface_get_arrays(i))
		var mat: Material = visual.get_active_material(i) if visual != null and visual.mesh != null and i < visual.mesh.get_surface_count() else null
		am.surface_set_material(i, mat if mat != null else m.surface_get_material(i))
	return am


## Rename sobre la salida final: un fallo nunca deja un archivo a medias.
## En Windows rename no pisa, asi que la salida anterior se aparta primero y
## se restaura si el rename falla; solo se borra cuando la nueva ya esta.
static func _publicar(temporal: String, final: String) -> Error:
	var apartado := final + ".anterior"
	var habia := FileAccess.file_exists(final)
	if habia:
		if FileAccess.file_exists(apartado):
			DirAccess.remove_absolute(apartado)
		var e := DirAccess.rename_absolute(final, apartado)
		if e != OK:
			return e
	var err := DirAccess.rename_absolute(temporal, final)
	if err != OK:
		if habia:
			DirAccess.rename_absolute(apartado, final)
		return err
	if habia:
		DirAccess.remove_absolute(apartado)
	return OK


## Quita "::Tipo::" y subrecursos ("ruta::id") y resuelve uid://.
static func _limpiar_ruta(p: String) -> String:
	if p.contains("::"):
		var partes := p.split("::")
		p = partes[partes.size() - 1] if partes[partes.size() - 1].begins_with("res://") or partes[partes.size() - 1].begins_with("uid://") else partes[0]
	if p.begins_with("uid://"):
		var id := ResourceUID.text_to_id(p)
		p = ResourceUID.get_id_path(id) if ResourceUID.has_id(id) else ""
	return p


## Rutas que usa un recurso: declaradas y, en los de texto, cualquier
## "res://..." escrito (load/preload por texto). Las que no existen van a
## faltan; una ruta a carpeta (carga dinamica por carpeta) trae su contenido.
static func _referencias(ruta: String, faltan: Dictionary) -> Array:
	var l := []
	for d in ResourceLoader.get_dependencies(ruta):
		var p := _limpiar_ruta(str(d))
		if p == "":
			faltan[str(d)] = ruta
		elif p.begins_with("res://"):
			if FileAccess.file_exists(p) or ResourceLoader.exists(p):
				l.append(p)
			else:
				faltan[p] = ruta
	if ruta.get_extension().to_lower() in TEXTO and FileAccess.file_exists(ruta):
		l.append_array(_rutas_en_texto(FileAccess.get_file_as_string(ruta), ruta, faltan))
	return l


static func _rutas_en_texto(texto: String, origen: String, faltan: Dictionary) -> Array:
	var l := []
	# Solo rutas entre comillas: admite espacios ("Bus stops/...") y deja
	# fuera texto suelto de comentarios.
	# El "*" es el prefijo de los autoloads en project.godot.
	var re := RegEx.create_from_string("[\"']\\*?(res://[^\"'\\n]*)[\"']")
	for m in re.search_all(texto):
		var p2 := _limpiar_ruta(m.get_string(1))
		if p2 == "":
			continue
		if FileAccess.file_exists(p2):
			l.append(p2)
		elif origen.get_extension() == "gd" and (p2.contains("%s") or p2.contains("%d")):
			# Ruta compuesta en ejecucion ("manos_%s.png" % camuflaje): entran
			# todos los archivos que encajan con el patron bajo su parte fija.
			_por_patron(p2, l)
		elif DirAccess.dir_exists_absolute(p2):
			_archivos_de_carpeta(p2, l)
		elif origen.get_extension() != "gd":
			# En scripts puede ser un prefijo para componer rutas (".../" + x):
			# solo los recursos de datos cuentan como dependencia rota.
			faltan[p2] = origen
	return l


## Archivos externos que el importador de un modelo lee por ruta relativa.
## gltf/glb: URIs de images y buffers (no data:). Si no existen o salen de
## res://, dependencia rota. fbx: nombres de imagen escritos en el binario;
## se prueba la ruta relativa y, si no, el nombre en la carpeta del modelo y
## en la de encima (donde suelen ir Texture/). Una textura que tampoco se
## encuentra en origen no es error: el modelo ya se importa sin ella aqui.
static func _externos_modelo(ruta: String, faltan: Dictionary) -> Array:
	var ext := ruta.get_extension().to_lower()
	var l := []
	if ext == "gltf" or ext == "glb":
		for uri in _uris_gltf(ruta):
			var p := resolver_relativa(ruta.get_base_dir(), uri.uri_decode())
			if p != "" and FileAccess.file_exists(p):
				l.append(p)
			else:
				faltan[p if p != "" else uri] = ruta
	elif ext == "fbx":
		var texto := FileAccess.get_file_as_bytes(ruta).get_string_from_ascii()
		var re := RegEx.create_from_string("[A-Za-z0-9_ ./\\\\:-]+\\.(?i:png|jpe?g|tga|bmp|webp|dds|tiff?)")
		var vistos := {}
		for m in re.search_all(texto):
			var nombre := m.get_string().replace("\\", "/")
			if vistos.has(nombre):
				continue
			vistos[nombre] = true
			var p := resolver_relativa(ruta.get_base_dir(), nombre)
			if p != "" and FileAccess.file_exists(p):
				l.append(p)
				continue
			for c in [ruta.get_base_dir(), ruta.get_base_dir().get_base_dir()]:
				l.append_array(_buscar_nombre(c, nombre.get_file(), 3))
	return l


## Resuelve una URI relativa contra la carpeta res:// del modelo. "../" vale
## mientras no suba por encima de res://; devuelve "" si escapa, si es
## absoluta o si trae esquema (http:, file:, C:...): no se puede empaquetar.
## Se hace por segmentos y no con simplify_path, que no dice si se salio.
static func resolver_relativa(base: String, uri: String) -> String:
	if not base.begins_with("res://") or uri.contains(":") or uri.begins_with("/") or uri.begins_with("\\"):
		return ""
	var partes: Array = Array(base.trim_prefix("res://").split("/", false))
	for seg in uri.replace("\\", "/").split("/", false):
		if seg == ".":
			continue
		if seg == "..":
			if partes.is_empty():
				return ""
			partes.pop_back()
		else:
			partes.append(seg)
	return "res://" + "/".join(partes)


static func _uris_gltf(ruta: String) -> Array:
	var json_texto := ""
	if ruta.get_extension().to_lower() == "gltf":
		json_texto = FileAccess.get_file_as_string(ruta)
	else:
		# glb: cabecera de 12 bytes y primer chunk = JSON (longitud, tipo, datos).
		var b := FileAccess.get_file_as_bytes(ruta)
		if b.size() < 20:
			return []
		json_texto = b.slice(20, 20 + b.decode_u32(12)).get_string_from_utf8()
	var datos = JSON.parse_string(json_texto)
	var l := []
	if datos is Dictionary:
		for clave in ["images", "buffers"]:
			for e in datos.get(clave, []):
				if e is Dictionary and e.has("uri") and not str(e.uri).begins_with("data:"):
					l.append(str(e.uri))
	return l


static func _buscar_nombre(c: String, nombre: String, hondura: int) -> Array:
	var l := []
	var d := DirAccess.open(c)
	if d == null or hondura < 0:
		return l
	if d.file_exists(nombre):
		l.append(c.path_join(nombre))
	for sub in d.get_directories():
		l.append_array(_buscar_nombre(c.path_join(sub), nombre, hondura - 1))
	return l


## Solo patrones que varian en el nombre de archivo dentro de una carpeta
## fija ("personaje/manos_%s.png"). Si la parte variable es una carpeta
## ("exterior/%s/%s.gltf", "kuptchi/%s/%s.fbx") el patron abarca catalogos
## enteros cuyo cierre llega a 1,5 GB: esos se dejan fuera y, si el nivel los
## usa, faltan en destino (limite documentado en el README).
static func _por_patron(patron: String, l: Array) -> void:
	var carpeta := patron.get_base_dir()
	if carpeta.contains("%") or carpeta == "res:" or not DirAccess.dir_exists_absolute(carpeta):
		return
	var re := RegEx.create_from_string("^" + _escapar(patron.get_file()).replace("%s", "[^/]*").replace("%d", "[0-9]+") + "$")
	var d := DirAccess.open(carpeta)
	for f in d.get_files():
		if not f.ends_with(".import") and not f.ends_with(".uid") and re.search(f) != null:
			l.append(carpeta.path_join(f))


static func _escapar(t: String) -> String:
	var r := ""
	for ch in t:
		r += ("\\" + ch) if ch in ".+*?^$()[]{}|\\" else ch
	return r


static func _archivos_de_carpeta(c: String, l: Array) -> void:
	var d := DirAccess.open(c)
	if d == null:
		return
	for f in d.get_files():
		if not f.ends_with(".uid") and not f.ends_with(".import"):
			l.append(c.path_join(f))
	for sub in d.get_directories():
		_archivos_de_carpeta(c.path_join(sub), l)


static func _proyecto_reducido(escena: String) -> String:
	var origen := FileAccess.get_file_as_string("res://project.godot")
	var salida := "; Generado por REE exportar_nivel (modo autonomo).\nconfig_version=5\n\n[application]\n\nconfig/name=\"Nivel REE\"\nrun/main_scene=\"%s\"\nconfig/features=PackedStringArray(\"4.7\")\n" % escena
	var seccion := ""
	for linea in origen.split("\n"):
		var l := linea.strip_edges()
		if l.begins_with("[") and l.ends_with("]"):
			seccion = l.substr(1, l.length() - 2)
			if seccion in SECCIONES:
				salida += "\n" + l + "\n"
			continue
		if seccion in SECCIONES:
			salida += linea + "\n"
	return salida


func _exportar_nivel(a: Dictionary, _tx) -> Dictionary:
	var raiz := _raiz()
	if raiz == null:
		return _err("sin_escena", "No hay escena abierta.")
	var escena: String = s.contexto.ruta_escena()
	if escena == "" or not FileAccess.file_exists(escena):
		return _err("sin_guardar", "Guarda la escena antes de exportarla.")
	# Se empaqueta el archivo, no la escena en memoria: con cambios sin
	# guardar el zip tendria un nivel distinto del que se ve.
	if s.contexto.sin_guardar():
		return _err("sin_guardar", "La escena tiene cambios sin guardar; guarda antes de exportar.")
	var ruta := str(a.ruta)
	var mal := _comprobar_salida(ruta, bool(a.sobrescribir), ".zip")
	if not mal.is_empty():
		return mal
	var autonomo := str(a.modo) == "autonomo"
	var destino_escena := escena.trim_prefix("res://") if escena.begins_with("res://") else "niveles/" + escena.get_file()
	var frontera := {}
	var proyecto := ""
	var faltan := {}
	var pendientes: Array = [escena]
	if autonomo:
		# Con la ruta de origen para el cierre; al escribirlo se cambia por la
		# de destino dentro del zip.
		proyecto = _proyecto_reducido(escena)
		pendientes.append_array(_rutas_en_texto(proyecto, "project.godot", faltan))
		for n in _todos(raiz):
			if n.has_method("_es_arranque_ree"):
				pendientes.append(str(n.escena_jugador))
	else:
		for n in _todos(raiz):
			if n.has_method("_es_arranque_ree"):
				frontera[str(n.escena_jugador)] = true
		frontera[JUGADOR] = true
	for b in BASE_REE:
		if DirAccess.dir_exists_absolute(b):
			_archivos_de_carpeta(b, pendientes)
		else:
			pendientes.append(b)
	var incluidos := {}
	var excluidos := {}
	while not pendientes.is_empty():
		var r: String = pendientes.pop_back()
		if incluidos.has(r) or r == "res://project.godot":
			continue
		if frontera.has(r):
			excluidos[r] = true
			continue
		if not FileAccess.file_exists(r):
			faltan[r] = "?"
			continue
		incluidos[r] = true
		pendientes.append_array(_referencias(r, faltan))
		# Los importadores de modelos leen texturas y buffers por ruta relativa
		# y no los declaran como dependencia res://. Se resuelven uno a uno:
		# copiar la carpeta del modelo no basta (../texturas) y en la raiz de
		# modelos/ arrastraria gigas.
		pendientes.append_array(_externos_modelo(r, faltan))
	for f in faltan.keys():
		if incluidos.has(f) or frontera.has(f):
			faltan.erase(f)
	if not faltan.is_empty():
		return _err("dependencias_rotas", "Referencias a archivos que no existen: %s" % JSON.stringify(faltan))
	var disco := _ruta_disco(ruta)
	var temporal := disco + ".tmp"
	DirAccess.make_dir_recursive_absolute(disco.get_base_dir())
	var zip := ZIPPacker.new()
	var err := zip.open(temporal)
	if err != OK:
		return _err("exportar", "No se pudo crear el zip: %s" % error_string(err))
	var lista := []
	var entradas := []
	for r in incluidos:
		var dentro: String = destino_escena if r == escena else r.trim_prefix("res://")
		for extra in ["", ".uid", ".import"]:
			if extra != "" and not FileAccess.file_exists(r + extra):
				continue
			entradas.append([dentro + extra, FileAccess.get_file_as_bytes(r + extra)])
	if autonomo:
		var principal := 'run/main_scene="%s"'
		entradas.append(["project.godot", proyecto.replace(principal % escena, principal % ("res://" + destino_escena)).to_utf8_buffer()])
	var leeme := "Nivel exportado con REE (Rotten Earth Editor), modo %s.\nEscena: res://%s\nGodot 4.7. " % [a.modo, destino_escena]
	leeme += "Abre la carpeta como proyecto: arranca en el nivel.\n" if autonomo else "Descomprime en la raiz de un proyecto con el juego e importa.\n"
	if not excluidos.is_empty():
		leeme += "No incluido (debe existir en el proyecto destino para jugar con el jugador real): %s\n" % ", ".join(excluidos.keys())
	entradas.append(["LEEME_REE.txt", leeme.to_utf8_buffer()])
	for e in entradas:
		err = zip.start_file(e[0])
		if err == OK:
			err = zip.write_file(e[1])
		if err == OK:
			err = zip.close_file()
		if err != OK:
			break
		lista.append(e[0])
	var err_cierre := zip.close()
	if err == OK:
		err = err_cierre
	if err == OK:
		err = _publicar(temporal, disco)
	if err != OK:
		DirAccess.remove_absolute(temporal)
		return _err("exportar", "No se pudo escribir el zip: %s" % error_string(err))
	lista.sort()
	return {"ruta": ruta, "modo": str(a.modo), "escena": "res://" + destino_escena, "archivos": lista.size(), "lista": lista, "excluidos": excluidos.keys()}


static func _todos(n: Node) -> Array:
	var l := [n]
	for h in n.get_children():
		l.append_array(_todos(h))
	return l
