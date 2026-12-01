@tool
extends RefCounted
const Ids := preload("res://addons/editor_nivel/nucleo/ids.gd")
const Clima := preload("res://addons/editor_nivel/juego/clima.gd")
const Musica := preload("res://addons/editor_nivel/juego/musica_capas.gd")
const Audio := preload("res://addons/editor_nivel/comandos/sonidos.gd")
const UV := preload("res://addons/editor_nivel/nucleo/desplegado_uv.gd")
const Datos := preload("res://addons/editor_nivel/piezas/datos_pieza.gd")
const Recursos := preload("res://addons/editor_nivel/comandos/recursos.gd")
const CLIMA := {"tipo":"lluvia", "tamano":[20,12,20], "cantidad":256, "velocidad":12.0, "viento":[0,0,0], "activo":true, "semilla":1}
var _s: WeakRef
var s: Object:
	get: return _s.get_ref()
func _init(servicio) -> void: _s = weakref(servicio)
func error(m: String) -> Dictionary: return {"error":{"codigo":"valor_invalido","mensaje":m}}
static func entero(v: Variant) -> bool:
	# JSON de Godot transporta tambien los enteros como float. Aceptar solo
	# valores exactos, nunca truncar decimales ni admitir booleanos.
	return (v is int or v is float) and is_finite(float(v)) and absf(float(v))<=2147483647 and float(v)==floor(float(v))

func registrar() -> void:
	var ref := {"tipo":"nodo","requerido":true}
	s.registrar("crear_clima", {"descripcion":"Crea una zona local de lluvia/nieve. campos: tipo, tamano XYZ (m), cantidad 0..2048, velocidad, viento XYZ, activo y semilla. Respeta colisiones y techos; no acumula nieve. Mover con las herramientas normales.","args":{"nombre":{"tipo":"texto","defecto":"Clima"},"posicion":{"tipo":"vector3","defecto":[0,6,0]},"campos":{"tipo":"objeto","defecto":{}}},"escribe":true},_crear_clima)
	s.registrar("configurar_clima", {"descripcion":"Cambia solo campos enviados de una zona de lluvia/nieve; un paso de deshacer.","args":{"nodo":ref,"campos":{"tipo":"objeto","requerido":true}},"escribe":true},_clima)
	s.registrar("crear_musica_capas", {"descripcion":"Crea 1..8 pistas WAV/OGG incrustadas y sincronizadas. Deben durar lo mismo y ser stems alineados desde su inicio. Todas repiten en un mismo reloj; cambiar mezcla no reinicia.","args":{"nombre":{"tipo":"texto","defecto":"Musica"},"archivos":{"tipo":"lista","requerido":true}},"escribe":true},_crear_musica)
	s.registrar("configurar_musica_capas", {"descripcion":"niveles y mezcla_evento: dB por pista (-80..0). transicion: segundos 0..30. al_inicio: booleano. Una zona de evento enlazada alterna ambas mezclas sin reiniciar.","args":{"nodo":ref,"campos":{"tipo":"objeto","requerido":true}},"escribe":true},_musica)
	s.registrar("escuchar_musica_capas", {"descripcion":"Vista previa explicita, sin historial; en autoria nunca suena sola.","args":{"nodo":ref,"accion":{"tipo":"texto","enum":["reproducir","detener","alternar"],"defecto":"reproducir"}},"en_lote":false},_escuchar)
	s.registrar("consultar_avanzados", {"descripcion":"Zonas de precipitacion y musica por capas del mapa, con ids estables y parametros."},func(_a,_tx): return _consultar())
	s.registrar("marcar_costuras_uv", {"descripcion":"Marca/quita costuras por pares de ids de vertice, no indices. No toca geometria ni UV hasta Desplegar. Un paso de deshacer.","args":{"nodo":ref,"aristas":{"tipo":"lista","requerido":true},"accion":{"tipo":"texto","enum":["anadir","quitar","reemplazar"],"defecto":"anadir"}},"escribe":true},_costuras)
	s.registrar("desplegar_uv", {"descripcion":"Abre las caras por las costuras guardadas, conserva longitudes relativas y empaqueta islas en 0..1. Rechaza ciclos incompatibles/solapes sin modificar el mapa; pide mas costuras. Hasta 512 caras planas. Un paso de deshacer.","args":{"nodo":ref,"margen":{"tipo":"numero","defecto":.05}},"escribe":true},_desplegar)
	s.registrar("consultar_desplegado_uv", {"descripcion":"Aristas con ids y costuras, caras con coordenadas UV para el visor 2D.","args":{"nodo":ref}},_consultar_uv)

