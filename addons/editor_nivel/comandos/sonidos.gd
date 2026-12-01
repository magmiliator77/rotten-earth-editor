@tool
extends RefCounted
const Ids := preload("res://addons/editor_nivel/nucleo/ids.gd")
const Sonido := preload("res://addons/editor_nivel/juego/sonido_ambiente.gd")
const MAX_BYTES := 32 * 1024 * 1024
const CAMPOS := ["modo", "bucle", "al_inicio", "volumen_db", "radio", "tono"]
const LIMITES := {"volumen_db":[-60,6],"radio":[.1,5000],"tono":[.25,4]}
var _servicio: WeakRef
var s: Object:
	get: return _servicio.get_ref()
func _init(servicio) -> void: _servicio = weakref(servicio)

func registrar() -> void:
	s.registrar("crear_sonido", {"descripcion": "Añade un sonido WAV u OGG Vorbis incrustado en el mapa. ambiente se oye sin posición; posicional atenúa con la distancia. En autoría solo reproduce al usar Escuchar. Un paso de deshacer.", "args": {
		"archivo": {"tipo":"texto","requerido":true}, "nombre":{"tipo":"texto","defecto":"Sonido"},
		"modo":{"tipo":"texto","enum":["ambiente","posicional"],"defecto":"posicional"},
		"posicion":{"tipo":"vector3","defecto":[0,0,0]}, "padre":{"tipo":"nodo","defecto":"."},
		"bucle":{"tipo":"booleano","defecto":true}, "al_inicio":{"tipo":"booleano","defecto":true},
		"volumen_db":{"tipo":"numero","defecto":-12.0}, "radio":{"tipo":"numero","defecto":25.0}, "tono":{"tipo":"numero","defecto":1.0}},"escribe":true}, _crear)
	s.registrar("configurar_sonido", {"descripcion":"Cambia modo, bucle, al_inicio, volumen_db (-60..6), radio (0.1..5000 m), tono (0.25..4) o archivo del sonido, sin alterar otras fuentes. Un paso de deshacer.","args":{"nodo":{"tipo":"nodo","requerido":true},"campos":{"tipo":"objeto","requerido":true}},"escribe":true},_configurar)
	s.registrar("consultar_sonidos", {"descripcion":"Fuentes de sonido con id, parámetros, posición, duración y estado de reproducción."},func(_a,_tx): return {"sonidos":_todos().map(func(n): return _describir(n))})
	s.registrar("escuchar_sonido", {"descripcion":"Reproduce o detiene una fuente en el editor, sin cambiar el mapa ni el historial.","args":{"nodo":{"tipo":"nodo","requerido":true},"accion":{"tipo":"texto","enum":["reproducir","detener"],"defecto":"reproducir"}},"en_lote":false},_escuchar)
	s.registrar("detener_sonidos", {"descripcion":"Detiene todas las vistas previas de sonidos del mapa, sin cambiar sus ajustes.","en_lote":false},func(_a,_tx):
		for n in _todos(): n.detener()
		return {"detenidos":_todos().size()})

func _err(c: String, m: String) -> Dictionary: return {"error":{"codigo":c,"mensaje":m}}

func _validar(d: Dictionary) -> String:
	for k in d:
		if not k in CAMPOS + ["archivo"]: return "Campo de sonido desconocido: " + str(k)
		var v: Variant = d[k]
		if k == "modo" and not (v is String and v in ["ambiente","posicional"]): return "modo debe ser ambiente o posicional."
		if k in ["bucle","al_inicio"] and not v is bool: return k + " debe ser booleano."
		if k == "archivo" and not v is String: return "archivo debe ser una ruta."
		if k in ["volumen_db","radio","tono"]:
			if not (v is int or v is float) or not is_finite(float(v)): return k + " debe ser un número finito."
			var limites: Array = LIMITES[k]
			if v < limites[0] or v > limites[1]: return "%s debe estar entre %s y %s." % [k,limites[0],limites[1]]
	return ""

