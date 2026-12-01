@tool
extends RefCounted
## Comandos de geometria editable (H1-H3): piezas con vertices y caras,
## importacion de .glb y conversion de mallas existentes.
##
## Todos siguen el mismo patron: copiar los datos de la pieza, editar la
## copia, validar la topologia y, solo si es valida, asignarla con la
## transaccion. Un fallo nunca deja la pieza a medias y deshacer devuelve el
## recurso anterior intacto.

const Ids := preload("res://addons/editor_nivel/nucleo/ids.gd")
const Valores := preload("res://addons/editor_nivel/nucleo/valores.gd")
const DatosPieza := preload("res://addons/editor_nivel/piezas/datos_pieza.gd")
const PiezaRoca := preload("res://addons/editor_nivel/piezas/pieza_roca.gd")
const Convertir := preload("res://addons/editor_nivel/piezas/convertir.gd")

const ETAPAS := ["blockout", "simple", "detallada"]

var _servicio: WeakRef
var s: Object:
	get:
		return _servicio.get_ref()


func _init(servicio) -> void:
	_servicio = weakref(servicio)


func registrar() -> void:
	var ref := {"tipo": "nodo", "descripcion": "Pieza: id estable o ruta."}
	var ids := {"tipo": "lista", "defecto": [], "descripcion": "Ids enteros (ver consultar_pieza)."}
	var espacio := {"tipo": "texto", "defecto": "local", "enum": ["local", "global"], "descripcion": "Espacio de posiciones y desplazamientos."}

	s.registrar("crear_pieza", {
		"descripcion": "Crea una PiezaRoca (volumen cerrado editable por vertices y caras). Formas: caja, rampa (sube hacia -Z), prisma de n lados y poligono (perfil XZ extruido en altura).",
		"args": {
			"forma": {"tipo": "texto", "requerido": true, "enum": ["caja", "rampa", "prisma", "poligono"]},
			"padre": {"tipo": "nodo", "defecto": "."},
			"nombre": {"tipo": "texto", "defecto": ""},
			"posicion": {"tipo": "vector3", "defecto": [0, 0, 0]},
			"rotacion_grados": {"tipo": "vector3", "defecto": [0, 0, 0]},
			"tamano": {"tipo": "vector3", "defecto": [2, 2, 2], "descripcion": "Caja y rampa: ancho X, alto Y, fondo Z."},
			"lados": {"tipo": "entero", "defecto": 6},
			"radio": {"tipo": "numero", "defecto": 1.0},
			"altura": {"tipo": "numero", "defecto": 2.0},
			"puntos": {"tipo": "lista", "defecto": [], "descripcion": "Poligono: [[x, z], ...], al menos 3, sin cruces."},
			"etapa": {"tipo": "texto", "defecto": "blockout", "enum": ETAPAS},
			"material": {"descripcion": "Recurso: 'res://...' o {nuevo: StandardMaterial3D, propiedades}."},
			"colision": {"tipo": "booleano", "defecto": true},
		},
		"escribe": true,
	}, _crear_pieza)

	s.registrar("consultar_pieza", {
		"descripcion": "Topologia de una pieza: vertices {id, pos}, caras {id, vertices, normal, centro, area, material}, volumen, validez y colision derivada.",
		"args": {"nodo": ref.merged({"requerido": true}), "espacio": espacio, "detalle": {"tipo": "booleano", "defecto": true}},
	}, _consultar_pieza)

	s.registrar("mover_vertices", {
		"descripcion": "Desplaza vertices (desplazamiento comun) o los coloca en posiciones concretas {id: [x,y,z]}. Rechaza el cambio si la pieza deja de cerrar volumen.",
		"args": {
			"nodo": ref.merged({"requerido": true}),
			"vertices": ids,
			"desplazamiento": {"tipo": "vector3"},
			"posiciones": {"tipo": "objeto", "defecto": {}},
			"espacio": espacio,
		},
		"escribe": true,
	}, _mover_vertices)

	s.registrar("mover_caras", {
		"descripcion": "Desplaza caras: a lo largo de su normal (distancia) o con un vector comun (desplazamiento). Los vertices compartidos se mueven una sola vez.",
		"args": {
			"nodo": ref.merged({"requerido": true}),
			"caras": ids.merged({"requerido": true}),
			"distancia": {"tipo": "numero"},
			"desplazamiento": {"tipo": "vector3"},
			"espacio": espacio,
		},
		"escribe": true,
	}, _mover_caras)

	s.registrar("extruir_caras", {
		"descripcion": "Extruye cada cara a lo largo de su normal y cose las caras laterales nuevas. Devuelve sus ids.",
		"args": {"nodo": ref.merged({"requerido": true}), "caras": ids.merged({"requerido": true}), "distancia": {"tipo": "numero", "requerido": true}},
		"escribe": true,
	}, _extruir_caras)

	s.registrar("soldar_vertices", {
		"descripcion": "Une varios vertices en uno (el primero, en el centroide). Quita las caras que se quedan sin area.",
		"args": {"nodo": ref.merged({"requerido": true}), "vertices": ids.merged({"requerido": true})},
		"escribe": true,
	}, _soldar)

	s.registrar("subdividir_arista", {
		"descripcion": "Corta la arista a-b insertando un vertice (t=0.5 en el centro) en las dos caras que la comparten.",
		"args": {"nodo": ref.merged({"requerido": true}), "a": {"tipo": "entero", "requerido": true}, "b": {"tipo": "entero", "requerido": true}, "t": {"tipo": "numero", "defecto": 0.5}},
		"escribe": true,
	}, _subdividir)

	s.registrar("dividir_cara", {
		"descripcion": "Corta una cara en dos por la diagonal entre dos de sus vertices no vecinos.",
		"args": {"nodo": ref.merged({"requerido": true}), "cara": {"tipo": "entero", "requerido": true}, "a": {"tipo": "entero", "requerido": true}, "b": {"tipo": "entero", "requerido": true}},
		"escribe": true,
	}, _dividir)

	s.registrar("asignar_material", {
		"descripcion": "Material de un conjunto de caras (vacio = todas). null vuelve al material por defecto.",
		"args": {"nodo": ref.merged({"requerido": true}), "caras": ids, "material": {"descripcion": "'res://...' o {nuevo: StandardMaterial3D, propiedades}."},
			"copiar_de": {"tipo": "objeto", "descripcion": "{nodo, cara} o {nodo, ranura}: reutiliza el material de esa cara o ranura de una pieza del mapa (los del nivel 1 van incrustados y no tienen ruta res://). Excluye 'material'."}},
		"escribe": true,
	}, _asignar_material)

	s.registrar("fijar_etapa", {
		"descripcion": "Etapa de acabado de una o varias piezas: blockout, simple o detallada.",
		"args": {"nodos": {"tipo": "lista", "requerido": true}, "etapa": {"tipo": "texto", "requerido": true, "enum": ETAPAS}},
		"escribe": true,
	}, _fijar_etapa)

	s.registrar("configurar_colision", {
		"descripcion": "Colision derivada de una o varias piezas: activa, modo (auto: convexa si la pieza lo es; malla: todas las caras por las dos caras; sin_verticales: como malla sin caras casi verticales, la de suelos y enlaces del nivel 1) y capa (bits 1-32; el nivel 1 usa 5 = capas 1 y 3 y 4 = solo capa 3 para techos). Se puede deshacer.",
		"args": {
			"nodos": {"tipo": "lista", "requerido": true},
			"activa": {"tipo": "booleano"},
			"modo": {"tipo": "texto", "enum": ["auto", "malla", "sin_verticales"]},
			"capa": {"tipo": "entero", "descripcion": "Mascara de capas, de 1 a 2^32-1."},
		},
		"escribe": true,
	}, _configurar_colision)

	s.registrar("seleccionar_elementos", {
		"descripcion": "Selecciona vertices y caras de una pieza (lo mismo que hacer clic en el visor en modo elementos). Con anadir=true (Mayus+clic) la seleccion puede abarcar varias piezas; el ultimo vertice elegido es el activo (destino de encajar_piezas). Listas vacias sin anadir = deseleccionar.",
		"args": {"nodo": ref.merged({"requerido": true}), "vertices": ids, "caras": ids, "anadir": {"tipo": "booleano", "defecto": false}},
		"en_lote": false,
	}, _seleccionar_elementos)

	s.registrar("modo_elementos", {
		"descripcion": "Activa o desactiva el modo elementos (clic en el visor elige caras o vertices de la pieza seleccionada). Sin argumentos devuelve el estado.",
		"args": {"activo": {"tipo": "booleano"}, "elige": {"tipo": "texto", "enum": ["caras", "vertices"]}},
		"en_lote": false,
	}, _modo_elementos)

	s.registrar("convertir_a_pieza", {
		"descripcion": "Sustituye un MeshInstance3D o CSG por una PiezaRoca equivalente (mismo nombre, id, padre y transformacion).",
		"args": {"nodo": ref.merged({"requerido": true}), "etapa": {"tipo": "texto", "defecto": "blockout", "enum": ETAPAS}},
		"escribe": true,
	}, _convertir_a_pieza)

	s.registrar("importar_glb", {
		"descripcion": "Importa un .glb/.gltf: cada malla pasa a PiezaRoca editable con volumen cerrado (modo piezas) o se instancia tal cual como referencia visual (modo instancia). Filtros por nombre (regex) y por region XZ del centro de cada pieza. Lee el archivo fuente sin modificarlo. Una malla que no cierra volumen se rechaza; con estricto=true (por defecto) entonces no se importa nada.",
		"args": {
			"ruta": {"tipo": "texto", "requerido": true, "descripcion": "res://....glb"},
			"padre": {"tipo": "nodo", "defecto": "."},
			"nombre": {"tipo": "texto", "defecto": "", "descripcion": "Nombre del grupo creado (por defecto, el del archivo)."},
			"modo": {"tipo": "texto", "defecto": "piezas", "enum": ["piezas", "instancia"]},
			"filtro_nombre": {"tipo": "texto", "defecto": "", "descripcion": "Expresion regular sobre el nombre del nodo."},
			"region": {"tipo": "objeto", "descripcion": "{min: [x, z], max: [x, z]} en coordenadas globales del archivo."},
			"etapa": {"tipo": "texto", "defecto": "blockout", "enum": ETAPAS},
			"colision": {"tipo": "booleano", "defecto": true},
			"capa_colision": {"tipo": "entero", "defecto": 5},
			"metros_por_uv": {"tipo": "numero", "defecto": 2.0, "descripcion": "Escala de la proyeccion de caja para las caras que no traen UV de la fuente o se creen al editar (o todas si conservar_uv es falso)."},
			"conservar_uv": {"tipo": "booleano", "defecto": false, "descripcion": "Guarda el UV de la fuente en cada cara. Usarlo con fuentes de UV coherentes por plano (mapas de Blender); con UV por triangulo impide fundir caras coplanares."},
			"limite": {"tipo": "entero", "defecto": 400, "descripcion": "Maximo de piezas, para no bloquear el editor por error."},
			"estricto": {"tipo": "booleano", "defecto": true, "descripcion": "true: si alguna malla se rechaza, no se importa ninguna. false: se importan las validas y se listan las rechazadas."},
			"pivote_base": {"tipo": "booleano", "defecto": false, "descripcion": "Situa el origen del grupo en el centro de su base para colocarlo sobre el suelo. false conserva las coordenadas de la fuente."},
		},
		"escribe": true,
	}, _importar_glb)


