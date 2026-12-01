@tool
extends Resource
## Topologia editable de una pieza: vertices y caras poligonales con ids
## persistentes.
##
## Las caras guardan ids de vertice, no indices: asi borrar o soldar vertices
## no desplaza las referencias que tenga la IA o la persona, y los ids
## sobreviven a guardar y recargar la escena. La malla y la colision NO se
## guardan: se derivan de estos datos (PiezaRoca), de modo que nunca pueden
## desincronizarse.
##
## Convenio de orientacion: cada cara lista sus vertices en sentido
## antihorario visto desde fuera (normal = regla de la mano derecha). Godot
## pinta las caras delanteras en sentido horario, asi que al construir la
## malla se invierte el orden.
##
## Las operaciones de edicion modifican ESTE recurso. Los comandos trabajan
## siempre sobre una copia (copiar()) y la asignan con la transaccion: el
## recurso anterior queda intacto para deshacer.

const ETAPAS := ["blockout", "simple", "detallada"]
const TOLERANCIA := 1e-5
## Arista mas corta admitida (0,1 mm), la misma que usan los enlaces.
const ARISTA_MIN := 1e-4

@export_enum("blockout", "simple", "detallada") var etapa := "blockout"
@export var vertices := PackedVector3Array()
@export var ids_vertices := PackedInt32Array()
## Cada cara: ids de vertice en orden antihorario visto desde fuera.
@export var caras: Array[PackedInt32Array] = []
@export var ids_caras := PackedInt32Array()
## Indice en `materiales` de cada cara (-1 = material por defecto).
@export var material_caras := PackedInt32Array()
@export var materiales: Array[Material] = []
## Metros por repeticion de textura en la proyeccion de caja.
@export var metros_por_uv := 2.0
## UV propios de cada cara (paralelo a `caras`), para conservar los de una
## malla importada. Cada uno es una aplicacion afin en espacio local:
## u = (a.x, a.y, a.z) . p + a.w ; v = (b.x, b.y, b.z) . p + b.w, guardada como
## 8 floats [ax, ay, az, aw, bx, by, bz, bw]. Vacio = proyeccion de caja.
## Afin y no por esquina: mover un vertice o dividir la cara no rompe la
## textura, igual que con la proyeccion de caja, y una cara poligonal con
## muchos vertices ocupa siempre 8 numeros. Una lista vacia (piezas antiguas)
## equivale a todas en proyeccion de caja.
@export var uv_caras: Array[PackedFloat32Array] = []
@export var siguiente_id := 1

var _mapa: Dictionary = {}
var _mapa_caras: Dictionary = {}
var _mapa_sucio := true


# --- construccion -----------------------------------------------------------

func copiar() -> Resource:
	var d: Resource = get_script().new()
	d.etapa = etapa
	d.vertices = vertices.duplicate()
	d.ids_vertices = ids_vertices.duplicate()
	var cs: Array[PackedInt32Array] = []
	for c in caras:
		cs.append(c.duplicate())
	d.caras = cs
	d.ids_caras = ids_caras.duplicate()
	d.material_caras = material_caras.duplicate()
	d.materiales = materiales.duplicate()
	d.metros_por_uv = metros_por_uv
	var uvs: Array[PackedFloat32Array] = []
	for u in uv_caras:
		uvs.append(u.duplicate())
	d.uv_caras = uvs
	d.siguiente_id = siguiente_id
	return d


func anadir_vertice(p: Vector3) -> int:
	var id := siguiente_id
	siguiente_id += 1
	vertices.append(p)
	ids_vertices.append(id)
	_mapa_sucio = true
	return id


func anadir_cara(ids: PackedInt32Array, material := -1, uv := PackedFloat32Array()) -> int:
	var id := siguiente_id
	siguiente_id += 1
	# Sin UV propios en ninguna cara la lista se queda vacia (piezas creadas
	# en el editor): no crece el archivo con una entrada vacia por cara.
	if not uv.is_empty() or not uv_caras.is_empty():
		_sincronizar_uv()
		uv_caras.append(uv)
	caras.append(ids)
	ids_caras.append(id)
	material_caras.append(material)
	_mapa_sucio = true
	return id


func _sincronizar_uv() -> void:
	while uv_caras.size() < caras.size():
		uv_caras.append(PackedFloat32Array())
	if uv_caras.size() > caras.size():
		uv_caras.resize(caras.size())


