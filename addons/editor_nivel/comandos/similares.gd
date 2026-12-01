@tool
extends RefCounted
## seleccionar_similares: el «Select all matching sectors» de Turok (manual,
## p. 62), extendido a todo lo que coloca REE. Selecciona en la escena activa
## lo que coincide con la referencia (la seleccion actual o `nodo`) segun un
## criterio explicito. No escribe: no toca geometria ni historial, y nunca
## cambia de escena. Lo usan igual la IA (bus) y el panel (boton).
##
## Criterios (CRITERIOS); cada nodo tiene una clave por criterio y coincide
## quien tenga la misma clave que alguna referencia:
## - tipo: misma categoria. Zona -> mismo tipo de zona (lo de Turok);
##   mecanismo -> puerta/plataforma; llave -> mismo color; interruptor -> mismo
##   modo; PiezaRoca -> todas las piezas; instancia de prefab -> misma escena;
##   resto -> misma clase y script.
## - material: piezas cuyas caras usan el mismo conjunto de materiales (los
##   huecos de datos.materiales que ya no usa ninguna cara no cuentan), mas el
##   de material_override. Solo piezas.
## - etapa: piezas en la misma etapa (blockout/simple/detallada).
## - tamano: mismas medidas globales redondeadas al centimetro (piezas: su
##   caja; zonas: su caja de colision, o la caja que envuelve el prisma). Ni el giro ni el reflejo cuentan:
##   magnitudes de la escala y medidas ordenadas. Es redondeo, no una
##   tolerancia: 1,004 y 1,006 m caen en centimetros distintos.
## Una referencia a la que el criterio no se aplica (p. ej. una zona con
## material) se ignora con un aviso; si no queda ninguna, error.

const Ids := preload("res://addons/editor_nivel/nucleo/ids.gd")

const CRITERIOS := ["tipo", "material", "etapa", "tamano"]
## Precision de tamano: se redondea a este paso (no es una tolerancia).
const PASO_TAMANO := 0.01

var _servicio: WeakRef
var s: Object:
	get:
		return _servicio.get_ref()


func _init(servicio) -> void:
	_servicio = weakref(servicio)


func registrar() -> void:
	s.registrar("seleccionar_similares", {
		"descripcion": "Selecciona en la escena activa lo que se parece a la referencia (la seleccion actual, o 'nodo'). criterio: tipo (mismo tipo de zona, de mecanismo, color de llave, modo de interruptor, todas las piezas, misma prefab o misma clase+script), material (piezas cuyas caras usan los mismos materiales, mas material_override), etapa (piezas en la misma etapa) o tamano (mismas medidas redondeadas al centimetro; piezas y zonas; giro y reflejo no cuentan). Las referencias siguen seleccionadas. No modifica nada ni cambia de escena.",
		"args": {
			"criterio": {"tipo": "texto", "defecto": "tipo", "enum": CRITERIOS},
			"nodo": {"tipo": "nodo", "descripcion": "Referencia; si falta, se usa la seleccion actual (cada nodo seleccionado con su propia clave)."},
			"anadir": {"tipo": "booleano", "defecto": false, "descripcion": "Anade a la seleccion actual en vez de sustituirla."},
		},
		"en_lote": false,
	}, _seleccionar_similares)


func _seleccionar_similares(a: Dictionary, _tx) -> Dictionary:
	var raiz: Node = s.contexto.raiz()
	if raiz == null:
		return _err("sin_escena", "No hay escena abierta.")
	var criterio := str(a.criterio)
	var refs: Array = []
	if a.get("nodo") != null:
		var n: Node = s.indice.resolver(raiz, a.nodo)
		if n == null:
			return _err("nodo_no_encontrado", "No hay nodo para la referencia %s." % JSON.stringify(a.nodo))
		refs = [n]
	else:
		refs = s.contexto.seleccion()
	# Solo la escena activa: una seleccion que no cuelga de ella no vale.
	refs = refs.filter(func(n): return n == raiz or raiz.is_ancestor_of(n))
	if refs.is_empty():
		return _err("sin_referencia", "Selecciona algo (o pasa 'nodo') para buscar lo que se le parece.")
	var avisos := []
	var claves := {}
	for n in refs:
		var k: Variant = clave(n, criterio)
		if k == null:
			avisos.append("%s: el criterio '%s' no se aplica a %s." % [n.name, criterio, categoria(n)])
		else:
			claves[k] = true
	if claves.is_empty():
		return _err("criterio_no_aplicable", "El criterio '%s' no se aplica a ninguna referencia (%s)." % [criterio, ", ".join(refs.map(func(n): return categoria(n)))], {"avisos": avisos})
	var elegidos: Array = s.contexto.seleccion() if a.anadir else []
	for n in refs:
		if not elegidos.has(n):
			elegidos.append(n)
	var nuevos := 0
	for n in candidatos(raiz):
		if elegidos.has(n):
			continue
		var k: Variant = clave(n, criterio)
		if k != null and claves.has(k):
			elegidos.append(n)
			nuevos += 1
	s.contexto.fijar_seleccion(elegidos)
	if nuevos == 0:
		avisos.append("Nada mas en la escena coincide por '%s'." % criterio)
	return {
		"criterio": criterio,
		"claves": claves.keys(),
		"referencias": refs.map(func(n): return str(n.name)),
		"coincidencias": nuevos,
		"seleccion": elegidos.map(func(n): return {"id": Ids.leer(n), "nombre": str(n.name), "categoria": categoria(n)}),
		"avisos": avisos,
	}


