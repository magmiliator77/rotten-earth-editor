extends Control
## Primera interfaz independiente: los cambios pasan por el bus REE.

const Servicio := preload("res://addons/editor_nivel/nucleo/servicio.gd")
const Registro := preload("res://addons/editor_nivel/nucleo/registro.gd")
const Contexto := preload("res://ree_externo/contexto.gd")
const Ids := preload("res://addons/editor_nivel/nucleo/ids.gd")
const Estilo := preload("res://ree_externo/estilo.gd")
const Superposicion := preload("res://ree_externo/superposicion.gd")
const Manipulador := preload("res://addons/editor_nivel/ui/manipulador.gd")
const Servidor := preload("res://addons/editor_nivel/red/servidor.gd")
const Autoria := preload("res://addons/editor_nivel/nucleo/autoria.gd")
const JuegoUI := preload("res://ree_externo/juego_ui.gd")
const EntornoUI := preload("res://ree_externo/entorno_ui.gd")
const Probar := preload("res://ree_externo/probar.gd")
const Paquete := preload("res://ree_externo/paquete.gd")
const PreviaEnemigos := preload("res://ree_externo/previa_enemigos.gd")
const GeometriaUI := preload("res://ree_externo/geometria_ui.gd")
const ProgresionUI := preload("res://ree_externo/progresion_ui.gd")
const Version := preload("res://ree_externo/version.gd")
const LucesUI := preload("res://ree_externo/luces_ui.gd")
const ModelosUI := preload("res://ree_externo/modelos_ui.gd")
const RecursosUI := preload("res://ree_externo/recursos_ui.gd")
const CamaraVuelo := preload("res://ree_externo/camara_vuelo.gd")
const MenuContextual := preload("res://ree_externo/menu_contextual.gd")
const ColocarUI := preload("res://ree_externo/colocar_ui.gd")
const PincelUI := preload("res://ree_externo/pincel_ui.gd")
const SonidosUI := preload("res://ree_externo/sonidos_ui.gd")
const AvanzadosUI := preload("res://ree_externo/avanzados_ui.gd")
const Miniaturas := preload("res://ree_externo/miniaturas.gd")
const Consola := preload("res://ree_externo/consola.gd")
const NavegacionVista := preload("res://ree_externo/navegacion_vista.gd")
const PreviaJugador := preload("res://ree_externo/previa_jugador.gd")
const VerticesContexto := preload("res://ree_externo/vertices_contexto.gd")
var vertices_ui
var previa_jugador
var actores_visibles := true
var filtro_seleccion := "todo"
var _filtro_objetos: OptionButton
var navegacion_vista := NavegacionVista.new()
var _boton_navegacion: CheckButton

var servicio
var contexto
var servidor
var visor: SubViewport
var mundo: Node3D
var camara: Camera3D
var arbol: Tree
var propiedades: VBoxContainer
var estado: Label
var ruta: Label
var archivo: FileDialog
var confirmar: ConfirmationDialog
var seleccion: Node3D
var destino_pendiente: Callable
var _actualizando := false
var _ocupado := false
## Boton derecho: vuelo, orbita y clic para el menu contextual.
var vuelo
var menu_ctx
var colocar
var pincel
var sonidos_ui
var avanzados_ui
## Escalar con el raton (R), igual que mover (G): previa y una orden al final.
var _escala := {}
var _centro := Vector3.ZERO
var _distancia := 24.0
var _angulo := Vector2(-0.6, 0.7)
var _resalte: MeshInstance3D
var _rejilla_nodo: MeshInstance3D
var _panel_izq: VBoxContainer
var _panel_der: TabContainer
var _selector_herramienta: OptionButton
var _accesos_herramienta: HFlowContainer
var _botones_herramienta := {}
var _contenedor: SubViewportContainer
var _overlay: Control
var _bienvenida: CenterContainer
var _vista_etiqueta: Label
var _seleccion_etiqueta: Label
var _datos_mapa: Label
var _botones_vista: Dictionary = {}
var _acciones: Array[Button] = []
var _boton_deshacer: Button
var _boton_rehacer: Button
var _filtro := ""
var _pan := false
var _movimiento := {}
var _previa_ocupada := false
var _snap := true
var _paso := 0.5
var _vista_actual := "perspectiva"
var _compacto := false
var _lista_antes := false
# Pulsacion izquierda sobre una pieza que aun no es arrastre: hasta pasar el
# umbral es un clic de seleccion, para que seleccionar no desplace nada.
var _pulsado := {}
var _hover_eje := ""
const UMBRAL_ARRASTRE := 5.0
const TOLERANCIA_EJE := 10.0
# Encaje a piezas vecinas: tolerancia en pixeles de pantalla, para que la
# atraccion sea igual de predecible cerca o lejos de la camara.
const TOLERANCIA_PIEZAS := 10.0
var _encaje_piezas := true
var _campos_inspector := {}
## Transformacion desplegada o plegada por tipo de seleccion; se recuerda
## al cambiar de elemento. Las luces empiezan plegadas: casi siempre se
## ajustan color y alcance, no la posicion numerica.
var _secciones_abiertas := {"luz": false}
var _escala_proporcional := false
var _resalte_objetivo: MeshInstance3D
var juego
var geometria
var progresion_ui
var entorno
var luces_ui
var modelos_ui
var recursos
var _sol_autor: DirectionalLight3D
var _ambiente_autor: Environment
var probar
var paquete
var _dialogo_paquete: ConfirmationDialog
var _formato_paquete: OptionButton
var _guardar_paquete: FileDialog
var previas
var _boton_probar: Button
var miniaturas: Node
var consola: VBoxContainer
## Grupos de la barra de herramientas (accesos de la derecha), como en KEX:
## lo que se usa junto queda junto. Lo que no esta aqui sigue en el selector.
const GRUPOS_HERRAMIENTAS := [["Propiedades"], ["Geometría", "Materiales", "Decorar"], ["Juego", "Progresión", "Enemigos"], ["Ambiente", "Luces"], ["Recursos"]]
var _config_juego: ConfirmationDialog
var menu_juego: MenuButton
var _campo_godot: LineEdit
var _campo_proyecto: LineEdit
var _aviso_config: Label


var _tema_fondo: ColorRect
var _tema_tarjeta: PanelContainer
var _tema_menu: PopupMenu


func _ready() -> void:
	# Antes de abrir ningun mapa: zonas, mecanismos y llaves se cargan sin
	# ejecutar su comportamiento de juego (ver nucleo/autoria.gd).
	Autoria.marcar()
	get_window().title = "Rotten Earth Editor · v%s · %s" % [Version.NUMERO, Version.CANAL]
	get_window().min_size = Vector2i(1080, 700)
	Estilo.usar(Estilo.cargar())
	theme = Estilo.tema()
	get_tree().auto_accept_quit = false
	_interfaz()
	contexto = Contexto.new(get_tree(), mundo, visor)
	servicio = Servicio.new(contexto)
	Registro.registrar_todo(servicio)
	servicio.registrar("consultar_version", {"descripcion": "Version instalada del editor, funciones disponibles, pendientes y requisitos de Probar."}, func(_a, _tx): return Version.datos())
	servicio.registrar("configurar_interfaz", {"descripcion":"Consultar o cambiar el tema de la interfaz sin modificar el mapa. La elección se guarda en este equipo.","args":{"tema":{"tipo":"texto","enum":Estilo.NOMBRES}},"en_lote":false},func(a,_tx):
		if a.has("tema"): return _aplicar_tema(str(a.tema))
		return {"tema":Estilo.actual,"temas":Estilo.NOMBRES})
	# Lo registra la app y no el addon: depende de lanzar otro proceso.
	probar = Probar.new(self)
	add_child(probar)
	probar.registrar(servicio)
	probar.cambiado.connect(_partida_cambiada)
	paquete = Paquete.new(self)
	add_child(paquete)
	paquete.registrar(servicio)
	paquete.cambiado.connect(_paquete_cambiado)
	previas = PreviaEnemigos.new(self)
	visor.add_child(previas)
	previas.registrar(servicio)
	previa_jugador = PreviaJugador.new(self)
	visor.add_child(previa_jugador)
	# El catalogo conserva los comandos originales pero declara los que aun
	# no estan portados como no disponibles, tanto para botones como para IA.
	var admitidos := ["describir_capacidades", "estado", "lote", "nueva_escena", "abrir_escena", "guardar", "deshacer", "rehacer", "consultar_escena", "consultar_nodo", "consultar_clase", "seleccionar", "obtener_seleccion", "asignar_ids", "crear_pieza", "consultar_pieza", "crear_csg", "transformar_nodo", "mover_nodos", "renombrar_nodo", "eliminar_nodo", "duplicar_nodo", "captura", "crear_zona", "forma_zona", "crear_mecanismo", "configurar_elemento", "enlazar_destinos", "consultar_mecanismos", "crear_marcador", "listar_marcadores", "modo_elementos", "seleccionar_elementos", "deseleccionar_elementos", "modo_manipulador", "mover_vertices", "mover_caras", "extruir_caras", "soldar_vertices", "subdividir_arista", "dividir_cara", "asignar_material", "fijar_etapa", "configurar_colision", "configurar_progresion", "crear_objeto_progresion", "configurar_objeto_progresion", "crear_acceso", "configurar_acceso", "crear_entrada_acceso", "configurar_entrada_acceso", "consultar_progresion"]
	admitidos.append("configurar_interfaz")
	for comando in servicio._comandos:
		if comando in ["enlazar_vertices","desenlazar_vertices","consultar_enlaces","encajar_piezas"]: continue
		if comando == "alinear_texturas_contiguas": continue
		if comando in ["crear_clima", "configurar_clima", "crear_musica_capas", "configurar_musica_capas", "escuchar_musica_capas", "consultar_avanzados", "marcar_costuras_uv", "desplegar_uv", "consultar_desplegado_uv"]:
			continue
		if comando in ["importar_textura", "crear_material", "configurar_material_biblioteca", "listar_recursos", "aplicar_material_recurso", "editar_material_mapa", "guardar_en_biblioteca", "borrar_recurso", "ajustar_uv", "consultar_uv"]:
			continue
		if not comando in admitidos + ["importar_glb", "listar_biblioteca", "guardar_prefab", "insertar_prefab", "agrupar_conjunto", "desagrupar_conjunto", "reparentar_nodo", "crear_luz", "configurar_luz", "consultar_luces", "consultar_version", "configurar_ambiente", "consultar_ambiente", "catalogo_enemigos", "crear_enemigo", "configurar_enemigo", "consultar_enemigos", "hornear_navegacion", "comprobar_nivel", "configurar_juego", "probar_en_juego", "estado_partida", "cerrar_partida", "consultar_previas", "pintar_decoracion", "borrar_decoracion", "consultar_decoracion", "consultar_materiales_superficie", "exportar_paquete", "estado_paquete", "cancelar_paquete", "crear_sonido", "configurar_sonido", "consultar_sonidos", "escuchar_sonido", "detener_sonidos", "exportar_glb"]:
			servicio._comandos[comando].requiere.append("port_completo")
	servicio.ejecutado.connect(_comando_terminado)
	for comando in ["enlazar_vertices","desenlazar_vertices","consultar_enlaces","encajar_piezas"]:
		servicio._comandos[comando].requiere = []
	consola.conectar(servicio)
	juego = JuegoUI.new(self)
	juego.montar(visor, _panel_der, servicio)
	# Despues de Juego: queda en la pestana 1, delante de ella.
	geometria = GeometriaUI.new(self)
	geometria.montar(_panel_der, servicio)
	progresion_ui = ProgresionUI.new(self)
	progresion_ui.montar(_panel_der, servicio)
	entorno = EntornoUI.new(self)
	entorno.montar()
	recursos = RecursosUI.new(self)
	recursos.montar()
	luces_ui = LucesUI.new(self)
	luces_ui.montar()
	miniaturas = Miniaturas.new()
	miniaturas.name = "Miniaturas"
	add_child(miniaturas)
	modelos_ui = ModelosUI.new(self)
	modelos_ui.montar()
	pincel = PincelUI.new(self)
	pincel.montar()
	sonidos_ui = SonidosUI.new(self)
	sonidos_ui.montar()
	avanzados_ui = AvanzadosUI.new(self)
	avanzados_ui.montar()
	Version.montar(_panel_der)
	_actualizar_herramientas()
	servicio.registrar("mostrar_herramienta", {"descripcion": "Muestra un panel de herramientas del editor sin modificar el mapa.", "args": {"herramienta": {"tipo": "texto", "enum": _nombres_herramientas(), "requerido": true}}}, func(a, _tx):
		mostrar_herramienta(a.herramienta)
		return {"herramienta": a.herramienta})
	servicio.registrar("consultar_herramientas", {"descripcion": "Paneles disponibles y herramienta visible en la interfaz."}, func(_a, _tx): return {"herramientas": _nombres_herramientas(), "activa": _panel_der.get_tab_title(_panel_der.current_tab)})
	vuelo = CamaraVuelo.new(self)
	colocar = ColocarUI.new(self)
	menu_ctx = MenuContextual.new(self)
	menu_ctx.montar()
	# Mismo nombre que el comando del plugin (alli mueve los visores del editor
	# Godot y aqui no existe): la IA usa una sola orden para la camara.
	servicio.registrar("vista", {"descripcion": "Camara del visor de REE. modo: perspectiva, planta, frente, lateral o enfocar (la seleccion). posicion+mirar colocan la camara libre (vuelo) mirando a un punto; velocidad son los m/s del vuelo con boton derecho+WASD. Sin argumentos devuelve el estado. No modifica el mapa.", "args": {"modo": {"tipo": "texto", "enum": ["perspectiva", "planta", "frente", "lateral", "enfocar"]}, "posicion": {"tipo": "vector3"}, "mirar": {"tipo": "vector3"}, "velocidad": {"tipo": "numero"}}, "en_lote": false}, _vista_api)
	servicio.registrar("consultar_acciones", {"descripcion": "Acciones del menu contextual (clic derecho del visor) para un elemento y/o un punto del mapa: las mismas que ve la persona, segun tipo y estado. Cada accion trae sus ordenes del bus; las interactivas marcan con <posicion>, <escala>, <giro> o <destino> el valor que hay que poner.", "args": {"nodo": {"tipo": "nodo"}, "posicion": {"tipo": "vector3", "descripcion": "Punto del mapa para las acciones «aquí» (colocar inicio, enemigo o piezas)."}}}, _consultar_acciones)
	servicio.registrar("vista_navegacion", {"descripcion": "Mostrar u ocultar la malla horneada como ayuda del visor; no modifica el mapa. Sin argumentos consulta el estado.", "args": {"visible": {"tipo": "booleano"}}, "en_lote": false}, func(a, _tx):
		if a.has("visible"):
			_boton_navegacion.button_pressed = a.visible
		return {"visible": navegacion_vista.activa, "regiones": navegacion_vista.regiones, "triangulos": navegacion_vista.triangulos})
	servicio.registrar("consultar_inicio_jugador", {"descripcion":"Vista previa del modelo completo en Puntos/Inicio, sin controlador ni IA."},func(_a,_tx): return previa_jugador.datos())
	vertices_ui = VerticesContexto.new(self)
	servicio.registrar("filtro_seleccion", {"descripcion":"Filtro del visor para elegir todo, geometria, actores, zonas o luces.","args":{"tipo":{"tipo":"texto","enum":["todo","geometria","actores","zonas","luces"],"requerido":true}}},func(a,_tx):
		filtro_seleccion = a.tipo
		if filtro_seleccion in ["zonas","actores","luces"] and geometria.activo():
			await servicio.ejecutar("modo_elementos",{"activo":false},"visor")
		_filtro_objetos.select(["todo","geometria","actores","zonas","luces"].find(a.tipo))
		return {"tipo":filtro_seleccion})
	if not "--sin-api" in OS.get_cmdline_user_args():
		# Nombre de conexion heredado para reutilizar puente.py sin modificarlo.
		# El perfil del proyecto externo lo separa del editor del juego.
		servidor = Servidor.new(servicio, "editor")
		var error: Error = servidor.iniciar(47612)
		if error != OK:
			servidor = null
			push_warning("No se pudo abrir la API externa: " + error_string(error))
	_camara()
	_actualizar()
	estado.text = "Crea o abre un mapa · Derecho mantenido + WASD: volar · Clic derecho: acciones · Rueda: zoom · F: centrar selección"


