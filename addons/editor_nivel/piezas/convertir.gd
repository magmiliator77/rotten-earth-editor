@tool
extends RefCounted
## Mallas -> DatosPieza.
##
## Suelda vertices por distancia y fusiona triangulos vecinos coplanares en
## caras poligonales, para que una pared importada se edite como una cara y
## no como veinte triangulos. Si un grupo coplanar no tiene un unico contorno
## (agujeros, contactos en un punto) se conservan sus triangulos.
##
## Una pieza SIEMPRE encierra volumen. Si la malla de origen no cierra, la
## conversion falla con el detalle de las aristas sin pareja: no se repara
## con colision a doble cara ni se marca como "abierta".
##
## Defecto corregido el 27/11/2026: GLTFDocument.generate_scene devuelve
## ArrayMesh con posiciones comprimidas (cuantizadas a 16 bits respecto a la
## caja de CADA superficie). Un mismo vertice compartido por dos materiales
## acababa en posiciones distintas a mas de 0,1 mm, la soldadura no lo unia y
## 19 de las 20 piezas "abiertas" del piloto lo eran solo por eso (la fuente
## Blender cierra en 229 de 233 mallas). Ahora importar_glb lee las
## superficies sin comprimir (ImporterMesh) y, si una malla ya viene
## comprimida, la soldadura se amplia al paso de cuantizacion.

const DatosPieza := preload("res://addons/editor_nivel/piezas/datos_pieza.gd")

const SOLDADURA := 1e-4
const SOLDADURA_ESTRICTA := 1e-6


## Superficies sin comprimir de un ImporterMesh (lo que lee importar_glb).
## conservar_uv: guarda el UV de la fuente por cara. Solo sirve si la fuente
## tiene UV coherentes por plano (nivel 1, exportado de Blender); en otro caso
## (CSG, cajas con UV por triangulo) impediria fundir las caras coplanares,
## asi que por defecto se usa la proyeccion de caja de siempre.
static func desde_importer_mesh(im: ImporterMesh, materiales_instancia: Array = [], etapa := "blockout", conservar_uv := false) -> Dictionary:
	var sup := []
	for s in im.get_surface_count():
		var mat: Material = im.get_surface_material(s)
		if mat == null and s < materiales_instancia.size():
			mat = materiales_instancia[s]
		sup.append({"arrays": im.get_surface_arrays(s), "material": mat, "primitiva": im.get_surface_primitive_type(s)})
	var r := desde_superficies(sup, etapa, SOLDADURA, conservar_uv)
	# Sin comprimir, un vertice compartido entre materiales llega con la misma
	# posicion exacta: basta soldar a 1 micra. La soldadura amplia (0,1 mm)
	# une a veces dos vertices distintos de Blender muy proximos y deja aristas
	# repetidas (nivel 1: Z03_Techo, Z08_Paredes, Z10_Paredes); entonces se
	# reintenta con la estricta.
	if r.has("error") and int(r.get("detalle", {}).get("repetidas", 0)) > 0:
		var estricta := desde_superficies(sup, etapa, SOLDADURA_ESTRICTA, conservar_uv)
		if not estricta.has("error"):
			estricta.avisos.append("Soldadura a %.0e m: la de %.0e m unia vertices distintos de la fuente." % [SOLDADURA_ESTRICTA, SOLDADURA])
			return estricta
	return r


