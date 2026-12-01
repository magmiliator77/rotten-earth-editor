@tool
extends RefCounted
## Conversion entre valores de Godot y JSON.
##
## La API habla JSON y el editor habla Variant. Todo lo que cruza esa frontera
## pasa por aqui para que la interfaz y la IA vean exactamente la misma forma
## de los datos (un Vector3 siempre es [x, y, z], un recurso siempre {clase, ruta}).

const Ids := preload("res://addons/editor_nivel/nucleo/ids.gd")


static func a_json(v: Variant, raiz: Node = null) -> Variant:
	match typeof(v):
		TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_STRING:
			return v
		TYPE_FLOAT:
			# JSON no admite NaN ni infinito; se devuelve texto para no romper el mensaje.
			if is_nan(v) or is_inf(v):
				return str(v)
			return v
		TYPE_STRING_NAME, TYPE_NODE_PATH:
			return str(v)
		TYPE_VECTOR2, TYPE_VECTOR2I:
			return [v.x, v.y]
		TYPE_VECTOR3, TYPE_VECTOR3I:
			return [v.x, v.y, v.z]
		TYPE_VECTOR4, TYPE_VECTOR4I, TYPE_QUATERNION:
			return [v.x, v.y, v.z, v.w]
		TYPE_COLOR:
			return [v.r, v.g, v.b, v.a]
		TYPE_RECT2, TYPE_RECT2I:
			return {"posicion": a_json(v.position), "tamano": a_json(v.size)}
		TYPE_AABB:
			return {"posicion": a_json(v.position), "tamano": a_json(v.size)}
		TYPE_BASIS:
			return {"x": a_json(v.x), "y": a_json(v.y), "z": a_json(v.z)}
		TYPE_TRANSFORM3D:
			return {"origen": a_json(v.origin), "base": a_json(v.basis)}
		TYPE_TRANSFORM2D:
			return {"origen": a_json(v.origin), "x": a_json(v.x), "y": a_json(v.y)}
		TYPE_ARRAY, TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, \
		TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY, TYPE_PACKED_STRING_ARRAY, \
		TYPE_PACKED_VECTOR2_ARRAY, TYPE_PACKED_VECTOR3_ARRAY, TYPE_PACKED_COLOR_ARRAY, \
		TYPE_PACKED_VECTOR4_ARRAY:
			var lista := []
			for e in v:
				lista.append(a_json(e, raiz))
			return lista
		TYPE_PACKED_BYTE_ARRAY:
			return {"bytes": v.size()}
		TYPE_DICTIONARY:
			var d := {}
			for k in v:
				d[str(k)] = a_json(v[k], raiz)
			return d
		TYPE_OBJECT:
			if v == null:
				return null
			if v is Node:
				return {"nodo": Ids.leer(v), "ruta": Ids.ruta(v, raiz)}
			if v is Resource:
				var r: Resource = v
				var ruta := r.resource_path
				# Un subrecurso incrustado tiene ruta "escena.tscn::id": no es cargable por si solo.
				return {"clase": r.get_class(), "ruta": ruta if not ruta.contains("::") else "", "incrustado": ruta == "" or ruta.contains("::")}
			return {"clase": v.get_class()}
	return str(v)


## Convierte un valor JSON al tipo que espera la propiedad destino.
## `actual` es el valor que tiene ahora la propiedad: de el se deduce el tipo
## cuando la lista de propiedades no basta (p. ej. propiedades de script).
static func desde_json(v: Variant, tipo: int, actual: Variant = null, raiz: Node = null) -> Variant:
	if v == null:
		return null
	match tipo:
		TYPE_BOOL:
			return bool(v)
		TYPE_INT:
			return int(v)
		TYPE_FLOAT:
			return float(v)
		TYPE_STRING:
			return str(v)
		TYPE_STRING_NAME:
			return StringName(str(v))
		TYPE_NODE_PATH:
			return NodePath(str(v))
		TYPE_VECTOR2:
			return Vector2(_n(v, 0), _n(v, 1))
		TYPE_VECTOR2I:
			return Vector2i(int(_n(v, 0)), int(_n(v, 1)))
		TYPE_VECTOR3:
			return vector3(v)
		TYPE_VECTOR3I:
			return Vector3i(int(_n(v, 0)), int(_n(v, 1)), int(_n(v, 2)))
		TYPE_VECTOR4:
			return Vector4(_n(v, 0), _n(v, 1), _n(v, 2), _n(v, 3))
		TYPE_QUATERNION:
			return Quaternion(_n(v, 0), _n(v, 1), _n(v, 2), _n(v, 3))
		TYPE_COLOR:
			if v is String:
				return Color(v)
			return Color(_n(v, 0), _n(v, 1), _n(v, 2), _n(v, 3) if v.size() > 3 else 1.0)
		TYPE_AABB:
			return AABB(vector3(v.posicion), vector3(v.tamano))
		TYPE_BASIS:
			return Basis(vector3(v.x), vector3(v.y), vector3(v.z))
		TYPE_TRANSFORM3D:
			return Transform3D(desde_json(v.base, TYPE_BASIS), vector3(v.origen))
		TYPE_PACKED_VECTOR3_ARRAY:
			var p := PackedVector3Array()
			for e in v:
				p.append(vector3(e))
			return p
		TYPE_PACKED_INT32_ARRAY:
			return PackedInt32Array(v)
		TYPE_PACKED_FLOAT32_ARRAY:
			return PackedFloat32Array(v)
		TYPE_PACKED_STRING_ARRAY:
			return PackedStringArray(v)
		TYPE_OBJECT:
			return _objeto(v, raiz)
		TYPE_ARRAY, TYPE_DICTIONARY:
			return v
	if actual != null and typeof(actual) != TYPE_NIL and typeof(actual) != tipo:
		return desde_json(v, typeof(actual), null, raiz)
	return v


