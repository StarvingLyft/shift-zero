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


func collect_core() -> void:
	if current_state != GameState.PLAYING:
		return
	collected_cores += 1
	cores_updated.emit(collected_cores, required_cores)
	if collected_cores >= required_cores:
		all_cores_collected.emit()


func win_game() -> void:
	if current_state != GameState.PLAYING:
		return
	current_state = GameState.WON
	get_tree().paused = true
	game_state_changed.emit(current_state)


func lose_game() -> void:
	if current_state != GameState.PLAYING:
		return
	current_state = GameState.LOST
	get_tree().paused = true
	game_state_changed.emit(current_state)


func toggle_pause() -> void:
	if current_state == GameState.PLAYING:
		current_state = GameState.PAUSED
		get_tree().paused = true
		game_state_changed.emit(current_state)
	elif current_state == GameState.PAUSED:
		current_state = GameState.PLAYING
		get_tree().paused = false
		game_state_changed.emit(current_state)


func restart_game(seed_value: int = -1) -> void:
	if seed_value >= 0:
		Main.queue_seed(seed_value)
	get_tree().paused = false
	get_tree().reload_current_scene()


func return_to_main_menu() -> void:
	Main.clear_pending_seed()
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scenes/ui/MainMenu.tscn")