func nodo(ref: Variant) -> Node: return s.indice.resolver(s.contexto.raiz(),ref)
func validar_clima(d: Dictionary) -> String:
	for k in d:
		if not CLIMA.has(k): return "Campo de clima desconocido: " + str(k)
		var v: Variant = d[k]
		match k:
			"tipo":
				if not v in ["lluvia","nieve"]: return "tipo debe ser lluvia o nieve."
			"activo":
				if not v is bool: return "activo debe ser booleano."
			"tamano", "viento":
				if not v is Array or v.size()!=3: return k+" necesita XYZ."
				for c in v:
					if not (c is int or c is float) or not is_finite(float(c)) or absf(float(c)) > 200: return k+" fuera de rango (hasta 200 m o m/s)."
					if k=="tamano" and float(c)<.1: return "El tamano minimo es 0.1 m."
			"cantidad", "semilla":
				if not entero(v): return k+" debe ser entero."
				if (k=="cantidad" and (v<0 or v>2048)) or (k=="semilla" and (v<0 or v>2147483647)): return k+" fuera de rango."
			"velocidad":
				if not (v is int or v is float) or not is_finite(float(v)) or v<.1 or v>100: return "velocidad debe estar entre 0.1 y 100 m/s."
	return ""

func aplicar_clima(n: Node, d: Dictionary, tx) -> void:
	for k in d:
		var v: Variant = Vector3(d[k][0],d[k][1],d[k][2]) if k in ["tamano","viento"] else d[k]
		if k in ["cantidad","semilla"]: v = int(v)
		if n.get(k)!=v: tx.propiedad(n,k,v)

func _crear_clima(a: Dictionary, tx) -> Dictionary:
	var r: Node = s.contexto.raiz()
	if r==null: return error("Crea o abre un mapa.")
	var e := validar_clima(a.campos)
	if e!="": return error(e)
	var n := Clima.new()
	n.name = str(a.nombre).validate_node_name() if not str(a.nombre).strip_edges().is_empty() else "Clima"
	n.set_meta(Ids.META,Ids.nuevo())
	tx.crear_nodo(r,n,r)
	tx.propiedad(n,"position",Vector3(a.posicion[0],a.posicion[1],a.posicion[2]))
	aplicar_clima(n,a.campos,tx)
	tx.anotar("creado",n,r)
	return describir(n)

func _clima(a: Dictionary, tx) -> Dictionary:
	var n := nodo(a.nodo)
	if n==null or not n.has_method("_es_clima_ree"): return error("Selecciona una zona de clima.")
	var e := validar_clima(a.campos)
	if e!="": return error(e)
	aplicar_clima(n,a.campos,tx)
	return describir(n)

func _crear_musica(a: Dictionary, tx) -> Dictionary:
	var r: Node = s.contexto.raiz()
	if r==null: return error("Crea o abre un mapa.")
	if a.archivos.is_empty() or a.archivos.size()>8: return error("Elige de una a ocho pistas.")
	var clips: Array[AudioStream] = []
	var nombres := PackedStringArray()
	var duracion := -1.0
	var cargador := Audio.new(s)
	for ruta in a.archivos:
		if not ruta is String: return error("Cada archivo necesita una ruta.")
		var clip: Variant = cargador._cargar(ruta)
		if clip is Dictionary: return clip
		# Una diferencia de una sola muestra se acumularia en cada bucle.
		if duracion>=0 and absf(clip.get_length()-duracion)>.000001: return error("Las pistas deben tener exactamente la misma duracion; exportalas alineadas desde el mismo inicio y final.")
		duracion = clip.get_length()
		clips.append(clip)
		nombres.append(ruta.get_file())
	var n := Musica.new()
	n.name = str(a.nombre).validate_node_name() if not str(a.nombre).strip_edges().is_empty() else "Musica"
	n.pistas = clips
	n.nombres = nombres
	var mezcla := PackedFloat32Array()
	for i in clips.size(): mezcla.append(-12.0 if i==0 else -80.0)
	n.niveles = mezcla
	n.mezcla_evento = mezcla.duplicate()
	n.set_meta(Ids.META,Ids.nuevo())
	tx.crear_nodo(r,n,r)
	tx.anotar("creado",n,r)
	return describir(n)

func _musica(a: Dictionary, tx) -> Dictionary:
	var n := nodo(a.nodo)
	if n==null or not n.has_method("_es_musica_ree"): return error("Selecciona musica por capas.")
	for k in a.campos:
		var v: Variant = a.campos[k]
		if k in ["niveles","mezcla_evento"]:
			if not v is Array or v.size()!=n.pistas.size(): return error("Indica un nivel por pista.")
			for db in v:
				if not (db is int or db is float) or not is_finite(float(db)) or db< -80 or db>0: return error("Volumenes entre -80 y 0 dB.")
		elif k=="transicion":
			if not (v is int or v is float) or not is_finite(float(v)) or v<0 or v>30: return error("Transicion entre 0 y 30 segundos.")
		elif k=="al_inicio":
			if not v is bool: return error("al_inicio debe ser booleano.")
		else: return error("Campo musical desconocido: "+str(k))
	for k in a.campos:
		var v: Variant = PackedFloat32Array(a.campos[k]) if k in ["niveles","mezcla_evento"] else a.campos[k]
		if n.get(k)!=v: tx.propiedad(n,k,v)
	return describir(n)