# --- utilidades -------------------------------------------------------------

func _raiz() -> Node:
	return s.contexto.raiz()


func _modo_elementos(a: Dictionary, _tx) -> Dictionary:
	if a.get("activo") != null:
		s.modo_elementos.activo = bool(a.activo)
	if a.get("elige") != null:
		s.modo_elementos.elige = str(a.elige)
	return s.modo_elementos.duplicate()


func _err(codigo: String, mensaje: String, extra: Dictionary = {}) -> Dictionary:
	var e := {"codigo": codigo, "mensaje": mensaje}
	e.merge(extra)
	return {"error": e}


static func es_pieza(n: Node) -> bool:
	return n != null and n.has_method("_es_pieza_roca")


func _pieza(ref: Variant) -> Variant:
	var n: Node = s.indice.resolver(_raiz(), ref)
	if n == null:
		return _err("nodo_no_encontrado", "No hay nodo para la referencia %s." % JSON.stringify(ref), {"referencia": ref})
	if not es_pieza(n):
		return _err("no_es_pieza", "%s es %s, no una PiezaRoca. Usa convertir_a_pieza." % [n.name, n.get_class()])
	if n.datos == null:
		return _err("sin_datos", "La pieza %s no tiene datos." % n.name)
	return n


func _enteros(lista: Array, nombre: String) -> Variant:
	var salida := []
	for e in lista:
		if not ((e is int or e is float) and float(e) == floor(float(e))):
			return _err("tipo_incorrecto", "'%s' debe ser una lista de ids enteros." % nombre, {"argumento": nombre})
		salida.append(int(e))
	return salida