## UV propios de la cara de indice i, o vacio si usa proyeccion de caja.
func uv_cara(i: int) -> PackedFloat32Array:
	return uv_caras[i] if i < uv_caras.size() else PackedFloat32Array()


func _quitar_cara(i: int) -> void:
	caras.remove_at(i)
	ids_caras.remove_at(i)
	material_caras.remove_at(i)
	if i < uv_caras.size():
		uv_caras.remove_at(i)
	_mapa_sucio = true


## Prisma recto: poligono en el plano XZ (antihorario o no, se corrige)
## extruido de y0 a y1. Es la base de caja, rampa y prisma de n lados.
static func prisma_desde_poligono(script: Script, puntos: PackedVector2Array, y0: float, y1: float) -> Resource:
	var d: Resource = script.new()
	# Normal superior +Y exige orden antihorario visto desde arriba, que en
	# (x, z) con z hacia el observador es horario: se mide y se corrige.
	var area := 0.0
	for i in puntos.size():
		var a := puntos[i]
		var b := puntos[(i + 1) % puntos.size()]
		area += a.x * b.y - b.x * a.y
	if area > 0.0:
		puntos = puntos.duplicate()
		puntos.reverse()
	var abajo := PackedInt32Array()
	var arriba := PackedInt32Array()
	for p in puntos:
		abajo.append(d.anadir_vertice(Vector3(p.x, y0, p.y)))
	for p in puntos:
		arriba.append(d.anadir_vertice(Vector3(p.x, y1, p.y)))
	d.anadir_cara(arriba)
	var inv := abajo.duplicate()
	inv.reverse()
	d.anadir_cara(inv)
	var n := puntos.size()
	for i in n:
		var j := (i + 1) % n
		d.anadir_cara(PackedInt32Array([abajo[i], abajo[j], arriba[j], arriba[i]]))
	return d


static func caja(script: Script, tam: Vector3) -> Resource:
	var h := tam * 0.5
	return prisma_desde_poligono(script, PackedVector2Array([
		Vector2(-h.x, -h.z), Vector2(h.x, -h.z), Vector2(h.x, h.z), Vector2(-h.x, h.z)]), -h.y, h.y)


static func prisma(script: Script, lados: int, radio: float, altura: float) -> Resource:
	var pts := PackedVector2Array()
	for i in lados:
		var a := TAU * i / lados
		pts.append(Vector2(cos(a), sin(a)) * radio)
	return prisma_desde_poligono(script, pts, -altura * 0.5, altura * 0.5)


## Rampa: sube de y=-alto/2 en +Z a y=+alto/2 en -Z. Perfil triangular en
## (z, y) extruido a lo largo de X; la permutacion de ejes es una rotacion,
## asi que conserva la orientacion de las caras.
static func rampa(script: Script, tam: Vector3) -> Resource:
	var h := tam * 0.5
	var d := prisma_desde_poligono(script, PackedVector2Array([
		Vector2(h.z, -h.y), Vector2(-h.z, -h.y), Vector2(-h.z, h.y)]), -h.x, h.x)
	for i in d.vertices.size():
		var p: Vector3 = d.vertices[i]
		# Prisma: (perfil_a, extrusion, perfil_b) -> (extrusion, perfil_b, perfil_a)
		d.vertices[i] = Vector3(p.y, p.z, p.x)
	d.orientar_hacia_fuera()
	return d


# --- consulta ---------------------------------------------------------------

func _reconstruir_mapa() -> void:
	if not _mapa_sucio and _mapa.size() == ids_vertices.size() and _mapa_caras.size() == ids_caras.size():
		return
	_mapa.clear()
	_mapa_caras.clear()
	for i in ids_vertices.size():
		_mapa[ids_vertices[i]] = i
	for i in ids_caras.size():
		_mapa_caras[ids_caras[i]] = i
	_mapa_sucio = false


func indice_vertice(id: int) -> int:
	_reconstruir_mapa()
	return _mapa.get(id, -1)


func indice_cara(id: int) -> int:
	_reconstruir_mapa()
	return _mapa_caras.get(id, -1)


func posicion(id: int) -> Vector3:
	return vertices[indice_vertice(id)]


