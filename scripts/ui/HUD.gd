class_name HUD
extends CanvasLayer

var game_manager: GameManager = null
var _current_seed: int = 0

@onready var cores_label: Label = $TopLeftPanel/VBoxContainer/CoresLabel
@onready var objective_label: Label = $TopLeftPanel/VBoxContainer/ObjectiveLabel
@onready var alert_label: Label = $TopLeftPanel/VBoxContainer/AlertLabel
@onready var status_message_label: Label = $StatusMessageLabel
@onready var status_timer: Timer = $StatusTimer
@onready var seed_label: Label = $SeedLabel
@onready var interaction_prompt_label: Label = $InteractionPromptLabel

@onready var overlay: ColorRect = $Overlay
@onready var overlay_title: Label = $Overlay/CenterContainer/VBoxContainer/TitleLabel
@onready var overlay_subtitle: Label = $Overlay/CenterContainer/VBoxContainer/SubtitleLabel
@onready var resume_button: Button = $Overlay/CenterContainer/VBoxContainer/ResumeButton
@onready var restart_button: Button = $Overlay/CenterContainer/VBoxContainer/RestartButton
@onready var seed_input: LineEdit = $Overlay/CenterContainer/VBoxContainer/SeedRow/SeedInput
@onready var restart_seed_button: Button = $Overlay/CenterContainer/VBoxContainer/SeedRow/RestartSeedButton
@onready var seed_error_label: Label = $Overlay/CenterContainer/VBoxContainer/SeedErrorLabel
@onready var main_menu_button: Button = $Overlay/CenterContainer/VBoxContainer/MainMenuButton


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	overlay.visible = false
	seed_error_label.visible = false
	status_message_label.visible = false
	interaction_prompt_label.visible = false
	update_alert_status("Patrol")

	status_timer.timeout.connect(_on_status_timer_timeout)
	resume_button.pressed.connect(_on_resume_pressed)
	restart_button.pressed.connect(_on_restart_pressed)
	restart_seed_button.pressed.connect(_on_restart_seed_pressed)
	main_menu_button.pressed.connect(_on_main_menu_pressed)
	seed_input.text_changed.connect(_on_seed_input_changed)
	seed_input.text_submitted.connect(_on_seed_submitted)


func _input(event: InputEvent) -> void:
	if event.is_echo():
		return
	if seed_input.has_focus():
		if event.is_action_pressed("pause"):
			seed_input.release_focus()
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		_request_pause()
	elif event.is_action_pressed("restart"):
		get_viewport().set_input_as_handled()
		_request_restart()


func _request_pause() -> void:
	if game_manager == null:
		return
	if game_manager.current_state == GameManager.GameState.PLAYING or game_manager.current_state == GameManager.GameState.PAUSED:
		game_manager.toggle_pause()


func _request_restart(seed_value: int = -1) -> void:
	if game_manager == null:
		return
	seed_input.release_focus()
	if seed_value < 0:
		seed_value = _current_seed
	game_manager.restart_game(seed_value)


func update_cores(collected: int, required: int) -> void:
	if not is_node_ready():
		return
	cores_label.text = "Cores: %d / %d" % [collected, required]
	if required > 0 and collected >= required:
		objective_label.text = "Objective: Reach the Exit!"
		show_status_message("ALL CORES COLLECTED — EXIT UNLOCKED!", 3.0)
	else:
		objective_label.text = "Objective: Collect %d Energy Cores" % required


func update_alert_status(state_name: String) -> void:
	if not is_node_ready():
		return
	match state_name.to_lower():
		"patrol":
			alert_label.text = "Warden: PATROLLING"
			alert_label.add_theme_color_override("font_color", Color(0.45, 0.8, 1.0, 1.0))
		"investigate":
			alert_label.text = "Warden: INVESTIGATING"
			alert_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.25, 1.0))
		"search":
			alert_label.text = "Warden: SEARCHING"
			alert_label.add_theme_color_override("font_color", Color(1.0, 0.65, 0.2, 1.0))
		"chase":
			alert_label.text = "Warden: DETECTED!"
			alert_label.add_theme_color_override("font_color", Color(1.0, 0.3, 0.25, 1.0))
		_:
			alert_label.text = "Warden: %s" % state_name.to_upper()
			alert_label.add_theme_color_override("font_color", Color(0.85, 0.85, 0.85, 1.0))


func set_seed_display(seed_value: int) -> void:
	if not is_node_ready():
		return
	_current_seed = seed_value
	if seed_label != null:
		seed_label.text = "SEED: %d" % seed_value


func _on_seed_input_changed(new_text: String) -> void:
	var digits_only: String = ""
	for i in new_text.length():
		var code: int = new_text.unicode_at(i)
		if code >= 48 and code <= 57:
			digits_only += new_text[i]
	if digits_only != new_text:
		var caret: int = seed_input.caret_column
		seed_input.text = digits_only
		seed_input.caret_column = mini(caret, digits_only.length())
	seed_error_label.visible = false


func _on_seed_submitted(_submitted_text: String) -> void:
	_on_restart_seed_pressed()


func _on_restart_seed_pressed() -> void:
	var raw: String = seed_input.text.strip_edges()
	var chosen_seed: int = 0
	if not raw.is_empty():
		if not raw.is_valid_int() or raw.to_int() <= 0:
			seed_error_label.text = "Enter a seed from 1 to 999999999, or leave blank for random."
			seed_error_label.visible = true
			return
		chosen_seed = raw.to_int()
	_request_restart(chosen_seed)


func _on_main_menu_pressed() -> void:
	seed_input.release_focus()
	if game_manager != null:
		game_manager.return_to_main_menu()


func set_interaction_prompt(prompt_text: String) -> void:
	interaction_prompt_label.text = prompt_text
	interaction_prompt_label.visible = not prompt_text.is_empty()


func on_locked_exit_attempted() -> void:
	show_status_message("EXIT LOCKED — Collect all Energy Cores first!", 2.5)


func on_game_state_changed(new_state: int) -> void:
	match new_state:
		GameManager.GameState.PLAYING:
			seed_input.release_focus()
			overlay.visible = false
		GameManager.GameState.PAUSED:
			_show_overlay("PAUSED", "Press ESC to Resume or R to Restart with the same seed.", true)
		GameManager.GameState.WON:
			_show_overlay("CONTAINMENT ESCAPED", "You collected all cores and reached the exit!\nPress R to Play Again", false)
		GameManager.GameState.LOST:
			_show_overlay("CAPTURED", "The Warden caught you.\nPress R to Try Again", false)


func show_status_message(text: String, duration: float = 2.5) -> void:
	status_message_label.text = text
	status_message_label.visible = true
	status_timer.start(duration)


func _show_overlay(title: String, subtitle: String, show_resume: bool) -> void:
	overlay_title.text = title
	overlay_subtitle.text = subtitle
	resume_button.visible = show_resume
	seed_error_label.visible = false
	seed_input.text = str(_current_seed) if _current_seed > 0 else ""
	seed_input.release_focus()
	overlay.visible = true


func _on_status_timer_timeout() -> void:
	status_message_label.visible = false


func _on_resume_pressed() -> void:
	_request_pause()


func _on_restart_pressed() -> void:
	_request_restart()
