extends Node
## Catalogo de enemigos. Autoload: se accede como CatalogoEnemigos.
##
## Estos datos viviran en la tabla "enemigo" de MySQL cuando exista el backend
## (fase 1). Se escriben aqui con la misma forma que tendra la tabla para que
## sustituirlos por una llamada a la API sea cambiar solo "obtener".
##
## COLUMNAS (futuras)
##   codigo          VARCHAR   clave, en minusculas y sin espacios
##   nombre          VARCHAR   lo que ve el jugador
##   vida            INT
##   velocidad       DECIMAL   metros por segundo
##   danio           INT       por impacto
##   cadencia        DECIMAL   ataques por segundo
##   alcance_ataque  DECIMAL   metros; a partir de aqui ataca
##   alcance_vision  DECIMAL   metros; a partir de aqui persigue
##   angulo_vision   DECIMAL   grados de apertura del cono, en total
##   puntos          INT       recompensa al matarlo
##   escena          VARCHAR   ruta de la escena que lo representa
##
## Las zonas seran su propia tabla ("zona_enemigo": codigo_enemigo, zona,
## multiplicador), porque son varias filas por enemigo. Aqui van como
## diccionario anidado para no adelantar esa estructura antes de tiempo.

const _ENEMIGOS := {
	"zombi": {
		"codigo": "zombi",
		"nombre": "Infectado",
		"vida": 80,
		# Mas lento que un robot con rifle: lo que asusta de una horda no es la
		# velocidad de cada uno, es que son muchos y no paran.
		#
		# 1,5 y no mas porque la animacion de andar esta hecha para 1,4 m/s: a
		# 2,4 habia que reproducirla al 171% y los brazos iban a destiempo del
		# paso. Asi va casi a su ritmo natural y los pies agarran el suelo.
		"velocidad": 1.5,
		"danio": 18,
		# Menos de un ataque por segundo: da tiempo a apartarse si lo ves venir.
		"cadencia": 0.8,
		# Tiene que tocarte para hacerte dano. Es la diferencia de fondo con el
		# robot, que disparaba desde lejos.
		"alcance_ataque": 1.8,
		# Vision infinita y cono completo: van a por ti desde que apareces. La
		# tension viene de la cantidad, no de esconderse.
		"alcance_vision": 9999.0,
		"angulo_vision": 360.0,
		"puntos": 100,
		"escena": "res://escenas/enemigos/ZombiCivil.tscn",
		"zonas": {
			"cabeza": 4.0,
			"torso": 1.0,
			"brazo": 0.7,
			"pierna": 0.6,
		},
	},
	"robot_fusilero": {
		"codigo": "robot_fusilero",
		"nombre": "Robot fusilero",
		"vida": 60,
		"velocidad": 3.2,
		"danio": 8,
		"cadencia": 1.2,
		# Doce metros y no treinta y cinco: a esa distancia se plantaba nada mas
		# verte y disparaba desde el otro lado de la sala. Acercandose se le ve
		# venir, da tiempo a decidir, y las oleadas se sienten como una marea.
		"alcance_ataque": 12.0,
		# Vision infinita y cono completo: los robots estan en red, todos saben
		# donde esta el jugador en todo momento. La tension del juego viene de
		# la cantidad, no de esconderse.
		"alcance_vision": 9999.0,
		"angulo_vision": 360.0,
		"puntos": 100,
		"escena": "res://escenas/enemigos/RobotFusilero.tscn",
		# Multiplicador de dano por donde entre el disparo. Con 60 de vida, la
		# pistola (25) mata de un tiro a la cabeza y de tres al torso, que es la
		# diferencia que hace que apuntar valga la pena.
		"zonas": {
			"cabeza": 4.0,
			"torso": 1.0,
			"brazo": 0.7,
			"pierna": 0.6,
		},
	},
}


## Datos de un enemigo por su codigo. Devuelve un diccionario vacio si no
## existe, para que el llamante no tenga que comprobar null.
func obtener(codigo: String) -> Dictionary:
	if codigo=="zombi_gordo":
		var gordo: Dictionary=_ENEMIGOS["zombi"].duplicate(true)
		gordo.merge({"codigo":"zombi_gordo","nombre":"Zombi gordo","vida":1200,"velocidad":2.2,"puntos":200,"escena":"res://escenas/enemigos/ZombiGordo.tscn"},true)
		return gordo
	if codigo in ["zombi_civil", "zombi_chaleco", "zombi_casco"]:
		var civil: Dictionary = _ENEMIGOS["zombi"].duplicate(true)
		civil["codigo"] = codigo
		civil["nombre"] = {"zombi_civil":"Infectado civil", "zombi_chaleco":"Zombi con chaleco", "zombi_casco":"Zombi con casco"}[codigo]
		civil["escena"] = "res://escenas/enemigos/%s.tscn" % {"zombi_civil":"ZombiCivil", "zombi_chaleco":"ZombiChaleco", "zombi_casco":"ZombiCasco"}[codigo]
		return civil
	if not _ENEMIGOS.has(codigo):
		push_warning("Enemigo desconocido: %s" % codigo)
		return {}
	return _ENEMIGOS[codigo].duplicate()


## Codigos de todos los enemigos, en el orden en que se definieron.
func codigos() -> Array:
	return _ENEMIGOS.keys() + ["zombi_civil","zombi_chaleco","zombi_casco","zombi_gordo"]