func posiciones_cara(i: int) -> PackedVector3Array:
	var lista := PackedVector3Array()
	for id in caras[i]:
		var k := indice_vertice(id)
		lista.append(vertices[k] if k >= 0 else Vector3.ZERO)
	return lista


## Normal por el metodo de Newell: robusta con poligonos no convexos o
## ligeramente alabeados.
static func normal_poligono(pts: PackedVector3Array) -> Vector3:
	var n := Vector3.ZERO
	for i in pts.size():
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		n.x += (a.y - b.y) * (a.z + b.z)
		n.y += (a.z - b.z) * (a.x + b.x)
		n.z += (a.x - b.x) * (a.y + b.y)
	return n


func normal_cara(i: int) -> Vector3:
	return normal_poligono(posiciones_cara(i)).normalized()


func area_cara(i: int) -> float:
	return normal_poligono(posiciones_cara(i)).length() * 0.5


func centro_cara(i: int) -> Vector3:
	var pts := posiciones_cara(i)
	var c := Vector3.ZERO
	for p in pts:
		c += p
	return c / maxi(pts.size(), 1)


## Mayor distancia de un vertice al plano medio de la cara.
func alabeo_cara(i: int) -> float:
	var pts := posiciones_cara(i)
	var n := normal_cara(i)
	var c := centro_cara(i)
	var m := 0.0
	for p in pts:
		m = maxf(m, absf((p - c).dot(n)))
	return m


func aabb() -> AABB:
	if vertices.is_empty():
		return AABB()
	var caja_ := AABB(vertices[0], Vector3.ZERO)
	for p in vertices:
		caja_ = caja_.expand(p)
	return caja_


## Triangulos de una cara como posiciones, en orden antihorario visto desde
## fuera. Proyecta al plano de la cara y triangula, asi admite caras concavas.
func triangulos_cara(i: int) -> PackedVector3Array:
	var pts := posiciones_cara(i)
	var salida := PackedVector3Array()
	if pts.size() < 3:
		return salida
	var n := normal_poligono(pts)
	if n.length_squared() < 1e-20:
		return salida
	n = n.normalized()
	if pts.size() == 3:
		return pts
	var u := (n.cross(Vector3.UP) if absf(n.y) < 0.9 else n.cross(Vector3.RIGHT)).normalized()
	var v := n.cross(u)
	var plano := PackedVector2Array()
	for p in pts:
		plano.append(Vector2(p.dot(u), p.dot(v)))
	var idx := Geometry2D.triangulate_polygon(plano)
	if idx.is_empty():
		# Poligono que se corta a si mismo: abanico como ultimo recurso; la
		# validacion ya lo habra marcado.
		for k in range(1, pts.size() - 1):
			idx.append_array([0, k, k + 1])
	for k in range(0, idx.size(), 3):
		var a := pts[idx[k]]
		var b := pts[idx[k + 1]]
		var c := pts[idx[k + 2]]
		if (b - a).cross(c - a).dot(n) < 0.0:
			salida.append_array([a, c, b])
		else:
			salida.append_array([a, b, c])
	return salida


func todos_los_triangulos() -> PackedVector3Array:
	var t := PackedVector3Array()
	for i in caras.size():
		t.append_array(triangulos_cara(i))
	return t


## Volumen por el teorema de la divergencia. Positivo con caras hacia fuera.
func volumen() -> float:
	var v := 0.0
	var t := todos_los_triangulos()
	# Respecto a un vertice de la pieza y no al origen: lejos del origen (el
	# nivel llega a x=400) los productos en float32 pierden precision.
	var o := t[0] if t.size() > 0 else Vector3.ZERO
	for k in range(0, t.size(), 3):
		v += (t[k] - o).dot((t[k + 1] - o).cross(t[k + 2] - o))
	return v / 6.0


func orientar_hacia_fuera() -> void:
	if volumen() < 0.0:
		for i in caras.size():
			var c := caras[i].duplicate()
			c.reverse()
			caras[i] = c


## Convexa si ningun vertice queda delante del plano de ninguna cara. Con
## piezas convexas la colision usa ConvexPolygonShape3D, mucho mas barata.
func es_convexa() -> bool:
	var tol := maxf(aabb().size.length() * 1e-4, 1e-5)
	for i in caras.size():
		var n := normal_cara(i)
		var c := centro_cara(i)
		for p in vertices:
			if (p - c).dot(n) > tol:
				return false
	return true