## Comprueba que un valor JSON encaja en el tipo destino ANTES de convertirlo.
## desde_json es permisivo (rellena con ceros) y aceptaria "abc" como
## Vector3(0,0,0) sin avisar. Devuelve "" si vale o el motivo si no.
static func validar_json(v: Variant, tipo: int) -> String:
	if v == null:
		return ""
	match tipo:
		TYPE_BOOL:
			return "" if v is bool else "se esperaba booleano"
		TYPE_INT:
			return "" if _numero(v) and float(v) == floor(float(v)) else "se esperaba entero"
		TYPE_FLOAT:
			return "" if _numero(v) else "se esperaba numero finito"
		TYPE_STRING, TYPE_STRING_NAME, TYPE_NODE_PATH:
			return "" if v is String else "se esperaba texto"
		TYPE_VECTOR2, TYPE_VECTOR2I:
			return _lista_numeros(v, 2, 2)
		TYPE_VECTOR3, TYPE_VECTOR3I:
			if v is Dictionary:
				for k in v:
					if not (k in ["x", "y", "z"]) or not _numero(v[k]):
						return "se esperaba {x, y, z} numericos"
				return ""
			return _lista_numeros(v, 3, 3)
		TYPE_VECTOR4, TYPE_VECTOR4I, TYPE_QUATERNION:
			return _lista_numeros(v, 4, 4)
		TYPE_COLOR:
			if v is String:
				return "" if Color.html_is_valid(v) or v.begins_with("#") and Color.html_is_valid(v.substr(1)) else "color html no valido"
			return _lista_numeros(v, 3, 4)
		TYPE_AABB, TYPE_RECT2, TYPE_RECT2I:
			if not (v is Dictionary) or not v.has("posicion") or not v.has("tamano"):
				return "se esperaba {posicion, tamano}"
			var n := 3 if tipo == TYPE_AABB else 2
			var e := _lista_numeros(v.posicion, n, n)
			return e if e != "" else _lista_numeros(v.tamano, n, n)
		TYPE_BASIS:
			if not (v is Dictionary):
				return "se esperaba {x, y, z} con tres vectores"
			for k in ["x", "y", "z"]:
				var e := _lista_numeros(v.get(k), 3, 3)
				if e != "":
					return "base.%s: %s" % [k, e]
			return ""
		TYPE_TRANSFORM3D:
			if not (v is Dictionary) or not v.has("origen") or not v.has("base"):
				return "se esperaba {origen, base}"
			var e := _lista_numeros(v.origen, 3, 3)
			return e if e != "" else validar_json(v.base, TYPE_BASIS)
		TYPE_PACKED_VECTOR3_ARRAY:
			if not (v is Array):
				return "se esperaba lista de [x, y, z]"
			for e in v:
				if _lista_numeros(e, 3, 3) != "":
					return "cada elemento debe ser [x, y, z]"
			return ""
		TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY:
			if not (v is Array):
				return "se esperaba lista de enteros"
			for e in v:
				if not _numero(e) or float(e) != floor(float(e)):
					return "se esperaba lista de enteros"
			return ""
		TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY:
			return _lista_numeros(v, 0, -1)
		TYPE_PACKED_STRING_ARRAY:
			if not (v is Array) or v.any(func(e): return not (e is String)):
				return "se esperaba lista de textos"
			return ""
		TYPE_ARRAY:
			return "" if v is Array else "se esperaba lista"
		TYPE_DICTIONARY:
			return "" if v is Dictionary else "se esperaba objeto"
		TYPE_OBJECT:
			if v is String:
				if not (v.begins_with("res://") or v.begins_with("user://")):
					return "un recurso es 'res://...' o {nuevo: Clase}"
				return "" if ResourceLoader.exists(v) else "no existe el recurso %s" % v
			if v is Dictionary:
				if v.has("ruta") and str(v.ruta) != "":
					return "" if ResourceLoader.exists(str(v.ruta)) else "no existe el recurso %s" % v.ruta
				if v.has("nuevo"):
					var clase := str(v.nuevo)
					if not ClassDB.class_exists(clase) or not ClassDB.can_instantiate(clase):
						return "%s no es una clase instanciable" % clase
					if not ClassDB.is_parent_class(clase, "Resource"):
						return "%s no es un recurso" % clase
					var props: Variant = v.get("propiedades", {})
					if not (props is Dictionary):
						return "propiedades debe ser un objeto"
					var obj: Object = ClassDB.instantiate(clase)
					var motivo := ""
					for nombre in props:
						var t := tipo_propiedad(obj, nombre)
						if t == TYPE_NIL and not (nombre in obj):
							motivo = "%s no tiene la propiedad '%s'" % [clase, nombre]
						else:
							var e := validar_json(props[nombre], t)
							if e != "":
								motivo = "%s.%s: %s" % [clase, nombre, e]
						if motivo != "":
							break
					if not (obj is RefCounted):
						obj.free()
					return motivo
				if v.has("nodo"):
					return ""
			return "un recurso es 'res://...' o {nuevo: Clase, propiedades}"
	return ""


