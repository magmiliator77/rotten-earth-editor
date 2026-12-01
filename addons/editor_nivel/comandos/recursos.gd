@tool
extends RefCounted
## Recursos del mapa: texturas importadas, materiales y UV por cara.
##
## La biblioteca del usuario vive en user://ree_biblioteca como datos (PNG y
## descriptores JSON), nunca como .tres: cargar un recurso de Godot escrito
## por otro podria ejecutar scripts, y en el ejecutable res:// es de solo
## lectura. Al aplicar un material al mapa se construye un StandardMaterial3D
## con su ImageTexture en memoria; al guardar, Godot lo incrusta en la escena,
## asi que el mapa no depende ni de la biblioteca ni de la imagen original.

const Ids := preload("res://addons/editor_nivel/nucleo/ids.gd")
const Piezas := preload("res://addons/editor_nivel/comandos/piezas.gd")
const Continuas := preload("res://addons/editor_nivel/nucleo/uv_continuas.gd")

const BIBLIOTECA := "user://ree_biblioteca"
const EXTENSIONES := ["png", "jpg", "jpeg", "webp"]
const MAX_BYTES := 32 * 1024 * 1024
const MAX_LADO_ORIGEN := 8192
const TRANSPARENCIAS := ["opaco", "mezcla", "recorte"]
const FILTRADOS := ["suave", "pixelado"]
const CANALES := ["r", "g", "b", "a", "gris"]
const MODOS_EMISION := ["sumar", "multiplicar"]
const TEXTURAS := {"textura": "albedo_texture", "textura_normal": "normal_texture", "textura_rugosidad": "roughness_texture", "textura_emision": "emission_texture"}
const POR_DEFECTO := {"color": [0.8, 0.8, 0.8], "textura": "", "rugosidad": 0.9, "metalico": 0.0, "transparencia": "opaco", "alfa": 1.0, "filtrado": "suave", "textura_normal": "", "fuerza_normal": 1.0, "textura_rugosidad": "", "canal_rugosidad": "r", "textura_emision": "", "color_emision": [0.0, 0.0, 0.0], "energia_emision": 1.0, "modo_emision": "sumar"}

## Las pruebas la cambian para no tocar la biblioteca real.
var carpeta := BIBLIOTECA
var _servicio: WeakRef
var s: Object:
	get: return _servicio.get_ref()


func _init(servicio) -> void:
	_servicio = weakref(servicio)