func _interfaz() -> void:
	var fondo := ColorRect.new()
	_tema_fondo = fondo
	fondo.color = Estilo.FONDO
	fondo.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fondo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(fondo)
	var margen := MarginContainer.new()
	margen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for lado in ["left", "right", "top", "bottom"]:
		margen.add_theme_constant_override("margin_" + lado, 10)
	add_child(margen)
	var columna := VBoxContainer.new()
	margen.add_child(columna)
	var cabecera := HBoxContainer.new()
	columna.add_child(cabecera)
	var menus := HBoxContainer.new()
	columna.add_child(menus)
	_menu_acciones(menus,"Archivo",[["Nuevo mapa",func(): _proteger(func(): _dialogo(true))],["Abrir mapa",func(): _proteger(func(): _dialogo(false))],["Guardar",func(): _ejecutar("guardar",{})]])
	_menu_acciones(menus,"Edición",[["Deshacer",func(): _ejecutar("deshacer",{})],["Rehacer",func(): _ejecutar("rehacer",{})],["Eliminar selección",_eliminar]])
	var menu_ver := _menu_acciones(menus,"Ver",[["Lista de elementos",func(): _panel_izq.visible = not _panel_izq.visible],["Zonas y enlaces",func(): juego.visibles = not juego.visibles; _resaltar()],["Modelos de actores",func(): actores_visibles = not actores_visibles],["Navegación",func(): _boton_navegacion.button_pressed = not _boton_navegacion.button_pressed],["Rejilla",_alternar_rejilla],["Maximizar visor",_alternar_paneles]])
	_tema_menu = PopupMenu.new()
	_tema_menu.name = "Temas"
	for i in Estilo.NOMBRES.size():
		_tema_menu.add_radio_check_item(Estilo.NOMBRES[i], i)
		_tema_menu.set_item_checked(i, Estilo.NOMBRES[i] == Estilo.actual)
	_tema_menu.id_pressed.connect(func(i): _aplicar_tema(Estilo.NOMBRES[i]))
	menu_ver.get_popup().add_child(_tema_menu)
	menu_ver.get_popup().add_separator()
	menu_ver.get_popup().add_submenu_item("Tema de interfaz", "Temas")
	var logo := TextureRect.new()
	logo.texture = preload("res://ree_externo/marca/ree.png")
	logo.custom_minimum_size = Vector2(30, 30)
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.tooltip_text = "Rotten Earth Editor"
	cabecera.add_child(logo)
	var marca := Label.new()
	marca.text = "ROTTEN EARTH"
	marca.add_theme_color_override("font_color", Estilo.ACENTO)
	marca.add_theme_font_size_override("font_size", 20)
	cabecera.add_child(marca)
	var subtitulo := Label.new()
	subtitulo.text = "  /  EDITOR DE NIVELES · v" + Version.NUMERO
	subtitulo.add_theme_color_override("font_color", Estilo.APAGADO)
	cabecera.add_child(subtitulo)
	var espacio := Control.new()
	espacio.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cabecera.add_child(espacio)
	ruta = Label.new()
	ruta.add_theme_color_override("font_color", Estilo.APAGADO)
	ruta.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ruta.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ruta.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ruta.clip_text = true
	cabecera.add_child(ruta)
	var barra_fondo := PanelContainer.new()
	columna.add_child(barra_fondo)
	# Barra agrupada por tareas, con el nombre de cada grupo encima: Archivo,
	# Historial, Ajuste, Ver y Juego. Debe caber en la ventana minima (1080 px).
	var barra := HBoxContainer.new()
	barra.name = "Barra"
	barra_fondo.add_child(barra)
	var g_archivo := _grupo(barra, "ARCHIVO")
	_boton(g_archivo, "Nuevo", func(): _proteger(func(): _dialogo(true)), "nuevo", "Crear un mapa · Ctrl+N")
	_boton(g_archivo, "Abrir", func(): _proteger(func(): _dialogo(false)), "abrir", "Abrir un mapa · Ctrl+O")
	_acciones.append(_boton(g_archivo, "Guardar", func(): _ejecutar("guardar", {}), "guardar", "Guardar mapa · Ctrl+S"))
	barra.add_child(VSeparator.new())
	var g_historial := _grupo(barra, "HISTORIAL")
	_boton_deshacer = _boton(g_historial, "", func(): _ejecutar("deshacer", {}), "deshacer", "Deshacer · Ctrl+Z")
	_boton_rehacer = _boton(g_historial, "", func(): _ejecutar("rehacer", {}), "rehacer", "Rehacer · Ctrl+Mayús+Z")
	barra.add_child(VSeparator.new())
	var g_ajuste := _grupo(barra, "AJUSTE")
	var rejilla := _boton(g_ajuste, "Rejilla", _alternar_rejilla, "rejilla", "Mostrar u ocultar rejilla")
	rejilla.toggle_mode = true
	rejilla.button_pressed = true
	var encaje := CheckButton.new()
	encaje.text = "Encajar"
	encaje.button_pressed = true
	encaje.tooltip_text = "Ajustar movimiento al paso de la rejilla. Ctrl lo omite durante el movimiento."
	encaje.toggled.connect(func(v): _snap = v)
	g_ajuste.add_child(encaje)
	var piezas_encaje := CheckButton.new()
	piezas_encaje.text = "Piezas"
	piezas_encaje.button_pressed = true
	piezas_encaje.tooltip_text = "Pegar a caras y bordes de piezas vecinas al mover. Usa la caja envolvente alineada con los ejes: exacto con piezas sin girar y aproximado con piezas giradas; no encaja caras inclinadas ni vértices. Ctrl lo omite durante el movimiento."
	piezas_encaje.toggled.connect(func(v): _encaje_piezas = v)
	g_ajuste.add_child(piezas_encaje)
	var paso := OptionButton.new()
	paso.tooltip_text = "Paso de la rejilla al mover y de las flechas de posición en Propiedades"
	for valor in ["0,25 m", "0,5 m", "1 m", "2 m"]: paso.add_item(valor)
	paso.select(1)
	paso.item_selected.connect(func(i):
		_paso = [0.25, 0.5, 1.0, 2.0][i]
		_inspector())
	g_ajuste.add_child(paso)
	barra.add_child(VSeparator.new())
	var g_ver := _grupo(barra, "VER")
	var zonas := CheckButton.new()
	zonas.text = "Zonas"
	zonas.button_pressed = true
	zonas.tooltip_text = "Mostrar zonas, interruptores, llaves, marcadores y enlaces. Ocultos tampoco se eligen con el ratón."
	zonas.toggled.connect(func(v):
		juego.visibles = v
		_resaltar())
	g_ver.add_child(zonas)
	# Solo icono: con Probar la barra debe caber en la ventana minima (1080 px).
	_boton(g_ver, "", _alternar_paneles, "maximizar", "Ocultar o mostrar paneles · Tab")
	var separador := Control.new()
	separador.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	barra.add_child(separador)
	var g_juego := _grupo(barra, "JUEGO")
	_boton_probar = _boton(g_juego, "Probar", probar_mapa, "jugar", "Guardar y probar el mapa en el juego con el jugador real · F5")
	_acciones.append(_boton_probar)
	# Configurar y exportar comparten un menu: otro boton desborda la ventana
	# minima de 1080 px.
	menu_juego = MenuButton.new()
	menu_juego.icon = Estilo.icono("ajustes")
	menu_juego.add_theme_constant_override("icon_max_width", 19)
	menu_juego.custom_minimum_size.y = 34
	menu_juego.flat = false
	menu_juego.tooltip_text = "Elegir Godot y el proyecto del juego para Probar · Exportar el nivel jugable sin REE (.exe de Windows o proyecto Godot .zip)"
	var opciones := menu_juego.get_popup()
	opciones.add_icon_item(Estilo.icono("ajustes"), "Configurar Probar…", 0)
	opciones.add_icon_item(Estilo.icono("exportar"), "Exportar nivel jugable…", 1)
	opciones.id_pressed.connect(func(id): _abrir_config_juego() if id == 0 else abrir_exportar_jugable())
	g_juego.add_child(menu_juego)
	var crear_barra := HBoxContainer.new()
	columna.add_child(crear_barra)
	_menu_acciones(crear_barra,"Crear pieza",[["Caja",func(): _crear("caja")],["Rampa",func(): _crear("rampa")],["Suelo",func(): _crear("suelo")],["Muro",func(): _crear("muro")]])
	_menu_acciones(crear_barra,"Colocar actor",[["Inicio del jugador",func(): colocar.empezar("inicio")],["Enemigo",func(): colocar.empezar("enemigo",menu_ctx._codigo_enemigo())]])
	_menu_acciones(crear_barra,"Crear zona",Zona_tipos())
	crear_barra.add_child(VSeparator.new())
	_boton(crear_barra,"Mover",func():
		if geometria.activo(): _ejecutar("modo_manipulador",{"modo":"mover"})
		else: _iniciar_movimiento(),"mover","Mover objeto, caras o vértices seleccionados")
	_boton(crear_barra,"Escalar",func():
		if geometria.activo(): _ejecutar("modo_manipulador",{"modo":"escalar"})
		else: _iniciar_escala(),"maximizar","Escalar objeto, caras, vértices o volumen · R")
	_menu_acciones(crear_barra,"Editar geometría",[["Objeto",func(): geometria.cambiar_modo("objeto")],["Caras",func(): geometria.cambiar_modo("caras")],["Vértices",func(): geometria.cambiar_modo("vertices")]])
	_filtro_objetos = OptionButton.new()
	for t in ["Seleccionar: todo","Solo geometría","Solo actores","Solo zonas","Solo luces"]: _filtro_objetos.add_item(t)
	_filtro_objetos.item_selected.connect(func(i): _ejecutar("filtro_seleccion",{"tipo":["todo","geometria","actores","zonas","luces"][i]}))
	crear_barra.add_child(_filtro_objetos)
	var division := HSplitContainer.new()
	division.size_flags_vertical = Control.SIZE_EXPAND_FILL
	division.split_offset = 190
	columna.add_child(division)
	_panel_izq = VBoxContainer.new()
	_panel_izq.custom_minimum_size.x = 170
	division.add_child(_panel_izq)
	_panel_izq.visible = false
	_titulo(_panel_izq, "CONSTRUIR")
	var piezas := GridContainer.new()
	piezas.columns = 2
	piezas.add_theme_constant_override("h_separation", 6)
	piezas.add_theme_constant_override("v_separation", 6)
	_panel_izq.add_child(piezas)
	piezas.visible = false
	for forma in ["caja", "rampa", "suelo", "muro"]:
		var crear := _boton(piezas, forma.capitalize(), func(): _crear(forma), forma, "Crear " + forma + " en el centro de la vista")
		crear.custom_minimum_size = Vector2(82, 60)
		crear.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		crear.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		_acciones.append(crear)
	_titulo(_panel_izq, "COLOCAR EN EL VISOR")
	var jugables := GridContainer.new()
	jugables.columns = 2
	jugables.add_theme_constant_override("h_separation", 6)
	_panel_izq.add_child(jugables)
	jugables.visible = false
	# El enemigo es el elegido en la herramienta Enemigos (catalogo del juego).
	for par in [["Inicio", "actor", "Colocar o mover el inicio del jugador: clic en el visor coloca, arrastrar orienta. Mayús al soltar: seguir colocando. Esc cancela."], ["Enemigo", "enemigo", "Colocar una aparición del enemigo elegido en Enemigos: clic coloca, arrastrar orienta. Mayús al soltar: colocar otro. Esc cancela."]]:
		var tipo: String = "inicio" if par[0] == "Inicio" else "enemigo"
		var b := _boton(jugables, par[0], func(): colocar.empezar(tipo, menu_ctx._codigo_enemigo()), par[1], par[2])
		b.custom_minimum_size = Vector2(82, 34)
		_acciones.append(b)
	_titulo(_panel_izq, "ELEMENTOS")
	var filtro := LineEdit.new()
	filtro.placeholder_text = "Buscar en el mapa…"
	filtro.text_changed.connect(func(t):
		_filtro = t.to_lower()
		_actualizar())
	_panel_izq.add_child(filtro)
	arbol = Tree.new()
	arbol.size_flags_vertical = Control.SIZE_EXPAND_FILL
	arbol.item_selected.connect(_seleccionar_arbol)
	_panel_izq.add_child(arbol)
	_datos_mapa = Label.new()
	_datos_mapa.add_theme_color_override("font_color", Estilo.APAGADO)
	_panel_izq.add_child(_datos_mapa)
	var derecha := HSplitContainer.new()
	derecha.split_offset = 850
	division.add_child(derecha)
	var vista_col := VBoxContainer.new()
	vista_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	derecha.add_child(vista_col)
	var vistas := HBoxContainer.new()
	vista_col.add_child(vistas)
	var grupo := ButtonGroup.new()
	for modo in ["perspectiva", "planta", "frente", "lateral"]:
		var vb := _boton(vistas, modo.capitalize(), func(): _vista(modo))
		vb.toggle_mode = true
		vb.button_group = grupo
		vb.button_pressed = modo == "perspectiva"
		_botones_vista[modo] = vb
	_boton_navegacion = CheckButton.new()
	_boton_navegacion.text = "Navegación"
	_boton_navegacion.tooltip_text = "Mostrar u ocultar los polígonos cian de la malla horneada para enemigos. Después de cambiar el suelo, vuelve a hornear en Enemigos."
	_boton_navegacion.button_pressed = navegacion_vista.activa
	_boton_navegacion.toggled.connect(func(v): navegacion_vista.mostrar(v))
	vistas.add_child(_boton_navegacion)
	var relleno := Control.new()
	relleno.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vistas.add_child(relleno)
	_boton(vistas, "", _enfocar, "centrar", "Enfocar selección · F")
	_contenedor = SubViewportContainer.new()
	_contenedor.stretch = true
	_contenedor.clip_contents = true
	_contenedor.custom_minimum_size = Vector2(390, 360)
	_contenedor.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_contenedor.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_contenedor.focus_mode = Control.FOCUS_ALL
	_contenedor.gui_input.connect(_entrada_visor)
	_contenedor.mouse_exited.connect(func():
		_limpiar_hover()
		if not Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT): vuelo.cancelar())
	vista_col.add_child(_contenedor)
	visor = SubViewport.new()
	visor.own_world_3d = true
	visor.msaa_3d = ProjectSettings.get_setting("rendering/anti_aliasing/quality/msaa_3d", Viewport.MSAA_DISABLED)
	visor.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_contenedor.add_child(visor)
	visor.add_child(navegacion_vista)
	mundo = Node3D.new()
	mundo.name = "MundoAutor"
	visor.add_child(mundo)
	camara = Camera3D.new()
	camara.current = true
	camara.far = 3000
	visor.add_child(camara)
	var sol := DirectionalLight3D.new()
	_sol_autor = sol
	sol.rotation_degrees = Vector3(-55, -25, 0)
	sol.light_energy = 1.15
	visor.add_child(sol)
	_ambiente_autor = Environment.new()
	_ambiente_autor.background_mode = Environment.BG_COLOR
	_ambiente_autor.background_color = Color("24292f")
	_ambiente_autor.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_ambiente_autor.ambient_light_color = Color("c5d0dc")
	_ambiente_autor.ambient_light_energy = 0.7
	camara.environment = _ambiente_autor
	_rejilla()
	_overlay = Superposicion.new()
	_overlay.editor = weakref(self)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.clip_contents = true
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_contenedor.add_child(_overlay)
	var banda := HBoxContainer.new()
	vista_col.add_child(banda)
	_vista_etiqueta = Label.new()
	_vista_etiqueta.text = "PERSPECTIVA"
	_vista_etiqueta.add_theme_color_override("font_color", Estilo.APAGADO)
	banda.add_child(_vista_etiqueta)
	_seleccion_etiqueta = Label.new()
	_seleccion_etiqueta.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_seleccion_etiqueta.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_seleccion_etiqueta.add_theme_color_override("font_color", Estilo.ACENTO)
	banda.add_child(_seleccion_etiqueta)
	_bienvenida = CenterContainer.new()
	_bienvenida.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bienvenida.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_contenedor.add_child(_bienvenida)
	var tarjeta := PanelContainer.new()
	_tema_tarjeta = tarjeta
	tarjeta.add_theme_stylebox_override("panel", Estilo.caja(Estilo.PANEL, Estilo.BORDE, 9, 24))
	_bienvenida.add_child(tarjeta)
	var inicio := VBoxContainer.new()
	tarjeta.add_child(inicio)
	_titulo(inicio, "MAPAS")
	var bienvenida := Label.new()
	bienvenida.text = "Crea un mapa y añade suelo, paredes y rampas."
	bienvenida.add_theme_color_override("font_color", Estilo.APAGADO)
	inicio.add_child(bienvenida)
	var iniciar := HBoxContainer.new()
	inicio.add_child(iniciar)
	_boton(iniciar, "Nuevo mapa", func(): _dialogo(true), "nuevo")
	_boton(iniciar, "Abrir mapa", func(): _dialogo(false), "abrir")
	var panel_herramientas := VBoxContainer.new()
	panel_herramientas.custom_minimum_size.x = 340
	derecha.add_child(panel_herramientas)
	var titulo_herramienta := Label.new()
	titulo_herramienta.text = "HERRAMIENTA"
	titulo_herramienta.add_theme_color_override("font_color", Estilo.APAGADO)
	panel_herramientas.add_child(titulo_herramienta)
	_selector_herramienta = OptionButton.new()
	_selector_herramienta.fit_to_longest_item = false
	_selector_herramienta.tooltip_text = "Todas las herramientas del editor. Elige una para mostrar sus controles."
	_selector_herramienta.item_selected.connect(func(i): _ejecutar("mostrar_herramienta", {"herramienta": _panel_der.get_tab_title(i)}))
	panel_herramientas.add_child(_selector_herramienta)
	var accesos := HBoxContainer.new()
	panel_herramientas.add_child(accesos)
	for par in [["Transformar","Propiedades"],["Actores","Enemigos"],["Zonas","Juego"]]:
		var nombre_panel: String = par[1]
		_boton(accesos,par[0],func(): mostrar_herramienta(nombre_panel))
	_accesos_herramienta = HFlowContainer.new()
	_accesos_herramienta.add_theme_constant_override("h_separation", 4)
	_accesos_herramienta.add_theme_constant_override("v_separation", 4)
	panel_herramientas.add_child(_accesos_herramienta)
	_panel_der = TabContainer.new()
	_panel_der.tabs_visible = false
	_panel_der.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_panel_der.custom_minimum_size.x = 330
	_panel_der.tab_changed.connect(func(i):
		if i >= 0 and i < _selector_herramienta.item_count: _selector_herramienta.select(i)
		_sincronizar_accesos())
	panel_herramientas.add_child(_panel_der)
	var scroll := ScrollContainer.new()
	scroll.name = "Propiedades"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_panel_der.add_child(scroll)
	propiedades = VBoxContainer.new()
	propiedades.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(propiedades)
	var ayuda_scroll := ScrollContainer.new()
	ayuda_scroll.name = "Controles"
	ayuda_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_panel_der.add_child(ayuda_scroll)
	var ayuda := VBoxContainer.new()
	ayuda.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ayuda_scroll.add_child(ayuda)
	for par in [["CÁMARA", "Derecho mantenido + ratón · Mirar\nDerecho mantenido + WASD · Volar (Q/E bajar/subir)\nMayús durante el vuelo · Más rápido\nRueda con el derecho pulsado · Velocidad\nAlt + derecho · Orbitar\nCentral o Mayús+derecho · Desplazar\nRueda · Acercar / alejar\nF · Enfocar selección"], ["MENÚ", "Clic derecho sin mover · Acciones del elemento\nSobre una superficie · Colocar aquí inicio, enemigo o pieza"], ["CONSTRUIR", "Clic · Seleccionar pieza\nArrastrar pieza · Mover libremente\nAlt + arrastrar · Copiar pieza\nMayús al arrastrar · Solo vertical\nFlechas de colores · Mover por eje\nG · Mover libremente\nR · Escalar (piezas y modelos)\nX / Y / Z · Restringir eje\nClic · Confirmar\nCtrl · Sin encaje (rejilla ni piezas)\nEsc · Cancelar o deseleccionar"], ["COLOCAR", "Inicio / Enemigo · Botones del panel izquierdo\nClic · Colocar · Arrastrar · Orientar\nMayús al soltar · Colocar otro\nEsc · Terminar"], ["DECORAR", "Pestaña Decorar · Pintar o Borrar
Arrastrar con el izquierdo · Un trazo (un paso de deshacer)
Ctrl al pulsar · Borrar
Derecho · Navegar sin soltar el pincel
Esc o clic derecho · Cerrar el pincel"], ["GEOMETRÍA", "Pestaña Geometría · Caras (1) o Vértices (2)
Clic · Elegir elemento · Mayús+clic añade
W / E / R · Mover, girar, escalar
Bola amarilla · Extruir caras
Ctrl al arrastrar · Sin rejilla
Esc · Limpiar selección; otra vez, modo objeto"], ["JUEGO", "Pestaña Juego · Crear zonas, mecanismos y marcadores\nClic en un volumen · Seleccionar zona\nEnlazar destino… · Después pulsa la puerta o el marcador\nEsc · Cancelar el enlace"], ["TRABAJO", "F5 · Probar en el juego (guarda antes)\nCtrl+S · Guardar\nCtrl+Z · Deshacer\nCtrl+Mayús+Z · Rehacer\nSupr · Eliminar selección\nTab · Solo visor"]]:
		_titulo(ayuda, par[0])
		var texto := Label.new()
		texto.text = par[1]
		texto.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		texto.add_theme_color_override("font_color", Estilo.APAGADO)
		ayuda.add_child(texto)
	estado = Label.new()
	estado.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	estado.add_theme_color_override("font_color", Estilo.APAGADO)
	consola = Consola.new(self, estado)
	columna.add_child(consola)
	archivo = FileDialog.new()
	archivo.access = FileDialog.ACCESS_FILESYSTEM
	archivo.filters = PackedStringArray(["*.tscn ; Mapas Godot"])
	archivo.file_selected.connect(_archivo_elegido)
	add_child(archivo)
	confirmar = ConfirmationDialog.new()
	confirmar.title = "Cambios sin guardar"
	confirmar.dialog_text = "Hay cambios sin guardar. ¿Quieres descartarlos y continuar?"
	confirmar.ok_button_text = "Descartar cambios"
	confirmar.confirmed.connect(func():
		if destino_pendiente.is_valid(): destino_pendiente.call())
	add_child(confirmar)
	_dialogo_juego()
	_dialogos_paquete()


## Grupo de la barra: nombre pequeno encima y sus controles debajo.
func _grupo(padre: Node, titulo: String) -> HBoxContainer:
	var caja := VBoxContainer.new()
	caja.name = titulo.capitalize()
	caja.add_theme_constant_override("separation", 1)
	padre.add_child(caja)
	var nombre := Label.new()
	nombre.text = titulo
	nombre.add_theme_font_size_override("font_size", 10)
	nombre.add_theme_color_override("font_color", Estilo.APAGADO)
	nombre.free()
	var fila := HBoxContainer.new()
	fila.add_theme_constant_override("separation", 4)
	caja.add_child(fila)
	return fila

func _menu_acciones(padre: Node, titulo: String, acciones: Array) -> MenuButton:
	var b := MenuButton.new()
	b.text = titulo
	b.flat = true
	padre.add_child(b)
	for i in acciones.size(): b.get_popup().add_item(acciones[i][0],i)
	b.get_popup().id_pressed.connect(func(i): acciones[i][1].call())
	return b

func Zona_tipos() -> Array:
	var lista := []
	for t in JuegoUI.NOMBRES_ZONA:
		var tipo: String = t
		lista.append([JuegoUI.NOMBRES_ZONA[t],func():
			var r := await _ejecutar("crear_zona",{"tipo":tipo,"posicion":[_centro.x,0,_centro.z]})
			if r.get("ok",false):
				await _ejecutar("seleccionar",{"nodos":[r.resultado.id]})
				mostrar_herramienta("Propiedades")])
	return lista


func _titulo(padre: Node, texto: String) -> void:
	var l := Label.new()
	l.text = texto
	l.add_theme_font_size_override("font_size", 12)
	l.add_theme_color_override("font_color", Estilo.APAGADO)
	padre.add_child(l)


func _boton(padre: Node, texto: String, accion: Callable, icono: String = "", ayuda: String = "") -> Button:
	var b := Button.new()
	b.text = texto
	b.tooltip_text = ayuda
	b.custom_minimum_size.y = 34
	if icono != "":
		b.icon = Estilo.icono(icono)
		b.add_theme_constant_override("icon_max_width", 19)
	b.pressed.connect(accion)
	padre.add_child(b)
	return b


func _rejilla() -> void:
	var m := ImmediateMesh.new()
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.surface_begin(Mesh.PRIMITIVE_LINES, material)
	for i in range(-80, 81):
		var mayor := i % 10 == 0
		var c := Color("53606b") if mayor else Color("39424b")
		c.a = 0.65 if mayor else 0.35
		for eje in 2:
			for j in range(-4, 4):
				for k in 2:
					var t := float(j + k) * 10.0
					var v := Vector3(i * 0.5, -0.02, t) if eje == 0 else Vector3(t, -0.02, i * 0.5)
					var color := c
					color.a *= clampf(1.0 - Vector2(v.x, v.z).length() / 45.0, 0.0, 1.0)
					if i == 0:
						color = Color(0.55, 0.23, 0.23, color.a) if eje == 1 else Color(0.24, 0.39, 0.58, color.a)
					m.surface_set_color(color)
					m.surface_add_vertex(v)
	m.surface_end()
	_rejilla_nodo = MeshInstance3D.new()
	_rejilla_nodo.mesh = m
	visor.add_child(_rejilla_nodo)


func _dialogo(nuevo: bool) -> void:
	archivo.file_mode = FileDialog.FILE_MODE_SAVE_FILE if nuevo else FileDialog.FILE_MODE_OPEN_FILE
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://mapas"))
	archivo.current_dir = ProjectSettings.globalize_path("user://mapas")
	archivo.current_file = "Mapa.tscn" if nuevo else ""
	archivo.title = "Crear mapa de geometría" if nuevo else "Abrir mapa de geometría"
	archivo.popup_centered_ratio(0.7)


func _archivo_elegido(p: String) -> void:
	var carpeta := ProjectSettings.globalize_path("user://mapas/").replace("\\", "/")
	if p.replace("\\", "/").begins_with(carpeta): p = "user://mapas/" + p.substr(carpeta.length())
	elif p.begins_with(ProjectSettings.globalize_path("res://mapas/")): p = "res://mapas/" + p.get_file()
	if archivo.file_mode == FileDialog.FILE_MODE_SAVE_FILE:
		await _ejecutar("nueva_escena", {"ruta": p, "nombre": p.get_file().get_basename()})
	else:
		await _ejecutar("abrir_escena", {"ruta": p})


func _proteger(accion: Callable) -> void:
	if _ocupado: return
	_cancelar_movimiento()
	if contexto.sin_guardar():
		destino_pendiente = accion
		confirmar.popup_centered()
	else:
		accion.call()


func _ejecutar(nombre: String, args: Dictionary) -> Dictionary:
	if _ocupado:
		return {"ok": false}
	_ocupado = true
	var respuesta: Dictionary = await servicio.ejecutar(nombre, args, "ui")
	_ocupado = false
	return respuesta


func _comando_terminado(_origen: String, nombre: String, _args: Dictionary, respuesta: Dictionary) -> void:
	if not _movimiento.is_empty():
		_movimiento.clear()
		servicio.cancelar_previa()
	# Otro comando (API o boton) durante un arrastre de elementos: la vista
	# previa ya no corresponde al mapa.
	if geometria != null and geometria.manipulador.arrastrando():
		geometria.cancelar()
	if not _escala.is_empty():
		_escala.clear()
		servicio.cancelar_previa()
	# Otro mapa, o el nodo que se orientaba ya no esta (borrado, deshecho):
	# el modo colocar y el menu abierto se refieren al estado anterior.
	if nombre in ["abrir_escena", "nueva_escena"]:
		if colocar != null: colocar.cancelar()
		if menu_ctx != null: menu_ctx.cerrar()
		if pincel != null: pincel.cancelar()
	elif colocar != null and colocar.activo() and not colocar.vigente():
		colocar.cancelar()
	# Otra orden en mitad de un trazo ya ha descartado su previa.
	if pincel != null and not nombre in ["pintar_decoracion", "borrar_decoracion"]:
		pincel.cancelar_trazo()
	# Un comando externo puede cortar el movimiento: sin esto quedaba el
	# contorno cian del encaje dibujado sobre la vecina.
	_mostrar_objetivos([])
	if respuesta.ok:
		var mensajes := {"crear_pieza": "Pieza añadida", "seleccionar": "Selección actualizada", "guardar": "Mapa guardado", "abrir_escena": "Mapa abierto", "nueva_escena": "Mapa creado", "transformar_nodo": "Transformación aplicada", "deshacer": "Operación deshecha", "rehacer": "Operación rehecha", "eliminar_nodo": "Elemento eliminado", "renombrar_nodo": "Nombre actualizado", "crear_zona": "Zona añadida", "forma_zona": "Forma de zona actualizada", "crear_mecanismo": "Mecanismo añadido", "configurar_elemento": "Parámetros aplicados", "enlazar_destinos": "Destinos actualizados", "crear_marcador": "Marcador colocado", "consultar_mecanismos": "Nivel comprobado"}
		estado.text = "✓ " + str(mensajes.get(nombre, "Operación completada"))
		if nombre == "nueva_escena":
			_centro = Vector3.ZERO
			_distancia = 20
			_vista("perspectiva")
	else:
		estado.text = " · ".join(respuesta.get("errores", []).map(func(e): return str(e.get("mensaje", e))))
	_actualizar()
	# Atajos visibles al elegir: lo que se puede hacer con lo seleccionado.
	if respuesta.ok and nombre == "seleccionar" and is_instance_valid(seleccion) and seleccion != contexto.raiz():
		estado.text = "✓ %s  ·  G: mover%s%s  ·  clic derecho: acciones" % [seleccion.name, "  ·  R: escalar" if _escalable(seleccion) else "", "  ·  Supr: eliminar"]


## Argumentos de crear_pieza para una forma con la base apoyada en suelo
## (punto de la superficie). Los usan los botones y el menu contextual.
func _args_pieza(forma: String, suelo: Vector3) -> Dictionary:
	var tam := Vector3(2, 2, 2)
	if forma == "suelo": tam = Vector3(8, 0.5, 8)
	elif forma == "muro": tam = Vector3(6, 3, 0.5)
	var pos := Vector3(suelo.x, suelo.y + tam.y * 0.5, suelo.z)
	if _snap:
		pos.x = snappedf(pos.x, _paso)
		pos.z = snappedf(pos.z, _paso)
	return {"forma": "rampa" if forma == "rampa" else "caja", "nombre": forma.capitalize(), "tamano": [tam.x, tam.y, tam.z], "posicion": [pos.x, pos.y, pos.z], "material": {"nuevo": "StandardMaterial3D", "propiedades": {"albedo_color": [0.57, 0.63, 0.68, 1], "roughness": 0.85}}}


func _crear(forma: String) -> void:
	if contexto.raiz() == null:
		estado.text = "Crea o abre un mapa para empezar a construir."
		return
	var args := _args_pieza(forma, Vector3(_centro.x, 0, _centro.z))
	var r := await _ejecutar("crear_pieza", args)
	if r.get("ok", false):
		await _ejecutar("seleccionar", {"nodos": [r.resultado.id]})


func _eliminar() -> void:
	if is_instance_valid(seleccion) and seleccion != contexto.raiz():
		await _ejecutar("eliminar_nodo", {"nodo": _referencia(seleccion)})


func _actualizar() -> void:
	_actualizando = true
	arbol.clear()
	var raiz: Node = contexto.raiz()
	# La camara del juego hereda WorldEnvironment del mundo. No buscarlo por
	# nombre ni sustituirlo: tambien puede estar anidado o llamarse de otra forma.
	# Las ayudas luminosas solo sirven mientras no hay ningun mapa abierto.
	camara.environment = _ambiente_autor if raiz == null else null
	_sol_autor.visible = raiz == null
	navegacion_vista.sincronizar(raiz)
	if entorno != null: entorno.sincronizar()
	if luces_ui != null: luces_ui.sincronizar()
	if modelos_ui != null: modelos_ui.sincronizar()
	if pincel != null: pincel.sincronizar()
	if sonidos_ui != null: sonidos_ui.sincronizar()
	if avanzados_ui != null: avanzados_ui.sincronizar()
	if recursos != null: recursos.sincronizar()
	seleccion = null
	var elegidos: Array = contexto.seleccion()
	if not elegidos.is_empty() and elegidos[0] is Node3D:
		seleccion = elegidos[0]
	if raiz != null:
		_item(raiz, null)
	ruta.text = (contexto.ruta_escena().get_file() if raiz != null else "Sin mapa abierto") + ("  • sin guardar" if contexto.sin_guardar() else "")
	ruta.tooltip_text = contexto.ruta_escena()
	_bienvenida.visible = raiz == null
	_datos_mapa.text = "%d elementos" % (_contar(raiz) - 1 if raiz != null else 0)
	_seleccion_etiqueta.text = str(seleccion.name) if is_instance_valid(seleccion) else "Sin selección"
	for boton in _acciones: boton.disabled = raiz == null
	var historia: Dictionary = contexto.historial()
	_boton_deshacer.disabled = not historia.get("puede_deshacer", false)
	_boton_rehacer.disabled = not historia.get("puede_rehacer", false)
	_actualizando = false
	if _movimiento.is_empty(): _limpiar_hover()
	if previas != null: previas.sincronizar()
	if previa_jugador != null: previa_jugador.sincronizar()
	if geometria != null: geometria.sincronizar()
	if progresion_ui != null: progresion_ui.sincronizar()
	_inspector()
	_resaltar()


func _item(n: Node, padre: TreeItem) -> void:
	if _filtro != "" and not _coincide(n): return
	var it := arbol.create_item(padre)
	it.set_text(0, str(n.name))
	it.set_metadata(0, n.get_instance_id())
	it.set_icon(0, Estilo.icono("caja", Estilo.APAGADO))
	it.set_icon_max_width(0, 16)
	if n == seleccion: it.select(0)
	for h in n.get_children():
		if h.owner != null:
			_item(h, it)


func _seleccionar_arbol() -> void:
	if _actualizando: return
	var it := arbol.get_selected()
	if it == null: return
	var n: Node = instance_from_id(it.get_metadata(0))
	if n != null and juego != null and juego.enlazando != "":
		await juego.completar_enlace(n)
		return
	if n != null:
		await _ejecutar("seleccionar", {"nodos": [_referencia(n)]})


func _inspector() -> void:
	_campos_inspector = {}
	for n in propiedades.get_children():
		propiedades.remove_child(n)
		n.queue_free()
	if not is_instance_valid(seleccion):
		_titulo(propiedades, "SIN SELECCIÓN")
		var vacio := Label.new()
		vacio.text = "Selecciona una pieza en el mapa o en la lista de elementos."
		vacio.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		vacio.add_theme_color_override("font_color", Estilo.APAGADO)
		propiedades.add_child(vacio)
		return
	var titulo_juego: String = JuegoUI.titulo(seleccion)
	if titulo_juego == "": titulo_juego = ProgresionUI.titulo(seleccion)
	_titulo(propiedades, "PIEZA SELECCIONADA" if seleccion.has_method("_es_pieza_roca") else (titulo_juego if titulo_juego != "" else "ELEMENTO SELECCIONADO"))
	var nombre := LineEdit.new()
	nombre.text = seleccion.name
	nombre.tooltip_text = "Escribe un nombre y pulsa Intro"
	nombre.text_submitted.connect(func(t): _ejecutar("renombrar_nodo", {"nodo": _referencia(seleccion), "nombre": t}))
	propiedades.add_child(nombre)
	if seleccion != contexto.raiz():
		_boton(propiedades, "Mover en el visor   G", func(): _iniciar_movimiento(), "mover", "Mover con el ratón. Clic confirma; Esc cancela.")
		if _escalable(seleccion):
			_boton(propiedades, "Escalar en el visor   R", func(): _iniciar_escala(), "maximizar", "Escalar con el ratón: alejar del centro agranda. X/Y/Z: un solo eje. Ctrl: sin rejilla. Clic confirma; Esc cancela.")
		if ColocarUI.es_orientable(seleccion):
			_boton(propiedades, "Orientar en el visor", func(): colocar.empezar("orientar", "", seleccion), "rehacer", "Girar hacia donde apunte el ratón. Clic confirma; Esc cancela.")
	propiedades.add_child(HSeparator.new())
	var transformaciones := VBoxContainer.new()
	var tipo_seccion := _tipo_seccion(seleccion)
	var abierta: bool = _secciones_abiertas.get(tipo_seccion, true)
	var desplegar := Button.new()
	desplegar.name = "DesplegarTransformacion"
	desplegar.toggle_mode = true
	desplegar.button_pressed = abierta
	desplegar.flat = true
	desplegar.alignment = HORIZONTAL_ALIGNMENT_LEFT
	desplegar.text = "▾ Transformación" if abierta else "▸ Transformación"
	desplegar.tooltip_text = "Plegar o desplegar. Se recuerda para este tipo de elemento."
	propiedades.add_child(desplegar)
	transformaciones.visible = abierta
	desplegar.toggled.connect(func(v):
		_secciones_abiertas[tipo_seccion] = v
		transformaciones.visible = v
		desplegar.text = "▾ Transformación" if v else "▸ Transformación")
	propiedades.add_child(transformaciones)
	var campos := {}
	var aplicar_transformacion := func():
		# Intro: el campo con foco aplica su texto (es el tecleado). Los demas
		# no: su texto puede ir un fotograma por detras de su valor
		# (proporcional, arrastre) y reaplicarlo pisaria lo propagado.
		for c in campos:
			for entrada in campos[c]:
				if entrada.get_line_edit().has_focus(): entrada.apply()
		var args := {"nodo": _referencia(seleccion)}
		for c in campos: args[c] = campos[c].map(func(entrada): return entrada.value)
		_ejecutar("transformar_nodo", args)
	for campo in ["posicion", "rotacion_grados", "escala"]:
		var titulos := {"posicion": "POSICIÓN  /  m", "rotacion_grados": "ROTACIÓN  /  °", "escala": "ESCALA"}
		if campo == "escala":
			var cabecera_escala := HBoxContainer.new()
			transformaciones.add_child(cabecera_escala)
			_titulo(cabecera_escala, titulos[campo])
			var proporcional := CheckBox.new()
			proporcional.name = "EscalaProporcional"
			proporcional.text = "Proporcional"
			proporcional.button_pressed = _escala_proporcional
			proporcional.tooltip_text = "Cambiar un eje de la escala cambia los otros en la misma proporción"
			proporcional.toggled.connect(func(v): _escala_proporcional = v)
			cabecera_escala.add_child(proporcional)
		else:
			_titulo(transformaciones, titulos[campo])
		var valores: Vector3 = seleccion.position if campo == "posicion" else (seleccion.rotation_degrees if campo == "rotacion_grados" else seleccion.scale)
		var entradas := []
		var fila := HBoxContainer.new()
		transformaciones.add_child(fila)
		for i in 3:
			var columna_eje := VBoxContainer.new()
			columna_eje.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			columna_eje.add_theme_constant_override("separation", 3)
			fila.add_child(columna_eje)
			var eje := Label.new()
			eje.text = ["X", "Y", "Z"][i]
			eje.add_theme_color_override("font_color", [Color("e77770"), Color("8dc47e"), Color("79a5e2")][i])
			columna_eje.add_child(eje)
			var entrada := SpinBox.new()
			entrada.min_value = 0.01 if campo == "escala" else -100000
			entrada.max_value = 100000
			# Precision de centimetro al escribir; las flechas y el arrastre
			# avanzan a pasos utiles: rejilla, 15 grados o una decima.
			entrada.step = 0.01
			entrada.custom_arrow_step = {"posicion": _paso, "rotacion_grados": 15.0, "escala": 0.1}[campo]
			entrada.value = valores[i]
			entrada.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			entrada.tooltip_text = "Intro aplica · flechas: %s" % {"posicion": "%s m (paso de la rejilla)" % _paso, "rotacion_grados": "15°", "escala": "0,1"}[campo]
			# Intro en cualquier campo aplica los tres grupos, como el boton.
			entrada.get_line_edit().text_submitted.connect(func(_t): aplicar_transformacion.call())
			# SpinBox (4.7) descarta lo tecleado al perder el foco y no lo
			# convierte en valor hasta Intro: asi el valor sigue a la escritura
			# y «Aplicar cambios» usa lo que se ve.
			entrada.update_on_text_changed = true
			columna_eje.add_child(entrada)
			entradas.append(entrada)
			_arrastre_eje(eje, entrada, campo)
		if campo == "escala":
			for i in 3:
				var propia: SpinBox = entradas[i]
				var previo := [propia.value]
				propia.value_changed.connect(func(v):
					if _escala_proporcional and previo[0] > 0.0 and not propia.has_meta(&"arrastrando_proporcion"):
						var factor: float = v / previo[0]
						for j in 3:
							if j == i: continue
							var otra: SpinBox = entradas[j]
							otra.set_meta(&"arrastrando_proporcion", true)
							otra.value = otra.value * factor
							otra.remove_meta(&"arrastrando_proporcion")
					previo[0] = v)
		campos[campo] = entradas
	_campos_inspector = campos
	var aplicar := _boton(transformaciones, "Aplicar cambios", aplicar_transformacion, "guardar", "Aplicar posición, rotación y escala · Intro en cualquier campo")
	aplicar.add_theme_color_override("font_color", Estilo.ACENTO)
	if seleccion.has_method("_es_aparicion_ree"):
		entorno.inspector(propiedades, seleccion)
	elif seleccion is Light3D and luces_ui != null:
		luces_ui.inspector(propiedades, seleccion)
	elif progresion_ui != null and ProgresionUI.es_suyo(seleccion):
		progresion_ui.inspector(propiedades, seleccion)
	elif juego != null and (JuegoUI.es_elemento(seleccion) or JuegoUI.es_marcador(seleccion)):
		juego.inspector(propiedades, seleccion)
	if seleccion != contexto.raiz():
		propiedades.add_child(HSeparator.new())
		_boton(propiedades, "Eliminar pieza" if seleccion.has_method("_es_pieza_roca") else "Eliminar", _eliminar, "borrar", "Eliminar selección · Supr")


## Categoria para recordar si la transformacion se muestra desplegada.
func _tipo_seccion(n: Node) -> String:
	if n is Light3D: return "luz"
	if n.has_method("_es_pieza_roca"): return "pieza"
	if n.has_method("_es_aparicion_ree"): return "enemigo"
	if JuegoUI.es_elemento(n) or JuegoUI.es_marcador(n) or ProgresionUI.es_suyo(n): return "juego"
	return "otro"


## Arrastrar la letra del eje cambia el valor (como en Blender o KEX):
## horizontal, un paso de flecha cada 8 px; Mayus va diez veces mas fino.
func _arrastre_eje(etiqueta: Label, entrada: SpinBox, campo: String) -> void:
	etiqueta.mouse_filter = Control.MOUSE_FILTER_STOP
	etiqueta.mouse_default_cursor_shape = Control.CURSOR_HSIZE
	etiqueta.tooltip_text = "Arrastra a izquierda o derecha para cambiar el valor · Mayús: fino · suelta para aplicar"
	var acumulado := [0.0, false]
	etiqueta.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseMotion and ev.button_mask & MOUSE_BUTTON_MASK_LEFT:
			acumulado[0] += ev.relative.x
			var paso: float = entrada.custom_arrow_step * (0.1 if ev.shift_pressed else 1.0)
			var pasos := int(acumulado[0] / 8.0)
			if pasos != 0:
				acumulado[0] -= pasos * 8.0
				entrada.value += pasos * paso
				# Si el campo se estaba editando, SpinBox conserva el texto
				# tecleado y apply() lo volveria a leer: se sincroniza aqui.
				entrada.get_line_edit().text = str(snappedf(entrada.value, 0.01))
				acumulado[1] = true
			etiqueta.accept_event()
		elif ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT and not ev.pressed:
			acumulado[0] = 0.0
			# Un clic sin arrastre no crea un paso de deshacer vacio.
			if acumulado[1]:
				acumulado[1] = false
				entrada.get_line_edit().text_submitted.emit(entrada.get_line_edit().text))


func _nombres_herramientas() -> Array:
	var nombres := []
	for i in _panel_der.get_tab_count(): nombres.append(_panel_der.get_tab_title(i))
	return nombres


func _actualizar_herramientas() -> void:
	_selector_herramienta.clear()
	for t in _nombres_herramientas(): _selector_herramienta.add_item(t)
	_selector_herramienta.select(_panel_der.current_tab)
	for b in _accesos_herramienta.get_children(): b.free()
	_botones_herramienta.clear()
	# Accesos persistentes: el panel cambia, el mapa y la seleccion se conservan.
	var iconos := {"Propiedades": "propiedades", "Geometría": "caja", "Materiales": "material", "Juego": "actor", "Progresión": "enlaces", "Ambiente": "ambiente", "Enemigos": "enemigo", "Luces": "luz", "Recursos": "abrir", "Decorar": "suelo"}
	var existentes := _nombres_herramientas()
	var orden := []
	for grupo in GRUPOS_HERRAMIENTAS:
		var del_grupo: Array = grupo.filter(func(t): return t in existentes and iconos.has(t))
		if del_grupo.is_empty(): continue
		if not orden.is_empty(): orden.append("|")
		orden.append_array(del_grupo)
	# Una herramienta nueva sin grupo no se pierde: va al final.
	for t in existentes:
		if iconos.has(t) and not t in orden: orden.append(t)
	for nombre in orden:
		if nombre == "|":
			_accesos_herramienta.add_child(VSeparator.new())
			continue
		var b := _boton(_accesos_herramienta, "", func(): _ejecutar("mostrar_herramienta", {"herramienta": nombre}), iconos[nombre], nombre)
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(32, 34)
		b.add_theme_constant_override("icon_max_width", 18)
		b.accessibility_name = nombre
		_botones_herramienta[nombre] = b
	_sincronizar_accesos()


func _sincronizar_accesos() -> void:
	if _panel_der == null or _panel_der.current_tab < 0: return
	var nombre := _panel_der.get_tab_title(_panel_der.current_tab)
	for t in _botones_herramienta:
		_botones_herramienta[t].set_pressed_no_signal(t == nombre)


func mostrar_herramienta(nombre: String) -> void:
	for i in _panel_der.get_tab_count():
		if _panel_der.get_tab_title(i) == nombre:
			if _compacto: _alternar_paneles()
			_panel_der.current_tab = i
			return


func _resaltar() -> void:
	if is_instance_valid(_resalte): _resalte.free()
	if _overlay != null: _overlay.queue_redraw()
	if juego != null: juego.dibujar()
	if not is_instance_valid(seleccion): return
	var local: Variant = _caja_local(seleccion)
	if local == null: return
	var caja: AABB = (local as AABB).grow(0.012)
	var puntos := []
	for i in 8:
		puntos.append(caja.position + caja.size * Vector3(float(i & 1), float((i >> 1) & 1), float((i >> 2) & 1)))
	var m := ImmediateMesh.new()
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Estilo.ACENTO
	material.no_depth_test = true
	m.surface_begin(Mesh.PRIMITIVE_LINES, material)
	for i in 8:
		for bit in [1, 2, 4]:
			if (i & bit) == 0:
				m.surface_add_vertex(puntos[i])
				m.surface_add_vertex(puntos[i | bit])
	m.surface_end()
	_resalte = MeshInstance3D.new()
	_resalte.mesh = m
	visor.add_child(_resalte)
	_resalte.global_transform = seleccion.global_transform


func _entrada_visor(e: InputEvent) -> void:
	# Escalar (R): como mover, el clic confirma y el derecho cancela.
	if not _escala.is_empty():
		if e is InputEventMouseMotion and not (e.button_mask & MOUSE_BUTTON_MASK_RIGHT):
			await _previsualizar_escala(e.position, e.ctrl_pressed)
			return
		if e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			_contenedor.grab_focus()
			if e.button_index == MOUSE_BUTTON_LEFT: await _confirmar_escala()
			else: _cancelar_escala()
			return
	# Colocar u orientar: el izquierdo coloca; el derecho sigue navegando.
	if colocar != null and colocar.activo():
		if e is InputEventMouseButton: _contenedor.grab_focus()
		if await colocar.entrada(e): return
	# Pincel de decoracion: el izquierdo pinta; el derecho sigue navegando.
	if pincel != null and pincel.activo:
		if e is InputEventMouseButton: _contenedor.grab_focus()
		if await pincel.entrada(e): return
	# Modo elementos: el clic izquierdo elige caras o vertices y agarra las
	if vertices_ui != null and not geometria.manipulador.arrastrando():
		if await vertices_ui.entrada(e):
			_overlay.queue_redraw()
			return
	# flechas del manipulador; orbitar, desplazar y la rueda siguen igual.
	if geometria != null and (geometria.manipulador.arrastrando() or (geometria.activo() and e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT)):
		if e is InputEventMouseButton: _contenedor.grab_focus()
		if await geometria.entrada(e, camara, visor.size.y):
			_overlay.queue_redraw()
			return
	if e is InputEventMouseButton:
		_contenedor.grab_focus()
		if not _movimiento.is_empty():
			if e.pressed and e.button_index == MOUSE_BUTTON_RIGHT:
				_cancelar_movimiento()
				return
			if e.button_index == MOUSE_BUTTON_LEFT:
				if (e.pressed and not _movimiento.get("asa", false)) or (not e.pressed and _movimiento.get("asa", false)):
					await _confirmar_movimiento()
				return
		if e.button_index == MOUSE_BUTTON_RIGHT:
			if e.pressed:
				vuelo.empezar(e.alt_pressed, e.shift_pressed, e.position)
			elif vuelo.terminar():
				# Clic sin navegar (aunque se mantuviera pulsado): menu, o fin
				# del modo colocar si estaba abierto.
				if colocar.activo(): colocar.cancelar()
				elif pincel.activo: pincel.cancelar()
				elif vertices_ui.puede_menu(): await vertices_ui.abrir(e.position)
				else: await menu_ctx.abrir(e.position)
			return
		if e.button_index == MOUSE_BUTTON_MIDDLE: _pan = e.pressed
		if e.button_index == MOUSE_BUTTON_LEFT and not e.pressed: _pulsado.clear()
		if e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			if vuelo.rueda(e.button_index == MOUSE_BUTTON_WHEEL_UP): return
			_distancia = clampf(_distancia * (0.88 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 1.14), 1, 1000)
			_camara()
		if e.pressed and e.button_index == MOUSE_BUTTON_LEFT and juego != null and juego.enlazando != "":
			await juego.completar_enlace(_golpe_pieza(e.position).get("nodo"))
			return
		if e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			# El gizmo tiene prioridad sobre el cuerpo: es la misma deteccion
			# que resalta el eje al pasar por encima.
			var eje := _eje_bajo(e.position)
			if eje != "":
				_iniciar_movimiento(eje, true, e.position)
				return
			var golpe := _golpe_pieza(e.position)
			var n: Node = golpe.get("nodo")
			_pulsado.clear()
			if n != null and n != contexto.raiz():
				_pulsado = {"pos": e.position, "nodo": n, "punto": golpe.punto, "alt": e.alt_pressed}
			await _ejecutar("seleccionar", {"nodos": [_referencia(n)] if n != null else []})
	elif e is InputEventMouseMotion:
		if not _movimiento.is_empty():
			await _previsualizar_movimiento(e.position, e.ctrl_pressed, e.shift_pressed)
		elif not _pulsado.is_empty():
			if not (e.button_mask & MOUSE_BUTTON_MASK_LEFT):
				_pulsado.clear()
			elif e.position.distance_to(_pulsado.pos) >= UMBRAL_ARRASTRE and not _ocupado and seleccion == _pulsado.nodo:
				# Se arranca desde el punto pulsado, no desde el actual: asi la
				# pieza no salta los pixeles del umbral.
				var p: Dictionary = _pulsado.duplicate()
				_pulsado.clear()
				_iniciar_movimiento("", true, p.pos, p.punto, p.alt or e.alt_pressed)
				if not _movimiento.is_empty():
					await _previsualizar_movimiento(e.position, e.ctrl_pressed, e.shift_pressed)
		elif vuelo.activo:
			vuelo.movimiento(e.relative, e.shift_pressed)
		elif _pan:
			_centro += (-camara.global_basis.x * e.relative.x + camara.global_basis.y * e.relative.y) * _distancia * 0.0015
			_camara()
		elif geometria != null and geometria.activo():
			_overlay.queue_redraw()
		else:
			_actualizar_hover(e.position)


## Pieza bajo el cursor y punto exacto de la superficie tocada.
func _golpe_pieza(raton: Vector2) -> Dictionary:
	if contexto == null or contexto.raiz() == null: return {}
	var inicio := camara.project_ray_origin(raton)
	var fin := inicio + camara.project_ray_normal(raton) * 3000
	var golpe := visor.find_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(inicio, fin))
	var n: Node = golpe.get("collider")
	# Las entradas de acceso son cuerpos propios (sin pieza): se eligen ellas.
	while n != null and n != contexto.raiz() and not n.has_method("_es_pieza_roca") and not n.has_method("_es_entrada_acceso_ree"):
		n = n.get_parent()
	# Las areas (zonas, interruptores, llaves) y los marcadores no los ve el
	# rayo de fisicas: se comprueban aparte y gana lo mas cercano.
	var area: Dictionary = juego.golpe(camara, raton) if juego != null else {}
	if filtro_seleccion in ["actores","zonas"]: return {"nodo":area.nodo,"punto":area.punto} if not area.is_empty() else {}
	if filtro_seleccion == "geometria": area = {}
	var luz: Dictionary = luces_ui.golpe(camara, raton) if luces_ui != null else {}
	if filtro_seleccion == "luces": return {"nodo":luz.nodo,"punto":luz.punto} if not luz.is_empty() else {}
	if filtro_seleccion == "geometria": luz = {}
	if not luz.is_empty() and (area.is_empty() or luz.distancia < area.distancia): area = luz
	var modelo: Dictionary = modelos_ui.golpe(camara, raton) if modelos_ui != null else {}
	if not modelo.is_empty() and (area.is_empty() or modelo.distancia < area.distancia): area = modelo
	if not area.is_empty() and (n == null or area.distancia < inicio.distance_to(golpe.position)):
		return {"nodo": area.nodo, "punto": area.punto}
	if n == null: return {}
	if juego != null: n = juego.ancestro_elemento(n)
	return {"nodo": n, "punto": golpe.position}