static func _numero(v: Variant) -> bool:
	return (v is int or v is float) and is_finite(float(v))


static func _lista_numeros(v: Variant, minimo: int, maximo: int) -> String:
	if not (v is Array):
		return "se esperaba lista de numeros"
	if v.size() < minimo or (maximo >= 0 and v.size() > maximo):
		return "se esperaban %s numeros" % (str(minimo) if minimo == maximo else "%d a %d" % [minimo, maximo])
	for e in v:
		if not _numero(e):
			return "se esperaban numeros finitos"
	return ""


static func vector3(v: Variant) -> Vector3:
	if v is Vector3:
		return v
	if v is Dictionary:
		return Vector3(float(v.get("x", 0)), float(v.get("y", 0)), float(v.get("z", 0)))
	return Vector3(_n(v, 0), _n(v, 1), _n(v, 2))


static func _n(v: Variant, i: int) -> float:
	if v is Array and v.size() > i:
		return float(v[i])
	return 0.0


## Un objeto llega como ruta "res://..." (recurso a cargar), como
## {"nuevo": "Clase", "propiedades": {...}} (recurso nuevo incrustado) o como
## referencia a nodo {"nodo": id}.
static func _objeto(v: Variant, raiz: Node) -> Variant:
	if v is String:
		if v.begins_with("res://") or v.begins_with("user://"):
			return load(v)
		return null
	if v is Dictionary:
		if v.has("ruta") and str(v.ruta) != "":
			return load(str(v.ruta))
		if v.has("nuevo"):
			var clase := str(v.nuevo)
			if not ClassDB.class_exists(clase) or not ClassDB.can_instantiate(clase):
				return null
			var obj: Object = ClassDB.instantiate(clase)
			var props: Dictionary = v.get("propiedades", {})
			for nombre in props:
				var tipo := tipo_propiedad(obj, nombre)
				obj.set(nombre, desde_json(props[nombre], tipo, obj.get(nombre), raiz))
			return obj
		if v.has("nodo") and raiz != null:
			return Ids.buscar(raiz, str(v.nodo))
	return null


## Valida y convierte. Devuelve {valor} o {error}. Para recursos comprueba
## ademas la clase que admite la propiedad (no se puede poner un Material
## en `mesh`).
static func convertir(obj: Object, nombre: String, v: Variant, raiz: Node = null) -> Dictionary:
	var tipo := tipo_propiedad(obj, nombre)
	var actual: Variant = obj.get(nombre)
	var tipo_efectivo := tipo if tipo != TYPE_NIL else typeof(actual)
	var motivo := validar_json(v, tipo_efectivo)
	if motivo != "":
		return {"error": "'%s': %s." % [nombre, motivo]}
	var valor: Variant = desde_json(v, tipo, actual, raiz)
	if v != null and tipo_efectivo == TYPE_OBJECT:
		if valor == null:
			return {"error": "'%s': no se pudo cargar o crear %s." % [nombre, JSON.stringify(v)]}
		var admitidas := clase_propiedad(obj, nombre)
		if admitidas != "":
			var vale := false
			for c in admitidas.split(","):
				if valor.is_class(c.strip_edges()):
					vale = true
			if not vale:
				return {"error": "'%s' admite %s, no %s." % [nombre, admitidas, valor.get_class()]}
	return {"valor": valor}


static func clase_propiedad(obj: Object, nombre: String) -> String:
	for p in obj.get_property_list():
		if p.name == nombre and (p.hint == PROPERTY_HINT_RESOURCE_TYPE or p.hint == PROPERTY_HINT_NODE_TYPE):
			return p.hint_string
	return ""


static func tipo_propiedad(obj: Object, nombre: String) -> int:
	for p in obj.get_property_list():
		if p.name == nombre:
			return p.type
	return TYPE_NIL