func registrar() -> void:
	var campos_material := {
		"color": {"tipo": "lista", "descripcion": "RGB 0..1. Se multiplica por la textura."},
		"textura": {"tipo": "texto", "descripcion": "Id de una textura de la biblioteca; '' quita la textura."},
		"rugosidad": {"tipo": "numero", "descripcion": "0 brillante .. 1 mate."},
		"metalico": {"tipo": "numero", "descripcion": "0 no metalico .. 1 metal."},
		"transparencia": {"tipo": "texto", "enum": TRANSPARENCIAS, "descripcion": "opaco; mezcla (cristal, usa alfa); recorte (rejillas, hojas: corta donde la textura es transparente)."},
		"alfa": {"tipo": "numero", "descripcion": "Opacidad 0..1 en mezcla."},
		"filtrado": {"tipo": "texto", "enum": FILTRADOS, "descripcion": "suave o pixelado (estilo retro)."},
		"textura_normal": {"tipo": "texto", "descripcion": "Id de mapa normal OpenGL (Y+); '' quita el relieve. No modifica la geometria ni la colision."},
		"fuerza_normal": {"tipo": "numero", "descripcion": "Intensidad del mapa normal, 0..8."},
		"textura_rugosidad": {"tipo": "texto", "descripcion": "Id de mapa de rugosidad; '' lo quita. Se multiplica por rugosidad."},
		"canal_rugosidad": {"tipo": "texto", "enum": CANALES, "descripcion": "Canal de rugosidad; permite mapas empaquetados (p. ej. G en ORM). No se invierte: blanco = mate."},
		"textura_emision": {"tipo": "texto", "descripcion": "Id de textura emisiva; '' la quita. La emision no crea luces."},
		"color_emision": {"tipo": "lista", "descripcion": "RGB 0..1. Se combina con la textura segun modo_emision."},
		"energia_emision": {"tipo": "numero", "descripcion": "Intensidad emisiva 0..16. Cero apaga la emision."},
		"modo_emision": {"tipo": "texto", "enum": MODOS_EMISION, "descripcion": "sumar: color + mapa; multiplicar: el color tine el mapa (blanco conserva sus colores)."},
	}
	var referencia := {"tipo": "objeto", "descripcion": "{nodo, cara} o {nodo, ranura}: un material ya usado en el mapa."}
	s.registrar("importar_textura", {
		"descripcion": "Importa una imagen PNG, JPG o WebP (ruta absoluta del equipo o user://; max. 32 MB y 8192 px por lado) a la biblioteca. Guarda una copia PNG: el original puede borrarse. Conserva la resolucion hasta tamano_max y avisa (reducida) si la reduce. Es una operacion de archivo: no entra en deshacer y no cambia el mapa.",
		"args": {"archivo": {"tipo": "texto", "requerido": true}, "nombre": {"tipo": "texto", "descripcion": "Por defecto, el nombre del archivo."}, "tamano_max": {"tipo": "entero", "defecto": 4096, "descripcion": "64..4096 px por lado; por encima se reduce."}, "sobrescribir": {"tipo": "booleano", "defecto": false}},
		"en_lote": false,
	}, _importar)
	var crear := {"nombre": {"tipo": "texto", "requerido": true}, "sobrescribir": {"tipo": "booleano", "defecto": false}}
	for k in campos_material:
		crear[k] = campos_material[k].merged({"defecto": POR_DEFECTO[k]})
	s.registrar("crear_material", {
		"descripcion": "Crea un material en la biblioteca: color, textura, normales OpenGL, rugosidad por canal, emision, metalico y transparencia. Se aplica con aplicar_material_recurso.",
		"args": crear,
		"en_lote": false,
	}, _crear_material)
	var config := {"material": {"tipo": "texto", "requerido": true, "descripcion": "Id del material de la biblioteca."}}
	config.merge(campos_material)
	s.registrar("configurar_material_biblioteca", {
		"descripcion": "Cambia campos de un material de la biblioteca. No altera los mapas que ya lo usan: para eso, editar_material_mapa o volver a aplicarlo.",
		"args": config,
		"en_lote": false,
	}, _configurar_biblioteca)
	s.registrar("listar_recursos", {
		"descripcion": "Texturas y materiales de la biblioteca y materiales usados en el mapa abierto (con cuantas caras los usan).",
		"args": {"buscar": {"tipo": "texto", "defecto": ""}},
	}, _listar)
	s.registrar("aplicar_material_recurso", {
		"descripcion": "Aplica a caras de una pieza (caras vacio = todas) un material de la biblioteca (material) o uno ya usado en el mapa (referencia). Sin nodo: caras seleccionadas en modo elementos o, si no hay, piezas seleccionadas. Un paso de deshacer.",
		"args": {"material": {"tipo": "texto", "descripcion": "Id de la biblioteca."}, "referencia": referencia, "nodo": {"tipo": "nodo"}, "caras": {"tipo": "lista", "defecto": []}, "alinear_contiguas": {"tipo":"booleano","defecto":false}, "esquinas": {"tipo":"booleano","defecto":false}},
		"escribe": true,
	}, _aplicar)
	var editar := {"referencia": referencia.merged({"requerido": true})}
	editar.merge(campos_material)
	editar["nombre"] = {"tipo": "texto", "descripcion": "Nombre visible del material."}
	s.registrar("editar_material_mapa", {
		"descripcion": "Cambia un material del mapa en todas las caras que lo usan (un paso de deshacer). Solo materiales estandar.",
		"args": editar,
		"escribe": true,
	}, _editar_mapa)
	s.registrar("guardar_en_biblioteca", {
		"descripcion": "Copia a la biblioteca un material del mapa (con su textura) para reutilizarlo en otros mapas.",
		"args": {"referencia": referencia.merged({"requerido": true}), "nombre": {"tipo": "texto", "requerido": true}, "sobrescribir": {"tipo": "booleano", "defecto": false}},
		"en_lote": false,
	}, _guardar_en_biblioteca)
	s.registrar("borrar_recurso", {
		"descripcion": "Borra una textura o material de la biblioteca (no se puede deshacer). Los mapas que ya lo usan no cambian: llevan su copia incrustada.",
		"args": {"tipo": {"tipo": "texto", "requerido": true, "enum": ["textura", "material"]}, "id": {"tipo": "texto", "requerido": true}, "forzar": {"tipo": "booleano", "defecto": false, "descripcion": "Borra una textura aunque la usen materiales de la biblioteca."}},
		"en_lote": false,
	}, _borrar)
	s.registrar("ajustar_uv", {
		"descripcion": "Coloca la textura en caras: escala (metros por repeticion relativa), giro en grados y desplazamiento en repeticiones. modo relativo suma a lo actual; absoluto parte de la proyeccion por defecto; ajustar estira una copia de la textura sobre cada cara; reiniciar vuelve a la proyeccion por defecto. Sin nodo: caras o piezas seleccionadas.",
		"args": {"nodo": {"tipo": "nodo"}, "caras": {"tipo": "lista", "defecto": []},
			"modo": {"tipo": "texto", "enum": ["relativo", "absoluto", "ajustar", "reiniciar"], "defecto": "relativo"},
			"escala": {"tipo": "lista", "defecto": [1.0, 1.0], "descripcion": "[x, y] > 0; 2 = textura el doble de grande."},
			"giro": {"tipo": "numero", "defecto": 0.0},
			"desplazamiento": {"tipo": "lista", "defecto": [0.0, 0.0]}},
		"escribe": true,
	}, _ajustar_uv)
	s.registrar("consultar_uv", {
		"descripcion": "Escala, giro y desplazamiento de la textura en una cara, medidos respecto a la proyeccion por defecto (los valores que acepta ajustar_uv modo absoluto).",
		"args": {"nodo": {"tipo": "nodo", "requerido": true}, "cara": {"tipo": "entero", "requerido": true}},
	}, _consultar_uv)
	s.registrar("alinear_texturas_contiguas", {"descripcion":"Alinea UV entre caras contiguas del mismo material. Conserva una cara vecina como referencia. esquinas despliega giros por el borde; los ciclos incompatibles conservan costuras. Un paso de deshacer.", "args":{"nodo":{"tipo":"nodo"},"caras":{"tipo":"lista","defecto":[]},"esquinas":{"tipo":"booleano","defecto":false}},"escribe":true}, _alinear_contiguas)


# --- utilidades -------------------------------------------------------------

func _err(codigo: String, mensaje: String) -> Dictionary:
	return {"error": {"codigo": codigo, "mensaje": mensaje}}


func _raiz() -> Node:
	return s.contexto.raiz()


func _piezas_mod():
	for m in s.modulos:
		if m.get_script() == Piezas:
			return m
	return null


static func id_de(nombre: String) -> String:
	var t := nombre.strip_edges().to_lower().replace(" ", "_")
	var salida := ""
	for c in t:
		if c in "abcdefghijklmnopqrstuvwxyz0123456789_-": salida += c
		elif c in "áàä": salida += "a"
		elif c in "éèë": salida += "e"
		elif c in "íìï": salida += "i"
		elif c in "óòö": salida += "o"
		elif c in "úùü": salida += "u"
		elif c == "ñ": salida += "n"
	return salida.left(40)


func _ruta_textura(id: String) -> String:
	return carpeta.path_join("texturas").path_join(id + ".png")


func _ruta_material(id: String) -> String:
	return carpeta.path_join("materiales").path_join(id + ".json")


