extends RefCounted
## Fuente comun de version para la interfaz, la API y la exportacion Windows.
const NUMERO := "0.11.0"
const CANAL := "experimental"
const FECHA := "01/12/2026"

static func datos() -> Dictionary:
	return {
		"producto": "Rotten Earth Editor",
		"version": NUMERO,
		"canal": CANAL,
		"fecha": FECHA,
		"motor": Engine.get_version_info().get("string", ""),
		"objetivo": "Crear y configurar niveles desde REE, con las mismas operaciones para la persona y la IA.",
		"incluido": [
			"Logo del cubo verde y temas Oscuro, Blanco, Azul y Arena; selección persistente en Ver > Tema de interfaz.",
			"Lluvia y nieve locales con viento y colisiones, musica sincronizada por capas y desplegado UV con costuras.",
			"Exportar a GLB lo visible o la seleccion, con materiales PBR y decoracion; vuelve como piezas o instancia.",
			"Exportar el nivel jugable sin REE: .exe de Windows o proyecto Godot .zip, con el Godot y el juego de Probar.",
			"Sonido WAV/OGG incrustado: ambiente o posicional, bucle, volumen, tono, radio, vista previa y zonas de evento.",
			"Preajustes de ambiente atardecer, noche e interior abandonado.",
			"Pincel en paredes y techos; mascaras de incluir/excluir materiales efectivos, previa y deshacer por trazo.",
			"Conjuntos reutilizables con zonas y mecanismos, destinos y llaves propios por copia.",
			"Materiales con normales OpenGL, rugosidad por canal y emision.",
			"Hasta ocho fuentes por trazo con pesos y separacion persistente.",

			"Crear mapas, guardar, reabrir y deshacer/rehacer.",
			"Volar con boton derecho y WASD; mirar con el raton, acelerar con Mayus y enfocar con F.",
			"Menu contextual por tipo de objeto; escalar piezas y modelos con R, cancelar y deshacer.",
			"Colocar y orientar Inicio y enemigos en el visor; el jugador respeta el giro del Inicio al jugar.",
			"Piezas, caras y vertices: transformar, extruir, cortar y soldar; colisiones.",
			"Importar PNG/JPG/WebP; crear y editar materiales con textura, color, rugosidad, metalico y transparencia.",
			"Aplicar materiales por pieza o cara; girar, escalar, voltear, ajustar y reiniciar UV.",
			"Importar GLB como geometria editable con colision o decoracion estatica; guardar e insertar conjuntos.",
			"Decorar: pintar y borrar hojas, piedras o modelos por trazos; radio, densidad, semilla y limites por superficie o zona. Un paso de deshacer por trazo y la misma orden por API/MCP.",
			"Luces puntuales, focos y direccionales con color, energia, alcance y sombras; iconos seleccionables.",
			"Accesos con iconos, ayudas y selector de herramientas sin pestanas recortadas.",
			"Zonas, eventos, llaves, puertas, plataformas y marcadores.",
			"Progresion: objetos, accesos, costes y oleadas.",
			"Ambiente global, niebla, sol y apariciones del catalogo de enemigos.",
			"Hornear/comprobar navegacion y Probar en el juego (F5)."
		],
		"pendiente": [

			"Importar animaciones o comportamientos desde modelos externos. La decoracion es estatica y sin colision.",

			"KEX: revisadas miniaturas de dos tutoriales, sin audio ni transcripcion; quedan detalles de interaccion por contrastar.",
			"Acumulacion de nieve y humedad de materiales. El contorno de zonas prisma se define por API/IA.",
			"Recorrido manual de uso y reparacion de los avisos heredados Z11/Z08."
		],
		"requisitos_probar": "Godot 4.7.2 y la carpeta celia-godot en el equipo. El ZIP no incluye el juego completo."
	}

static func montar(pestanas: TabContainer) -> void:
	var d := datos()
	var scroll := ScrollContainer.new()
	scroll.name = "Versión"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	pestanas.add_child(scroll)
	var texto := RichTextLabel.new()
	texto.name = "InformacionVersion"
	texto.bbcode_enabled = true
	texto.fit_content = true
	texto.selection_enabled = true
	texto.scroll_active = false
	texto.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texto.custom_minimum_size.x = 270
	scroll.add_child(texto)
	var lineas := PackedStringArray([
		"[b]ROTTEN EARTH EDITOR[/b]",
		"[b]v%s · %s[/b]" % [NUMERO, CANAL],
		"Actualización: " + FECHA,
		"Motor: " + str(d.motor),
		"", "[b]OBJETIVO[/b]", str(d.objetivo),
		"", "[b]DISPONIBLE EN ESTA VERSIÓN[/b]"
	])
	for t in d.incluido: lineas.append("• " + str(t))
	lineas.append("")
	lineas.append("[b]PENDIENTE[/b]")
	for t in d.pendiente: lineas.append("• " + str(t))
	lineas.append("")
	lineas.append("[b]PROBAR EN EL JUEGO[/b]")
	lineas.append(str(d.requisitos_probar))
	texto.text = "\n\n".join(lineas)