## Aplica `editar` sobre una copia de los datos y, si la topologia resultante
## es valida, la asigna. editar(copia) -> Dictionary (puede traer "error").
func _editar(pieza: Node, tx, nombre_cambio: String, editar: Callable) -> Dictionary:
	var copia: Resource = pieza.datos.copiar()
	var extra: Variant = editar.call(copia)
	if extra is String:
		extra = {"error": extra} if extra != "" else {}
	if extra.has("error"):
		return _err("edicion_invalida", str(extra.error))
	var v: Dictionary = copia.validar()
	if not v.errores.is_empty():
		return _err("topologia_invalida", "El resultado no es una pieza valida: %s" % v.errores[0].mensaje, {"detalles": v.errores})
	tx.propiedad(pieza, "datos", copia)
	tx.anotar("modificado", pieza, _raiz(), {"campo": nombre_cambio})
	var r := _resumen(pieza)
	r.merge(extra)
	if not v.avisos.is_empty():
		r["_avisos"] = v.avisos.map(func(a): return a.mensaje)
	return r


func _resumen(pieza: Node) -> Dictionary:
	var d: Resource = pieza.datos
	var forma: Shape3D = pieza.forma_derivada()
	return {
		"id": Ids.leer(pieza),
		"nombre": str(pieza.name),
		"ruta": Ids.ruta(pieza, _raiz()),
		"etapa": d.etapa,
		"num_vertices": d.vertices.size(),
		"num_caras": d.caras.size(),
		"volumen": d.volumen(),
		"colision": forma.get_class() if forma != null else "",
	}


## Desplazamiento en el espacio local de la pieza.
func _local_delta(pieza: Node3D, v: Variant, espacio: String) -> Vector3:
	var d := Valores.vector3(v)
	if espacio == "global":
		return pieza.global_transform.basis.inverse() * d
	return d


func _local_punto(pieza: Node3D, v: Variant, espacio: String) -> Vector3:
	var p := Valores.vector3(v)
	if espacio == "global":
		return pieza.global_transform.affine_inverse() * p
	return p


func _nueva_pieza(nombre: String, datos: Resource, colision: bool) -> Node3D:
	var p: Node3D = PiezaRoca.new()
	p.name = nombre
	p.colision = colision
	p.datos = datos
	p.set_meta(Ids.META, Ids.nuevo())
	return p