func _leer_json(ruta: String) -> Variant:
	if not FileAccess.file_exists(ruta): return null
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(ruta))
	return d if d is Dictionary else null


func _escribir_json(ruta: String, d: Dictionary) -> int:
	DirAccess.make_dir_recursive_absolute(ruta.get_base_dir())
	var f := FileAccess.open(ruta, FileAccess.WRITE)
	if f == null: return FileAccess.get_open_error()
	f.store_string(JSON.stringify(d, "\t"))
	return OK


func _validar_campos(d: Dictionary) -> String:
	for clave in ["color", "color_emision"]:
		var c: Variant = d.get(clave, POR_DEFECTO[clave])
		if not (c is Array and c.size() == 3 and c.all(func(x): return (x is int or x is float) and is_finite(float(x)) and x >= 0 and x <= 1)):
			return "%s debe ser [r, g, b] con valores entre 0 y 1." % clave
	for k in ["rugosidad", "metalico", "alfa"]:
		var v: Variant = d.get(k)
		if not ((v is int or v is float) and is_finite(float(v)) and v >= 0 and v <= 1):
			return "%s debe estar entre 0 y 1." % k
	if not d.get("transparencia") in TRANSPARENCIAS: return "transparencia debe ser opaco, mezcla o recorte."
	if not d.get("filtrado") in FILTRADOS: return "filtrado debe ser suave o pixelado."
	for k in {"fuerza_normal": 8.0, "energia_emision": 16.0}:
		var v: Variant = d.get(k, POR_DEFECTO[k])
		var maximo: float = 8.0 if k == "fuerza_normal" else 16.0
		if not ((v is int or v is float) and is_finite(float(v)) and v >= 0 and v <= maximo):
			return "%s debe estar entre 0 y %s." % [k, maximo]
	if not d.get("canal_rugosidad", "r") in CANALES: return "canal_rugosidad debe ser r, g, b, a o gris."
	if not d.get("modo_emision", "sumar") in MODOS_EMISION: return "modo_emision debe ser sumar o multiplicar."
	for k in TEXTURAS:
		var t: Variant = d.get(k, "")
		if not t is String: return "%s debe ser un id de textura o ''." % k
		if t != "" and not FileAccess.file_exists(_ruta_textura(t)):
			return "No hay ninguna textura '%s' para %s en la biblioteca (importala antes)." % [t, k]
	return ""


func _cargar_imagen(ruta: String) -> Image:
	var img := Image.new()
	var bytes := FileAccess.get_file_as_bytes(ruta)
	if bytes.is_empty() or img.load_png_from_buffer(bytes) != OK:
		return null
	return img


# --- biblioteca --------------------------------------------------------------

func _importar(a: Dictionary, _tx) -> Dictionary:
	var archivo := str(a.archivo).strip_edges()
	if archivo.begins_with("res://"):
		return _err("ruta_no_permitida", "Elige una imagen del equipo; los archivos internos del programa no se importan.")
	if not (archivo.begins_with("user://") or archivo.is_absolute_path()):
		return _err("ruta_no_permitida", "La ruta de la imagen debe ser absoluta (C:/...) o user://.")
	var ext := archivo.get_extension().to_lower()
	if not ext in EXTENSIONES:
		return _err("formato_no_admitido", "Solo se importan imagenes PNG, JPG o WebP (no .%s)." % ext)
	if not FileAccess.file_exists(archivo):
		return _err("no_existe", "No se encuentra la imagen %s." % archivo)
	var f := FileAccess.open(archivo, FileAccess.READ)
	if f == null:
		return _err("no_legible", "No se pudo abrir %s (%s)." % [archivo, error_string(FileAccess.get_open_error())])
	if f.get_length() > MAX_BYTES:
		return _err("demasiado_grande", "La imagen ocupa %.1f MB; el maximo es 32 MB." % (f.get_length() / 1048576.0))
	var bytes := f.get_buffer(f.get_length())
	f.close()
	# La firma se mira antes de decodificar: un archivo renombrado se
	# rechaza con un mensaje claro y sin errores del motor en el registro.
	if not _firma_valida(bytes, ext):
		return _err("imagen_invalida", "%s no es una imagen %s valida." % [archivo.get_file(), ext.to_upper()])
	# Se decodifica desde los bytes segun la extension: Image.load_from_file
	# avisa de exportacion con rutas internas y no aporta nada aqui.
	var img := Image.new()
	var err: int = {"png": img.load_png_from_buffer, "jpg": img.load_jpg_from_buffer, "jpeg": img.load_jpg_from_buffer, "webp": img.load_webp_from_buffer}[ext].call(bytes)
	if err != OK or img.is_empty():
		return _err("imagen_invalida", "%s no es una imagen %s valida." % [archivo.get_file(), ext.to_upper()])
	if img.get_width() > MAX_LADO_ORIGEN or img.get_height() > MAX_LADO_ORIGEN:
		return _err("demasiado_grande", "La imagen mide %dx%d; el maximo es %d px por lado." % [img.get_width(), img.get_height(), MAX_LADO_ORIGEN])
	var maximo := int(a.tamano_max)
	if maximo < 64 or maximo > 4096:
		return _err("valor_invalido", "tamano_max debe estar entre 64 y 4096.")
	var nombre := str(a.get("nombre", "")).strip_edges()
	if nombre == "": nombre = archivo.get_file().get_basename()
	var id := id_de(nombre)
	if id == "":
		return _err("nombre_invalido", "El nombre debe tener letras o numeros.")
	var destino := _ruta_textura(id)
	if FileAccess.file_exists(destino) and not a.sobrescribir:
		return _err("ya_existe", "Ya hay una textura '%s'. Usa otro nombre o sobrescribir." % id)
	var original := Vector2i(img.get_width(), img.get_height())
	if img.is_compressed(): img.decompress()
	if img.get_format() != Image.FORMAT_RGBA8 and img.get_format() != Image.FORMAT_RGB8:
		img.convert(Image.FORMAT_RGBA8 if img.detect_alpha() != Image.ALPHA_NONE else Image.FORMAT_RGB8)
	var mayor := maxi(img.get_width(), img.get_height())
	if mayor > maximo:
		var k := float(maximo) / mayor
		img.resize(maxi(1, roundi(img.get_width() * k)), maxi(1, roundi(img.get_height() * k)), Image.INTERPOLATE_LANCZOS)
	DirAccess.make_dir_recursive_absolute(destino.get_base_dir())
	err = img.save_png(destino)
	if err != OK:
		return _err("guardar", "No se pudo guardar la textura: %s." % error_string(err))
	_escribir_json(destino.get_basename() + ".json", {"nombre": nombre, "origen": archivo.get_file(), "ancho": img.get_width(), "alto": img.get_height()})
	return {"id": id, "nombre": nombre, "ancho": img.get_width(), "alto": img.get_height(), "reducida": Vector2i(img.get_width(), img.get_height()) != original, "transparente": img.detect_alpha() != Image.ALPHA_NONE}