## Eje del gizmo bajo el cursor; si varios se solapan, el mas cercano.
func _eje_bajo(raton: Vector2) -> String:
	var mejor := ""
	var distancia := TOLERANCIA_EJE
	var asas := _ejes_pantalla()
	for eje in asas:
		var cerca := Geometry2D.get_closest_point_to_segment(raton, asas[eje].desde, asas[eje].hasta)
		if cerca.distance_to(asas[eje].desde) > 14 and cerca.distance_to(raton) < distancia:
			distancia = cerca.distance_to(raton)
			mejor = eje
	return mejor


func _actualizar_hover(raton: Vector2) -> void:
	var eje := _eje_bajo(raton)
	var forma := Control.CURSOR_ARROW
	if eje != "":
		forma = Control.CURSOR_POINTING_HAND
	else:
		var bajo: Node = _golpe_pieza(raton).get("nodo")
		if bajo != null and bajo != contexto.raiz(): forma = Control.CURSOR_MOVE
	_contenedor.mouse_default_cursor_shape = forma
	if eje != _hover_eje:
		_hover_eje = eje
		if _overlay != null: _overlay.queue_redraw()


func _limpiar_hover() -> void:
	if _contenedor != null: _contenedor.mouse_default_cursor_shape = Control.CURSOR_ARROW
	if _hover_eje == "": return
	_hover_eje = ""
	if _overlay != null: _overlay.queue_redraw()