# --- manejadores -------------------------------------------------------------

func _crear_pieza(a: Dictionary, tx) -> Dictionary:
	var padre: Node = s.indice.resolver(_raiz(), a.padre)
	if padre == null:
		return _err("nodo_no_encontrado", "No hay padre %s." % JSON.stringify(a.padre))
	var datos: Resource
	var tam := Valores.vector3(a.tamano)
	match str(a.forma):
		"caja", "rampa":
			if tam.x <= 0 or tam.y <= 0 or tam.z <= 0:
				return _err("valor_invalido", "tamano debe ser positivo en los tres ejes.")
			datos = DatosPieza.caja(DatosPieza, tam) if a.forma == "caja" else DatosPieza.rampa(DatosPieza, tam)
		"prisma":
			if int(a.lados) < 3 or int(a.lados) > 64 or float(a.radio) <= 0 or float(a.altura) <= 0:
				return _err("valor_invalido", "prisma: lados entre 3 y 64, radio y altura positivos.")
			datos = DatosPieza.prisma(DatosPieza, int(a.lados), float(a.radio), float(a.altura))
		"poligono":
			var pts := PackedVector2Array()
			for p in a.puntos:
				if not (p is Array) or p.size() != 2 or not (p[0] is float or p[0] is int) or not (p[1] is float or p[1] is int):
					return _err("valor_invalido", "puntos debe ser [[x, z], ...].")
				pts.append(Vector2(float(p[0]), float(p[1])))
			if pts.size() < 3 or float(a.altura) <= 0:
				return _err("valor_invalido", "poligono: al menos 3 puntos y altura positiva.")
			if Geometry2D.triangulate_polygon(pts).is_empty():
				return _err("valor_invalido", "El poligono se corta a si mismo o es degenerado.")
			datos = DatosPieza.prisma_desde_poligono(DatosPieza, pts, 0.0, float(a.altura))
	datos.etapa = str(a.etapa)
	if a.get("material") != null:
		var motivo := Valores.validar_json(a.material, TYPE_OBJECT)
		if motivo != "":
			return _err("valor_invalido", "material: " + motivo)
		var m: Variant = Valores.desde_json(a.material, TYPE_OBJECT)
		if not (m is Material):
			return _err("valor_invalido", "material no es un Material.")
		datos.asignar_material([], m)
	var v: Dictionary = datos.validar()
	if not v.errores.is_empty():
		return _err("topologia_invalida", v.errores[0].mensaje, {"detalles": v.errores})
	var nombre := str(a.nombre) if str(a.nombre) != "" else "Pieza_" + str(a.forma).capitalize()
	var p := _nueva_pieza(nombre, datos, bool(a.colision))
	p.position = Valores.vector3(a.posicion)
	p.rotation_degrees = Valores.vector3(a.rotacion_grados)
	tx.crear_nodo(padre, p, _raiz())
	tx.anotar("creado", p, _raiz())
	return _resumen(p)


func _consultar_pieza(a: Dictionary, _tx) -> Dictionary:
	var p: Variant = _pieza(a.nodo)
	if p is Dictionary:
		return p
	var base: Transform3D = p.global_transform if str(a.espacio) == "global" and p.is_inside_tree() else Transform3D.IDENTITY
	var r := _resumen(p)
	r.merge(p.datos.describir(base, bool(a.detalle)))
	r["espacio"] = a.espacio
	var forma: Shape3D = p.forma_derivada()
	r["colision"] = {"forma": forma.get_class() if forma != null else "", "activa": p.colision, "capa": p.capa_colision}
	var malla: Mesh = p.malla_derivada()
	var tris := 0
	if malla != null:
		for i in malla.get_surface_count():
			tris += malla.surface_get_array_len(i) / 3
	r["malla"] = {"superficies": malla.get_surface_count() if malla != null else 0, "triangulos": tris}
	var e: Dictionary = s.subseleccion.get(Ids.leer(p), {})
	r["seleccion"] = {"vertices": e.get("vertices", []), "caras": e.get("caras", [])}
	return r


func _mover_vertices(a: Dictionary, tx) -> Dictionary:
	var p: Variant = _pieza(a.nodo)
	if p is Dictionary:
		return p
	var lista: Variant = _enteros(a.vertices, "vertices")
	if lista is Dictionary:
		return lista
	var posiciones: Dictionary = a.posiciones
	if a.get("desplazamiento") == null and posiciones.is_empty():
		return _err("falta_argumento", "Indica desplazamiento (con vertices) o posiciones.")
	for k in posiciones:
		if not str(k).is_valid_int() or Valores.validar_json(posiciones[k], TYPE_VECTOR3) != "":
			return _err("valor_invalido", "posiciones debe ser {id: [x, y, z]}.")
	var espacio := str(a.espacio)
	return _editar(p, tx, "vertices", func(d):
		if a.get("desplazamiento") != null:
			if lista.is_empty():
				return "desplazamiento necesita la lista de vertices."
			var e: String = d.mover_vertices(lista, _local_delta(p, a.desplazamiento, espacio))
			if e != "":
				return e
		for k in posiciones:
			var e2: String = d.fijar_posicion(int(k), _local_punto(p, posiciones[k], espacio))
			if e2 != "":
				return e2
		return {})