## Aristas dirigidas -> recuento. En una superficie cerrada y bien orientada
## cada arista aparece exactamente una vez en cada sentido.
func _aristas() -> Dictionary:
	var aristas := {}
	for c in caras:
		for k in c.size():
			var clave := Vector2i(c[k], c[(k + 1) % c.size()])
			aristas[clave] = aristas.get(clave, 0) + 1
	return aristas


## Vertices en los que las caras que los rodean no forman un unico abanico
## (p. ej. dos cubos unidos solo por una esquina). Supone superficie cerrada.
func vertices_no_manifold() -> Array:
	# Para cada vertice: anterior -> siguiente en cada cara que lo contiene.
	var abanicos := {}
	for c in caras:
		var n := c.size()
		for k in n:
			var v: int = c[k]
			if not abanicos.has(v):
				abanicos[v] = {}
			abanicos[v][c[(k - 1 + n) % n]] = c[(k + 1) % n]
	var malos := []
	for v in abanicos:
		var m: Dictionary = abanicos[v]
		# La cara vecina a traves de la arista (v, siguiente) es la que tiene
		# ese vertice como anterior: recorrer el ciclo desde cualquiera.
		var inicio: int = m.keys()[0]
		var actual := inicio
		var vistos := 0
		while true:
			if not m.has(actual):
				break
			actual = m[actual]
			vistos += 1
			if actual == inicio or vistos > m.size():
				break
		if vistos != m.size():
			malos.append(v)
	return malos


func es_cerrada() -> bool:
	var aristas := _aristas()
	for clave in aristas:
		if aristas[clave] != 1 or aristas.get(Vector2i(clave.y, clave.x), 0) != 1:
			return false
	return true