func _escuchar(a: Dictionary, _tx) -> Dictionary:
	var n := nodo(a.nodo)
	if n==null or not n.has_method("_es_musica_ree"): return error("Selecciona musica por capas.")
	if a.accion=="detener": n.detener()
	elif a.accion=="alternar": n.activar()
	else: n.reproducir()
	return describir(n)

func describir(n: Node) -> Dictionary:
	var d := {"id":Ids.leer(n),"nombre":str(n.name)}
	if n.has_method("_es_clima_ree"):
		for k in CLIMA:
			var v: Variant = n.get(k)
			d[k] = [v.x,v.y,v.z] if v is Vector3 else v
	else:
		d.merge({"nombres":Array(n.nombres),"niveles":Array(n.niveles),"mezcla_evento":Array(n.mezcla_evento),"transicion":n.transicion,"al_inicio":n.al_inicio,"duracion":n.pistas[0].get_length() if not n.pistas.is_empty() else 0})
	return d

func _consultar() -> Dictionary:
	var d := {"climas":[],"musicas":[]}
	var r: Node = s.contexto.raiz()
	if r==null: return d
	var pila: Array[Node] = [r]
	while not pila.is_empty():
		var n: Node = pila.pop_back()
		if n.has_method("_es_clima_ree"): d.climas.append(describir(n))
		if n.has_method("_es_musica_ree"): d.musicas.append(describir(n))
		pila.append_array(n.get_children().filter(func(h): return not h.has_meta(&"editor_nivel_derivado")))
	return d

func pieza(ref: Variant) -> Node:
	var n := nodo(ref)
	return n if n!=null and n.get("datos") is Datos else null

func _costuras(a: Dictionary, tx) -> Dictionary:
	var n := pieza(a.nodo)
	if n==null: return error("Selecciona una pieza editable.")
	var bordes := UV.aristas(n.datos)
	var cortes: Array = [] if a.accion=="reemplazar" else n.get_meta("ree_costuras_uv",[]).duplicate(true)
	for par in a.aristas:
		if not par is Array or par.size()!=2 or not (entero(par[0]) and entero(par[1])) or not bordes.has(UV.clave(int(par[0]),int(par[1]))): return error("La costura no corresponde a una arista existente.")
		var orden: Array = bordes[UV.clave(int(par[0]),int(par[1]))].vertices.duplicate()
		if a.accion=="quitar": cortes.erase(orden)
		elif not cortes.has(orden): cortes.append(orden)
	if cortes!=n.get_meta("ree_costuras_uv",[]): tx.meta(n,"ree_costuras_uv",cortes)
	return {"costuras":cortes}

func _desplegar(a: Dictionary, tx) -> Dictionary:
	var n := pieza(a.nodo)
	if n==null: return error("Selecciona una pieza editable.")
	if not is_finite(float(a.margen)) or a.margen<.001 or a.margen>10: return error("Margen entre 0.001 y 10 unidades locales.")
	var d: Resource = n.datos.copiar()
	var r := UV.ejecutar(d,n.get_meta("ree_costuras_uv",[]),float(a.margen))
	if r.has("error"): return error(r.error)
	tx.propiedad(n,"datos",d)
	tx.anotar("modificado",n,s.contexto.raiz())
	return r

func _consultar_uv(a: Dictionary, _tx) -> Dictionary:
	var n := pieza(a.nodo)
	if n==null: return error("Selecciona una pieza editable.")
	var d: Resource = n.datos
	var caras := []
	var mapas := {}
	for i in d.caras.size():
		var c: PackedFloat32Array = d.uv_cara(i)
		if c.is_empty(): c = Recursos.uv_base(d.normal_cara(i),d.metros_por_uv)
		mapas[i] = c
		caras.append({"id":int(d.ids_caras[i]),"uv":Array(UV.poligono(d,i,c)).map(func(v): return [v.x,v.y])})
	var bordes := UV.aristas(d).values()
	var costuras: Array = n.get_meta("ree_costuras_uv",[])
	var ady := {}
	for i in d.caras.size(): ady[i] = []
	for b in bordes:
		if b.caras.size()!=2 or costuras.has(b.vertices): continue
		var primera: int = b.caras[0]
		var j: int = b.caras[1]
		var continuo := true
		for v in b.vertices:
			if Datos.evaluar_uv(mapas[primera],d.posicion(v)).distance_to(Datos.evaluar_uv(mapas[j],d.posicion(v)))>.0001: continuo = false
		if continuo:
			ady[primera].append(j)
			ady[j].append(primera)
	var visitados := {}
	var islas := []
	for i in d.caras.size():
		if visitados.has(i): continue
		var cola := [i]
		var isla := []
		visitados[i] = true
		while not cola.is_empty():
			var f: int = cola.pop_front()
			isla.append(int(d.ids_caras[f]))
			for j in ady[f]:
				if not visitados.has(j):
					visitados[j] = true
					cola.append(j)
		islas.append(isla)
	return {"aristas":bordes,"costuras":costuras,"caras":caras,"islas":islas}
