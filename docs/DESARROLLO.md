# Ejecutar, compilar y comprobar

La referencia de esta edición es Godot **4.7.2**, renderer Forward+. Python **3.10+** solo es necesario para los scripts auxiliares y MCP. El ejecutable de Windows funciona sin instalar Python ni Godot.

## Ejecutar

```powershell
git clone https://github.com/magmiliator77/rotten-earth-editor.git
cd rotten-earth-editor
godot --editor --path .
```

Deja que Godot importe los recursos y ejecuta el proyecto. También puedes iniciar la aplicación directamente con `godot --path .`. Sustituye `godot` por la ruta de tu ejecutable si no está en PATH.

## Compilar Windows

Instala desde Godot las plantillas de exportación de la misma versión. El preset incluye los recursos dentro del EXE:

```powershell
python scripts/verificar.py --godot "RUTA_A_GODOT" --exportar
```

La salida queda en `dist/RottenEarthEditor.exe`. El script importa el proyecto y exporta con el preset Windows Desktop. Los metadatos de versión del preset y `ree_externo/version.gd` corresponden a 0.11.0.

## Pruebas

```powershell
python scripts/verificar.py --godot "RUTA_A_GODOT" --pruebas
```

Se ejecutan las regresiones de geometría, recursos y temas de interfaz en un perfil temporal. Los registros quedan en `dist/verificacion/`. El script devuelve error si Godot informa de errores o una prueba falla.

Las otras pruebas de `ree_externo/prueba*.gd` proceden del desarrollo del juego. Algunas requieren modelos, mapas o un proyecto de Rotten Earth y no forman parte del conjunto independiente. Las comprobaciones automáticas no sustituyen una revisión visual de un mapa real.

## Cambios

Para añadir una operación, revisa el registro y las transacciones existentes. Mantén la validación junto a la operación para que la interfaz y la API se comporten igual. No guardes cachés `.godot`, perfiles, credenciales ni mapas personales.