func _mover_caras(a: Dictionary, tx) -> Dictionary:
	var p: Variant = _pieza(a.nodo)
	if p is Dictionary:
		return p
	var lista: Variant = _enteros(a.caras, "caras")
	if lista is Dictionary:
		return lista
	if lista.is_empty():
		return _err("falta_argumento", "Indica al menos una cara.")
	if (a.get("distancia") == null) == (a.get("desplazamiento") == null):
		return _err("falta_argumento", "Indica distancia (normal) o desplazamiento, uno de los dos.")
	return _editar(p, tx, "caras", func(d):
		for idc in lista:
			if d.indice_cara(idc) < 0:
				return "No existe la cara %d." % idc
		if a.get("desplazamiento") != null:
			return d.mover_vertices(d.vertices_de_caras(lista), _local_delta(p, a.desplazamiento, str(a.espacio)))
		# Normal media de las caras: con varias caras coplanares equivale a la
		# de cada una; con caras distintas, desplaza el conjunto sin abrirlo.
		var n := Vector3.ZERO
		for idc in lista:
			n += d.normal_cara(d.indice_cara(idc))
		if n.length_squared() < 1e-12:
			return "Las normales de las caras se anulan entre si: usa desplazamiento."
		return d.mover_vertices(d.vertices_de_caras(lista), n.normalized() * float(a.distancia)))


func _extruir_caras(a: Dictionary, tx) -> Dictionary:
	var p: Variant = _pieza(a.nodo)
	if p is Dictionary:
		return p
	var lista: Variant = _enteros(a.caras, "caras")
	if lista is Dictionary:
		return lista
	if lista.is_empty() or is_zero_approx(float(a.distancia)):
		return _err("valor_invalido", "Indica caras y una distancia distinta de cero.")
	return _editar(p, tx, "extrusion", func(d): return d.extruir_caras(lista, float(a.distancia)))


func _soldar(a: Dictionary, tx) -> Dictionary:
	var p: Variant = _pieza(a.nodo)
	if p is Dictionary:
		return p
	var lista: Variant = _enteros(a.vertices, "vertices")
	if lista is Dictionary:
		return lista
	return _editar(p, tx, "soldadura", func(d): return d.soldar_vertices(lista))


func _subdividir(a: Dictionary, tx) -> Dictionary:
	var p: Variant = _pieza(a.nodo)
	if p is Dictionary:
		return p
	if float(a.t) <= 0.0 or float(a.t) >= 1.0:
		return _err("valor_invalido", "t debe estar entre 0 y 1 (sin incluirlos).")
	return _editar(p, tx, "subdivision", func(d): return d.subdividir_arista(int(a.a), int(a.b), float(a.t)))


func _dividir(a: Dictionary, tx) -> Dictionary:
	var p: Variant = _pieza(a.nodo)
	if p is Dictionary:
		return p
	return _editar(p, tx, "division", func(d): return d.dividir_cara(int(a.cara), int(a.a), int(a.b)))


func _asignar_material(a: Dictionary, tx) -> Dictionary:
	var p: Variant = _pieza(a.nodo)
	if p is Dictionary:
		return p
	var lista: Variant = _enteros(a.caras, "caras")
	if lista is Dictionary:
		return lista
	var m: Variant = null
	if a.get("copiar_de") != null:
		if a.get("material") != null:
			return _err("valor_invalido", "Usa 'material' o 'copiar_de', no los dos.")
		var origen: Variant = _material_de(a.copiar_de)
		if origen is Dictionary:
			return origen
		m = origen
	elif a.get("material") != null:
		var motivo := Valores.validar_json(a.material, TYPE_OBJECT)
		if motivo != "":
			return _err("valor_invalido", "material: " + motivo)
		m = Valores.desde_json(a.material, TYPE_OBJECT)
		if not (m is Material):
			return _err("valor_invalido", "material no es un Material.")
	return _editar(p, tx, "material", func(d): return d.asignar_material(lista, m))


## Material ya usado en el mapa: {nodo, cara} o {nodo, ranura}. Devuelve el
## Material (o null si esa cara no tiene) o un diccionario de error.
func _material_de(c: Variant) -> Variant:
	if not c is Dictionary or not c.has("nodo") or (c.has("cara") == c.has("ranura")):
		return _err("valor_invalido", "copiar_de debe ser {nodo, cara} o {nodo, ranura}.")
	for k in c:
		if not str(k) in ["nodo", "cara", "ranura"]:
			return _err("valor_invalido", "copiar_de: campo desconocido '%s'." % str(k))
	var origen: Variant = _pieza(c.nodo)
	if origen is Dictionary:
		return origen
	var d: Resource = origen.datos
	var clave := "cara" if c.has("cara") else "ranura"
	var v: Variant = c[clave]
	if not (v is int or (v is float and is_finite(v) and float(v) == floor(float(v)))):
		return _err("valor_invalido", "copiar_de.%s debe ser un entero." % clave)
	var slot := int(v)
	if clave == "cara":
		var i: int = d.indice_cara(slot)
		if i < 0:
			return _err("valor_invalido", "copiar_de: la pieza no tiene la cara %d." % slot)
		slot = d.material_caras[i]
		if slot < 0:
			return null
	if slot < 0 or slot >= d.materiales.size():
		return _err("valor_invalido", "copiar_de: la pieza no tiene la ranura %d." % slot)
	return d.materiales[slot]


