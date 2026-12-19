class_name MainMenu
extends Control

const MAIN_SCENE_PATH: String = "res://scenes/main/Main.tscn"
const MAX_SEED_DIGITS: int = 9

@onready var seed_input: LineEdit = $CenterContainer/VBoxContainer/SeedRow/SeedInput
@onready var start_button: Button = $CenterContainer/VBoxContainer/StartButton
@onready var quit_button: Button = $CenterContainer/VBoxContainer/QuitButton
@onready var error_label: Label = $CenterContainer/VBoxContainer/ErrorLabel


func _ready() -> void:
	Main.clear_pending_seed()
	error_label.visible = false
	seed_input.text_changed.connect(_on_seed_input_changed)
	seed_input.text_submitted.connect(_on_seed_submitted)
	start_button.pressed.connect(_on_start_pressed)
	quit_button.pressed.connect(_on_quit_pressed)
	seed_input.grab_focus()


func _on_seed_input_changed(new_text: String) -> void:
	var digits_only: String = ""
	for i in new_text.length():
		var code: int = new_text.unicode_at(i)
		if code >= 48 and code <= 57:
			digits_only += new_text[i]
	if digits_only.length() > MAX_SEED_DIGITS:
		digits_only = digits_only.substr(0, MAX_SEED_DIGITS)
	if digits_only != new_text:
		var caret: int = seed_input.caret_column
		seed_input.text = digits_only
		seed_input.caret_column = mini(caret, digits_only.length())
	error_label.visible = false


func _on_seed_submitted(_submitted_text: String) -> void:
	_on_start_pressed()


func _on_start_pressed() -> void:
	var raw: String = seed_input.text.strip_edges()
	var chosen_seed: int = 0
	if not raw.is_empty():
		if not raw.is_valid_int() or raw.to_int() <= 0:
			_show_error("Enter a seed from 1 to 999999999, or leave blank for a random facility.")
			return
		chosen_seed = raw.to_int()
	Main.queue_seed(chosen_seed)
	get_tree().change_scene_to_file(MAIN_SCENE_PATH)


func _on_quit_pressed() -> void:
	get_tree().quit()


func _show_error(message: String) -> void:
	error_label.text = message
	error_label.visible = true