func _process(delta: float) -> void:
	if servidor != null:
		servidor.sondear()
	if vuelo != null: vuelo.procesar(delta)


func _camara() -> void:
	camara.position = _centro + Basis.from_euler(Vector3(_angulo.x, _angulo.y, 0)) * Vector3(0, 0, _distancia)
	camara.look_at(_centro)
	camara.size = _distancia
	if _overlay != null: _overlay.queue_redraw()


func _vista(modo: String) -> void:
	_cancelar_movimiento()
	_cancelar_escala()
	if geometria != null: geometria.cancelar()
	_pulsado.clear()
	_limpiar_hover()
	_vista_actual = modo
	camara.projection = Camera3D.PROJECTION_PERSPECTIVE if modo == "perspectiva" else Camera3D.PROJECTION_ORTHOGONAL
	_angulo = {"perspectiva": Vector2(-0.6, 0.7), "planta": Vector2(-1.5707, 0), "frente": Vector2.ZERO, "lateral": Vector2(0, PI * 0.5)}.get(modo, Vector2.ZERO)
	if _vista_etiqueta != null: _vista_etiqueta.text = modo.to_upper()
	if _botones_vista.has(modo): _botones_vista[modo].button_pressed = true
	_camara()


func _enfocar() -> void:
	if is_instance_valid(seleccion):
		_centro = seleccion.global_position
		_distancia = 12.0
		var local: Variant = _caja_local(seleccion)
		if local != null:
			var caja: AABB = local
			_centro = seleccion.global_transform * caja.get_center()
			_distancia = clampf((seleccion.global_basis * caja.size).length() * 2.2, 5, 500)
	_camara()


