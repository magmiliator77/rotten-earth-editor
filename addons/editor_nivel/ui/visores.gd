@tool
extends RefCounted
## Los visores 3D del editor. Godot 4.7.2 crea siempre cuatro y oculta los
## que no usa la distribucion elegida (Vista > 1, 2, 3 o 4 visores). Antes REE
## usaba siempre el 0: con dos o cuatro visores las flechas se dibujaban y se
## agarraban con la camara del primero aunque el raton estuviera en otro.
## Lo comparten el plugin (raton y dibujo) y los comandos de interfaz (pruebas
## y API), para que resuelvan el visor exactamente igual.

const MAXIMO := 4


static func _ei() -> Object:
	return Engine.get_singleton(&"EditorInterface")


## {indice, vp, contenedor, camara, marco} de un visor visible, o {}.
static func datos(i: int) -> Dictionary:
	if i < 0 or i >= MAXIMO or _ei() == null:
		return {}
	var vp: SubViewport = _ei().get_editor_viewport_3d(i)
	if vp == null:
		return {}
	var contenedor := vp.get_parent() as Control
	if contenedor == null or not contenedor.is_visible_in_tree() or vp.get_camera_3d() == null or contenedor.size.x < 1.0 or contenedor.size.y < 1.0:
		return {}
	# La capa de dibujo cuelga del Node3DEditorViewport, padre del contenedor.
	return {"indice": i, "vp": vp, "contenedor": contenedor, "camara": vp.get_camera_3d(), "marco": contenedor.get_parent()}


static func visibles() -> Array:
	var lista := []
	for i in MAXIMO:
		var d := datos(i)
		if not d.is_empty():
			lista.append(d)
	return lista


## Visor bajo un punto de la ventana del editor, o {}.
static func en_punto(en_ventana: Vector2) -> Dictionary:
	for d in visibles():
		if d.contenedor.get_global_rect().has_point(en_ventana):
			return d
	return {}


## Visor al que pertenece la capa de dibujo que Godot pasa a
## _forward_3d_draw_over_viewport (se llama una vez por visor).
static func de_capa(capa: Control) -> Dictionary:
	for d in visibles():
		if d.marco != null and d.marco.is_ancestor_of(capa):
			return d
	return {}


## Punto de la ventana -> coordenadas del SubViewport, que son las de su
## camara (el visor puede renderizar a otra resolucion que el control). Fuera
## del rectangulo sigue valiendo: un arrastre que sale del visor conserva la
## proyeccion del visor donde empezo.
static func local(d: Dictionary, en_ventana: Vector2) -> Vector2:
	return (en_ventana - d.contenedor.get_global_rect().position) * (Vector2(d.vp.size) / d.contenedor.size)


## Inverso de local: punto del SubViewport -> ventana del editor.
static func a_ventana(d: Dictionary, en_vp: Vector2) -> Vector2:
	return d.contenedor.get_global_transform_with_canvas() * (en_vp * (d.contenedor.size / Vector2(d.vp.size)))


static func rect(d: Dictionary) -> Array:
	var r: Rect2 = d.contenedor.get_global_rect()
	return [r.position.x, r.position.y, r.size.x, r.size.y]