## Nodos elegibles: los de la escena activa, sin entrar en instancias (sus
## hijos son de la prefab) ni en nodos derivados que REE regenera.
static func candidatos(raiz: Node) -> Array:
	var lista := []
	var pila: Array = [raiz]
	while not pila.is_empty():
		var n: Node = pila.pop_front()
		if n != raiz:
			lista.append(n)
			if n.scene_file_path != "":
				continue
		for h in n.get_children():
			if not h.has_meta(&"editor_nivel_derivado") and (h.owner == raiz or h.owner == null and n == raiz):
				pila.append(h)
	return lista


static func categoria(n: Node) -> String:
	if n.scene_file_path != "" and n.owner != null:
		return "prefab:" + n.scene_file_path
	if n.has_method("_es_zona_ree"):
		return "zona:" + str(n.tipo)
	if n.has_method("_es_mecanismo_ree"):
		return "mecanismo:" + str(n.tipo)
	if n.has_method("_es_llave_ree"):
		return "llave:" + str(n.llave)
	if n.has_method("_es_interruptor_ree"):
		return "interruptor:" + str(n.modo)
	if n.has_method("_es_pieza_roca"):
		return "pieza"
	var guion: Script = n.get_script()
	return n.get_class() + (":" + guion.resource_path if guion != null else "")


## Clave del nodo para el criterio, o null si no se le aplica.
static func clave(n: Node, criterio: String) -> Variant:
	match criterio:
		"tipo":
			return categoria(n)
		"material":
			if not n.has_method("_es_pieza_roca") or n.datos == null:
				return null
			# Solo los materiales que usa alguna cara: asignar_material deja el
			# hueco del material anterior aunque ya no lo use nadie, y dos
			# piezas que se ven iguales no coincidian.
			var usados := {}
			for i in n.datos.material_caras:
				var m: Material = n.datos.materiales[i] if i >= 0 and i < n.datos.materiales.size() else null
				usados[_id_recurso(m)] = true
			var mats := usados.keys()
			mats.sort()
			return "mat:" + ",".join(mats) + "|over:" + _id_recurso(n.material_override)
		"etapa":
			if not n.has_method("_es_pieza_roca") or n.datos == null:
				return null
			return "etapa:" + str(n.datos.etapa)
		"tamano":
			var t: Variant = tamano(n)
			if t == null:
				return null
			# Redondeo al centimetro (limite documentado: medidas casi iguales a
			# ambos lados de un escalon no coinciden).
			var v: Vector3 = t
			var orden := [v.x, v.y, v.z]
			orden.sort()
			return "tam:%d,%d,%d" % [roundi(orden[0] / PASO_TAMANO), roundi(orden[1] / PASO_TAMANO), roundi(orden[2] / PASO_TAMANO)]
	return null


## Medidas globales: pieza = su caja de vertices; zona = su caja de colision.
static func tamano(n: Node) -> Variant:
	if not (n is Node3D):
		return null
	# get_scale lleva el signo del determinante: un reflejo (-1,1,1) daba
	# medidas negativas. Las medidas son magnitudes.
	var escala: Vector3 = n.global_transform.basis.get_scale().abs()
	if n.has_method("_es_pieza_roca") and n.datos != null:
		return n.datos.aabb().size * escala
	if n.has_method("_es_zona_ree"):
		if n.has_method("es_prisma") and n.es_prisma():
			var r := Rect2(n.contorno[0], Vector2.ZERO)
			for q in n.contorno:
				r = r.expand(q)
			return Vector3(r.size.x, n.alto, r.size.y) * escala
		for h in n.get_children():
			if h is CollisionShape3D and h.shape is BoxShape3D:
				return h.shape.size * escala * h.transform.basis.get_scale().abs()
	return null


## Material guardado: su ruta; incrustado o nuevo: el propio recurso (dos
## piezas que comparten la instancia coinciden; dos copias iguales no).
static func _id_recurso(r: Resource) -> String:
	if r == null:
		return "-"
	if r.resource_path != "" and not r.resource_path.contains("::"):
		return r.resource_path
	return "inst%d" % r.get_instance_id()


func _err(codigo: String, mensaje: String, extra: Dictionary = {}) -> Dictionary:
	var e := {"codigo": codigo, "mensaje": mensaje}
	e.merge(extra)
	return {"error": e}