## Malla ya construida (convertir_a_pieza). Si esta comprimida, la soldadura
## se amplia al paso de cuantizacion de su superficie mas grande.
static func desde_malla(malla: Mesh, etapa := "blockout", conservar_uv := false) -> Dictionary:
	if malla == null or malla.get_surface_count() == 0:
		return {"error": "La malla esta vacia."}
	var sup := []
	var soldadura := SOLDADURA
	var comprimida := false
	for s in malla.get_surface_count():
		sup.append({"arrays": malla.surface_get_arrays(s), "material": malla.surface_get_material(s), "primitiva": malla.surface_get_primitive_type(s)})
		if malla is ArrayMesh and (malla.surface_get_format(s) & Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES):
			comprimida = true
			var pos: PackedVector3Array = sup[-1].arrays[Mesh.ARRAY_VERTEX]
			var caja := AABB(pos[0], Vector3.ZERO) if pos.size() > 0 else AABB()
			for p in pos:
				caja = caja.expand(p)
			soldadura = maxf(soldadura, caja.get_longest_axis_size() / 65535.0 * 2.0)
	var r := desde_superficies(sup, etapa, soldadura, conservar_uv)
	if comprimida and r.has("datos"):
		r.avisos.append("La malla estaba comprimida: vertices soldados a %.4f m (paso de cuantizacion)." % soldadura)
	return r


