class_name GameManager
extends Node

signal cores_updated(collected: int, required: int)
signal all_cores_collected
signal game_state_changed(new_state: GameState)

enum GameState {
	PLAYING,
	PAUSED,
	WON,
	LOST
}

@export var required_cores: int = 3

var current_state: GameState = GameState.PLAYING
var collected_cores: int = 0


func _ready() -> void:
	get_tree().paused = false
	current_state = GameState.PLAYING
	call_deferred("emit_signal", "cores_updated", collected_cores, required_cores)
	print("[GameManager] Ready. State: PLAYING | Cores: 0/%d" % required_cores)


func collect_core() -> void:
	if current_state != GameState.PLAYING:
		return
	collected_cores += 1
	cores_updated.emit(collected_cores, required_cores)
	print("[GameManager] Core collected: %d/%d" % [collected_cores, required_cores])
	if collected_cores >= required_cores:
		all_cores_collected.emit()
		print("[GameManager] All cores collected! Exit unlocked.")


func win_game() -> void:
	if current_state != GameState.PLAYING:
		return
	current_state = GameState.WON
	get_tree().paused = true
	game_state_changed.emit(current_state)
	print("[GameManager] State changed: WON")


func lose_game() -> void:
	if current_state != GameState.PLAYING:
		return
	current_state = GameState.LOST
	get_tree().paused = true
	game_state_changed.emit(current_state)
	print("[GameManager] State changed: LOST")


func toggle_pause() -> void:
	if current_state == GameState.PLAYING:
		current_state = GameState.PAUSED
		get_tree().paused = true
		game_state_changed.emit(current_state)
	elif current_state == GameState.PAUSED:
		current_state = GameState.PLAYING
		get_tree().paused = false
		game_state_changed.emit(current_state)


func restart_game() -> void:
	if (current_state == GameState.PLAYING or current_state == GameState.PAUSED) and ShiftIntel.has_left_spawn:
		ShiftIntel.commit_manual_restart()
	get_tree().paused = false
	get_tree().reload_current_scene()
