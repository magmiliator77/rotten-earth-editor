@tool
extends Node3D
## Un solo reloj de audio para todas las pistas. Cambiar ganancias no reinicia.
const Autoria := preload("res://addons/editor_nivel/nucleo/autoria.gd")
@export var pistas: Array[AudioStream] = []:
	set(v):
		pistas = v
		_reconstruir.call_deferred()
@export var nombres := PackedStringArray()
@export var niveles := PackedFloat32Array()
@export var mezcla_evento := PackedFloat32Array()
@export var transicion := 1.0
@export var al_inicio := true
var _audio: AudioStreamPlayer
var _sync: AudioStreamSynchronized
var _ganancias := PackedFloat32Array()
var _evento := false
var _origen := PackedFloat32Array()
var _destino := PackedFloat32Array()
var _pasado := 0.0
var _ultima_transicion := -1.0

func _es_musica_ree() -> bool: return true

func _ready() -> void:
	_reconstruir()
	if not Autoria.activa() and al_inicio: reproducir()

func _reconstruir() -> void:
	if not is_inside_tree(): return
	var seguir := is_instance_valid(_audio) and _audio.playing
	var posicion := _audio.get_playback_position() if seguir else 0.0
	if is_instance_valid(_audio): _audio.free()
	_audio = AudioStreamPlayer.new()
	_audio.set_meta(&"editor_nivel_derivado", true)
	_sync = AudioStreamSynchronized.new()
	_sync.stream_count = mini(pistas.size(), 8)
	_ganancias.resize(_sync.stream_count)
	for i in _sync.stream_count:
		var clip: AudioStream = pistas[i].duplicate(true)
		if clip is AudioStreamWAV:
			clip.loop_mode = AudioStreamWAV.LOOP_FORWARD
			clip.loop_begin = 0
			clip.loop_end = roundi(clip.get_length() * clip.mix_rate)
		elif clip is AudioStreamOggVorbis:
			clip.loop = true
			clip.loop_offset = 0
		_sync.set_sync_stream(i, clip)
		_ganancias[i] = db_to_linear(niveles[i] if i < niveles.size() else -80.0)
		_sync.set_sync_stream_volume(i, linear_to_db(maxf(_ganancias[i], .0001)))
	_audio.stream = _sync
	_destino = PackedFloat32Array()
	add_child(_audio)
	if seguir: _audio.play(posicion)

func _process(delta: float) -> void:
	if not is_instance_valid(_audio): return
	var destino := mezcla_evento if _evento and mezcla_evento.size() == pistas.size() else niveles
	var objetivos := PackedFloat32Array()
	for i in _ganancias.size():
		objetivos.append(db_to_linear(destino[i] if i < destino.size() else -80.0))
	if objetivos!=_destino or transicion!=_ultima_transicion:
		_destino = objetivos
		_origen = _ganancias.duplicate()
		_pasado = 0
		_ultima_transicion = transicion
	_pasado += delta
	var t := 1.0 if transicion<=0 else clampf(_pasado/transicion,0,1)
	for i in _ganancias.size():
		_ganancias[i] = lerpf(_origen[i],_destino[i],t)
		_sync.set_sync_stream_volume(i, linear_to_db(maxf(_ganancias[i], .0001)))

func reproducir() -> void:
	if not is_instance_valid(_audio): _reconstruir()
	if is_instance_valid(_audio): _audio.play()

func detener() -> void:
	if is_instance_valid(_audio): _audio.stop()

func activar(_emisor: Node = null) -> bool:
	_evento = not _evento
	if not is_instance_valid(_audio) or not _audio.playing: reproducir()
	return true
