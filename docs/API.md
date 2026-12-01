# API local y MCP

REE expone sus operaciones en TCP sobre `127.0.0.1`. El servidor genera un token por sesión y escribe los datos de conexión en el perfil de Godot. No subas esos archivos de conexión al repositorio.

El protocolo usa un objeto JSON por línea. Una petición lleva `token`, `id`, `comando` y `args`. La respuesta conserva el identificador e indica `ok`, el resultado y los cambios o el error. El registro del editor es la referencia de comandos disponible en cada versión.

## Usar el puente

Con el editor abierto, ejecuta Python 3.10 o posterior:

```powershell
python scripts/puente_mcp.py --llamar estado
python scripts/puente_mcp.py --llamar describir_capacidades
```

Si no encuentra la sesión, indica la carpeta que contiene `conexion_editor.json` o `conexion_headless.json`:

```powershell
python scripts/puente_mcp.py --conexion "RUTA_A_LA_CARPETA_DE_CONEXION" --llamar estado
```

Para un cliente MCP que admita servidores stdio, configura el ejecutable de Python y la ruta absoluta a `scripts/puente_mcp.py` como argumento. El puente lee JSON-RPC por entrada estándar y responde por salida estándar; no necesita instalar paquetes. Usa `--conexion` si la detección automática no coincide con tu perfil.

## Antes de automatizar

Consulta `describir_capacidades` para conocer los nombres y los argumentos de esta versión. Consulta la escena antes de modificarla, trabaja sobre una copia y guarda después de comprobar el resultado. La IA usa el mismo servicio de comandos que la interfaz, aunque algunas operaciones avanzadas solo están expuestas por API.

El servidor es una herramienta para el equipo local. No lo publiques mediante un túnel ni compartas los tokens de conexión. Los mapas y scripts de Godot deben proceder de una fuente de confianza.

## Tema de interfaz

`configurar_interfaz` sin argumentos devuelve el tema activo y las opciones disponibles. Con `{"tema":"Blanco"}` cambia la interfaz y guarda la elección. También admite Oscuro, Azul y Arena. No modifica el mapa.
