extends RefCounted
## Proyeccion afin por cara, en coordenadas mundiales. Une caras coplanares
## por bordes compartidos (tambien losas con un pequeno solape de encaje).
## Opcionalmente despliega esquinas alrededor del borde. Los ciclos que no
## pueden cerrarse conservan una costura explicita en vez de deformar el UV.

const TOL := 0.06
const MAX_CARAS := 12000

static func _base(n: Vector3, metros: float) -> Array:
	var a := n.abs()
	var e := 1.0 / maxf(metros,0.001)
	if a.y >= a.x and a.y >= a.z: return [Vector3(e,0,0),Vector3(0,0,e),Vector2.ZERO]
	if a.x >= a.z: return [Vector3(0,0,e),Vector3(0,-e,0),Vector2.ZERO]
	return [Vector3(e,0,0),Vector3(0,-e,0),Vector2.ZERO]

static func _global(f: Dictionary) -> Array:
	var c: PackedFloat32Array = f.p.datos.uv_cara(f.i)
	if c.is_empty():
		var base := _base(f.p.datos.normal_cara(f.i),f.p.datos.metros_por_uv)
		c = PackedFloat32Array([base[0].x,base[0].y,base[0].z,0,base[1].x,base[1].y,base[1].z,0])
	var inv: Transform3D = f.p.global_transform.affine_inverse()
	var u := inv.basis.transposed()*Vector3(c[0],c[1],c[2])
	var v := inv.basis.transposed()*Vector3(c[4],c[5],c[6])
	return [u,v,Vector2(c[3],c[7])+Vector2(Vector3(c[0],c[1],c[2]).dot(inv.origin),Vector3(c[4],c[5],c[6]).dot(inv.origin))]

static func _local(f: Dictionary, c: Array) -> PackedFloat32Array:
	var xf: Transform3D = f.p.global_transform
	var u: Vector3 = xf.basis.transposed()*c[0]
	var v: Vector3 = xf.basis.transposed()*c[1]
	var o: Vector2 = c[2]+Vector2(c[0].dot(xf.origin),c[1].dot(xf.origin))
	return PackedFloat32Array([u.x,u.y,u.z,o.x,v.x,v.y,v.z,o.y])

static func _borde(a: Dictionary,b: Dictionary, esquinas: bool) -> Array:
	if not a.caja.grow(TOL).intersects(b.caja.grow(TOL)): return []
	var dot: float = a.n.dot(b.n)
	if dot < -0.5 or (not esquinas and dot < 0.999): return []
	if dot > 0.999 and absf(a.n.dot(b.pts[0]-a.pts[0])) > TOL: return []
	for i in a.pts.size():
		var p: Vector3 = a.pts[i]
		var q: Vector3 = a.pts[(i+1)%a.pts.size()]
		var eje := (q-p).normalized()
		for j in b.pts.size():
			var r: Vector3 = b.pts[j]
			var s: Vector3 = b.pts[(j+1)%b.pts.size()]
			if absf(eje.dot((s-r).normalized())) < 0.999: continue
			if (r-p).cross(eje).length() > TOL or (s-p).cross(eje).length() > TOL: continue
			var lo := maxf(0,minf((r-p).dot(eje),(s-p).dot(eje)))
			var hi := minf((q-p).length(),maxf((r-p).dot(eje),(s-p).dot(eje)))
			if hi-lo > 0.01: return [p+eje*lo,eje]
	return []

static func plan(raiz: Node, objetivos: Array, esquinas := false) -> Dictionary:
	var elegidos := {}
	for o in objetivos:
		for id in (Array(o[0].datos.ids_caras) if o[1].is_empty() else o[1]):
			elegidos[str(o[0].get_instance_id())+":"+str(id)] = true
	var caras := []
	var pila: Array[Node] = [raiz]
	while not pila.is_empty():
		var p: Node = pila.pop_back()
		pila.append_array(p.get_children())
		if not p.has_method("_es_pieza_roca") or p.datos == null: continue
		if absf(p.global_transform.basis.determinant())<1e-8: continue
		for i in p.datos.caras.size():
			var ranura: int = p.datos.material_caras[i]
			if ranura<0 or ranura>=p.datos.materiales.size(): continue
			var mat: Material = p.datos.materiales[ranura]
			if mat == null: continue
			var pts := PackedVector3Array()
			for v in p.datos.posiciones_cara(i): pts.append(p.global_transform*v)
			if pts.size()<3: continue
			var caja := AABB(pts[0],Vector3.ZERO)
			for v in pts: caja = caja.expand(v)
			var n: Vector3 = (p.global_transform.basis.inverse().transposed()*p.datos.normal_cara(i)).normalized()
			var id: int = p.datos.ids_caras[i]
			caras.append({"p":p,"i":i,"id":id,"pts":pts,"n":n,"caja":caja,"mat":mat,"seleccionada":elegidos.has(str(p.get_instance_id())+":"+str(id))})
			if caras.size()>MAX_CARAS: return {"error":{"codigo":"limite","mensaje":"Demasiadas caras para alinear de una vez."}}
	var vistos := {}
	var cambios := {}
	var costuras := 0
	var islas := 0
	for inicio in caras.size():
		if not caras[inicio].seleccionada or vistos.has(inicio): continue
		# Buscar una cara vecina no seleccionada como referencia estable.
		var semilla := inicio
		for j in caras.size():
			if caras[j].seleccionada or caras[j].mat != caras[inicio].mat: continue
			if not _borde(caras[inicio],caras[j],esquinas).is_empty():
				semilla = j
				break
		if vistos.has(semilla): continue
		islas += 1
		var cola := [semilla]
		vistos[semilla] = _global(caras[semilla])
		while not cola.is_empty():
			var k: int = cola.pop_front()
			var f: Dictionary = caras[k]
			var coef: Array = vistos[k]
			var pid: int = f.p.get_instance_id()
			if k != semilla or f.seleccionada:
				if not cambios.has(pid): cambios[pid] = {"pieza":f.p,"caras":{}}
				cambios[pid].caras[f.id] = _local(f,coef)
			for j in caras.size():
				if j == k or caras[j].mat != f.mat: continue
				var b := _borde(f,caras[j],esquinas)
				if b.is_empty(): continue
				var rot := Basis.IDENTITY
				if f.n.dot(caras[j].n)<0.999:
					rot = Basis(b[1],(caras[j].n as Vector3).signed_angle_to(f.n,b[1]))
				var u: Vector3 = rot.transposed()*coef[0]
				var v: Vector3 = rot.transposed()*coef[1]
				var t: Vector2 = coef[2]+Vector2((coef[0]-u).dot(b[0]),(coef[1]-v).dot(b[0]))
				if vistos.has(j):
					var previo: Array = vistos[j]
					for punto in [b[0],b[0]+b[1]]:
						var uv0: Vector2 = previo[2]+Vector2(previo[0].dot(punto),previo[1].dot(punto))
						var uv1: Vector2 = t+Vector2(u.dot(punto),v.dot(punto))
						if uv0.distance_to(uv1)>0.001:
							costuras += 1
							break
					continue
				vistos[j] = [u,v,t]
				cola.append(j)
	return {"cambios":cambios.values(),"caras":vistos.size(),"islas":islas,"costuras":costuras/2}
