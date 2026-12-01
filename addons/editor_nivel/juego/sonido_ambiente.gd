@tool
extends Node3D
## Fuente persistente: el recurso de audio viaja dentro del mapa.
## El reproductor es derivado; autoría solo suena por petición explícita.
const Autoria := preload("res://addons/editor_nivel/nucleo/autoria.gd")
@export var audio: AudioStream:
	set(v):
		audio = v
		actualizar()
@export var archivo_nombre := ""
@export_enum("ambiente", "posicional") var modo := "posicional":
	set(v):
		modo = v
		actualizar()
@export var bucle := true:
	set(v):
		bucle = v
		actualizar()
@export var al_inicio := true
@export var volumen_db := -12.0:
	set(v):
		volumen_db = v
		actualizar()
@export var radio := 25.0:
	set(v):
		radio = v
		actualizar()
@export var tono := 1.0:
	set(v):
		tono = v
		actualizar()
var _audio: Node

func _es_sonido_ree() -> bool: return true

func _ready() -> void:
	actualizar()
	if not Autoria.activa() and al_inicio: reproducir()

func actualizar() -> void:
	if not is_inside_tree(): return
	var seguir: bool = is_instance_valid(_audio) and _audio.playing
	if is_instance_valid(_audio):
		_audio.stop()
		_audio.free()
	_audio = null
	if audio == null: return
	_audio = AudioStreamPlayer3D.new() if modo == "posicional" else AudioStreamPlayer.new()
	_audio.name = "ReproductorDerivado"
	_audio.set_meta(&"editor_nivel_derivado", true)
	# No modificar el recurso compartido con otra fuente o el historial.
	var clip: AudioStream = audio.duplicate(true)
	if clip is AudioStreamWAV:
		clip.loop_mode = AudioStreamWAV.LOOP_FORWARD if bucle else AudioStreamWAV.LOOP_DISABLED
		clip.loop_begin = 0
		clip.loop_end = roundi(clip.get_length() * clip.mix_rate)
	elif clip is AudioStreamOggVorbis:
		clip.loop = bucle
		clip.loop_offset = 0
	_audio.stream = clip
	_audio.volume_db = volumen_db
	_audio.pitch_scale = tono
	if _audio is AudioStreamPlayer3D:
		_audio.max_distance = radio
		_audio.unit_size = minf(1.0, radio)
		_audio.max_db = volumen_db
	add_child(_audio)
	if seguir: _audio.play()

func reproducir() -> bool:
	if not is_instance_valid(_audio): actualizar()
	if not is_instance_valid(_audio): return false
	_audio.play()
	return true

func detener() -> void:
	if is_instance_valid(_audio): _audio.stop()

func reproduciendo() -> bool:
	return is_instance_valid(_audio) and _audio.playing

func activar(_emisor: Node = null) -> bool:
	return reproducir()