## Validacion completa. errores: la pieza no se acepta. avisos: se acepta,
## pero conviene saberlo.
func validar() -> Dictionary:
	var errores := []
	var avisos := []
	_mapa_sucio = true
	if not etapa in ETAPAS:
		errores.append({"codigo": "etapa_invalida", "mensaje": "Etapa '%s' no es %s." % [etapa, ETAPAS]})
	if ids_vertices.size() != vertices.size():
		errores.append({"codigo": "datos_incoherentes", "mensaje": "Hay %d vertices y %d ids." % [vertices.size(), ids_vertices.size()]})
		return {"errores": errores, "avisos": avisos}
	if ids_caras.size() != caras.size() or material_caras.size() != caras.size():
		errores.append({"codigo": "datos_incoherentes", "mensaje": "Caras, ids de cara y materiales no coinciden en numero."})
		return {"errores": errores, "avisos": avisos}
	if not uv_caras.is_empty() and uv_caras.size() != caras.size():
		errores.append({"codigo": "datos_incoherentes", "mensaje": "Hay %d caras y %d UV de cara." % [caras.size(), uv_caras.size()]})
		return {"errores": errores, "avisos": avisos}
	for u in uv_caras:
		if not u.is_empty() and (u.size() != 8 or not Vector4(u[0], u[1], u[2], u[3]).is_finite() or not Vector4(u[4], u[5], u[6], u[7]).is_finite()):
			errores.append({"codigo": "datos_incoherentes", "mensaje": "Un UV de cara debe tener 8 valores finitos o ninguno."})
			return {"errores": errores, "avisos": avisos}
	var vistos := {}
	for id in ids_vertices:
		if vistos.has(id):
			errores.append({"codigo": "id_repetido", "mensaje": "Id de vertice %d repetido." % id, "vertice": id})
		vistos[id] = true
		if id >= siguiente_id:
			errores.append({"codigo": "datos_incoherentes", "mensaje": "Id %d no es menor que siguiente_id." % id})
	for id in ids_caras:
		if vistos.has(id):
			errores.append({"codigo": "id_repetido", "mensaje": "Id de cara %d repetido o compartido con un vertice." % id, "cara": id})
		vistos[id] = true
	for p in vertices:
		if not p.is_finite():
			errores.append({"codigo": "vertice_no_finito", "mensaje": "Hay vertices con NaN o infinito."})
			break
	if caras.size() < 4:
		errores.append({"codigo": "sin_volumen", "mensaje": "Una pieza necesita al menos 4 caras para encerrar volumen."})
	var usados := {}
	var escala := maxf(aabb().size.length(), 1e-3)
	for i in caras.size():
		var c := caras[i]
		var idc := ids_caras[i]
		if c.size() < 3:
			errores.append({"codigo": "cara_degenerada", "mensaje": "La cara %d tiene menos de 3 vertices." % idc, "cara": idc})
			continue
		var en_cara := {}
		for id in c:
			if indice_vertice(id) < 0:
				errores.append({"codigo": "vertice_inexistente", "mensaje": "La cara %d usa el vertice %d, que no existe." % [idc, id], "cara": idc})
			if en_cara.has(id):
				errores.append({"codigo": "cara_degenerada", "mensaje": "La cara %d repite el vertice %d." % [idc, id], "cara": idc})
			en_cara[id] = true
			usados[id] = true
		# Umbral relativo muy bajo: las mallas reales de Blender tienen caras
		# finisimas pero legitimas; solo se rechaza lo que no tiene area.
		if area_cara(i) < 1e-10 * escala * escala:
			errores.append({"codigo": "cara_degenerada", "mensaje": "La cara %d no tiene area." % idc, "cara": idc})
		elif alabeo_cara(i) > 1e-3 * escala:
			avisos.append({"codigo": "cara_alabeada", "mensaje": "La cara %d no es plana (%.3f m); se triangula igualmente." % [idc, alabeo_cara(i)], "cara": idc})
		var m := material_caras[i]
		if m < -1 or m >= materiales.size():
			errores.append({"codigo": "material_inexistente", "mensaje": "La cara %d usa el material %d." % [idc, m], "cara": idc})
	for id in ids_vertices:
		if not usados.has(id):
			avisos.append({"codigo": "vertice_suelto", "mensaje": "El vertice %d no pertenece a ninguna cara." % id, "vertice": id})
	# Dos vertices de una arista en (casi) el mismo punto: el area de la cara
	# no lo detecta si quedan a 1e-7 m, que es lo que deja un giro de 90
	# grados en coma flotante. Antes solo lo comprobaban los enlaces (mismo
	# umbral, enlaces.gd ARISTA_MIN).
	if errores.is_empty():
		for i in caras.size():
			var c := caras[i]
			for k in c.size():
				var va: int = c[k]
				var vb: int = c[(k + 1) % c.size()]
				if posicion(va).distance_to(posicion(vb)) < ARISTA_MIN:
					errores.append({"codigo": "arista_nula", "mensaje": "La arista v%d-v%d de la cara %d mide menos de %.1f mm: dos vertices en el mismo punto." % [mini(va, vb), maxi(va, vb), ids_caras[i], ARISTA_MIN * 1000.0], "cara": ids_caras[i]})
					break
			if errores.size() >= 5:
				break
	if not errores.is_empty():
		return {"errores": errores, "avisos": avisos}
	# Sin excepciones: toda pieza encierra volumen (regla del 26/11/2026).
	if not es_cerrada():
		errores.append({"codigo": "no_cerrada", "mensaje": "La superficie no es cerrada o tiene aristas compartidas por mas de dos caras: no encierra volumen."})
	elif not vertices_no_manifold().is_empty():
		# Dos solidos que solo se tocan en un punto cierran arista a arista,
		# pero no son un unico solido: se rechaza.
		var malos := vertices_no_manifold()
		errores.append({"codigo": "vertice_no_manifold", "mensaje": "Los vertices %s unen volumenes que solo se tocan en un punto." % str(malos.slice(0, 5)), "vertices": malos})
	else:
		var vol := volumen()
		if vol <= TOLERANCIA * escala * escala * escala:
			errores.append({"codigo": "sin_volumen", "mensaje": "El volumen es %.6f m3: las caras miran hacia dentro o la pieza esta aplastada." % vol})
	return {"errores": errores, "avisos": avisos}


# --- edicion ----------------------------------------------------------------
# Devuelven "" si todo va bien o un mensaje de error. No validan la topologia
# final: eso lo hace el comando con validar(), una sola vez al final.

func mover_vertices(ids: Array, delta: Vector3) -> String:
	for id in ids:
		var k := indice_vertice(int(id))
		if k < 0:
			return "No existe el vertice %s." % id
		vertices[k] += delta
	return ""


