# Verificación de la edición pública 0.11.0

- Godot 4.7.2, Windows x86_64, Forward+.
- Importación limpia y compilación Windows completadas.
- Geometría: 125 comprobaciones, 0 fallos.
- Recursos: 103 comprobaciones, 0 fallos.
- EXE 0.11: arranque, consulta de versión, apertura del ejemplo, cambio entre los cuatro temas y guardado. El archivo del mapa no cambia al elegir un tema.
- Segundo proceso: recuperación del tema Arena y apertura del mapa guardado.
- Registros del EXE sin errores de scripts ni carga de recursos.

No se ha probado una partida FPS con esta distribución independiente: necesita el proyecto del juego. Tampoco se certifica compatibilidad con todas las GPU ni con otros sistemas operativos.

## Temas e icono

- 75 comprobaciones de temas: menú, persistencia, contraste mínimo 4,5:1 del texto, selección e historial conservados y rechazo de nombres desconocidos.
- Los cuatro temas se han capturado en una ventana real para revisar la interfaz.
- El icono ICO contiene imágenes de 16, 24, 32, 48, 64, 128 y 256 píxeles. La fuente SVG se incluye en `ree_externo/marca/ree.svg`.
- Icono del EXE extraído mediante Windows y comprobado visualmente; metadatos de archivo y producto 0.11.0.0.
