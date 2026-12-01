<p align="center"><img src="docs/imagenes/portada.svg" alt="Rotten Earth Editor" width="100%"></p>

<p align="center">
  <a href="https://github.com/magmiliator77/rotten-earth-editor/releases/tag/v0.11.0"><img alt="Descargar para Windows" src="https://img.shields.io/badge/Windows-Descargar-96dc58?style=for-the-badge&logo=windows&logoColor=101816"></a>
  <img alt="Versión experimental 0.11.0" src="https://img.shields.io/badge/versión-0.11.0_experimental-263c35?style=for-the-badge">
  <img alt="Godot 4.7.2" src="https://img.shields.io/badge/Godot-4.7.2-478cbf?style=for-the-badge&logo=godotengine&logoColor=white">
</p>

REE es el editor de mapas de **Rotten Earth**, desarrollado con Godot.

Permite editar piezas, caras y vértices, aplicar materiales, colocar luces y configurar elementos del juego. Incluye una API local y un puente MCP para editar mapas mediante scripts o asistentes.

**Está en desarrollo.** Esta es la edición pública del editor. Los personajes y el proyecto completo de Rotten Earth se distribuyen por separado. Puedes construir y guardar mapas aquí; para probarlos con el jugador real necesitas configurar el proyecto del juego.

<p align="center"><a href="#empezar"><b>Empezar</b></a> · <a href="docs/GUIA.md">Guía de uso</a> · <a href="docs/ARQUITECTURA.md">Cómo funciona</a> · <a href="docs/API.md">API y MCP</a> · <a href="docs/DESARROLLO.md">Ejecutar las fuentes</a></p>

![Interfaz de REE: visor central, herramientas y panel de propiedades](docs/imagenes/interfaz_010.png)

## Qué puedes hacer

| Construcción | Acabado | Nivel |
| --- | --- | --- |
| Crear y transformar piezas | Texturas por pieza y cara | Inicio del jugador y apariciones |
| Editar caras y vértices | Materiales PBR y ajustes UV | Zonas, puertas y mecanismos |
| Extruir, cortar, dividir y soldar | Luces, ambiente y niebla | Llaves, accesos y progresión |
| Importar GLB editables | Pincel de decoración | Navegación opcional |
| Guardar conjuntos reutilizables | Clima y música por capas | Exportación GLB y conexión con el juego |

La geometría se valida al editarla y los cambios admiten deshacer. Los enlaces entre vértices de piezas distintas mantienen las piezas separadas y propagan el movimiento.

<p align="center"><img src="docs/imagenes/flujo.svg" alt="Geometría, materiales, iluminación, elementos de juego y pruebas" width="100%"></p>

## Temas de interfaz

El tema se cambia desde **Ver > Tema de interfaz**. Hay cuatro opciones y la elección se guarda para la próxima sesión.

| Oscuro | Blanco |
| --- | --- |
| [![Tema oscuro](docs/imagenes/tema_oscuro.png)](docs/imagenes/tema_oscuro.png) | [![Tema blanco](docs/imagenes/tema_blanco.png)](docs/imagenes/tema_blanco.png) |
| Azul | Arena |
| [![Tema azul](docs/imagenes/tema_azul.png)](docs/imagenes/tema_azul.png) | [![Tema arena](docs/imagenes/tema_arena.png)](docs/imagenes/tema_arena.png) |

El cambio afecta a la interfaz. La iluminación, los materiales y el resto de datos del mapa se conservan. El logo del programa es el cubo verde, también en el icono del ejecutable de Windows.

## Empezar

### Windows

1. Descarga el ZIP de la [última versión](https://github.com/magmiliator77/rotten-earth-editor/releases/tag/v0.11.0).
2. Extrae la carpeta y abre `RottenEarthEditor.exe`.
3. Crea un mapa desde **Archivo** y empieza con **Crear pieza**.
4. Guarda el mapa antes de cerrar. La [guía](docs/GUIA.md) explica los controles y el flujo de trabajo.

No hace falta instalar Godot para abrir el ejecutable. El visor usa **Forward+** y necesita una GPU y unos controladores compatibles con Vulkan. La descarga de Windows no lleva firma digital.

El ZIP incluye `mapas/PrimerRecorrido.tscn`: un ejemplo sencillo con suelo, rampa, plataforma y marcadores. Cópialo a la carpeta `mapas` del perfil que indica la [guía](docs/GUIA.md) y ábrelo desde Archivo. No sobrescribas un mapa tuyo con el mismo nombre.

### Desde las fuentes

Abre `project.godot` con **Godot 4.7.2** y ejecuta el proyecto con F6 sobre `ree_externo/principal.tscn` o F5 desde Godot. Consulta [desarrollo y compilación](docs/DESARROLLO.md) para ejecutarlo por terminal, compilar y pasar las pruebas.

## Capturas

![Ejemplo construido y reabierto con el ejecutable público, sin modelos del juego](docs/imagenes/edicion_publica.png)

El mapa de ejemplo está incluido en la descarga y se puede editar.

![Mapa de cuevas en el visor del editor](docs/imagenes/inicio_mapa_real.png)

Las capturas de esta página proceden de la entrega 0.10 usada durante el desarrollo de Rotten Earth. Enseñan un mapa real y algunos modelos de la edición privada; esos modelos y ese mapa no están incluidos en este repositorio.

<details>
<summary><b>Ver la captura de actores de la entrega original</b></summary>

![Referencias visuales de los actores en el editor original](docs/imagenes/actores_010.png)

En esta edición pública las apariciones siguen siendo editables, pero se representan mediante marcadores. Las vistas previas originales no ejecutan IA ni el controlador del jugador y tampoco se guardan en los mapas.

</details>

## Requisitos y limitaciones

- **F5 / Probar en el juego** necesita Godot y una copia compatible del proyecto de Rotten Earth. Este repositorio por sí solo no incluye una partida FPS.
- La exportación de un nivel jugable también depende del juego; para generar un EXE hacen falta las plantillas de exportación del motor.
- La alineación UV puede dejar costuras en ciclos y superficies cerradas. Después de mover piezas puede hacer falta alinearlas de nuevo.
- Los GLB importados como decoración son estáticos. No se importan comportamientos o animaciones del modelo.
- La versión de Windows es el objetivo de distribución actual. No he validado una entrega para Linux o macOS.

## Documentación

| Contenido | Documento |
| --- | --- |
| Uso del editor | [Guía de uso](docs/GUIA.md) |
| Entender la estructura y el guardado | [Arquitectura](docs/ARQUITECTURA.md) |
| Conectar un asistente o un script | [API local y MCP](docs/API.md) |
| Ejecutar, compilar o verificar el editor | [Desarrollo](docs/DESARROLLO.md) |
| Saber qué cambió en esta edición | [Historial](CHANGELOG.md) |
| Revisar la distribución de recursos | [Recursos y condiciones](NOTICE.md) |
| Consultar las comprobaciones realizadas | [Verificación de esta edición](docs/VERIFICACION.md) |

Si encuentras un fallo, abre una [incidencia](https://github.com/magmiliator77/rotten-earth-editor/issues) con los pasos para reproducirlo, la versión y una captura si ayuda. Haz una copia del mapa antes de probar cambios grandes.

---

Un proyecto de [Miguel Torres Martínez](https://github.com/magmiliator77), desarrollado para los mapas de Rotten Earth.