func fijar_posicion(id: int, p: Vector3) -> String:
	var k := indice_vertice(id)
	if k < 0:
		return "No existe el vertice %d." % id
	vertices[k] = p
	return ""


func vertices_de_caras(ids_c: Array) -> Array:
	var vistos := {}
	for idc in ids_c:
		var i := indice_cara(int(idc))
		if i < 0:
			continue
		for id in caras[i]:
			vistos[id] = true
	return vistos.keys()


## Extruye cada cara por separado a lo largo de su normal. Las caras laterales
## nuevas se cosen a las vecinas, asi que la pieza sigue cerrada.
## Devuelve {error} o {caras_nuevas, vertices_nuevos}.
func extruir_caras(ids_c: Array, distancia: float) -> Dictionary:
	var nuevas_caras := []
	var nuevos_vertices := []
	for idc in ids_c:
		var i := indice_cara(int(idc))
		if i < 0:
			return {"error": "No existe la cara %s." % idc}
		var n := normal_cara(i)
		var original := caras[i]
		var arriba := PackedInt32Array()
		for id in original:
			var w := anadir_vertice(posicion(id) + n * distancia)
			arriba.append(w)
			nuevos_vertices.append(w)
		caras[i] = arriba
		for k in original.size():
			var j := (k + 1) % original.size()
			nuevas_caras.append(anadir_cara(PackedInt32Array([original[k], original[j], arriba[j], arriba[k]]), material_caras[i]))
	return {"caras_nuevas": nuevas_caras, "vertices_nuevos": nuevos_vertices}


## Suelda vertices en uno (el primero de la lista, en el centroide). Las caras
## que quedan con menos de tres vertices desaparecen.
func soldar_vertices(ids: Array) -> String:
	if ids.size() < 2:
		return "Hacen falta al menos dos vertices."
	var destino := int(ids[0])
	var suma := Vector3.ZERO
	var quitar := {}
	for id in ids:
		var k := indice_vertice(int(id))
		if k < 0:
			return "No existe el vertice %s." % id
		suma += vertices[k]
		if int(id) != destino:
			quitar[int(id)] = true
	fijar_posicion(destino, suma / ids.size())
	var i := 0
	while i < caras.size():
		var nueva := PackedInt32Array()
		for id in caras[i]:
			var v := destino if quitar.has(id) else id
			if nueva.is_empty() or nueva[nueva.size() - 1] != v:
				nueva.append(v)
		while nueva.size() > 1 and nueva[0] == nueva[nueva.size() - 1]:
			nueva.remove_at(nueva.size() - 1)
		if nueva.size() < 3:
			_quitar_cara(i)
		else:
			caras[i] = nueva
			i += 1
	_quitar_vertices(quitar.keys())
	return ""


## Anade la topologia de `otro` transformada por `t` (espacio de `otro` ->
## espacio de esta pieza). Ids nuevos; materiales compartidos se reutilizan.
## Devuelve {id_de_otro: id_nuevo} para vertices y caras.
func combinar(otro: Resource, t: Transform3D) -> Dictionary:
	var mapa := {}
	for k in otro.vertices.size():
		mapa[otro.ids_vertices[k]] = anadir_vertice(t * otro.vertices[k])
	var invertir := t.basis.determinant() < 0.0
	for i in otro.caras.size():
		var c := PackedInt32Array()
		for id in otro.caras[i]:
			c.append(mapa[id])
		if invertir:
			c.reverse()
		var m: int = otro.material_caras[i]
		if m >= 0:
			var mat: Material = otro.materiales[m]
			m = materiales.find(mat)
			if m < 0:
				materiales.append(mat)
				m = materiales.size() - 1
		mapa[otro.ids_caras[i]] = anadir_cara(c, m, transformar_uv(otro.uv_cara(i), t))
	return mapa


## UV afin de una cara expresado en otro espacio: si q = t * p, entonces
## u = a . p + w = a . t^-1(q) + w. Asi la textura acompana a la cara al
## combinar piezas con transformaciones distintas.
static func transformar_uv(uv: PackedFloat32Array, t: Transform3D) -> PackedFloat32Array:
	if uv.is_empty():
		return uv
	var inv := t.affine_inverse()
	var salida := PackedFloat32Array()
	for k in [0, 4]:
		var a := Vector3(uv[k], uv[k + 1], uv[k + 2])
		# a . (B q + o) = (B^T a) . q + a . o
		var na := inv.basis.transposed() * a
		salida.append_array([na.x, na.y, na.z, uv[k + 3] + a.dot(inv.origin)])
	return salida