func _configurar_colision(a: Dictionary, tx) -> Dictionary:
	if a.get("activa") == null and a.get("modo") == null and a.get("capa") == null:
		return _err("valor_invalido", "Indica activa, modo o capa.")
	if a.get("capa") != null and (int(a.capa) < 1 or int(a.capa) > 0xFFFFFFFF):
		return _err("valor_invalido", "capa debe estar entre 1 y 4294967295.")
	# Validar todas antes de tocar ninguna: el cambio es atomico.
	var piezas := []
	for ref in a.nodos:
		var p: Variant = _pieza(ref)
		if p is Dictionary:
			return p
		piezas.append(p)
	if piezas.is_empty():
		return _err("valor_invalido", "nodos esta vacio.")
	var hechas := []
	for p in piezas:
		if a.get("activa") != null:
			tx.propiedad(p, "colision", bool(a.activa))
		if a.get("modo") != null:
			tx.propiedad(p, "modo_colision", str(a.modo))
		if a.get("capa") != null:
			tx.propiedad(p, "capa_colision", int(a.capa))
		tx.anotar("modificado", p, _raiz(), {"campo": "colision"})
		hechas.append({"id": Ids.leer(p), "activa": p.colision, "modo": p.modo_colision, "capa": p.capa_colision})
	return {"piezas": hechas}


func _fijar_etapa(a: Dictionary, tx) -> Dictionary:
	var hechas := []
	var piezas := []
	for ref in a.nodos:
		var p: Variant = _pieza(ref)
		if p is Dictionary:
			return p
		piezas.append(p)
	for p in piezas:
		var r := _editar(p, tx, "etapa", func(d):
			d.etapa = str(a.etapa)
			return {})
		if r.has("error"):
			return r
		hechas.append(Ids.leer(p))
	return {"piezas": hechas, "etapa": a.etapa}


func _seleccionar_elementos(a: Dictionary, _tx) -> Dictionary:
	var p: Variant = _pieza(a.nodo)
	if p is Dictionary:
		return p
	var vs: Variant = _enteros(a.vertices, "vertices")
	if vs is Dictionary:
		return vs
	var cs: Variant = _enteros(a.caras, "caras")
	if cs is Dictionary:
		return cs
	for id in vs:
		if p.datos.indice_vertice(id) < 0:
			return _err("elemento_no_encontrado", "No existe el vertice %d." % id)
	for id in cs:
		if p.datos.indice_cara(id) < 0:
			return _err("elemento_no_encontrado", "No existe la cara %d." % id)
	var id_p := Ids.leer(p)
	if not a.anadir:
		# Sin anadir se empieza de cero; con anadir (Mayus) la seleccion puede
		# abarcar varias piezas, para encajar o fusionar entre ellas.
		limpiar_seleccion()
	var e: Dictionary = s.subseleccion.get(id_p, {"vertices": [], "caras": []})
	for id in vs:
		if not id in e.vertices:
			e.vertices.append(id)
	for id in cs:
		if not id in e.caras:
			e.caras.append(id)
	s.subseleccion[id_p] = e
	if not vs.is_empty():
		var anterior: Dictionary = s.elemento_activo
		s.elemento_activo = {"pieza": id_p, "vertice": int(vs[-1])}
		if not anterior.is_empty() and anterior.pieza != id_p:
			var n_ant: Node = s.indice.buscar(_raiz(), anterior.pieza)
			if es_pieza(n_ant):
				var e_ant: Dictionary = s.subseleccion.get(anterior.pieza, {"vertices": [], "caras": []})
				n_ant.resaltar(e_ant.caras, e_ant.vertices)
	elif s.elemento_activo.get("pieza", "") == id_p and not s.elemento_activo.vertice in e.vertices:
		s.elemento_activo = {}
	p.resaltar(e.caras, e.vertices, s.elemento_activo.vertice if s.elemento_activo.get("pieza", "") == id_p else -1)
	return {"pieza": id_p, "vertices": e.vertices, "caras": e.caras, "activo": s.elemento_activo}


## Quita el resaltado y la seleccion de elementos de todas las piezas.
func limpiar_seleccion() -> void:
	for otro in s.subseleccion.keys():
		var n: Node = s.indice.buscar(_raiz(), otro)
		if n != null and es_pieza(n):
			n.resaltar([], [])
	s.subseleccion.clear()
	s.elemento_activo = {}