func _cargar(ruta: String) -> Variant:
	if not (ruta.is_absolute_path() or ruta.begins_with("user://") or ruta.begins_with("res://")):
		return _err("ruta_invalida","Elige una ruta absoluta, user:// o res://.")
	if not ruta.get_extension().to_lower() in ["wav","ogg"]: return _err("formato","Admite WAV y OGG Vorbis.")
	var f := FileAccess.open(ruta,FileAccess.READ)
	if f == null: return _err("no_existe","No se puede leer " + ruta)
	if f.get_length() > MAX_BYTES or f.get_length() < 32: return _err("tamano","El sonido debe ocupar entre 32 bytes y 32 MB.")
	var bytes := f.get_buffer(f.get_length())
	f.close()
	if ruta.get_extension().to_lower() == "wav":
		if bytes.slice(0,4).get_string_from_ascii() != "RIFF" or bytes.slice(8,12).get_string_from_ascii() != "WAVE": return _err("formato","El archivo no es un WAV RIFF válido.")
		# Comprobar límites de los chunks antes de llamar al decodificador.
		var i := 12
		var formato := false
		var datos := false
		while i + 8 <= bytes.size():
			var tam := bytes.decode_u32(i+4)
			if tam > bytes.size()-i-8: return _err("formato","WAV truncado.")
			var id := bytes.slice(i,i+4).get_string_from_ascii()
			if id == "fmt ":
				if tam < 16: return _err("formato","Cabecera WAV incompleta.")
				var canales := bytes.decode_u16(i+10)
				var frecuencia := bytes.decode_u32(i+12)
				if canales not in [1,2] or frecuencia < 8000 or frecuencia > 192000: return _err("formato","WAV: usa mono/estéreo entre 8000 y 192000 Hz.")
				formato = true
			if id == "data" and tam > 0: datos = true
			i += 8 + tam + tam % 2
		if not formato or not datos: return _err("formato","WAV sin formato o muestras.")
		var wav := AudioStreamWAV.load_from_buffer(bytes)
		if wav == null or wav.get_length() <= 0: return _err("formato","No se pudo decodificar el WAV.")
		return wav
	if bytes.slice(0,4).get_string_from_ascii() != "OggS": return _err("formato","El archivo no es OGG Vorbis.")
	var inicio := 27 + int(bytes[26])
	if inicio + 7 > bytes.size() or bytes[inicio] != 1 or bytes.slice(inicio+1,inicio+7).get_string_from_ascii() != "vorbis":
		return _err("formato","El contenedor OGG debe contener Vorbis, no otro códec.")
	var ogg := AudioStreamOggVorbis.load_from_buffer(bytes)
	if ogg == null or ogg.get_length() <= 0: return _err("formato","No se pudo decodificar OGG Vorbis.")
	return ogg

func _crear(a: Dictionary, tx) -> Dictionary:
	var r: Node = s.contexto.raiz()
	if r == null: return _err("sin_escena","Crea o abre un mapa.")
	var d := {}
	for k in CAMPOS: d[k] = a[k]
	var error := _validar(d)
	if error != "": return _err("valor_invalido",error)
	var padre: Node = s.indice.resolver(r,a.padre)
	if not padre is Node3D: return _err("padre_invalido","El padre debe ser un nodo 3D del mapa.")
	var audio: Variant = _cargar(a.archivo)
	if audio is Dictionary: return audio
	var n := Sonido.new()
	n.name = str(a.nombre).validate_node_name() if str(a.nombre).strip_edges() != "" else "Sonido"
	n.audio = audio
	n.archivo_nombre = str(a.archivo).get_file()
	for k in CAMPOS: n.set(k,d[k])
	n.set_meta(Ids.META,Ids.nuevo())
	tx.crear_nodo(padre,n,r)
	var pos := Vector3(a.posicion[0],a.posicion[1],a.posicion[2])
	tx.propiedad(n,"global_position",pos)
	tx.anotar("creado",n,r)
	return _describir(n)

func _configurar(a: Dictionary, tx) -> Dictionary:
	var r: Node = s.contexto.raiz()
	var n: Node = s.indice.resolver(r,a.nodo)
	if n == null or not n.has_method("_es_sonido_ree"): return _err("no_es_sonido","Selecciona una fuente de sonido.")
	var error := _validar(a.campos)
	if error != "": return _err("valor_invalido",error)
	var clip: Variant = null
	if a.campos.has("archivo"):
		clip = _cargar(a.campos.archivo)
		if clip is Dictionary: return clip
	for k in CAMPOS:
		if a.campos.has(k) and n.get(k) != a.campos[k]: tx.propiedad(n,k,a.campos[k])
	if clip != null:
		tx.propiedad(n,"audio",clip)
		tx.propiedad(n,"archivo_nombre",str(a.campos.archivo).get_file())
	tx.anotar("modificado",n,r)
	return _describir(n)

func _todos() -> Array:
	var lista := []
	var raiz: Node = s.contexto.raiz()
	if raiz == null: return lista
	var pila: Array[Node] = [raiz]
	while not pila.is_empty():
		var n: Node = pila.pop_back()
		if n.has_method("_es_sonido_ree"): lista.append(n)
		pila.append_array(n.get_children().filter(func(h): return not h.has_meta(&"editor_nivel_derivado")))
	return lista

func _describir(n: Node) -> Dictionary:
	var d := {"id":Ids.leer(n),"nombre":str(n.name),"archivo":n.archivo_nombre,"duracion":n.audio.get_length() if n.audio != null else 0.0,"reproduciendo":n.reproduciendo(),"posicion":[n.global_position.x,n.global_position.y,n.global_position.z]}
	for k in CAMPOS: d[k] = n.get(k)
	return d

func _escuchar(a: Dictionary, _tx) -> Dictionary:
	var n: Node = s.indice.resolver(s.contexto.raiz(),a.nodo)
	if n == null or not n.has_method("_es_sonido_ree"): return _err("no_es_sonido","No existe la fuente de sonido.")
	if a.accion == "detener": n.detener()
	else: n.reproducir()
	return _describir(n)
