# Guía de uso de REE

REE se abre como una aplicación independiente. El visor ocupa el centro y las propiedades de la selección aparecen a la derecha. Arriba están los menús generales y las acciones para crear piezas, actores y zonas. La lista de elementos se puede desplegar desde **Ver**.

## Cambiar el tema

Abre **Ver > Tema de interfaz** y elige **Oscuro**, **Blanco**, **Azul** o **Arena**. El cambio es inmediato y se recuerda al volver a abrir el editor. No modifica la escena ni añade pasos al historial de deshacer.

La preferencia se guarda en `interfaz.cfg`, dentro del perfil del editor. No hace falta copiar este archivo para trasladar un mapa a otro equipo.

## 1. Crear y guardar

Crea un mapa desde Archivo y guárdalo con un nombre que puedas reconocer. REE usa escenas `.tscn` de Godot. Guarda a menudo y conserva copias antes de una edición grande.

En Windows el perfil habitual está en `%APPDATA%/Godot/app_userdata/Rotten Earth Editor Externo/`. La carpeta `mapas` contiene los mapas guardados allí. Copiar solo el EXE a otro equipo no traslada ese perfil: copia también tus mapas y los recursos externos que utilicen.

Para abrir el ejemplo incluido, copia `mapas/PrimerRecorrido.tscn` del ZIP a la carpeta `mapas` de ese perfil y selecciónalo desde Archivo. Conserva cualquier archivo anterior que tenga el mismo nombre. Desde las fuentes, también puedes abrir `res://mapas/PrimerRecorrido.tscn`.

## 2. Moverse por el visor

| Control | Acción |
| --- | --- |
| Botón derecho + ratón | Mirar / navegar |
| Botón derecho + WASD | Desplazarse |
| Q / E durante navegación | Bajar / subir |
| Rueda + botón derecho | Ajustar velocidad |
| Mayús durante navegación | Acelerar |
| F | Enfocar la selección |
| W / E / R fuera de navegación | Mover / girar / escalar elementos |
| Ctrl+Z | Deshacer |

## 3. Crear y editar piezas

Usa **Crear pieza** para añadir un suelo, después paredes y plataformas. Trabaja primero con volúmenes sencillos y revisa proporciones y pasos. El inspector permite ajustar las transformaciones y la colisión.

Al seleccionar una pieza aparecen sus esquinas y aristas. Pulsa una esquina para entrar en vértices; Mayús suma puntos y el recuadro selecciona varios. Arrastra las flechas para moverlos. El menú contextual ofrece soldar, enlazar entre piezas, cortar una arista o dividir una cara. La operación se rechaza si rompe la validez del sólido.

Soldar modifica la topología de una pieza. Enlazar entre piezas conserva ambos sólidos: al mover un punto se mueve su pareja. Para volver a manipular la pieza completa, usa **Editar geometría > Objeto**.

## 4. Materiales y recursos

Importa texturas PNG, JPG o WebP desde las herramientas de materiales y aplícalas a una pieza o a caras concretas. Ajusta escala y giro UV antes de cubrir todo el mapa. Los materiales admiten mapas PBR.

**Alinear con superficies contiguas** intenta mantener escala, giro y fase entre caras vecinas del mismo material. Continuar en esquinas despliega la textura al girar por el borde. Un recorrido cerrado puede necesitar una costura; esta acción no tapa huecos ni suelda geometría.

Puedes importar GLB como geometría editable con colisión o como decoración estática. Los conjuntos sirven para reutilizar grupos. El pincel permite distribuir decoración sobre superficies, con fuentes, pesos y filtros.

## 5. Ambiente y luz

Añade luces y ajusta color, energía, alcance y sombras. Usa Ambiente para el sol, la niebla y los preajustes. Las herramientas de clima y música por capas guardan su configuración en el mapa. Los bucles de música deben tener la misma duración exacta para no desfasarse.

## 6. Actores, zonas y recorridos

Coloca Inicio y apariciones desde **Colocar actor**. En la edición pública aparecen marcadores: los modelos del juego no se incluyen.

Crea zonas desde la barra superior. El filtro **Solo zonas** permite seleccionarlas aunque estés dentro. Ajusta forma, tamaño y altura en el inspector. Puedes configurar mecanismos, destinos, llaves y accesos; comprueba el recorrido completo antes de decorarlo.

## 7. Probar y exportar

Guarda y abre la configuración de Probar. Indica el ejecutable de Godot y la carpeta de un proyecto compatible de Rotten Earth, la que contiene `project.godot`. F5 desde REE guarda el mapa y lanza el juego en otra ventana. Sin ese proyecto puedes editar, guardar y exportar geometría GLB, pero no jugar con el controlador de Rotten Earth.

Para exportar un nivel jugable necesitas el mismo proyecto y, si quieres un EXE, las plantillas de exportación de Godot. Comprueba siempre la carpeta exportada en un entorno limpio antes de compartirla.

## Problemas frecuentes

Si Probar no arranca, revisa las rutas de Godot y del juego. Si no aparecen personajes, recuerda que esta edición lleva marcadores. Si una textura deja una costura, revisa continuidad, escala y ciclos. Si el visor no arranca, comprueba los controladores y el soporte Vulkan de la GPU.
