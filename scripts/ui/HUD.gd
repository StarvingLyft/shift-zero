class_name HUD
extends CanvasLayer

var game_manager: GameManager = null

@onready var cores_label: Label = $TopLeftPanel/VBoxContainer/CoresLabel
@onready var objective_label: Label = $TopLeftPanel/VBoxContainer/ObjectiveLabel
@onready var alert_label: Label = $TopLeftPanel/VBoxContainer/AlertLabel
@onready var status_message_label: Label = $StatusMessageLabel
@onready var status_timer: Timer = $StatusTimer
@onready var seed_label: Label = $SeedLabel
@onready var eagle_vision_tint: ColorRect = $EagleVisionTint
@onready var eagle_vision_label: Label = $EagleVisionPanel/VBoxContainer/StatusLabel
@onready var eagle_vision_bar: ProgressBar = $EagleVisionPanel/VBoxContainer/ProgressBar
@onready var interaction_prompt_label: Label = $InteractionPromptLabel
@onready var carry_status_label: Label = $CarryStatusLabel

@onready var overlay: ColorRect = $Overlay
@onready var overlay_title: Label = $Overlay/CenterContainer/VBoxContainer/TitleLabel
@onready var overlay_subtitle: Label = $Overlay/CenterContainer/VBoxContainer/SubtitleLabel
@onready var resume_button: Button = $Overlay/CenterContainer/VBoxContainer/ResumeButton
@onready var restart_button: Button = $Overlay/CenterContainer/VBoxContainer/RestartButton


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	overlay.visible = false
	status_message_label.visible = false
	eagle_vision_tint.visible = false
	interaction_prompt_label.visible = false
	carry_status_label.visible = false
	update_cores(0, 3)
	update_alert_status("Patrol")

	status_timer.timeout.connect(_on_status_timer_timeout)
	resume_button.pressed.connect(_on_resume_pressed)
	restart_button.pressed.connect(_on_restart_pressed)


func _input(event: InputEvent) -> void:
	if event.is_echo():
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


func _request_restart() -> void:
	if game_manager != null:
		game_manager.restart_game()


func update_cores(collected: int, required: int) -> void:
	if not is_node_ready():
		return
	cores_label.text = "Cores: %d / %d" % [collected, required]
	if collected >= required:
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
	if seed_label != null:
		seed_label.text = "SEED: %d" % seed_value


func update_eagle_vision(state_name: String, progress: float, time_left: float) -> void:
	if not is_node_ready():
		return
	var state_key: String = state_name.to_upper()
	eagle_vision_bar.value = clampf(progress, 0.0, 1.0) * 100.0
	match state_key:
		"ACTIVE":
			eagle_vision_label.text = "SCAN ACTIVE %.1fs" % time_left
			eagle_vision_label.add_theme_color_override("font_color", Color(0.25, 0.9, 1.0, 1.0))
			eagle_vision_bar.modulate = Color(0.25, 0.9, 1.0, 1.0)
		"COOLDOWN":
			eagle_vision_label.text = "SCAN RECHARGE %.1fs" % time_left
			eagle_vision_label.add_theme_color_override("font_color", Color(0.55, 0.65, 0.75, 1.0))
			eagle_vision_bar.modulate = Color(0.48, 0.58, 0.68, 1.0)
		_:
			eagle_vision_label.text = "SCAN [F] — READY"
			eagle_vision_label.add_theme_color_override("font_color", Color(0.82, 0.96, 1.0, 1.0))
			eagle_vision_bar.modulate = Color(0.25, 0.75, 0.9, 1.0)


func set_eagle_vision_tint(alpha: float) -> void:
	if eagle_vision_tint == null:
		return
	var tint_alpha: float = 0.18 * clampf(alpha, 0.0, 1.0)
	eagle_vision_tint.color = Color(0.05, 0.16, 0.24, tint_alpha)
	eagle_vision_tint.visible = tint_alpha > 0.001


func clear_eagle_vision() -> void:
	set_eagle_vision_tint(0.0)
	update_eagle_vision("READY", 1.0, 0.0)


func set_interaction_prompt(prompt_text: String) -> void:
	interaction_prompt_label.text = prompt_text
	interaction_prompt_label.visible = not prompt_text.is_empty()


func set_carried_status(is_carrying: bool, time_left: float) -> void:
	carry_status_label.visible = is_carrying
	if is_carrying:
		carry_status_label.text = "CARRYING WARDEN — SPEED REDUCED\nWAKES IN %.1fs" % time_left


func on_locked_exit_attempted() -> void:
	show_status_message("EXIT LOCKED — Collect all Energy Cores first!", 2.5)


func on_game_state_changed(new_state: int) -> void:
	match new_state:
		GameManager.GameState.PLAYING:
			overlay.visible = false
		GameManager.GameState.PAUSED:
			_show_overlay("PAUSED", "Press ESC to Resume or R to Restart", true)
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
	overlay.visible = true


func _on_status_timer_timeout() -> void:
	status_message_label.visible = false


func _on_resume_pressed() -> void:
	_request_pause()


func _on_restart_pressed() -> void:
	_request_restart()
