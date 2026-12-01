@tool
extends RefCounted
## Identificadores estables de nodo.
##
## El nombre y la ruta cambian al renombrar o reparentar; la IA necesita una
## referencia que sobreviva a eso y al guardado. Se guarda como metadato del
## nodo, que el .tscn conserva.

const META := &"editor_nivel_id"


static func leer(nodo: Node) -> String:
	if nodo != null and nodo.has_meta(META):
		return str(nodo.get_meta(META))
	return ""


static func nuevo() -> String:
	# 12 bytes aleatorios en hexadecimal: suficiente para no colisionar dentro
	# de un nivel y corto para que la IA lo pueda copiar sin errores.
	var c := Crypto.new()
	return c.generate_random_bytes(12).hex_encode()


static func ruta(nodo: Node, raiz: Node) -> String:
	if nodo == null:
		return ""
	if raiz == null or nodo == raiz:
		return "."
	if not raiz.is_ancestor_of(nodo):
		return ""
	return str(raiz.get_path_to(nodo))


static func buscar(raiz: Node, id: String) -> Node:
	if raiz == null or id == "":
		return null
	if leer(raiz) == id:
		return raiz
	for hijo in raiz.get_children():
		var n := buscar(hijo, id)
		if n != null:
			return n
	return null


## Resuelve una referencia {"id": ...} o {"ruta": ...} o una cadena (id o ruta).
static func resolver(raiz: Node, ref: Variant) -> Node:
	if raiz == null or ref == null:
		return null
	if ref is Dictionary:
		if ref.has("id") and str(ref.id) != "":
			return buscar(raiz, str(ref.id))
		if ref.has("ruta"):
			return resolver_ruta(raiz, str(ref.ruta))
		if ref.has("nodo"):
			return buscar(raiz, str(ref.nodo))
		return null
	var texto := str(ref)
	var n := buscar(raiz, texto)
	if n != null:
		return n
	return resolver_ruta(raiz, texto)


static func resolver_ruta(raiz: Node, ruta_txt: String) -> Node:
	if ruta_txt == "" or ruta_txt == ".":
		return raiz
	return raiz.get_node_or_null(NodePath(ruta_txt))