func _unhandled_key_input(e: InputEvent) -> void:
	if not e is InputEventKey or not e.pressed or e.echo: return
	if not _escala.is_empty():
		if e.keycode == KEY_ESCAPE: _cancelar_escala()
		elif e.keycode in [KEY_ENTER, KEY_KP_ENTER]: _confirmar_escala()
		elif e.keycode in [KEY_X, KEY_Y, KEY_Z]:
			var eje: String = {KEY_X: "x", KEY_Y: "y", KEY_Z: "z"}[e.keycode]
			# La misma tecla otra vez vuelve a escalar en los tres ejes.
			_escala.eje = "" if _escala.eje == eje else eje
			_previsualizar_escala(visor.get_mouse_position(), Input.is_key_pressed(KEY_CTRL))
		else: return
		get_viewport().set_input_as_handled()
		return
	if colocar != null and colocar.tecla(e):
		get_viewport().set_input_as_handled()
		return
	if pincel != null and pincel.tecla(e):
		get_viewport().set_input_as_handled()
		return
	if not _movimiento.is_empty():
		if e.keycode == KEY_ESCAPE: _cancelar_movimiento()
		elif e.keycode == KEY_ENTER: _confirmar_movimiento()
		elif e.keycode in [KEY_X, KEY_Y, KEY_Z]: _iniciar_movimiento({KEY_X: "x", KEY_Y: "y", KEY_Z: "z"}[e.keycode], _movimiento.get("asa", false), Vector2.INF, Vector3.INF, _movimiento.get("copia", false))  # soltar el boton sigue confirmando
		else: return
	elif e.ctrl_pressed:
		if e.keycode == KEY_S: _ejecutar("guardar", {})
		elif e.keycode == KEY_N: _proteger(func(): _dialogo(true))
		elif e.keycode == KEY_O: _proteger(func(): _dialogo(false))
		elif e.keycode == KEY_Z: _ejecutar("rehacer" if e.shift_pressed else "deshacer", {})
		else: return
	else:
		var foco := get_viewport().gui_get_focus_owner()
		if foco is LineEdit or foco is TextEdit: return
		if geometria != null and geometria.tecla(e):
			get_viewport().set_input_as_handled()
			return
		if e.keycode == KEY_F: _enfocar()
		elif e.keycode == KEY_F5: probar_mapa()
		elif e.keycode == KEY_G: _iniciar_movimiento()
		# Fuera del modo elementos (alli R es el escalado de caras/vertices).
		elif e.keycode == KEY_R: _iniciar_escala()
		elif e.keycode == KEY_ESCAPE:
			if juego == null or not juego.cancelar_enlace(): _ejecutar("seleccionar", {"nodos": []})
		elif e.keycode == KEY_DELETE: _eliminar()
		elif e.keycode == KEY_TAB: _alternar_paneles()
		# º es la tecla bajo Esc en el teclado espanol (consola de muchos motores).
		elif e.keycode == KEY_F12 or e.physical_keycode == KEY_QUOTELEFT: consola.alternar()
		else: return
	get_viewport().set_input_as_handled()


