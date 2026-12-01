extends RefCounted
## Desplegado rigido por caras planas. No deforma la geometria ni corta
## aristas implicitamente. Rechaza ciclos incompatibles y solapes internos.
const Datos := preload("res://addons/editor_nivel/piezas/datos_pieza.gd")

static func clave(a: int, b: int) -> String:
	return "%d:%d" % [mini(a,b), maxi(a,b)]

static func aristas(d: Resource) -> Dictionary:
	var mapa := {}
	for i in d.caras.size():
		var c: PackedInt32Array = d.caras[i]
		for j in c.size():
			var a := int(c[j])
			var b := int(c[(j+1)%c.size()])
			var k := clave(a,b)
			if not mapa.has(k): mapa[k] = {"vertices":[mini(a,b),maxi(a,b)], "caras":[]}
			mapa[k].caras.append(i)
	return mapa

static func afin(x: Vector3, y: Vector3, origen: Vector3, u: Vector2, ex: Vector2, ey: Vector2) -> PackedFloat32Array:
	var a := x * ex.x + y * ey.x
	var b := x * ex.y + y * ey.y
	return PackedFloat32Array([a.x,a.y,a.z,u.x-a.dot(origen),b.x,b.y,b.z,u.y-b.dot(origen)])

static func poligono(d: Resource, cara: int, coef: PackedFloat32Array) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for p in d.posiciones_cara(cara): pts.append(Datos.evaluar_uv(coef,p))
	return pts

static func area(p: PackedVector2Array) -> float:
	var suma := 0.0
	for i in p.size(): suma += p[i].cross(p[(i+1)%p.size()])
	return absf(suma)*.5

static func ejecutar(d: Resource, costuras: Array, margen: float) -> Dictionary:
	if d.caras.size() > 512: return {"error":"El desplegado admite hasta 512 caras por pieza; divide la pieza."}
	for i in d.caras.size():
		if d.alabeo_cara(i) > .0001: return {"error":"La cara %s no es plana; triangulala antes de desplegar." % d.ids_caras[i]}
	var bordes := aristas(d)
	var cortes := {}
	for par in costuras:
		if not par is Array or par.size()!=2 or not (par[0] is int and par[1] is int): return {"error":"Cada costura necesita dos ids de vertice enteros."}
		var k := clave(par[0],par[1])
		if not bordes.has(k): return {"error":"Costura obsoleta o inexistente: " + k}
		cortes[k] = true
	var ady := {}
	for i in d.caras.size(): ady[i] = []
	for k in bordes:
		var b: Dictionary = bordes[k]
		if not cortes.has(k) and b.caras.size()==2:
			ady[b.caras[0]].append([b.caras[1],b.vertices])
			ady[b.caras[1]].append([b.caras[0],b.vertices])
	var mapas := {}
	var islas := []
	var rectangulos := []
	var area_total := 0.0
	var ancho_minimo := 0.0
	for semilla in d.caras.size():
		if mapas.has(semilla): continue
		var pts: PackedVector3Array = d.posiciones_cara(semilla)
		var x := (pts[1]-pts[0]).normalized()
		var y: Vector3 = d.normal_cara(semilla).cross(x).normalized()
		mapas[semilla] = afin(x,y,pts[0],Vector2.ZERO,Vector2.RIGHT,Vector2.DOWN)
		var cola := [semilla]
		var isla := []
		while not cola.is_empty():
			var i: int = cola.pop_front()
			isla.append(i)
			for arista in ady[i]:
				var j: int = arista[0]
				var p0: Vector3 = d.posicion(arista[1][0])
				var p1: Vector3 = d.posicion(arista[1][1])
				var u0 := Datos.evaluar_uv(mapas[i],p0)
				var u1 := Datos.evaluar_uv(mapas[i],p1)
				if mapas.has(j):
					if u0.distance_to(Datos.evaluar_uv(mapas[j],p0)) > .0001 or u1.distance_to(Datos.evaluar_uv(mapas[j],p1)) > .0001:
						return {"error":"Faltan costuras: el ciclo de caras no se puede abrir sin deformar. Marca mas aristas."}
					continue
				var ex := (u1-u0).normalized()
				var ey := Vector2(-ex.y,ex.x)
				var lado := ex.cross(Datos.evaluar_uv(mapas[i],d.centro_cara(i))-u0)
				var eje := (p1-p0).normalized()
				var otro: Vector3 = d.normal_cara(j).cross(eje).normalized()
				var signo := signf((d.centro_cara(j)-p0).dot(otro))
				if signo == 0 or absf(lado)<.000001: return {"error":"Cara degenerada junto a la costura."}
				ey *= -signf(lado)*signo
				mapas[j] = afin(eje,otro,p0,u0,ex,ey)
				cola.append(j)
		# Las caras de una misma isla tampoco pueden montarse unas sobre otras.
		for a in isla.size():
			for b in range(a+1,isla.size()):
				for inter in Geometry2D.intersect_polygons(poligono(d,isla[a],mapas[isla[a]]),poligono(d,isla[b],mapas[isla[b]])):
					if area(inter) > .00001: return {"error":"Hay solape dentro de una isla; anade costuras para separarla."}
		var minimo := Vector2(INF,INF)
		var maximo := -minimo
		for i in isla:
			for uv in poligono(d,i,mapas[i]):
				minimo = minimo.min(uv)
				maximo = maximo.max(uv)
		var tam := maximo-minimo
		rectangulos.append({"indices":isla,"minimo":minimo,"tamano":tam})
		area_total += (tam.x+margen)*(tam.y+margen)
		ancho_minimo = maxf(ancho_minimo,tam.x)
		islas.append(isla.map(func(i): return int(d.ids_caras[i])))
	# Filas ordenadas por altura: evita desperdiciar casi todo el atlas con
	# una tira horizontal larga cuando hay muchas caras separadas.
	rectangulos.sort_custom(func(a,b): return a.tamano.y>b.tamano.y)
	var objetivo := maxf(ancho_minimo,sqrt(area_total))
	var cursor := Vector2(margen,margen)
	var fila_alto := 0.0
	var limite := Vector2.ZERO
	for rect in rectangulos:
		if cursor.x>margen and cursor.x+rect.tamano.x>objetivo+margen:
			cursor.x = margen
			cursor.y += fila_alto+margen
			fila_alto = 0
		for i in rect.indices:
			mapas[i][3] += cursor.x-rect.minimo.x
			mapas[i][7] += cursor.y-rect.minimo.y
		limite = limite.max(cursor+rect.tamano)
		cursor.x += rect.tamano.x+margen
		fila_alto = maxf(fila_alto,rect.tamano.y)
	var escala := maxf(limite.x,limite.y)+margen
	if escala <= .00001: return {"error":"La pieza no tiene superficie util."}
	d._sincronizar_uv()
	for i in mapas:
		var c: PackedFloat32Array = mapas[i]
		for j in c.size(): c[j] /= escala
		d.uv_caras[i] = c
	return {"islas":islas, "caras":d.caras.size()}
