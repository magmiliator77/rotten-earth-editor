# Cómo está organizado

REE tiene una aplicación independiente y un núcleo compartido con el complemento de Godot. La interfaz y la API local envían operaciones al mismo servicio de comandos. Así una edición manual y una automatizada pasan por la misma validación y el mismo historial.

![Interfaz y API local usan el mismo servicio de comandos, validación e historial](imagenes/arquitectura.svg)

La interfaz y la API son dos entradas al servicio; no es necesario pasar por TCP para utilizar la interfaz.

| Carpeta | Responsabilidad |
| --- | --- |
| `ree_externo/` | Ventana, visor, inspectores, previsualizaciones y pruebas de la aplicación |
| `addons/editor_nivel/nucleo/` | Servicio, registro, transacciones, identificadores y datos de autoría |
| `addons/editor_nivel/comandos/` | Operaciones de construcción, materiales, elementos y consulta |
| `addons/editor_nivel/piezas/` | Datos y representación de piezas editables |
| `addons/editor_nivel/ui/` | Herramientas compartidas y manipulador |
| `addons/editor_nivel/red/` | API TCP local |
| `addons/editor_nivel/juego/` | Componentes que acompañan al mapa en el juego |
| `addons/editor_nivel/probar/` | Integración y empaquetado con el proyecto del juego |
| `scripts/puente_mcp.py` | Adaptador MCP de Python, sin dependencias externas |

## De una acción a un cambio guardado

La interfaz reúne los argumentos y el servicio busca el comando registrado. La operación comprueba los datos, aplica el cambio y registra lo necesario para deshacerlo. Las consultas permiten inspeccionar el estado antes de seguir editando.

Los mapas son escenas `.tscn`. La geometría, los materiales, las UV y la configuración persistente viven en la escena y sus recursos. Las ayudas visuales y las previas de actores son datos derivados del visor: no se añaden al mapa guardado.

## Editor y juego

La aplicación de autoría no carga el controlador FPS ni ejecuta la IA de los personajes. Probar abre otro proceso de Godot con el proyecto del juego configurado. Esa separación permite seguir editando sin convertir el visor en una partida.

La edición pública utiliza el código de la entrega 0.10, sin copiar el directorio de modelos del juego. El manifiesto de previas está vacío y el inicio comprueba si existe su modelo antes de cargarlo.