func _notification(que: int) -> void:
	if que == NOTIFICATION_WM_CLOSE_REQUEST:
		_proteger(func(): get_tree().quit())
	elif que in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT]:
		# Sin foco no llega la suelta del boton: un arrastre quedaria enganchado.
		_pulsado.clear()
		vuelo.cancelar()
		_pan = false
		_cancelar_movimiento()
		_cancelar_escala()
		if colocar != null: colocar.cancelar()
		if pincel != null: pincel.cancelar_trazo()
		if geometria != null: geometria.cancelar()
		_limpiar_hover()


func _exit_tree() -> void:
	if servidor != null:
		servidor.detener()
	if servicio != null:
		servicio.cancelar_previa()
	if contexto != null:
		contexto.liberar()


## Caja local de lo que ocupa la seleccion: geometria de una pieza o volumen
## de un elemento de juego. null si no tiene (grupos, raiz).
func _caja_local(n: Node) -> Variant:
	if n == null or n == contexto.raiz(): return null
	if n is Light3D: return AABB(Vector3.ONE * -0.25, Vector3.ONE * 0.5)
	if n.has_method("_es_pieza_roca"): return n.datos.aabb()
	if JuegoUI.es_elemento(n) or JuegoUI.es_marcador(n): return JuegoUI.caja_local(n)
	if n is MeshInstance3D or n.has_meta("origen_glb"): return ModelosUI.caja(n)
	return null


func _referencia(n: Node) -> String:
	var id := Ids.leer(n)
	return id if id != "" else Ids.ruta(n, contexto.raiz())


func _contar(n: Node) -> int:
	var total := 1
	for h in n.get_children():
		if h.owner != null: total += _contar(h)
	return total


func _coincide(n: Node) -> bool:
	if str(n.name).to_lower().contains(_filtro): return true
	for h in n.get_children():
		if h.owner != null and _coincide(h): return true
	return false


func _alternar_rejilla() -> void:
	_rejilla_nodo.visible = not _rejilla_nodo.visible


func _alternar_paneles() -> void:
	if not _compacto: _lista_antes = _panel_izq.visible
	_compacto = not _compacto
	_panel_izq.visible = false if _compacto else _lista_antes
	_panel_der.visible = not _compacto
	_panel_der.get_parent().visible = not _compacto


func _ejes_pantalla() -> Dictionary:
	if not is_instance_valid(seleccion) or contexto == null or seleccion == contexto.raiz(): return {}
	var origen := seleccion.global_position
	var local: Variant = _caja_local(seleccion)
	if local != null:
		origen = seleccion.global_transform * (local as AABB).get_center()
	if camara.is_position_behind(origen): return {}
	var largo := _distancia * 0.12
	var salida := {}
	var colores := {"x": Color("ed7d76"), "y": Color("9ed185"), "z": Color("83b1ef")}
	for nombre in colores:
		var eje: Vector3 = {"x": Vector3.RIGHT, "y": Vector3.UP, "z": Vector3.BACK}[nombre]
		var desde := camara.unproject_position(origen)
		var hasta := camara.unproject_position(origen + eje * largo)
		if desde.distance_to(hasta) >= 22:
			var activo: String = _movimiento.get("eje", "") if not _movimiento.is_empty() else _hover_eje
			salida[nombre] = {"desde": desde, "hasta": hasta, "color": colores[nombre], "resaltado": nombre == activo}
	return salida


## ancla: punto del plano de arrastre. Por defecto el origen de la pieza (G);
## al agarrar el cuerpo, el punto tocado, para que siga exactamente al cursor.
## copia: Alt+arrastrar. La previa y la confirmacion usan duplicar_nodo con
## desplazamiento, asi el original no se toca y deshacer es una sola accion.
func _iniciar_movimiento(eje: String = "", asa: bool = false, raton: Vector2 = Vector2.INF, ancla: Vector3 = Vector3.INF, copia: bool = false) -> void:
	if _ocupado or not is_instance_valid(seleccion) or seleccion == contexto.raiz(): return
	_cancelar_movimiento()
	_cancelar_escala()
	if colocar != null: colocar.cancelar()
	_contenedor.grab_focus()
	if raton == Vector2.INF: raton = visor.get_mouse_position()
	var origen := seleccion.global_position
	if ancla == Vector3.INF: ancla = origen
	var normal := camara.global_basis.z
	var rayo := camara.project_ray_origin(raton)
	var direccion := camara.project_ray_normal(raton)
	var inicial: Variant = Plane(normal, ancla).intersects_ray(rayo, direccion)
	var vector: Vector3 = {"": Vector3.ZERO, "x": Vector3.RIGHT, "y": Vector3.UP, "z": Vector3.BACK}[eje]
	if eje != "": inicial = Manipulador.parametro_en_eje(rayo, direccion, origen, vector)
	if inicial == null:
		estado.text = "Este eje apunta hacia la cámara. Cambia de vista para moverlo."
		return
	# base/bruto/vertical: al alternar Mayús se reancla desde el desplazamiento
	# acumulado, asi cambiar de modo no hace saltar la pieza.
	var caja0: Variant = null
	var local: Variant = _caja_local(seleccion)
	if local != null:
		caja0 = seleccion.global_transform * (local as AABB)
	_movimiento = {"id": _referencia(seleccion), "origen": origen, "ancla": ancla, "normal": normal, "inicial": inicial, "vector": vector, "eje": eje, "asa": asa, "orden": [], "base": Vector3.ZERO, "bruto": Vector3.ZERO, "vertical": false, "copia": copia, "caja0": caja0}
	_movimiento["esperar_raton"] = not Rect2(Vector2.ZERO, Vector2(visor.size)).has_point(raton)
	var accion := "COPIAR" if copia else ("ARRASTRAR" if eje == "" and asa else "MOVER " + eje.to_upper())
	if eje == "" and asa:
		estado.text = "%s  ·  Mayús: solo vertical  ·  Ctrl: sin encaje  ·  Esc: cancelar  ·  Soltar: confirmar" % accion
	else:
		estado.text = "%s  ·  Clic / Intro: confirmar  ·  Esc: cancelar  ·  X/Y/Z: eje  ·  Ctrl: sin encaje%s" % [accion, "  ·  Mayús: solo vertical" if eje == "" else ""]
	_movimiento["pista"] = estado.text
	if _overlay != null: _overlay.queue_redraw()