## superficies: [{arrays, material, primitiva}]. Devuelve {datos, avisos} o
## {error, detalle}.
static func desde_superficies(superficies: Array, etapa: String, soldadura: float, conservar_uv := false) -> Dictionary:
	var d: Resource = DatosPieza.new()
	d.etapa = etapa
	var avisos := []
	var rejilla := {}
	var tris := []  # [a, b, c, slot], antihorario visto desde fuera
	for s in superficies.size():
		var sup: Dictionary = superficies[s]
		if sup.primitiva != Mesh.PRIMITIVE_TRIANGLES:
			return {"error": "La superficie %d no es de triangulos: no se puede garantizar el volumen." % s}
		var arrays: Array = sup.arrays
		var pos: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		if idx.is_empty():
			for k in pos.size():
				idx.append(k)
		var slot := -1
		if sup.material != null:
			slot = d.materiales.find(sup.material)
			if slot < 0:
				d.materiales.append(sup.material)
				slot = d.materiales.size() - 1
		var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV] if arrays.size() > Mesh.ARRAY_TEX_UV and arrays[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
		var ids := PackedInt32Array()
		for p in pos:
			ids.append(_soldar(d, rejilla, p, soldadura))
		for k in range(0, idx.size() - 2, 3):
			var a := ids[idx[k]]
			var b := ids[idx[k + 1]]
			var c := ids[idx[k + 2]]
			if a == b or b == c or a == c:
				continue
			# UV de la fuente como aplicacion afin del triangulo (exacta en sus
			# tres esquinas); sin UV en la fuente, proyeccion de caja.
			var mapa := PackedFloat32Array()
			if conservar_uv and uv.size() == pos.size():
				mapa = uv_afin(pos[idx[k]], pos[idx[k + 1]], pos[idx[k + 2]], uv[idx[k]], uv[idx[k + 1]], uv[idx[k + 2]])
			# Godot: horario = delantera. Datos: antihorario desde fuera.
			tris.append([a, c, b, slot, mapa])
	if tris.is_empty():
		return {"error": "La malla no tiene triangulos validos."}
	var gemelos := _quitar_laminas(tris)
	if gemelos > 0:
		avisos.append("Se quitaron %d pares de triangulos identicos con orientacion opuesta (laminas de volumen cero de la fuente)." % gemelos)
	var separadas := _separar_aristas_compartidas(d, tris)
	if separadas > 0:
		avisos.append("%d aristas compartidas por dos solidos que solo se tocan en ellas: se separan (mismos puntos, vertices propios en cada solido)." % separadas)
	var cierre := _cierre(tris)
	if cierre.sin_pareja > 0 or cierre.repetidas > 0:
		return {"error": "La malla de origen no cierra volumen: %d aristas sin pareja y %d repetidas." % [cierre.sin_pareja, cierre.repetidas], "detalle": cierre}
	_fusionar_coplanares(d, tris)
	_quitar_sueltos(d)
	d.orientar_hacia_fuera()
	return {"datos": d, "avisos": avisos}


## Soldadura por distancia (no por redondeo: dos puntos a 0,01 mm a cada lado
## de un borde de celda no se unirian redondeando).
static func _soldar(d: Resource, rejilla: Dictionary, p: Vector3, tol: float) -> int:
	var celda := Vector3i((p / tol).floor())
	for x in range(-1, 2):
		for y in range(-1, 2):
			for z in range(-1, 2):
				var vecina := celda + Vector3i(x, y, z)
				if not rejilla.has(vecina):
					continue
				for id in rejilla[vecina]:
					if d.posicion(id).distance_to(p) <= tol:
						return id
	var nuevo: int = d.anadir_vertice(p)
	if not rejilla.has(celda):
		rejilla[celda] = []
	rejilla[celda].append(nuevo)
	return nuevo


## Un triangulo y su gemelo invertido (mismos vertices, orden opuesto) son una
## lamina sin volumen: aportan volumen opuesto y sus aristas se emparejan entre
## si. Quitarlos no cambia la forma. Dos copias con la MISMA orientacion no se
## tocan: eso es un defecto real y el cierre lo rechazara.
static func _quitar_laminas(tris: Array) -> int:
	var por_clave := {}
	for i in tris.size():
		var t: Array = tris[i]
		var orden := [t[0], t[1], t[2]]
		orden.sort()
		var clave := Vector3i(orden[0], orden[1], orden[2])
		if not por_clave.has(clave):
			por_clave[clave] = []
		por_clave[clave].append(i)
	var quitar := {}
	for clave in por_clave:
		var lista: Array = por_clave[clave]
		var directos := []
		var inversos := []
		var ref: Array = tris[lista[0]]
		for i in lista:
			if _misma_orientacion(tris[i], ref):
				directos.append(i)
			else:
				inversos.append(i)
		for k in mini(directos.size(), inversos.size()):
			quitar[directos[k]] = true
			quitar[inversos[k]] = true
	if quitar.is_empty():
		return 0
	var restantes := []
	for i in tris.size():
		if not quitar.has(i):
			restantes.append(tris[i])
	tris.clear()
	tris.append_array(restantes)
	return quitar.size() / 2


static func _misma_orientacion(t: Array, ref: Array) -> bool:
	for k in 3:
		if t[k] == ref[0] and t[(k + 1) % 3] == ref[1]:
			return true
	return false


## Una arista usada dos veces en cada sentido (cuatro triangulos) es la de dos
## solidos que se tocan solo a lo largo de ella; la fuente los tenia con
## vertices distintos en el mismo punto, pero el glTF parte los vertices por
## esquina y la soldadura los une (nivel 1: Z03_Techo, Z08_Paredes,
## Z10_Paredes). Se separan por componentes conexas a traves de aristas
## normales: si los cuatro triangulos quedan en dos solidos con un triangulo de
## cada sentido, el segundo solido recibe vertices propios en los extremos de la
## arista. La forma no cambia y cada solido sigue cerrado. Si no se puede
## separar asi, no se toca y el cierre la rechaza.
static func _separar_aristas_compartidas(d: Resource, tris: Array) -> int:
	var dirigidas := {}
	for i in tris.size():
		var t: Array = tris[i]
		for k in 3:
			var e := Vector2i(t[k], t[(k + 1) % 3])
			if not dirigidas.has(e):
				dirigidas[e] = []
			dirigidas[e].append(i)
	var malas := []
	for e in dirigidas:
		if dirigidas[e].size() == 2 and dirigidas.get(Vector2i(e.y, e.x), []).size() == 2 and e.x < e.y:
			malas.append(e)
	if malas.is_empty():
		return 0
	# Componentes conexas por aristas normales (una vez en cada sentido).
	var padre := range(tris.size())
	var buscar := func(i: int) -> int:
		while padre[i] != i:
			padre[i] = padre[padre[i]]
			i = padre[i]
		return i
	for e in dirigidas:
		var inversa: Array = dirigidas.get(Vector2i(e.y, e.x), [])
		if dirigidas[e].size() == 1 and inversa.size() == 1:
			var ri: int = buscar.call(dirigidas[e][0])
			var rj: int = buscar.call(inversa[0])
			if ri != rj:
				padre[ri] = rj
	var separadas := 0
	for e in malas:
		var ida: Array = dirigidas[e]
		var vuelta: Array = dirigidas[Vector2i(e.y, e.x)]
		var solidos := {}
		for i in ida + vuelta:
			var r: int = buscar.call(i)
			if not solidos.has(r):
				solidos[r] = [0, 0]
		for i in ida:
			solidos[buscar.call(i)][0] += 1
		for i in vuelta:
			solidos[buscar.call(i)][1] += 1
		if solidos.size() != 2 or solidos.values().any(func(x): return x != [1, 1]):
			continue
		var otro: int = solidos.keys()[1]
		var nuevo_a: int = d.anadir_vertice(d.posicion(e.x))
		var nuevo_b: int = d.anadir_vertice(d.posicion(e.y))
		for i in tris.size():
			if buscar.call(i) != otro:
				continue
			var t: Array = tris[i]
			for k in 3:
				if t[k] == e.x:
					t[k] = nuevo_a
				elif t[k] == e.y:
					t[k] = nuevo_b
		separadas += 1
	return separadas


static func _cierre(tris: Array) -> Dictionary:
	var aristas := {}
	for t in tris:
		for k in 3:
			var e := Vector2i(t[k], t[(k + 1) % 3])
			aristas[e] = aristas.get(e, 0) + 1
	var sin_pareja := 0
	var repetidas := 0
	var ejemplos := []
	for e in aristas:
		if aristas[e] > 1:
			repetidas += 1
		elif not aristas.has(Vector2i(e.y, e.x)):
			sin_pareja += 1
			if ejemplos.size() < 5:
				ejemplos.append([e.x, e.y])
	return {"sin_pareja": sin_pareja, "repetidas": repetidas, "ejemplos": ejemplos}


static func _quitar_sueltos(d: Resource) -> void:
	var usados := {}
	for c in d.caras:
		for id in c:
			usados[id] = true
	var sueltos := []
	for id in d.ids_vertices:
		if not usados.has(id):
			sueltos.append(id)
	if not sueltos.is_empty():
		d._quitar_vertices(sueltos)


static func _normal(d: Resource, t: Array) -> Vector3:
	var a: Vector3 = d.posicion(t[0])
	return (d.posicion(t[1]) - a).cross(d.posicion(t[2]) - a)


static func _fusionar_coplanares(d: Resource, tris: Array) -> void:
	var n := tris.size()
	var normales := []
	var areas := []
	for t in tris:
		var nn := _normal(d, t)
		normales.append(nn.normalized())
		areas.append(nn.length() * 0.5)
	# Triangulos sin area util (tres vertices casi alineados): su normal no
	# es fiable y, solos, serian una cara sin area que la validacion rechaza.
	# Se unen a la cara vecina por su arista mas larga: el vertice del medio
	# queda como un vertice mas del contorno de esa cara y la forma no cambia.
	# Umbral: el de cara_degenerada en DatosPieza.validar, con margen.
	var caja := AABB(d.vertices[0], Vector3.ZERO) if d.vertices.size() > 0 else AABB()
	for p in d.vertices:
		caja = caja.expand(p)
	var umbral := 1e-9 * maxf(caja.size.length_squared(), 1e-6)
	var degenerado := []
	for i in n:
		degenerado.append(areas[i] < umbral)
	# Triangulo degenerado -> triangulo vecino al que se une.
	var destino := {}
	# Arista no dirigida -> triangulos que la usan.
	var por_arista := {}
	for i in n:
		var t: Array = tris[i]
		for k in 3:
			var x: int = t[k]
			var y: int = t[(k + 1) % 3]
			var clave := Vector2i(mini(x, y), maxi(x, y))
			if not por_arista.has(clave):
				por_arista[clave] = []
			por_arista[clave].append(i)
	var padre := range(n)
	var buscar := func(i: int) -> int:
		while padre[i] != i:
			padre[i] = padre[padre[i]]
			i = padre[i]
		return i
	for i in n:
		if not degenerado[i]:
			continue
		var t: Array = tris[i]
		var mejor := Vector2i(-1, -1)
		var largo := -1.0
		for k in 3:
			var x: int = t[k]
			var y: int = t[(k + 1) % 3]
			var l: float = d.posicion(x).distance_to(d.posicion(y))
			if l > largo:
				largo = l
				mejor = Vector2i(mini(x, y), maxi(x, y))
		var vecinos: Array = por_arista.get(mejor, [])
		if vecinos.size() == 2:
			var j: int = vecinos[0] if vecinos[1] == i else vecinos[1]
			destino[i] = j
			var ri: int = buscar.call(i)
			var rj: int = buscar.call(j)
			if ri != rj:
				padre[ri] = rj
	# Crecimiento desde una semilla: cada triangulo que entra se compara con la
	# SEMILLA (plano, material y UV), no con su vecino. Comparar por pares
	# dejaba acumular pequenas diferencias de UV a lo largo de una tira
	# coplanar (enlaces del nivel 1) y la cara fusionada perdia la textura.
	var region := []
	region.resize(n)
	region.fill(-1)
	for semilla in n:
		if degenerado[semilla] or region[semilla] >= 0:
			continue
		region[semilla] = semilla
		var normal: Vector3 = normales[semilla]
		var plano_d: float = normal.dot(d.posicion(tris[semilla][0]))
		var cola := [semilla]
		while not cola.is_empty():
			var i: int = cola.pop_back()
			var t: Array = tris[i]
			for k in 3:
				var x: int = t[k]
				var y: int = t[(k + 1) % 3]
				var lista: Array = por_arista.get(Vector2i(mini(x, y), maxi(x, y)), [])
				if lista.size() != 2:
					continue
				var j: int = lista[0] if lista[1] == i else lista[1]
				if region[j] >= 0 or degenerado[j]:
					continue
				if tris[j][3] != tris[semilla][3] or normal.dot(normales[j]) < 0.99999:
					continue
				# Misma textura que la semilla: una costura de UV deja caras
				# distintas, o la cara fusionada perderia los UV.
				if not _mismo_uv(d, tris[semilla], tris[j]):
					continue
				# Mismo plano (no solo paralelos).
				var fuera := false
				for v in tris[j].slice(0, 3):
					if absf(normal.dot(d.posicion(v)) - plano_d) > 1e-4:
						fuera = true
				if fuera:
					continue
				region[j] = semilla
				var ri: int = buscar.call(j)
				var rj: int = buscar.call(semilla)
				if ri != rj:
					padre[ri] = rj
				cola.append(j)
	var grupos := {}
	for i in n:
		var r: int = buscar.call(i)
		if not grupos.has(r):
			grupos[r] = []
		grupos[r].append(i)
	for r in grupos:
		var miembros: Array = grupos[r]
		var contorno := _contorno(tris, miembros)
		# Material y UV de un miembro con area (el degenerado no los define).
		var rep: int = miembros[0]
		for i in miembros:
			if not degenerado[i]:
				rep = i
				break
		if contorno.size() >= 3 and miembros.size() > 1:
			d.anadir_cara(PackedInt32Array(contorno), tris[rep][3], tris[rep][4])
			# Un contorno que se toca a si mismo (por ejemplo con un vertice
			# absorbido de un triangulo degenerado) puede triangularse con el
			# area correcta pero cubriendo otra region: quedaria un hueco
			# visible (nivel 1: Z06_Techo). Si la triangulacion no cubre el
			# centro de cada triangulo fuente, la cara se deshace en ellos.
			if not _cubre(d, d.caras.size() - 1, tris, miembros, degenerado):
				d._quitar_cara(d.caras.size() - 1)
				# Un triangulo por cara, cada uno con los degenerados que se le
				# unieron: su vertice del medio sigue en el contorno y las caras
				# vecinas, que lo usan, siguen cosidas.
				var sub := {}
				for i in miembros:
					var j: int = i
					var pasos := 0
					while degenerado[j] and destino.has(j) and pasos < 8:
						j = destino[j]
						pasos += 1
					if not sub.has(j):
						sub[j] = []
					sub[j].append(i)
				for j in sub:
					var cont := _contorno(tris, sub[j]) if not degenerado[j] else []
					if cont.size() >= 3:
						d.anadir_cara(PackedInt32Array(cont), tris[j][3], tris[j][4])
					else:
						for i in sub[j]:
							d.anadir_cara(PackedInt32Array(tris[i].slice(0, 3)), tris[i][3], tris[i][4])
		elif contorno.size() >= 3:
			d.anadir_cara(PackedInt32Array(contorno), tris[rep][3], tris[rep][4])
		else:
			for i in miembros:
				d.anadir_cara(PackedInt32Array(tris[i].slice(0, 3)), tris[i][3], tris[i][4])


## La triangulacion de un contorno que se toca a si mismo depende de su
## sentido, y orientar_hacia_fuera puede invertirlo despues: se exige que
## cubra en los dos sentidos.
static func _cubre(d: Resource, cara: int, tris: Array, miembros: Array, degenerado: Array) -> bool:
	if not _cubre_sentido(d, cara, tris, miembros, degenerado):
		return false
	var original: PackedInt32Array = d.caras[cara]
	var invertida := original.duplicate()
	invertida.reverse()
	d.caras[cara] = invertida
	var ok := _cubre_sentido(d, cara, tris, miembros, degenerado)
	d.caras[cara] = original
	return ok


static func _cubre_sentido(d: Resource, cara: int, tris: Array, miembros: Array, degenerado: Array) -> bool:
	var t: PackedVector3Array = d.triangulos_cara(cara)
	# Triangulos solapados (y por tanto un hueco en otro sitio): la suma de
	# sus areas supera la de los triangulos fuente. Z06_Techo del nivel 1
	# sobraba 0,04 m2 en 153 m2.
	var suma := 0.0
	for k in range(0, t.size(), 3):
		suma += (t[k + 1] - t[k]).cross(t[k + 2] - t[k]).length() * 0.5
	var fuente := 0.0
	for i in miembros:
		var a: Vector3 = d.posicion(tris[i][0])
		fuente += (d.posicion(tris[i][1]) - a).cross(d.posicion(tris[i][2]) - a).length() * 0.5
	if absf(suma - fuente) > 2e-5 * fuente + 1e-7:
		return false
	var n: Vector3 = d.normal_cara(cara)
	var u := (n.cross(Vector3.UP) if absf(n.y) < 0.9 else n.cross(Vector3.RIGHT)).normalized()
	var v := n.cross(u)
	var planos := PackedVector2Array()
	for p in t:
		planos.append(Vector2(p.dot(u), p.dot(v)))
	for i in miembros:
		if degenerado[i]:
			continue
		var p0: Vector3 = d.posicion(tris[i][0])
		var p1: Vector3 = d.posicion(tris[i][1])
		var p2: Vector3 = d.posicion(tris[i][2])
		# Centro y tres puntos interiores hacia cada esquina. Con tolerancia,
		# porque en un cuadrado partido por la otra diagonal el centro cae
		# justo sobre la arista comun; varios puntos, porque un solo punto en
		# un borde de una triangulacion equivocada la daria por buena.
		for pesos in [Vector3(1, 1, 1) / 3.0, Vector3(0.6, 0.2, 0.2), Vector3(0.2, 0.6, 0.2), Vector3(0.2, 0.2, 0.6)]:
			var c: Vector3 = p0 * pesos.x + p1 * pesos.y + p2 * pesos.z
			var q := Vector2(c.dot(u), c.dot(v))
			var dentro := false
			for k in range(0, planos.size(), 3):
				if _dentro_tolerante(q, planos[k], planos[k + 1], planos[k + 2]):
					dentro = true
					break
			if not dentro:
				return false
	return true


static func _dentro_tolerante(q: Vector2, a: Vector2, b: Vector2, c: Vector2) -> bool:
	var area := (b - a).cross(c - a)
	if absf(area) < 1e-12:
		return false
	var l1 := (b - q).cross(c - q) / area
	var l2 := (c - q).cross(a - q) / area
	var l3 := 1.0 - l1 - l2
	const TOL := -1e-5
	return l1 >= TOL and l2 >= TOL and l3 >= TOL


## UV de un triangulo como aplicacion afin u = a.p + aw, v = b.p + bw sin
## variacion a lo largo de la normal (formato de DatosPieza.uv_caras). Con la
## base dual de (e1, e2, n): d1 . e1 = 1, d1 . e2 = 0, d1 . n = 0 y al reves
## para d2. Triangulo sin area: vacio (proyeccion de caja).
static func uv_afin(p0: Vector3, p1: Vector3, p2: Vector3, t0: Vector2, t1: Vector2, t2: Vector2) -> PackedFloat32Array:
	var e1 := p1 - p0
	var e2 := p2 - p0
	var n := e1.cross(e2)
	var nn := n.length_squared()
	if nn < 1e-14:
		return PackedFloat32Array()
	var d1 := e2.cross(n) / nn
	var d2 := n.cross(e1) / nn
	var salida := PackedFloat32Array()
	for eje in 2:
		var a := d1 * (t1[eje] - t0[eje]) + d2 * (t2[eje] - t0[eje])
		salida.append_array([a.x, a.y, a.z, t0[eje] - a.dot(p0)])
	return salida


## Dos triangulos comparten textura si la aplicacion de uno reproduce los UV
## del otro en sus esquinas (2e-4 de UV: menos de 1 mm con 4 m por textura).
static func _mismo_uv(d: Resource, ti: Array, tj: Array) -> bool:
	var a: PackedFloat32Array = ti[4]
	var b: PackedFloat32Array = tj[4]
	if a.is_empty() or b.is_empty():
		return a.is_empty() and b.is_empty()
	for v in tj.slice(0, 3):
		var p: Vector3 = d.posicion(v)
		if DatosPieza.evaluar_uv(a, p).distance_to(DatosPieza.evaluar_uv(b, p)) > 2e-4:
			return false
	return true


## Contorno unico de un grupo de triangulos, o [] si no lo hay.
static func _contorno(tris: Array, miembros: Array) -> Array:
	if miembros.size() == 1:
		return tris[miembros[0]].slice(0, 3)
	var dirigidas := {}
	for i in miembros:
		var t: Array = tris[i]
		for k in 3:
			dirigidas[Vector2i(t[k], t[(k + 1) % 3])] = true
	var siguiente := {}
	for e in dirigidas:
		if dirigidas.has(Vector2i(e.y, e.x)):
			continue
		if siguiente.has(e.x):
			return []  # dos salidas desde un vertice: contorno no simple
		siguiente[e.x] = e.y
	if siguiente.is_empty():
		return []
	var inicio: int = siguiente.keys()[0]
	var lista := [inicio]
	var actual: int = siguiente[inicio]
	while actual != inicio:
		if lista.size() > siguiente.size() or not siguiente.has(actual):
			return []
		lista.append(actual)
		actual = siguiente[actual]
	if lista.size() != siguiente.size():
		return []  # hay mas de un contorno (agujero)
	return lista