func _convertir_a_pieza(a: Dictionary, tx) -> Dictionary:
	var n: Node = s.indice.resolver(_raiz(), a.nodo)
	if n == null:
		return _err("nodo_no_encontrado", "No hay nodo para %s." % JSON.stringify(a.nodo))
	if n == _raiz():
		return _err("es_raiz", "La raiz no se puede convertir.")
	if es_pieza(n):
		return _err("ya_es_pieza", "%s ya es una PiezaRoca." % n.name)
	var malla: Mesh = null
	var avisos := []
	if n is CSGShape3D:
		if not n.is_root_shape():
			return _err("no_es_raiz_csg", "Convierte el CSG raiz: sus hijos solo existen combinados con el.")
		var mallas: Array = n.get_meshes()
		if mallas.size() < 2:
			return _err("malla_vacia", "El CSG no genera malla todavia.")
		malla = mallas[1]
	elif n is MeshInstance3D:
		malla = n.mesh
	else:
		return _err("no_convertible", "Solo se convierten MeshInstance3D y CSG raiz.")
	var c := Convertir.desde_malla(malla, str(a.etapa))
	if c.has("error"):
		return _err("conversion_fallida", c.error)
	avisos.append_array(c.avisos)
	var v: Dictionary = c.datos.validar()
	if not v.errores.is_empty():
		return _err("topologia_invalida", v.errores[0].mensaje, {"detalles": v.errores})
	var padre := n.get_parent()
	var indice := n.get_index()
	var p := _nueva_pieza(str(n.name), c.datos, true)
	# Conservar el id: lo que la IA ya referenciaba sigue apuntando a la pieza.
	if Ids.leer(n) != "":
		p.set_meta(Ids.META, Ids.leer(n))
	p.transform = n.transform
	if n is GeometryInstance3D and n.material_override != null:
		p.material_override = n.material_override
	# Hijos propios del nodo original (no los internos del CSG) pasan a la pieza.
	var hijos := []
	for h in n.get_children():
		if h.owner == _raiz() and not (h is CSGShape3D):
			hijos.append(h)
	tx.anotar("eliminado", n, _raiz())
	tx.eliminar_nodo(n)
	tx.crear_nodo(padre, p, _raiz())
	tx.mover_hijo(padre, p, indice)
	for h in hijos:
		tx.eliminar_nodo(h, false)
		tx.crear_nodo(p, h, _raiz(), false)
	tx.anotar("creado", p, _raiz())
	var r := _resumen(p)
	if not avisos.is_empty():
		r["_avisos"] = avisos
	return r


