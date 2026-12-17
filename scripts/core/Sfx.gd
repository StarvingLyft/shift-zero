class_name Sfx
extends Node

const STREAM_PICKUP: AudioStream = preload("res://assets/audio/pickup.wav")
const STREAM_UNLOCK: AudioStream = preload("res://assets/audio/unlock.wav")
const STREAM_LOCKED: AudioStream = preload("res://assets/audio/locked.wav")
const STREAM_NOISE: AudioStream = preload("res://assets/audio/noise.wav")
const STREAM_ALERT: AudioStream = preload("res://assets/audio/alert.wav")
const STREAM_SUSPICIOUS: AudioStream = preload("res://assets/audio/suspicious.wav")
const STREAM_WIN: AudioStream = preload("res://assets/audio/win.wav")
const STREAM_LOSE: AudioStream = preload("res://assets/audio/lose.wav")

@export var master_volume_db: float = -4.0

var _players: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_register(&"pickup", STREAM_PICKUP, -2.0)
	_register(&"unlock", STREAM_UNLOCK, -2.0)
	_register(&"locked", STREAM_LOCKED, -4.0)
	_register(&"noise", STREAM_NOISE, -3.0)
	_register(&"alert", STREAM_ALERT, -2.0)
	_register(&"suspicious", STREAM_SUSPICIOUS, -6.0)
	_register(&"win", STREAM_WIN, -2.0)
	_register(&"lose", STREAM_LOSE, -2.0)


func play_pickup() -> void:
	_play(&"pickup")


func play_unlock() -> void:
	_play(&"unlock")


func play_locked() -> void:
	_play(&"locked")


func play_noise() -> void:
	_play(&"noise")


func play_alert() -> void:
	_play(&"alert")


func play_suspicious() -> void:
	_play(&"suspicious")


func play_win() -> void:
	_play(&"win")


func play_lose() -> void:
	_play(&"lose")


func _play(cue: StringName) -> void:
	if not _players.has(cue):
		return
	var player: AudioStreamPlayer = _players[cue]
	player.stop()
	player.play()


func _register(cue: StringName, stream: AudioStream, volume_db: float) -> void:
	_players[cue] = _make_player(cue, stream, volume_db)


func _make_player(cue: StringName, stream: AudioStream, volume_db: float) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.name = "%sPlayer" % String(cue).to_pascal_case()
	player.stream = stream
	player.volume_db = master_volume_db + volume_db
	add_child(player)
	return player
