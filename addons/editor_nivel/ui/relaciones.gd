@tool
extends RefCounted
## Lineas en el visor entre emisores y destinos (R4, «relaciones visibles»):
## con una zona o interruptor seleccionado se ve a que activa; con una puerta,
## quien la activa y que llave la abre; con una llave, que puertas abre.
## Equivalente legible de los TID numericos de Turok (manual pp. 40-42).

const Ids := preload("res://addons/editor_nivel/nucleo/ids.gd")
const COLOR_ACTIVA := Color(0.1, 0.85, 0.95)
const COLOR_LLAVE := Color(1.0, 0.8, 0.1)
const COLOR_ROTO := Color(1.0, 0.25, 0.2)


static func _todos(raiz: Node) -> Array:
	var l := []
	var pila: Array[Node] = [raiz]
	while not pila.is_empty():
		var n: Node = pila.pop_back()
		if n is Node3D and (("destinos" in n and (n.has_method("_es_zona_ree") or n.has_method("_es_interruptor_ree"))) or n.has_method("_es_mecanismo_ree") or n.has_method("_es_llave_ree")):
			l.append(n)
		pila.append_array(n.get_children())
	return l


## [{desde: Vector3, hasta: Vector3, color, texto}] de los nodos seleccionados.
static func lineas(seleccion: Array, raiz: Node) -> Array:
	var res := []
	if raiz == null or seleccion.is_empty():
		return res
	var todos := _todos(raiz)
	var vistos := {}
	for sel in seleccion:
		if not (sel is Node3D):
			continue
		for n in todos:
			# Emisor -> destino, si el seleccionado es uno de los dos extremos.
			if "destinos" in n and n.has_method("activar") == false:
				for id in n.destinos:
					var d: Node = Ids.buscar(raiz, id)
					if n == sel or d == sel:
						var clave := "%s>%s" % [n.get_instance_id(), id]
						if vistos.has(clave):
							continue
						vistos[clave] = true
						if d is Node3D:
							res.append({"desde": n.global_position, "hasta": d.global_position, "color": COLOR_ACTIVA, "texto": "%s -> %s" % [n.name, d.name]})
						elif n == sel:
							res.append({"desde": n.global_position, "hasta": n.global_position + Vector3.UP * 2.0, "color": COLOR_ROTO, "texto": "%s -> ? (no existe)" % n.name})
			# Llave -> puertas con su cerradura.
			if n.has_method("_es_llave_ree"):
				for p in todos:
					if p.has_method("_es_mecanismo_ree") and str(p.cerradura) != "" and str(p.cerradura) == str(n.llave) and (n == sel or p == sel):
						var clave2 := "%s>%s" % [n.get_instance_id(), p.get_instance_id()]
						if not vistos.has(clave2):
							vistos[clave2] = true
							res.append({"desde": n.global_position, "hasta": p.global_position, "color": COLOR_LLAVE, "texto": "llave %s -> %s" % [n.llave, p.name]})
	return res


static func dibujar(overlay: Control, camara: Camera3D, lista: Array, k: Vector2) -> void:
	var fuente := overlay.get_theme_default_font()
	for l in lista:
		if camara.is_position_behind(l.desde) or camara.is_position_behind(l.hasta):
			continue
		var a: Vector2 = camara.unproject_position(l.desde) * k
		var b: Vector2 = camara.unproject_position(l.hasta) * k
		overlay.draw_line(a, b, Color(0, 0, 0, 0.7), 5.0, true)
		overlay.draw_dashed_line(a, b, l.color, 2.5, 10.0)
		# Punta en el destino: se lee hacia donde va la relacion.
		var dir := (b - a).normalized()
		var lado := Vector2(-dir.y, dir.x) * 6.0
		overlay.draw_colored_polygon(PackedVector2Array([b, b - dir * 14.0 + lado, b - dir * 14.0 - lado]), l.color)
		overlay.draw_string(fuente, (a + b) * 0.5 + Vector2(6, -6), l.texto, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, l.color)