func _previsualizar_movimiento(raton: Vector2, sin_encaje: bool = false, vertical: bool = false) -> void:
	if _movimiento.is_empty() or _previa_ocupada: return
	if _movimiento.get("esperar_raton", false):
		var eje: String = _movimiento.eje
		_iniciar_movimiento(eje, false, raton, Vector3.INF, _movimiento.get("copia", false))
		return
	_previa_ocupada = true
	var rayo := camara.project_ray_origin(raton)
	var direccion := camara.project_ray_normal(raton)
	var delta := Vector3.ZERO
	if _movimiento.eje == "":
		if vertical != _movimiento.vertical:
			_movimiento.vertical = vertical
			_movimiento.base = _movimiento.bruto
			var ref: Vector3 = _movimiento.ancla + _movimiento.base
			_movimiento.inicial = Manipulador.parametro_en_eje(rayo, direccion, ref, Vector3.UP) if vertical else Plane(_movimiento.normal, ref).intersects_ray(rayo, direccion)
		var referencia: Vector3 = _movimiento.ancla + _movimiento.base
		var bruto: Vector3 = _movimiento.base
		if _movimiento.inicial == null:
			# Vertical con la camara mirando a lo largo de Y (planta): no hay
			# forma de leer altura desde el cursor; se mantiene la posicion.
			estado.text = "En esta vista la altura no se puede arrastrar. Usa Frente o Lateral, o suelta Mayús."
		elif vertical:
			var t: Variant = Manipulador.parametro_en_eje(rayo, direccion, referencia, Vector3.UP)
			if t != null: bruto += Vector3.UP * (float(t) - float(_movimiento.inicial))
		else:
			var corte: Variant = Plane(_movimiento.normal, referencia).intersects_ray(rayo, direccion)
			if corte == null:
				_previa_ocupada = false
				return
			bruto += corte - _movimiento.inicial
		_movimiento.bruto = bruto
		delta = bruto
	else:
		var t: Variant = Manipulador.parametro_en_eje(rayo, direccion, _movimiento.origen, _movimiento.vector)
		if t == null:
			_previa_ocupada = false
			return
		delta = _movimiento.vector * (float(t) - float(_movimiento.inicial))
	# La copia de la previa anterior no debe contar como vecina de si misma.
	if _movimiento.copia: servicio.cancelar_previa()
	var bruto_final := delta
	var pegado := {}
	if not sin_encaje:
		if _snap: delta = delta.snapped(Vector3.ONE * _paso)
		if _encaje_piezas:
			pegado = _encajar_a_vecinas(bruto_final, _ejes_de_encaje())
			for i in pegado.get("ejes", {}):
				delta[i] = pegado.ejes[i]
	_mostrar_objetivos(pegado.get("objetivos", []))
	_pista_encaje(pegado)
	if delta.is_zero_approx():
		servicio.cancelar_previa()
		_movimiento.orden = []
		_previa_ocupada = false
		_resaltar()
		_inspector_en_vivo()
		return
	var p: Vector3 = _movimiento.origen + delta
	var orden: Array
	if _movimiento.copia:
		orden = ["duplicar_nodo", {"nodo": _movimiento.id, "desplazamiento": [delta.x, delta.y, delta.z]}]
	else:
		orden = ["transformar_nodo", {"nodo": _movimiento.id, "posicion": [p.x, p.y, p.z], "espacio": "global"}]
	var r: Dictionary = await servicio.previsualizar([orden])
	_previa_ocupada = false
	if _movimiento.is_empty(): return
	if r.get("ok", false):
		_movimiento.orden = orden
		_resaltar()
		_inspector_en_vivo(delta)
		_seleccion_etiqueta.text = "%sX %.2f   Y %.2f   Z %.2f m   ·   Δ %+.2f  %+.2f  %+.2f%s" % ["COPIA  ·  " if _movimiento.copia else "", p.x, p.y, p.z, delta.x, delta.y, delta.z, "   · VERTICAL" if _movimiento.get("vertical", false) else ""]
	else:
		_movimiento.orden = []
		estado.text = "No se puede mover a esa posición. Esc cancela."


func _confirmar_movimiento() -> void:
	if _previa_ocupada or _movimiento.is_empty(): return
	var orden: Array = _movimiento.orden.duplicate(true)
	_cancelar_movimiento()
	if orden.is_empty(): return
	var r := await _ejecutar(orden[0], orden[1])
	if orden[0] == "duplicar_nodo" and r.get("ok", false):
		# La copia queda seleccionada; seleccionar no entra en el historial.
		await _ejecutar("seleccionar", {"nodos": [r.resultado.id]})


func _cancelar_movimiento() -> void:
	if _movimiento.is_empty(): return
	_movimiento.clear()
	servicio.cancelar_previa()
	_mostrar_objetivos([])
	_resaltar()
	_inspector_en_vivo()
	estado.text = "Movimiento cancelado."


## Ejes en los que actua el encaje a piezas: el eje elegido, Y con Mayús, o
## los que recorre el plano de arrastre (en una vista ortografica el eje de
## profundidad no se ve, y pegarlo moveria la pieza sin control visual).
func _ejes_de_encaje() -> Array:
	if _movimiento.eje != "": return [{"x": 0, "y": 1, "z": 2}[_movimiento.eje]]
	if _movimiento.vertical: return [1]
	var ejes := []
	for i in 3:
		var unitario := Vector3.ZERO
		unitario[i] = 1.0
		if absf(unitario.dot(_movimiento.normal)) < 0.9: ejes.append(i)
	return ejes


func _piezas_vecinas(n: Node, salida: Array) -> Array:
	for h in n.get_children():
		if h.owner == null: continue
		# Al copiar, el original no se mueve y sirve de vecino para dejar la
		# copia pegada a el.
		if not _movimiento.get("copia", false) and (h == seleccion or seleccion.is_ancestor_of(h)): continue
		if h.has_method("_es_pieza_roca") and h.is_visible_in_tree():
			salida.append(h)
		_piezas_vecinas(h, salida)
	return salida


func _pixeles(punto: Vector3, eje: int, metros: float) -> float:
	var d := Vector3.ZERO
	d[eje] = metros
	if camara.is_position_behind(punto) or camara.is_position_behind(punto + d): return INF
	return camara.unproject_position(punto).distance_to(camara.unproject_position(punto + d))


## Compara la caja envolvente mundial que se mueve con la de cada pieza
## vecina: cara contra cara o cara alineada (borde). Solo si en los otros ejes
## ya se tocan o casi, para no atraer piezas lejanas. Devuelve el
## desplazamiento final de los ejes que encajan; el resto no se toca.
func _encajar_a_vecinas(bruto: Vector3, ejes: Array) -> Dictionary:
	if _movimiento.get("caja0") == null or ejes.is_empty() or contexto.raiz() == null: return {}
	var caja: AABB = _movimiento.caja0
	caja.position += bruto
	var centro := caja.get_center()
	var margen := Vector3.ZERO
	for j in 3:
		var px := _pixeles(centro, j, 1.0)
		margen[j] = TOLERANCIA_PIEZAS / px if px > 0.001 and px != INF else 0.0
	var mejores := {}
	for vecina in _piezas_vecinas(contexto.raiz(), []):
		var otra: AABB = vecina.global_transform * vecina.datos.aabb()
		for i in ejes:
			var cerca := true
			for j in 3:
				if j != i and (caja.end[j] < otra.position[j] - margen[j] or caja.position[j] > otra.end[j] + margen[j]):
					cerca = false
			if not cerca: continue
			for candidato in [[otra.end[i] - caja.position[i], "cara"], [otra.position[i] - caja.end[i], "cara"], [otra.position[i] - caja.position[i], "borde"], [otra.end[i] - caja.end[i], "borde"]]:
				var px := _pixeles(centro, i, candidato[0])
				if px <= TOLERANCIA_PIEZAS and px < mejores.get(i, {}).get("px", INF):
					mejores[i] = {"px": px, "desplazamiento": candidato[0], "nodo": vecina, "caja": otra, "tipo": candidato[1]}
	if mejores.is_empty(): return {}
	var resultado := {"ejes": {}, "objetivos": [], "descripcion": []}
	for i in mejores:
		resultado.ejes[i] = bruto[i] + mejores[i].desplazamiento
		if not (mejores[i].caja in resultado.objetivos): resultado.objetivos.append(mejores[i].caja)
		resultado.descripcion.append("%s (%s %s)" % [mejores[i].nodo.name, mejores[i].tipo, "XYZ"[i]])
	return resultado


## La pista de encaje vive en el estado mientras hay destino; al soltarlo
## (Ctrl, fuera de tolerancia) vuelve la pista del movimiento. Otros avisos
## del estado, como el de altura en Planta, no se pisan.
func _pista_encaje(pegado: Dictionary) -> void:
	if not pegado.get("objetivos", []).is_empty():
		estado.text = "Pegado a " + ", ".join(pegado.descripcion) + "  ·  Ctrl: sin encaje"
	elif estado.text.begins_with("Pegado a"):
		estado.text = _movimiento.get("pista", "")


func _mostrar_objetivos(cajas: Array) -> void:
	if is_instance_valid(_resalte_objetivo):
		_resalte_objetivo.free()
	if cajas.is_empty(): return
	var m := ImmediateMesh.new()
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color("5fd4e8")
	material.no_depth_test = true
	m.surface_begin(Mesh.PRIMITIVE_LINES, material)
	for caja in cajas:
		var c: AABB = caja.grow(0.02)
		for i in 8:
			for bit in [1, 2, 4]:
				if (i & bit) == 0:
					var k: int = i | bit
					m.surface_add_vertex(c.position + c.size * Vector3(float(i & 1), float((i >> 1) & 1), float((i >> 2) & 1)))
					m.surface_add_vertex(c.position + c.size * Vector3(float(k & 1), float((k >> 1) & 1), float((k >> 2) & 1)))
	m.surface_end()
	_resalte_objetivo = MeshInstance3D.new()
	_resalte_objetivo.mesh = m
	visor.add_child(_resalte_objetivo)


## Refleja en los campos del inspector la transformacion de la previa sin
## reconstruirlos ni emitir senales; el campo que se esta editando no se toca.
func _inspector_en_vivo(delta: Vector3 = Vector3.ZERO) -> void:
	if _campos_inspector.is_empty() or not is_instance_valid(seleccion): return
	var posicion := seleccion.position
	if not _movimiento.is_empty() and _movimiento.copia and seleccion.get_parent() is Node3D:
		posicion += seleccion.get_parent().global_basis.inverse() * delta
	var valores := {"posicion": posicion, "rotacion_grados": seleccion.rotation_degrees, "escala": seleccion.scale}
	var foco := get_viewport().gui_get_focus_owner()
	for campo in valores:
		for i in 3:
			var caja: SpinBox = _campos_inspector[campo][i]
			if not is_instance_valid(caja) or foco == caja or foco == caja.get_line_edit(): continue
			caja.set_value_no_signal(valores[campo][i])


func _input(e: InputEvent) -> void:
	# Con el derecho pulsado WASD/QE vuelan y no llegan a los atajos (W/E/R
	# del manipulador, Q...). Las sueltas siempre se recogen.
	if e is InputEventKey and not e.echo and vuelo != null and vuelo.tecla(e):
		get_viewport().set_input_as_handled()
		return
	# Raton capturado (navegando): la posicion no sirve para la interfaz, el
	# visor recibe aqui el giro y la suelta (que ya no puede ser un clic).
	if vuelo != null and vuelo.capturado:
		if e is InputEventMouseMotion:
			vuelo.movimiento(e.relative, e.shift_pressed)
			get_viewport().set_input_as_handled()
			return
		if e is InputEventMouseButton:
			if e.button_index == MOUSE_BUTTON_RIGHT and not e.pressed:
				vuelo.terminar()
			elif e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
				vuelo.rueda(e.button_index == MOUSE_BUTTON_WHEEL_UP)
			get_viewport().set_input_as_handled()
			return
	# Tab se recoge antes de la navegacion de foco de los controles. Dentro
	# de un campo conserva su uso normal para pasar al siguiente campo.
	if e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_TAB:
		var foco := get_viewport().gui_get_focus_owner()
		if not archivo.visible and not confirmar.visible and not (foco is LineEdit or foco is TextEdit):
			_alternar_paneles()
			get_viewport().set_input_as_handled()
	# Pulsar o soltar Mayús/Ctrl sin mover el raton tambien cambia el modo.
	if e is InputEventKey and not e.echo and e.keycode in [KEY_SHIFT, KEY_CTRL] and not _movimiento.is_empty():
		var vertical: bool = e.pressed if e.keycode == KEY_SHIFT else Input.is_key_pressed(KEY_SHIFT)
		var sin_encaje: bool = e.pressed if e.keycode == KEY_CTRL else Input.is_key_pressed(KEY_CTRL)
		_previsualizar_movimiento(visor.get_mouse_position(), sin_encaje, vertical)
	if e is InputEventMouseButton and not e.pressed:
		# Soltar fuera del visor: el visor no recibe la suelta; nunca abre menu.
		if e.button_index == MOUSE_BUTTON_RIGHT and not _contenedor.get_global_rect().has_point(get_global_mouse_position()): vuelo.cancelar()
		if e.button_index == MOUSE_BUTTON_MIDDLE: _pan = false
		if e.button_index == MOUSE_BUTTON_LEFT: _pulsado.clear()
		if e.button_index == MOUSE_BUTTON_LEFT and not _movimiento.is_empty() and _movimiento.get("asa", false):
			if not _contenedor.get_global_rect().has_point(get_global_mouse_position()): _confirmar_movimiento()
		# Pincel: soltar fuera del visor termina el trazo igual que dentro.
		if e.button_index == MOUSE_BUTTON_LEFT and pincel != null and not pincel.trazo.is_empty() and not _contenedor.get_global_rect().has_point(get_global_mouse_position()):
			pincel.terminar()


# --- Probar en el juego -------------------------------------------------------

## Boton y F5. Sin Godot o proyecto detectados abre la configuracion en vez
## de fallar: la IA usa configurar_juego directamente.
func probar_mapa() -> void:
	if contexto.raiz() == null:
		estado.text = "Crea o abre un mapa antes de probarlo."
		return
	if probar.abierta():
		estado.text = "Ya hay una partida abierta: ciérrala para probar de nuevo."
		return
	if not probar.configurado():
		_abrir_config_juego()
		return
	_cancelar_movimiento()
	var r: Dictionary = await _ejecutar("probar_en_juego", {})
	if r.get("ok", false):
		estado.text = "▶ Abriendo el juego con %s…" % contexto.ruta_escena().get_file()


func _partida_cambiada(datos: Dictionary) -> void:
	var simbolos := {"jugando": "▶ ", "terminado": "✓ ", "cerrado": "■ ", "error": "✗ ", "fallo": "✗ ", "sin_respuesta": "⚠ "}
	estado.text = str(simbolos.get(datos.get("estado"), "… ")) + str(datos.get("mensaje", ""))
	_boton_probar.tooltip_text = "Partida abierta: ciérrala para probar de nuevo" if probar.abierta() else "Guardar y probar el mapa en el juego con el jugador real · F5"


func _paquete_cambiado(datos: Dictionary) -> void:
	var simbolos := {"terminado": "✓ ", "error": "✗ ", "fallo": "✗ ", "cancelado": "■ ", "sin_respuesta": "⚠ "}
	estado.text = str(simbolos.get(datos.get("estado"), "… ")) + str(datos.get("mensaje", ""))


## Formato -> extension y filtro del dialogo de guardar.
const FORMATOS_PAQUETE := [["ejecutable", "exe", "*.exe ; Juego para Windows"], ["proyecto", "zip", "*.zip ; Proyecto Godot"]]


