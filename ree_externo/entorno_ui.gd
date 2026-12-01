extends RefCounted
const Estilo := preload("res://ree_externo/estilo.gd")
## Formularios de B/C consumen el mismo esquema que la API.
const Formulario := preload("res://ree_externo/formulario.gd")
const Ambiente := preload("res://addons/editor_nivel/comandos/ambiente.gd")
var _editor: WeakRef
var ambiente
var enemigo
var catalogo_texto: Label
var preajuste: OptionButton
var _mostrado := {}
func _init(editor) -> void: _editor = weakref(editor)
func ed(): return _editor.get_ref()

func _columna(nombre: String) -> VBoxContainer:
	var sc := ScrollContainer.new()
	sc.name = nombre
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	ed()._panel_der.add_child(sc)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(col)
	return col

func _nota(col: Node, t: String) -> Label:
	var l := Label.new()
	l.text = t
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(l)
	return l

func montar() -> void:
	var e = ed()
	var col := _columna("Ambiente")
	_nota(col, "Ambiente del mapa: se guarda y se ve en el visor. Hora orienta el sol; no ejecuta un reloj. Clima sin lluvia ni nieve.")
	preajuste = OptionButton.new()
	for t in Ambiente.PREAJUSTES: preajuste.add_item(str(t).replace("_", " ").capitalize())
	col.add_child(preajuste)
	var aplicar := Button.new()
	aplicar.text = "Aplicar preajuste"
	col.add_child(aplicar)
	aplicar.pressed.connect(func(): e._ejecutar("configurar_ambiente", {"preajuste": Ambiente.PREAJUSTES.keys()[preajuste.selected]}))
	ambiente = Formulario.new()
	col.add_child(ambiente)
	ambiente.construir(e.servicio, "configurar_ambiente", Ambiente.BASE.keys(), Ambiente.BASE, "Aplicar ambiente")
	ambiente.enviado.connect(func(c, a): e._ejecutar(c, tocados(a)))
	col = _columna("Enemigos")
	_nota(col, "Elige un enemigo del catálogo del juego. El visor muestra el modelo del juego en reposo, con una flecha hacia su frente (+Z), sin ejecutar IA. Al iniciar desactivado: enlaza un evento o interruptor a este punto.")
	enemigo = Formulario.new()
	col.add_child(enemigo)
	enemigo.construir(e.servicio, "crear_enemigo", ["codigo", "cantidad", "intervalo", "al_inicio", "una_vez"], {}, "Colocar enemigo")
	enemigo.enviado.connect(func(c, a): e.juego._crear(c, a))
	catalogo_texto = _nota(col, "")
	enemigo.control("codigo").item_selected.connect(func(_i): _catalogo())
	_catalogo()
	_nota(col, "Navegación: ajusta el agente al tamaño del enemigo y rehornea tras cambiar geometría. Máscara 5 usa capas 1 y 3; 4 usa solo capa 3.")
	var hornear = Formulario.new()
	col.add_child(hornear)
	hornear.construir(e.servicio, "hornear_navegacion", [], {"mascara_colision": 5}, "Hornear navegación")
	hornear.enviado.connect(func(c, a): e._ejecutar(c, a))
	var validar := Button.new()
	validar.text = "Comprobar navegación y apariciones"
	col.add_child(validar)
	var informe := _nota(col, "")
	validar.pressed.connect(func():
		var r: Dictionary = await e._ejecutar("comprobar_nivel", {})
		informe.text = ("Sin problemas de navegación." if r.resultado.correcto else "\n".join(r.resultado.problemas)) if r.get("ok", false) else "No se pudo comprobar el mapa.")

func _catalogo() -> void:
	var c = enemigo._controles.codigo
	var codigo: String = c.valores[c.control.selected]
	var modulo = preload("res://addons/editor_nivel/comandos/actores.gd")
	for d in modulo.catalogo():
		if d.codigo == codigo:
			catalogo_texto.text = "%s\nVida: %s · Velocidad: %s m/s\nDaño: %s · Cadencia: %s\nDatos originales del juego." % [d.nombre, d.vida, d.velocidad, d.danio, d.cadencia]

func sincronizar() -> void:
	var consulta = Ambiente.new(ed().servicio)
	if ambiente == null: return
	ambiente.fijar(consulta.consultar().campos)
	_mostrado = ambiente.leer()


## Solo los campos que el usuario ha cambiado. Los controles redondean
## (hora a 0,01, colores a float32): reenviar todo reescribiria la
## orientacion del sol o el cielo de un mapa importado sin que nadie
## lo pidiera. Se compara con lo que el propio formulario mostraba.
func tocados(a: Dictionary) -> Dictionary:
	var salida := {}
	for k in a:
		if not _mostrado.has(k) or a[k] != _mostrado[k]: salida[k] = a[k]
	return salida

func inspector(padre: VBoxContainer, n: Node) -> void:
	if ed().previas != null:
		var previa := _nota(padre, ed().previas.descripcion(n))
		previa.add_theme_color_override("font_color", Estilo.APAGADO)
	var f = Formulario.new()
	padre.add_child(f)
	var d := {}
	for k in ["codigo", "cantidad", "intervalo", "al_inicio", "una_vez"]: d[k] = n.get(k)
	f.construir(ed().servicio, "crear_enemigo", d.keys(), d, "Aplicar aparición")
	var id: String = ed()._referencia(n)
	f.enviado.connect(func(_c, a):
		a["nodo"] = id
		ed()._ejecutar("configurar_enemigo", a))