## Suelda vertices a menos de `tol` (cada grupo en su vertice de id menor) y
## quita pares de caras con los mismos vertices y orientacion opuesta: dos
## solidos apoyados cara con cara pasan a ser uno. Devuelve cuantos pares de
## caras se quitaron.
func fusionar_coincidentes(tol: float) -> int:
	var orden := Array(ids_vertices)
	orden.sort()
	var grupo := {}
	for i in orden.size():
		var a: int = orden[i]
		if grupo.has(a):
			continue
		var lista := [a]
		for j in range(i + 1, orden.size()):
			var b: int = orden[j]
			if not grupo.has(b) and posicion(a).distance_to(posicion(b)) <= tol:
				lista.append(b)
				grupo[b] = a
		if lista.size() > 1:
			soldar_vertices(lista)
	# Caras opuestas: mismo conjunto de vertices, una recorrida al reves.
	var por_clave := {}
	for i in caras.size():
		var ids := Array(caras[i])
		ids.sort()
		var clave := str(ids)
		if not por_clave.has(clave):
			por_clave[clave] = []
		por_clave[clave].append(i)
	var quitar := []
	for clave in por_clave:
		var lista: Array = por_clave[clave]
		if lista.size() == 2 and _opuestas(caras[lista[0]], caras[lista[1]]):
			quitar.append_array(lista)
	quitar.sort()
	quitar.reverse()
	for i in quitar:
		_quitar_cara(i)
	_mapa_sucio = true
	var usados := {}
	for c in caras:
		for id in c:
			usados[id] = true
	var sueltos := []
	for id in ids_vertices:
		if not usados.has(id):
			sueltos.append(id)
	_quitar_vertices(sueltos)
	return quitar.size() / 2


static func _opuestas(a: PackedInt32Array, b: PackedInt32Array) -> bool:
	if a.size() != b.size():
		return false
	var n := a.size()
	var k := Array(b).find(a[0])
	if k < 0:
		return false
	for i in n:
		if a[i] != b[(k - i + n) % n]:
			return false
	return true


func _quitar_vertices(ids: Array) -> void:
	for id in ids:
		var k := indice_vertice(int(id))
		if k >= 0:
			vertices.remove_at(k)
			ids_vertices.remove_at(k)
			_mapa_sucio = true


## Inserta un vertice en la arista a-b (en las dos caras que la comparten).
func subdividir_arista(a: int, b: int, t: float) -> Dictionary:
	if indice_vertice(a) < 0 or indice_vertice(b) < 0:
		return {"error": "No existen los vertices %d y %d." % [a, b]}
	var afectadas := 0
	var m := -1
	for i in caras.size():
		var c := caras[i]
		for k in c.size():
			var x := c[k]
			var y := c[(k + 1) % c.size()]
			if (x == a and y == b) or (x == b and y == a):
				if m < 0:
					m = anadir_vertice(posicion(a).lerp(posicion(b), t))
				c.insert(k + 1, m)
				caras[i] = c
				afectadas += 1
				break
	if afectadas == 0:
		return {"error": "Los vertices %d y %d no forman una arista." % [a, b]}
	return {"vertice_nuevo": m, "caras_afectadas": afectadas}


## Corta una cara en dos por la diagonal a-b (dos vertices de la cara que no
## sean vecinos). La cara original conserva su id en la mitad que empieza en a.
func dividir_cara(idc: int, a: int, b: int) -> Dictionary:
	var i := indice_cara(idc)
	if i < 0:
		return {"error": "No existe la cara %d." % idc}
	var c := caras[i]
	var ka := c.find(a)
	var kb := c.find(b)
	if ka < 0 or kb < 0:
		return {"error": "Los vertices %d y %d deben pertenecer a la cara %d." % [a, b, idc]}
	var n := c.size()
	if absi(ka - kb) == 1 or absi(ka - kb) == n - 1:
		return {"error": "Los vertices %d y %d ya son vecinos: no hay diagonal que cortar." % [a, b]}
	var primera := PackedInt32Array()
	var k := ka
	while true:
		primera.append(c[k])
		if k == kb:
			break
		k = (k + 1) % n
	var segunda := PackedInt32Array()
	k = kb
	while true:
		segunda.append(c[k])
		if k == ka:
			break
		k = (k + 1) % n
	caras[i] = primera
	# Las dos mitades estan en el mismo plano: comparten la textura.
	var nueva := anadir_cara(segunda, material_caras[i], uv_cara(i).duplicate())
	return {"cara_nueva": nueva}