func _dialogos_paquete() -> void:
	_dialogo_paquete = ConfirmationDialog.new()
	_dialogo_paquete.title = "Exportar nivel jugable"
	_dialogo_paquete.ok_button_text = "Elegir dónde guardar…"
	_dialogo_paquete.cancel_button_text = "Cancelar"
	var col := VBoxContainer.new()
	col.custom_minimum_size = Vector2(520, 0)
	_dialogo_paquete.add_child(col)
	var nota := Label.new()
	nota.text = "Convierte el mapa guardado en un nivel que se juega sin REE, con el jugador real. Usa el Godot y el proyecto del juego de Probar y tarda unos minutos; puedes seguir editando mientras."
	nota.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	nota.custom_minimum_size.x = 520
	col.add_child(nota)
	_formato_paquete = OptionButton.new()
	_formato_paquete.add_item("Juego para Windows (.exe)")
	_formato_paquete.add_item("Proyecto Godot 4.7 (.zip)")
	col.add_child(_formato_paquete)
	var nota2 := Label.new()
	nota2.text = "El .exe necesita las plantillas de exportación de tu Godot y tarda unos 10 minutos; el .zip, alrededor de 1. Ocupan cientos de MB porque llevan el jugador completo con sus armas. El .zip se abre con Godot 4.7 y arranca en el nivel."
	nota2.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	nota2.custom_minimum_size.x = 520
	nota2.add_theme_color_override("font_color", Estilo.APAGADO)
	col.add_child(nota2)
	_dialogo_paquete.confirmed.connect(func():
		var f: Array = FORMATOS_PAQUETE[_formato_paquete.selected]
		_guardar_paquete.filters = PackedStringArray([f[2]])
		_guardar_paquete.current_file = "%s.%s" % [contexto.raiz().name, f[1]]
		_guardar_paquete.popup_centered_ratio(0.7))
	add_child(_dialogo_paquete)
	_guardar_paquete = FileDialog.new()
	_guardar_paquete.access = FileDialog.ACCESS_FILESYSTEM
	_guardar_paquete.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	_guardar_paquete.title = "Guardar nivel jugable"
	# El dialogo ya confirma antes de pisar un archivo existente.
	_guardar_paquete.file_selected.connect(func(ruta): exportar_jugable(ruta, FORMATOS_PAQUETE[_formato_paquete.selected][0], true))
	add_child(_guardar_paquete)


func abrir_exportar_jugable() -> void:
	if contexto.raiz() == null:
		estado.text = "Crea o abre un mapa antes de exportarlo."
		return
	if paquete.en_curso():
		estado.text = "Ya se está exportando un nivel jugable: espera o usa cancelar_paquete."
		return
	if not probar.configurado():
		_abrir_config_juego()
		return
	_dialogo_paquete.popup_centered(Vector2i(560, 200))


func exportar_jugable(ruta: String, formato: String, sobrescribir := false) -> Dictionary:
	var extension: String = "exe" if formato == "ejecutable" else "zip"
	if ruta.get_extension().to_lower() != extension: ruta += "." + extension
	var r: Dictionary = await _ejecutar("exportar_paquete", {"ruta": ruta, "formato": formato, "sobrescribir": sobrescribir})
	if not r.get("ok", false):
		estado.text = "✗ " + " · ".join(r.get("errores", []).map(func(e): return str(e.get("mensaje", e))))
	return r


func _dialogo_juego() -> void:
	_config_juego = ConfirmationDialog.new()
	_config_juego.title = "Probar en el juego"
	_config_juego.ok_button_text = "Guardar"
	_config_juego.cancel_button_text = "Cancelar"
	# Se cierra a mano solo si la ruta es valida.
	_config_juego.dialog_hide_on_ok = false
	var col := VBoxContainer.new()
	col.custom_minimum_size = Vector2(560, 0)
	_config_juego.add_child(col)
	var nota := Label.new()
	nota.text = "Para probar mapas hace falta Godot 4.7.2 y la carpeta del proyecto del juego (celia-godot). REE no modifica ese proyecto: juega una copia del mapa."
	nota.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# Ancho fijo: un texto con ajuste de linea sin ancho mide su alto como si
	# cupiera una palabra por linea y el dialogo crece hasta la pantalla.
	nota.custom_minimum_size.x = 560
	col.add_child(nota)
	_campo_godot = _fila_ruta(col, "Ejecutable de Godot", FileDialog.FILE_MODE_OPEN_FILE)
	_campo_proyecto = _fila_ruta(col, "Proyecto del juego", FileDialog.FILE_MODE_OPEN_DIR)
	_aviso_config = Label.new()
	_aviso_config.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_aviso_config.custom_minimum_size.x = 560
	_aviso_config.add_theme_color_override("font_color", Estilo.ACENTO)
	col.add_child(_aviso_config)
	_config_juego.confirmed.connect(_guardar_config_juego)
	add_child(_config_juego)


func _guardar_config_juego() -> void:
	var r: Dictionary = await _ejecutar("configurar_juego", {"godot": _campo_godot.text, "proyecto": _campo_proyecto.text})
	if r.get("ok", false):
		_config_juego.hide()
		estado.text = "✓ Juego configurado: pulsa Probar o F5."
	else:
		_aviso_config.text = " · ".join(r.get("errores", []).map(func(e): return str(e.get("mensaje", e))))


func _fila_ruta(col: VBoxContainer, texto: String, modo: FileDialog.FileMode) -> LineEdit:
	var etiqueta := Label.new()
	etiqueta.text = texto
	col.add_child(etiqueta)
	var fila := HBoxContainer.new()
	col.add_child(fila)
	var campo := LineEdit.new()
	campo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fila.add_child(campo)
	var buscar := FileDialog.new()
	buscar.access = FileDialog.ACCESS_FILESYSTEM
	buscar.file_mode = modo
	if modo == FileDialog.FILE_MODE_OPEN_FILE:
		buscar.filters = PackedStringArray(["godot*.exe ; Godot"])
	buscar.file_selected.connect(func(p): campo.text = p)
	buscar.dir_selected.connect(func(p): campo.text = p)
	add_child(buscar)
	_boton(fila, "Examinar…", func(): buscar.popup_centered_ratio(0.6))
	return campo


func _abrir_config_juego() -> void:
	_campo_godot.text = probar.godot
	_campo_proyecto.text = probar.proyecto
	_aviso_config.text = "" if probar.configurado() else "No se encontró automáticamente: elige las dos rutas."
	_config_juego.size = Vector2i(600, 280)
	_config_juego.popup_centered(Vector2i(600, 280))


# --- Escalar con el raton (R) -------------------------------------------------

## Piezas y modelos GLB. Zonas y mecanismos tienen su tamano en sus
## propiedades; marcadores, luces y apariciones no tienen tamano.
func _escalable(n: Node) -> bool:
	if not n is Node3D or n == contexto.raiz(): return false
	return n.has_method("_es_pieza_roca") or n is MeshInstance3D or n.has_meta("origen_glb") or n.has_method("_es_zona_ree")


## La distancia del cursor al centro de la pieza en pantalla, relativa a la del
## inicio, es el factor. Con rejilla, el tamano resultante en metros se
## redondea al paso (como el movimiento); Ctrl lo deja libre.
func _iniciar_escala() -> void:
	if _ocupado or not is_instance_valid(seleccion): return
	if not _escalable(seleccion):
		estado.text = "R escala piezas y modelos. Zonas y mecanismos cambian de tamaño en sus propiedades."
		return
	_cancelar_movimiento()
	_cancelar_escala()
	if colocar != null: colocar.cancelar()
	_contenedor.grab_focus()
	var local: AABB = _caja_local(seleccion) if _caja_local(seleccion) != null else AABB(Vector3.ZERO, Vector3.ONE)
	var centro: Vector3 = seleccion.global_transform * local.get_center()
	if camara.is_position_behind(centro):
		estado.text = "La pieza está detrás de la cámara: enfócala (F) para escalarla."
		return
	var centro_px := camara.unproject_position(centro)
	var raton := visor.get_mouse_position()
	var d0 := maxf(raton.distance_to(centro_px), 40.0)
	_escala = {"id": _referencia(seleccion), "inicial": seleccion.scale, "local": local.size, "centro_px": centro_px, "d0": d0, "raton0": raton, "eje": "", "orden": []}
	if seleccion.has_method("_es_zona_ree"):
		_escala.zona = {"contorno":Array(seleccion.contorno).map(func(p): return [p.x,p.y]),"alto":seleccion.alto,"tamano":local.size}
	estado.text = "ESCALAR  ·  Aleja el ratón del centro para agrandar  ·  X/Y/Z: un eje  ·  Ctrl: sin rejilla  ·  Clic / Intro: confirmar  ·  Esc o derecho: cancelar"


func _previsualizar_escala(raton: Vector2, libre: bool) -> void:
	if _escala.is_empty() or _previa_ocupada: return
	_previa_ocupada = true
	var factor := clampf(raton.distance_to(_escala.centro_px) / _escala.d0, 0.02, 100.0)
	var inicial: Vector3 = _escala.inicial
	var nueva := inicial
	for i in 3:
		if _escala.eje != "" and "xyz"[i] != _escala.eje: continue
		nueva[i] = inicial[i] * factor
		var medida: float = absf(_escala.local[i] * nueva[i])
		if _snap and not libre and absf(_escala.local[i]) > 0.0001:
			medida = maxf(_paso, snappedf(medida, _paso))
			nueva[i] = medida / absf(_escala.local[i]) * signf(inicial[i] if inicial[i] != 0 else 1.0)
	var orden := ["transformar_nodo", {"nodo": _escala.id, "escala": [nueva.x, nueva.y, nueva.z]}]
	if _escala.has("zona"):
		var z: Dictionary = _escala.zona
		var razon := nueva/inicial
		var args := {"nodo":_escala.id}
		if z.contorno.is_empty():
			var tam: Vector3 = z.tamano*razon
			args.tamano = [tam.x,tam.y,tam.z]
		else:
			args.contorno = z.contorno.map(func(p): return [p[0]*razon.x,p[1]*razon.z])
			args.alto = z.alto*razon.y
		orden = ["forma_zona",args]
	var r: Dictionary = await servicio.previsualizar([orden])
	_previa_ocupada = false
	if _escala.is_empty(): return
	if r.get("ok", false):
		_escala.orden = orden
		_resaltar()
		_inspector_en_vivo()
		var tam: Vector3 = (_escala.local as Vector3) * nueva
		_seleccion_etiqueta.text = "TAMAÑO %.2f × %.2f × %.2f m   ·   ESCALA %.2f  %.2f  %.2f%s" % [absf(tam.x), absf(tam.y), absf(tam.z), nueva.x, nueva.y, nueva.z, ("   · SOLO " + _escala.eje.to_upper()) if _escala.eje != "" else ""]
	else:
		_escala.orden = []
		estado.text = "No se puede escalar a ese tamaño. Esc cancela."


func _confirmar_escala() -> void:
	if _previa_ocupada or _escala.is_empty(): return
	var orden: Array = _escala.orden.duplicate(true)
	_cancelar_escala(false)
	if orden.is_empty():
		estado.text = "Escalado sin cambios."
		return
	await _ejecutar(orden[0], orden[1])


func _cancelar_escala(avisar := true) -> void:
	if _escala.is_empty(): return
	_escala.clear()
	servicio.cancelar_previa()
	_resaltar()
	_inspector_en_vivo()
	if avisar: estado.text = "Escalado cancelado."


# --- API de la camara y del menu contextual -------------------------------------

func _vista_api(a: Dictionary, _tx) -> Dictionary:
	if a.get("velocidad") != null:
		var v := float(a.velocidad)
		if not is_finite(v) or v < CamaraVuelo.VELOCIDAD_MIN or v > CamaraVuelo.VELOCIDAD_MAX:
			return {"error": {"codigo": "valor_invalido", "mensaje": "velocidad debe estar entre %s y %s m/s." % [CamaraVuelo.VELOCIDAD_MIN, CamaraVuelo.VELOCIDAD_MAX]}}
		vuelo.velocidad = v
	if (a.get("posicion") == null) != (a.get("mirar") == null):
		return {"error": {"codigo": "valor_invalido", "mensaje": "posicion y mirar van juntos."}}
	if a.get("modo") != null:
		if a.modo == "enfocar":
			if not is_instance_valid(seleccion): return {"error": {"codigo": "sin_seleccion", "mensaje": "Selecciona algo antes de enfocar."}}
			_enfocar()
		else:
			_vista(str(a.modo))
	if a.get("posicion") != null:
		var p: Variant = a.posicion
		var m: Variant = a.mirar
		var fallo: Variant = vuelo.colocar(Vector3(p[0], p[1], p[2]), Vector3(m[0], m[1], m[2]))
		if fallo != null: return {"error": {"codigo": "valor_invalido", "mensaje": fallo}}
	return vuelo.datos()


func _consultar_acciones(a: Dictionary, _tx) -> Dictionary:
	if contexto.raiz() == null: return {"error": {"codigo": "sin_escena", "mensaje": "Crea o abre un mapa primero."}}
	var n: Node = null
	if a.get("nodo") != null:
		n = servicio.indice.resolver(contexto.raiz(), a.nodo)
		if n == null: return {"error": {"codigo": "no_encontrado", "mensaje": "No existe el nodo %s." % a.nodo}}
	var p: Variant = null
	if a.get("posicion") != null: p = Vector3(a.posicion[0], a.posicion[1], a.posicion[2])
	if n == null and p == null: return {"error": {"codigo": "valor_invalido", "mensaje": "Indica nodo, posicion o ambos."}}
	return {"acciones": menu_ctx.acciones(n, p)}


func _aplicar_tema(nombre: String) -> Dictionary:
	if not Estilo.PALETAS.has(nombre):
		return {"error":{"codigo":"tema","mensaje":"Tema de interfaz desconocido."}}
	var error := Estilo.guardar(nombre)
	if error != OK:
		estado.text = "No se pudo guardar el tema: " + error_string(error)
		return {"error":{"codigo":"guardar_tema","mensaje":estado.text}}
	var anterior: Dictionary = Estilo.PALETAS[Estilo.actual]
	Estilo.usar(nombre)
	theme = Estilo.tema()
	Estilo.recolorear(self, anterior, theme)
	_tema_fondo.color = Estilo.FONDO
	_tema_tarjeta.add_theme_stylebox_override("panel", Estilo.caja(Estilo.PANEL, Estilo.BORDE, 9, 24))
	for i in Estilo.NOMBRES.size():
		_tema_menu.set_item_checked(i, Estilo.NOMBRES[i] == nombre)
	consola.actualizar_tema()
	queue_redraw()
	return {"tema":nombre,"temas":Estilo.NOMBRES,"guardado":true}