static func _firma_valida(b: PackedByteArray, ext: String) -> bool:
	if b.size() < 12: return false
	match ext:
		"png": return b.slice(0, 8) == PackedByteArray([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
		"jpg", "jpeg": return b[0] == 0xFF and b[1] == 0xD8 and b[2] == 0xFF
		"webp": return b.slice(0, 4).get_string_from_ascii() == "RIFF" and b.slice(8, 12).get_string_from_ascii() == "WEBP"
	return false


func _crear_material(a: Dictionary, _tx) -> Dictionary:
	var nombre := str(a.nombre).strip_edges()
	var id := id_de(nombre)
	if id == "":
		return _err("nombre_invalido", "El nombre debe tener letras o numeros.")
	var ruta := _ruta_material(id)
	var previo: Variant = _leer_json(ruta)
	if previo != null and not a.sobrescribir:
		return _err("ya_existe", "Ya hay un material '%s'. Usa otro nombre o sobrescribir." % id)
	var d := {"id": id, "nombre": nombre, "version": (int(previo.get("version", 0)) + 1) if previo != null else 1}
	for k in POR_DEFECTO: d[k] = a[k]
	var motivo := _validar_campos(d)
	if motivo != "": return _err("valor_invalido", motivo)
	var err := _escribir_json(ruta, d)
	if err != OK: return _err("guardar", "No se pudo guardar el material: %s." % error_string(err))
	return d


func _configurar_biblioteca(a: Dictionary, _tx) -> Dictionary:
	var d: Variant = _leer_json(_ruta_material(str(a.material)))
	if d == null:
		return _err("no_existe", "No hay ningun material '%s' en la biblioteca." % a.material)
	d = _normalizar(d)
	for k in POR_DEFECTO:
		if a.has(k): d[k] = a[k]
	var motivo := _validar_campos(d)
	if motivo != "": return _err("valor_invalido", motivo)
	d.version = int(d.get("version", 1)) + 1
	_escribir_json(_ruta_material(d.id), d)
	return d


## Descriptores de versiones anteriores o editados a mano: campos que
## falten toman su valor por defecto.
func _normalizar(d: Dictionary) -> Dictionary:
	var salida := POR_DEFECTO.duplicate(true)
	for k in d: salida[k] = d[k]
	return salida


func _texturas() -> Array:
	var lista := []
	var dir := DirAccess.open(carpeta.path_join("texturas"))
	if dir == null: return lista
	for f in dir.get_files():
		if f.get_extension() != "png": continue
		var id := f.get_basename()
		var info: Variant = _leer_json(carpeta.path_join("texturas").path_join(id + ".json"))
		var t := {"id": id, "nombre": id, "ruta": _ruta_textura(id)}
		if info != null: t.merge(info, true)
		lista.append(t)
	lista.sort_custom(func(x, y): return str(x.nombre).naturalnocasecmp_to(str(y.nombre)) < 0)
	return lista


func _materiales_biblioteca() -> Array:
	var lista := []
	var dir := DirAccess.open(carpeta.path_join("materiales"))
	if dir == null: return lista
	for f in dir.get_files():
		if f.get_extension() != "json": continue
		var d: Variant = _leer_json(carpeta.path_join("materiales").path_join(f))
		if d is Dictionary and d.has("id"): lista.append(_normalizar(d))
	lista.sort_custom(func(x, y): return str(x.nombre).naturalnocasecmp_to(str(y.nombre)) < 0)
	return lista


func _piezas_mapa() -> Array:
	var r := _raiz()
	var lista := []
	if r == null: return lista
	var pila := [r]
	while not pila.is_empty():
		var n: Node = pila.pop_back()
		if Piezas.es_pieza(n) and n.datos != null: lista.append(n)
		for h in n.get_children(): pila.append(h)
	return lista


## Materiales del mapa agrupados por instancia: [{material, usos, ref}].
func _materiales_mapa() -> Array:
	var por_id := {}
	var orden := []
	for p in _piezas_mapa():
		var d: Resource = p.datos
		for i in d.caras.size():
			var ranura: int = d.material_caras[i] if i < d.material_caras.size() else -1
			if ranura < 0 or ranura >= d.materiales.size() or d.materiales[ranura] == null: continue
			var m: Material = d.materiales[ranura]
			var k := m.get_instance_id()
			if not por_id.has(k):
				por_id[k] = {"material": m, "caras": 0, "piezas": {}, "ref": {"nodo": Ids.leer(p), "ranura": ranura}}
				orden.append(k)
			por_id[k].caras += 1
			por_id[k].piezas[p] = true
	return orden.map(func(k): return por_id[k])


static func describir_material(m: Material) -> Dictionary:
	var d := {"nombre": m.resource_name if m.resource_name != "" else str(m.get_meta("ree_material", "")), "clase": m.get_class(), "biblioteca": str(m.get_meta("ree_material", "")), "estandar": m is BaseMaterial3D}
	if m is BaseMaterial3D:
		var c: Color = m.albedo_color
		d.color = [c.r, c.g, c.b]
		d.alfa = c.a
		d.rugosidad = m.roughness
		d.metalico = m.metallic
		d.textura = m.albedo_texture != null
		d.textura_normal = m.normal_texture != null
		d.fuerza_normal = m.normal_scale if m.normal_enabled or m.normal_texture == null else 0.0
		d.textura_rugosidad = m.roughness_texture != null
		d.canal_rugosidad = CANALES[clampi(m.roughness_texture_channel, 0, 4)]
		d.textura_emision = m.emission_texture != null
		d.color_emision = [m.emission.r, m.emission.g, m.emission.b]
		d.energia_emision = m.emission_energy_multiplier if m.emission_enabled or (m.emission_texture == null and m.emission == Color.BLACK) else 0.0
		d.modo_emision = "multiplicar" if m.emission_operator == BaseMaterial3D.EMISSION_OP_MULTIPLY else "sumar"
		d.transparencia = {BaseMaterial3D.TRANSPARENCY_ALPHA: "mezcla", BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR: "recorte"}.get(m.transparency, "opaco")
		d.filtrado = "pixelado" if m.texture_filter in [BaseMaterial3D.TEXTURE_FILTER_NEAREST, BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS] else "suave"
	return d


func _listar(a: Dictionary, _tx) -> Dictionary:
	var buscar := str(a.buscar).strip_edges().to_lower()
	var coincide := func(t: String) -> bool: return buscar == "" or t.to_lower().contains(buscar)
	var mapa := []
	var n := 0
	for e in _materiales_mapa():
		n += 1
		var d := describir_material(e.material)
		if d.nombre == "": d.nombre = "Material %d" % n
		d.referencia = e.ref
		d.caras = e.caras
		d.piezas = e.piezas.size()
		if coincide.call(d.nombre): mapa.append(d)
	return {
		"carpeta": ProjectSettings.globalize_path(carpeta),
		"texturas": _texturas().filter(func(t): return coincide.call(str(t.nombre)) or coincide.call(t.id)),
		"materiales": _materiales_biblioteca().filter(func(m): return coincide.call(str(m.nombre)) or coincide.call(m.id)),
		"mapa": mapa,
	}


func _borrar(a: Dictionary, _tx) -> Dictionary:
	var id := str(a.id)
	if a.tipo == "material":
		var ruta := _ruta_material(id)
		if not FileAccess.file_exists(ruta): return _err("no_existe", "No hay ningun material '%s'." % id)
		DirAccess.remove_absolute(ruta)
		return {"borrado": id}
	var ruta := _ruta_textura(id)
	if not FileAccess.file_exists(ruta): return _err("no_existe", "No hay ninguna textura '%s'." % id)
	var usan := _materiales_biblioteca().filter(func(m): return TEXTURAS.keys().any(func(k): return m.get(k, "") == id)).map(func(m): return m.nombre)
	if not usan.is_empty() and not a.forzar:
		return _err("en_uso", "La usan estos materiales de la biblioteca: %s. Pasa forzar para borrarla igualmente." % ", ".join(usan))
	DirAccess.remove_absolute(ruta)
	DirAccess.remove_absolute(ruta.get_basename() + ".json")
	return {"borrado": id, "materiales_afectados": usan}


# --- materiales en el mapa ---------------------------------------------------

## Textura de biblioteca como ImageTexture del mapa. Si el mapa ya tiene esa
## misma imagen (mismo id y huella) se reutiliza: se incrusta una sola vez.
func _textura_mapa(id: String, normal := false) -> Variant:
	var ruta := _ruta_textura(id)
	var huella := FileAccess.get_md5(ruta)
	for e in _materiales_mapa():
		for propiedad in TEXTURAS.values():
			var t: Variant = e.material.get(propiedad)
			if t is Texture2D and t.get_meta("ree_textura", "") == id and t.get_meta("ree_huella", "") == huella and t.get_meta("ree_normal", false) == normal:
				return t
	var img := _cargar_imagen(ruta)
	if img == null:
		return _err("imagen_invalida", "La textura '%s' de la biblioteca no se puede leer." % id)
	img.generate_mipmaps(normal)
	var tex := ImageTexture.create_from_image(img)
	tex.resource_name = id
	tex.set_meta("ree_textura", id)
	tex.set_meta("ree_huella", huella)
	tex.set_meta("ree_normal", normal)
	return tex


func _aplicar_campos(m: BaseMaterial3D, d: Dictionary, cargar: Callable = Callable()) -> Variant:
	if d.has("color") or d.has("alfa"):
		var c: Array = d.get("color", [m.albedo_color.r, m.albedo_color.g, m.albedo_color.b])
		m.albedo_color = Color(c[0], c[1], c[2], float(d.get("alfa", m.albedo_color.a)))
	if d.has("rugosidad"): m.roughness = d.rugosidad
	if d.has("metalico"): m.metallic = d.metalico
	if d.has("transparencia"):
		m.transparency = {"mezcla": BaseMaterial3D.TRANSPARENCY_ALPHA, "recorte": BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR}.get(d.transparencia, BaseMaterial3D.TRANSPARENCY_DISABLED)
	if d.has("filtrado"):
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS if d.filtrado == "pixelado" else BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	for k in TEXTURAS:
		if not d.has(k): continue
		if str(d[k]) == "": m.set(TEXTURAS[k], null)
		else:
			var t: Variant = cargar.call(str(d[k]), k == "textura_normal") if cargar.is_valid() else _textura_mapa(str(d[k]), k == "textura_normal")
			if t is Dictionary: return t
			m.set(TEXTURAS[k], t)
	if d.has("textura_normal") or d.has("fuerza_normal"):
		if d.has("fuerza_normal"): m.normal_scale = d.fuerza_normal
		m.normal_enabled = m.normal_texture != null and m.normal_scale > 0.0
	if d.has("canal_rugosidad"): m.roughness_texture_channel = CANALES.find(d.canal_rugosidad)
	if d.has("color_emision"):
		var c: Array = d.color_emision
		m.emission = Color(c[0], c[1], c[2])
	if d.has("energia_emision"): m.emission_energy_multiplier = d.energia_emision
	if d.has("modo_emision"): m.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY if d.modo_emision == "multiplicar" else BaseMaterial3D.EMISSION_OP_ADD
	if d.has("color_emision") or d.has("textura_emision") or d.has("energia_emision") or d.has("modo_emision"):
		m.emission_enabled = m.emission_energy_multiplier > 0.0 and (m.emission_texture != null or m.emission != Color.BLACK)
	return null


func _material_de_biblioteca(id: String) -> Variant:
	var d: Variant = _leer_json(_ruta_material(id))
	if d == null:
		return _err("no_existe", "No hay ningun material '%s' en la biblioteca." % id)
	d = _normalizar(d)
	var motivo := _validar_campos(d)
	if motivo != "": return _err("valor_invalido", "Material '%s': %s" % [id, motivo])
	var huellas := []
	for k in TEXTURAS:
		huellas.append([k, d[k], FileAccess.get_md5(_ruta_textura(d[k])) if d[k] != "" else ""])
	var firma := JSON.stringify(huellas)
	for e in _materiales_mapa():
		var m: Material = e.material
		if m.get_meta("ree_material", "") == d.id and int(m.get_meta("ree_version", -1)) == int(d.get("version", 1)) and m.get_meta("ree_texturas_firma", "") == firma:
			return m
	var m := StandardMaterial3D.new()
	m.resource_name = str(d.nombre)
	var e: Variant = _aplicar_campos(m, d)
	if e != null: return e
	m.set_meta("ree_material", d.id)
	m.set_meta("ree_version", int(d.get("version", 1)))
	m.set_meta("ree_texturas_firma", firma)
	return m


## [[pieza, caras]] desde nodo/caras o desde la seleccion actual.
func _objetivos(a: Dictionary) -> Variant:
	var pm = _piezas_mod()
	if a.get("nodo") != null:
		var p: Variant = pm._pieza(a.nodo)
		if p is Dictionary: return p
		for c in a.caras:
			if not ((c is int or c is float) and p.datos.indice_cara(int(c)) >= 0):
				return _err("elemento_no_encontrado", "La pieza %s no tiene la cara %s." % [p.name, c])
		return [[p, a.caras.map(func(c): return int(c))]]
	var lista := []
	if s.modo_elementos.get("activo", false):
		for id in s.subseleccion:
			var caras: Array = s.subseleccion[id].caras
			var n: Node = s.indice.buscar(_raiz(), id)
			if not caras.is_empty() and Piezas.es_pieza(n): lista.append([n, caras.duplicate()])
	if lista.is_empty():
		for n in s.contexto.seleccion():
			if Piezas.es_pieza(n) and n.datos != null: lista.append([n, []])
	if lista.is_empty():
		return _err("sin_seleccion", "Selecciona una pieza o, en modo Caras, las caras a las que aplicarlo.")
	return lista


func _aplicar(a: Dictionary, tx) -> Dictionary:
	if _raiz() == null: return _err("sin_mapa", "Abre o crea un mapa primero.")
	if a.has("material") == a.has("referencia"):
		return _err("valor_invalido", "Indica material (biblioteca) o referencia (material del mapa), uno de los dos.")
	var m: Variant = _material_de_biblioteca(str(a.material)) if a.has("material") else _material_referido(a.referencia)
	if m is Dictionary: return m
	var objetivos: Variant = _objetivos(a)
	if objetivos is Dictionary: return objetivos
	var pm = _piezas_mod()
	var caras := 0
	for o in objetivos:
		var r: Dictionary = pm._editar(o[0], tx, "material", func(d): return d.asignar_material(o[1], m))
		if r.has("error"): return r
		caras += o[1].size() if not o[1].is_empty() else o[0].datos.caras.size()
	var resultado := {"material": a.get("material", describir_material(m).nombre), "piezas": objetivos.map(func(o): return Ids.leer(o[0])), "caras": caras}
	if a.get("alinear_contiguas",false):
		var alineacion := _alinear_objetivos(objetivos,tx,a.get("esquinas",false))
		if alineacion.has("error"): return alineacion
		resultado.alineacion = alineacion
	return resultado

func _alinear_contiguas(a: Dictionary,tx) -> Dictionary:
	var objetivos: Variant = _objetivos(a)
	if objetivos is Dictionary: return objetivos
	return _alinear_objetivos(objetivos,tx,a.get("esquinas",false))

func _alinear_objetivos(objetivos: Array,tx,esquinas: bool) -> Dictionary:
	var plan := Continuas.plan(_raiz(),objetivos,esquinas)
	if plan.has("error"): return plan
	for cambio in plan.cambios:
		var r: Dictionary = _piezas_mod()._editar(cambio.pieza,tx,"uv_contiguas",func(d):
			while d.uv_caras.size()<d.caras.size(): d.uv_caras.append(PackedFloat32Array())
			for id in cambio.caras: d.uv_caras[d.indice_cara(id)] = cambio.caras[id]
			return "")
		if r.has("error"): return r
	return {"caras":plan.caras,"islas":plan.islas,"costuras":plan.costuras}


func _material_referido(ref: Dictionary) -> Variant:
	var pm = _piezas_mod()
	var m: Variant = pm._material_de(ref)
	if m is Dictionary: return m
	if m == null: return _err("sin_material", "Esa cara usa el material por defecto: aplica antes uno de la biblioteca.")
	return m


func _editar_mapa(a: Dictionary, tx) -> Dictionary:
	var m: Variant = _material_referido(a.referencia)
	if m is Dictionary: return m
	if not m is BaseMaterial3D:
		return _err("no_editable", "Ese material es de tipo %s; solo se editan materiales estandar." % m.get_class())
	var campos := {}
	for k in POR_DEFECTO:
		if a.has(k): campos[k] = a[k]
	var prueba := describir_material(m)
	for k in TEXTURAS: prueba[k] = ""
	# Solo validar los campos PBR que se editan. Un material importado puede
	# tener intensidad HDR fuera del rango de los controles y debe conservarla
	# al cambiar, por ejemplo, su color base.
	for k in ["fuerza_normal", "color_emision", "energia_emision"]: prueba[k] = POR_DEFECTO[k]
	prueba.merge(campos, true)
	var motivo := _validar_campos(prueba)
	if motivo != "": return _err("valor_invalido", motivo)
	# Copia nueva: la anterior queda intacta en el historial para deshacer.
	var nuevo: BaseMaterial3D = m.duplicate()
	var e: Variant = _aplicar_campos(nuevo, campos)
	if e != null: return e
	if a.has("nombre"): nuevo.resource_name = str(a.nombre)
	# Ya no coincide con la version de la biblioteca: aplicarla de nuevo
	# debe crear su propio material, no reutilizar este.
	nuevo.remove_meta("ree_version")
	var pm = _piezas_mod()
	var piezas := 0
	for p in _piezas_mapa():
		if not m in p.datos.materiales: continue
		var r: Dictionary = pm._editar(p, tx, "material", func(d):
			for i in d.materiales.size():
				if d.materiales[i] == m: d.materiales[i] = nuevo
			return "")
		if r.has("error"): return r
		piezas += 1
	return {"material": describir_material(nuevo), "piezas": piezas}


func _guardar_en_biblioteca(a: Dictionary, _tx) -> Dictionary:
	var m: Variant = _material_referido(a.referencia)
	if m is Dictionary: return m
	if not m is BaseMaterial3D:
		return _err("no_editable", "Solo se guardan materiales estandar.")
	var nombre := str(a.nombre).strip_edges()
	var id := id_de(nombre)
	if id == "": return _err("nombre_invalido", "El nombre debe tener letras o numeros.")
	if FileAccess.file_exists(_ruta_material(id)) and not a.sobrescribir:
		return _err("ya_existe", "Ya hay un material '%s'. Usa otro nombre o sobrescribir." % id)
	var d := describir_material(m)
	var pendientes := []
	var ids := {}
	var ajenas := {}
	for otro in _materiales_biblioteca():
		if otro.id == id: continue
		for canal in TEXTURAS:
			if str(otro.get(canal, "")) != "": ajenas[str(otro[canal])] = otro.id
	for clave in TEXTURAS:
		ids[clave] = ""
		var t: Texture2D = m.get(TEXTURAS[clave])
		if t == null: continue
		var img := t.get_image()
		if img == null: return _err("textura_no_legible", "No se pudo leer %s de ese material." % clave)
		img = img.duplicate()
		if img.is_compressed(): img.decompress()
		img.clear_mipmaps()
		var textura: String = id if clave == "textura" else id + "_" + str(clave).trim_prefix("textura_")
		var ruta := _ruta_textura(textura)
		if ajenas.has(textura):
			return _err("en_uso", "La textura '%s' pertenece al material '%s'. Usa otro nombre." % [textura, ajenas[textura]])
		if FileAccess.file_exists(ruta) and not a.sobrescribir:
			return _err("ya_existe", "Ya hay una textura '%s'. Usa otro nombre o sobrescribir." % textura)
		ids[clave] = textura
		pendientes.append({"ruta": ruta, "imagen": img, "tipo": clave})
	var prueba := d.duplicate(true)
	for clave in TEXTURAS: prueba[clave] = ""
	var motivo := _validar_campos(prueba)
	if motivo != "": return _err("valor_invalido", "El material tiene valores fuera del rango de la biblioteca: " + motivo)
	# Validacion previa de imagenes y colisiones; los errores de disco se informan abajo.
	for entrada in pendientes:
		var ruta: String = entrada.ruta
		var img: Image = entrada.imagen
		DirAccess.make_dir_recursive_absolute(ruta.get_base_dir())
		var err := img.save_png(ruta)
		if err != OK: return _err("guardar", "No se pudo guardar la textura: %s." % error_string(err))
		_escribir_json(ruta.get_basename() + ".json", {"nombre": nombre if entrada.tipo == "textura" else nombre + " · " + entrada.tipo, "origen": "mapa", "ancho": img.get_width(), "alto": img.get_height()})
	var previo: Variant = _leer_json(_ruta_material(id))
	var desc := {"id": id, "nombre": nombre, "version": (int(previo.get("version", 0)) + 1) if previo != null else 1}
	for clave in POR_DEFECTO: desc[clave] = ids[clave] if ids.has(clave) else d.get(clave, POR_DEFECTO[clave])
	var err := _escribir_json(_ruta_material(id), desc)
	if err != OK: return _err("guardar", "No se pudo guardar el material: %s." % error_string(err))
	return desc


# --- UV ----------------------------------------------------------------------

## Coeficientes de la proyeccion de caja por defecto (datos_pieza._uv).
static func uv_base(n: Vector3, metros: float) -> PackedFloat32Array:
	var a := n.abs()
	var e := 1.0 / maxf(metros, 1e-3)
	if a.y >= a.x and a.y >= a.z:
		return PackedFloat32Array([e, 0, 0, 0, 0, 0, e, 0])
	if a.x >= a.z:
		return PackedFloat32Array([0, 0, e, 0, 0, -e, 0, 0])
	return PackedFloat32Array([e, 0, 0, 0, 0, -e, 0, 0])


## uv' = M uv + t sobre unos coeficientes.
static func componer(c: PackedFloat32Array, m: Transform2D, t: Vector2) -> PackedFloat32Array:
	var a := Vector4(c[0], c[1], c[2], c[3])
	var b := Vector4(c[4], c[5], c[6], c[7])
	var na := a * m.x.x + b * m.y.x
	var nb := a * m.x.y + b * m.y.y
	return PackedFloat32Array([na.x, na.y, na.z, na.w + t.x, nb.x, nb.y, nb.z, nb.w + t.y])


static func matriz(escala: Vector2, giro: float) -> Transform2D:
	# Escala de textura: 2 la hace el doble de grande, asi que divide el UV.
	return Transform2D(deg_to_rad(giro), Vector2.ZERO) * Transform2D(Vector2(1.0 / escala.x, 0), Vector2(0, 1.0 / escala.y), Vector2.ZERO)


static func _eval(c: PackedFloat32Array, p: Vector3) -> Vector2:
	return Vector2(c[0] * p.x + c[1] * p.y + c[2] * p.z + c[3], c[4] * p.x + c[5] * p.y + c[6] * p.z + c[7])


## Parametros (escala, giro, desplazamiento) que llevan de base a actual en
## el plano de la cara.
static func medir(base: PackedFloat32Array, actual: PackedFloat32Array, pts: PackedVector3Array, n: Vector3) -> Dictionary:
	var t1 := (pts[1] - pts[0]).normalized()
	var t2 := n.cross(t1).normalized()
	var p0 := pts[0]
	var jb := Transform2D(_eval(base, p0 + t1) - _eval(base, p0), _eval(base, p0 + t2) - _eval(base, p0), Vector2.ZERO)
	var jc := Transform2D(_eval(actual, p0 + t1) - _eval(actual, p0), _eval(actual, p0 + t2) - _eval(actual, p0), Vector2.ZERO)
	if absf(jb.determinant()) < 1e-9:
		return {"escala": [1.0, 1.0], "giro": 0.0, "desplazamiento": [0.0, 0.0]}
	var m := jc * jb.affine_inverse()
	var sx := m.x.length()
	var giro := rad_to_deg(atan2(m.x.y, m.x.x))
	var sy := m.y.length() * signf(m.determinant())
	var t := _eval(actual, p0) - m.basis_xform(_eval(base, p0))
	return {"escala": [1.0 / sx if sx > 1e-9 else 0.0, 1.0 / sy if absf(sy) > 1e-9 else 0.0], "giro": giro, "desplazamiento": [t.x, t.y]}


func _ajustar_uv(a: Dictionary, tx) -> Dictionary:
	var esc: Variant = a.escala
	var des: Variant = a.desplazamiento
	if not (esc is Array and esc.size() == 2 and esc.all(func(x): return (x is int or x is float) and is_finite(float(x)) and absf(float(x)) >= 0.001 and absf(float(x)) <= 1000)):
		return _err("valor_invalido", "escala debe ser [x, y] con valores entre 0,001 y 1000 (negativo voltea).")
	if not (des is Array and des.size() == 2 and des.all(func(x): return (x is int or x is float) and is_finite(float(x)))):
		return _err("valor_invalido", "desplazamiento debe ser [x, y].")
	if not is_finite(float(a.giro)): return _err("valor_invalido", "giro debe ser un numero.")
	var objetivos: Variant = _objetivos(a)
	if objetivos is Dictionary: return objetivos
	var m := matriz(Vector2(esc[0], esc[1]), float(a.giro))
	var t := Vector2(des[0], des[1])
	var pm = _piezas_mod()
	var total := 0
	for o in objetivos:
		var r: Dictionary = pm._editar(o[0], tx, "uv", func(d):
			while d.uv_caras.size() < d.caras.size(): d.uv_caras.append(PackedFloat32Array())
			var ids: Array = o[1] if not o[1].is_empty() else Array(d.ids_caras)
			for idc in ids:
				var i: int = d.indice_cara(int(idc))
				if i < 0: return "No existe la cara %s." % idc
				var base := uv_base(d.normal_cara(i), d.metros_por_uv)
				match str(a.modo):
					"reiniciar": d.uv_caras[i] = PackedFloat32Array()
					"absoluto": d.uv_caras[i] = componer(base, m, t)
					"relativo":
						var actual: PackedFloat32Array = d.uv_cara(i)
						d.uv_caras[i] = componer(base if actual.is_empty() else actual, m, t)
					"ajustar":
						var minimo := Vector2(INF, INF)
						var maximo := -minimo
						for p in d.posiciones_cara(i):
							var uv := _eval(base, p)
							minimo = minimo.min(uv)
							maximo = maximo.max(uv)
						var tam := (maximo - minimo).max(Vector2(1e-6, 1e-6))
						var k := Transform2D(Vector2(1.0 / tam.x, 0), Vector2(0, 1.0 / tam.y), Vector2.ZERO)
						d.uv_caras[i] = componer(base, k, -minimo / tam)
			total += ids.size()
			return "")
		if r.has("error"): return r
	return {"modo": a.modo, "caras": total, "piezas": objetivos.map(func(o): return Ids.leer(o[0]))}


func _consultar_uv(a: Dictionary, _tx) -> Dictionary:
	var p: Variant = _piezas_mod()._pieza(a.nodo)
	if p is Dictionary: return p
	var d: Resource = p.datos
	var i: int = d.indice_cara(int(a.cara))
	if i < 0: return _err("elemento_no_encontrado", "La pieza %s no tiene la cara %s." % [p.name, a.cara])
	var n: Vector3 = d.normal_cara(i)
	var base := uv_base(n, d.metros_por_uv)
	var actual: PackedFloat32Array = d.uv_cara(i)
	var r := medir(base, base if actual.is_empty() else actual, d.posiciones_cara(i), n)
	r.propio = not actual.is_empty()
	r.coeficientes = Array(actual if not actual.is_empty() else base)
	var ranura: int = d.material_caras[i] if i < d.material_caras.size() else -1
	r.material = describir_material(d.materiales[ranura]) if ranura >= 0 and ranura < d.materiales.size() and d.materiales[ranura] != null else null
	return r