## Material de un conjunto de caras. Reutiliza el hueco si el material ya
## estaba en la lista.
func asignar_material(ids_c: Array, material: Material) -> String:
	var slot := -1
	if material != null:
		slot = materiales.find(material)
		if slot < 0:
			materiales.append(material)
			slot = materiales.size() - 1
	var objetivo := ids_c if not ids_c.is_empty() else Array(ids_caras)
	for idc in objetivo:
		var i := indice_cara(int(idc))
		if i < 0:
			return "No existe la cara %s." % idc
		material_caras[i] = slot
	return ""


# --- derivados --------------------------------------------------------------

## Malla con normales planas por cara, una superficie por material y UV por
## proyeccion de caja en espacio local.
func construir_malla() -> ArrayMesh:
	var malla := ArrayMesh.new()
	var por_slot := {}
	for i in caras.size():
		var s := material_caras[i] if i < material_caras.size() else -1
		if not por_slot.has(s):
			por_slot[s] = []
		por_slot[s].append(i)
	var slots := por_slot.keys()
	slots.sort()
	for s in slots:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for i in por_slot[s]:
			var n := normal_cara(i)
			var t := triangulos_cara(i)
			var propio := uv_cara(i)
			for k in range(0, t.size(), 3):
				# Orden antihorario (convenio de los datos) -> horario (Godot).
				for p in [t[k], t[k + 2], t[k + 1]]:
					st.set_normal(n)
					st.set_uv(_uv(p, n) if propio.is_empty() else evaluar_uv(propio, p))
					st.add_vertex(p)
		if s >= 0 and s < materiales.size():
			st.set_material(materiales[s])
		# La base tangente sigue las UV (tambien al girarlas o voltearlas).
		# Los mapas normales necesitan esta base ademas de la normal plana.
		st.generate_tangents()
		st.commit(malla)
	return malla


static func evaluar_uv(uv: PackedFloat32Array, p: Vector3) -> Vector2:
	return Vector2(uv[0] * p.x + uv[1] * p.y + uv[2] * p.z + uv[3], uv[4] * p.x + uv[5] * p.y + uv[6] * p.z + uv[7])


func _uv(p: Vector3, n: Vector3) -> Vector2:
	var a := n.abs()
	var esc := 1.0 / maxf(metros_por_uv, 1e-3)
	if a.y >= a.x and a.y >= a.z:
		return Vector2(p.x, p.z) * esc
	if a.x >= a.z:
		return Vector2(p.z, -p.y) * esc
	return Vector2(p.x, -p.y) * esc


func describir(base: Transform3D = Transform3D.IDENTITY, detalle := true) -> Dictionary:
	var v := validar()
	var d := {
		"etapa": etapa,
		"num_vertices": vertices.size(),
		"num_caras": caras.size(),
		"cerrada": es_cerrada(),
		"convexa": es_convexa(),
		"volumen": volumen(),
		"valida": v.errores.is_empty(),
		"errores": v.errores,
		"avisos": v.avisos,
		"materiales": materiales.map(func(m): return {"clase": m.get_class(), "ruta": m.resource_path} if m != null else null),
	}
	if detalle:
		var lv := []
		for i in vertices.size():
			var p: Vector3 = base * vertices[i]
			lv.append({"id": ids_vertices[i], "pos": [p.x, p.y, p.z]})
		var lc := []
		for i in caras.size():
			var n := (base.basis * normal_cara(i)).normalized()
			var c: Vector3 = base * centro_cara(i)
			lc.append({"id": ids_caras[i], "vertices": Array(caras[i]), "normal": [n.x, n.y, n.z], "centro": [c.x, c.y, c.z], "area": area_cara(i), "material": material_caras[i]})
		d["vertices"] = lv
		d["caras"] = lc
	return d