func _importar_glb(a: Dictionary, tx) -> Dictionary:
	var ruta := str(a.ruta)
	if not (ruta.ends_with(".glb") or ruta.ends_with(".gltf")):
		return _err("ruta_invalida", "importar_glb admite .glb o .gltf.")
	if not FileAccess.file_exists(ruta):
		return _err("no_existe", "No existe %s." % ruta)
	var padre: Node = s.indice.resolver(_raiz(), a.padre)
	if padre == null:
		return _err("nodo_no_encontrado", "No hay padre %s." % JSON.stringify(a.padre))
	var filtro: RegEx = null
	if str(a.filtro_nombre) != "":
		filtro = RegEx.create_from_string(str(a.filtro_nombre))
		if filtro == null or not filtro.is_valid():
			return _err("valor_invalido", "filtro_nombre no es una expresion regular valida.")
	var region: Variant = a.get("region")
	if region != null:
		if Valores.validar_json(region.get("min"), TYPE_VECTOR2) != "" or Valores.validar_json(region.get("max"), TYPE_VECTOR2) != "":
			return _err("valor_invalido", "region debe ser {min: [x, z], max: [x, z]}.")
	# Se lee el archivo fuente, no la cache de importacion: asi se ve la
	# ultima exportacion de Blender (igual que construir.gd del nivel 1).
	var doc := GLTFDocument.new()
	var estado := GLTFState.new()
	var err := doc.append_from_file(ProjectSettings.globalize_path(ruta) if ruta.begins_with("res://") else ruta, estado)
	if err != OK:
		return _err("glb_invalido", "No se pudo leer %s: %s" % [ruta, error_string(err)])
	var escena: Node = doc.generate_scene(estado)
	if escena == null:
		return _err("glb_invalido", "%s no genera escena." % ruta)
	var elegidas := []
	_recoger(escena, Transform3D.IDENTITY, filtro, region, elegidas)
	if elegidas.size() > int(a.limite):
		escena.free()
		return _err("demasiadas_piezas", "%d piezas superan el limite %d; filtra o sube limite." % [elegidas.size(), a.limite])
	var avisos_piezas := []
	var grupo := Node3D.new()
	grupo.name = str(a.nombre) if str(a.nombre) != "" else ruta.get_file().get_basename()
	grupo.set_meta(Ids.META, Ids.nuevo())
	grupo.set_meta(&"origen_glb", ruta)
	grupo.set_meta(&"ree_modelo_modo", str(a.modo))
	var creadas := []
	var rechazadas := []
	var mallas_gltf: Array = estado.get_meshes()
	var nodos_gltf: Array = estado.get_nodes()
	# generate_scene no deja enlazados sus MeshInstance3D con el estado
	# (get_node_index devuelve -1): se casan por nombre, unico en el glTF.
	var malla_por_nombre := {}
	for nodo_gltf in nodos_gltf:
		if nodo_gltf.mesh >= 0:
			malla_por_nombre[str(nodo_gltf.resource_name).validate_node_name()] = nodo_gltf.mesh
	for e in elegidas:
		var mi: MeshInstance3D = e[0]
		if str(a.modo) == "instancia":
			var copia := MeshInstance3D.new()
			copia.name = mi.name
			copia.mesh = mi.mesh
			for i in mi.mesh.get_surface_count(): copia.set_surface_override_material(i, mi.get_active_material(i))
			copia.transform = e[1]
			copia.set_meta(Ids.META, Ids.nuevo())
			grupo.add_child(copia)
			creadas.append(str(copia.name))
			continue
		# Superficies SIN comprimir del documento glTF. La malla de generate_scene
		# viene cuantizada por superficie y abre las costuras entre materiales
		# (ver convertir.gd).
		var c: Dictionary
		var i_nodo: int = estado.get_node_index(mi)
		var i_malla: int = nodos_gltf[i_nodo].mesh if i_nodo >= 0 and i_nodo < nodos_gltf.size() else malla_por_nombre.get(str(mi.name), -1)
		if i_malla >= 0 and i_malla < mallas_gltf.size() and mallas_gltf[i_malla].mesh != null:
			c = Convertir.desde_importer_mesh(mallas_gltf[i_malla].mesh, Array(mallas_gltf[i_malla].instance_materials), str(a.etapa), bool(a.conservar_uv))
		else:
			c = Convertir.desde_malla(mi.mesh, str(a.etapa), bool(a.conservar_uv))
		if c.has("error"):
			rechazadas.append({"nombre": str(mi.name), "motivo": c.error, "detalle": c.get("detalle", {})})
			continue
		var v: Dictionary = c.datos.validar()
		if not v.errores.is_empty():
			rechazadas.append({"nombre": str(mi.name), "motivo": v.errores[0].mensaje})
			continue
		if not c.avisos.is_empty():
			avisos_piezas.append("%s: %s" % [mi.name, "; ".join(c.avisos)])
		c.datos.metros_por_uv = maxf(float(a.metros_por_uv), 0.01)
		var p := _nueva_pieza(str(mi.name), c.datos, bool(a.colision))
		p.capa_colision = int(a.capa_colision)
		p.transform = e[1]
		p.set_meta(&"origen_glb", "%s::%s" % [ruta, e[2]])
		grupo.add_child(p)
		creadas.append(str(p.name))
	escena.free()
	if not rechazadas.is_empty() and bool(a.estricto):
		grupo.free()
		return _err("mallas_rechazadas", "%d mallas de %s no forman un volumen cerrado valido; no se importa nada (estricto). Corrige la fuente o usa estricto=false para importar solo las validas." % [rechazadas.size(), ruta], {"rechazadas": rechazadas})
	if creadas.is_empty():
		grupo.free()
		return _err("nada_importado", "Ninguna malla de %s paso los filtros o se pudo convertir." % ruta, {"rechazadas": rechazadas})
	if bool(a.pivote_base):
		var caja := AABB()
		var primera := true
		for p in grupo.get_children():
			var local: AABB = p.datos.aabb() if p.has_method("_es_pieza_roca") else p.get_aabb()
			var limites: AABB = p.transform * local
			caja = limites if primera else caja.merge(limites)
			primera = false
		var pivote := Vector3(caja.get_center().x, caja.position.y, caja.get_center().z)
		for p in grupo.get_children(): p.position -= pivote
	tx.crear_nodo(padre, grupo, _raiz())
	tx.anotar("creado", grupo, _raiz(), {"piezas": creadas.size()})
	var r := {"id": Ids.leer(grupo), "nombre": str(grupo.name), "ruta": Ids.ruta(grupo, _raiz()), "piezas": creadas.size(), "nombres": creadas, "rechazadas": rechazadas}
	var avisos := avisos_piezas.duplicate()
	if not rechazadas.is_empty():
		avisos.append("%d mallas rechazadas por no cerrar volumen (ver rechazadas)." % rechazadas.size())
	if str(a.modo) == "instancia":
		avisos.append("Modo instancia: mallas de referencia, no piezas; no cuentan como arquitectura.")
	if not avisos.is_empty():
		r["_avisos"] = avisos
	return r


func _recoger(n: Node, base: Transform3D, filtro: RegEx, region: Variant, salida: Array, camino := "") -> void:
	var t := base
	if n is Node3D:
		t = base * n.transform
	var nombre_camino := camino + "/" + str(n.name) if camino != "" else str(n.name)
	if n is MeshInstance3D and n.mesh != null:
		var pasa := filtro == null or filtro.search(str(n.name)) != null
		if pasa and region != null:
			var c: Vector3 = t * n.mesh.get_aabb().get_center()
			var mn: Array = region.min
			var mx: Array = region.max
			pasa = c.x >= minf(mn[0], mx[0]) and c.x <= maxf(mn[0], mx[0]) and c.z >= minf(mn[1], mx[1]) and c.z <= maxf(mn[1], mx[1])
		if pasa:
			salida.append([n, t, nombre_camino])
	for h in n.get_children():
		_recoger(h, t, filtro, region, salida, nombre_camino)
