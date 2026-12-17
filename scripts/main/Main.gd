class_name Main
extends Node3D

@export var seed_override: int = 0 # Set > 0 in Inspector to lock a seed
@export var player_scene: PackedScene = preload("res://scenes/player/Player.tscn")
@export var warden_scene: PackedScene = preload("res://scenes/enemy/Warden.tscn")
@export var energy_core_scene: PackedScene = preload("res://scenes/interactables/EnergyCore.tscn")
@export var exit_scene: PackedScene = preload("res://scenes/interactables/Exit.tscn")
@export var security_camera_scene: PackedScene = preload("res://scenes/hazards/SecurityCamera.tscn")
@export var laser_gate_scene: PackedScene = preload("res://scenes/hazards/LaserGate.tscn")

@onready var game_manager: GameManager = $GameManager
@onready var level_generator: LevelGenerator = $LevelGenerator
@onready var nav_region: NavigationRegion3D = $NavigationRegion3D
@onready var generated_tiles: Node3D = $NavigationRegion3D/GeneratedTiles
@onready var entities_root: Node3D = $Entities
@onready var interactables_root: Node3D = $Entities/Interactables
@onready var enemies_root: Node3D = $Entities/Enemies
@onready var hazards_root: Node3D = $Entities/Hazards
@onready var hud: HUD = $HUD
@onready var shift_debrief: ShiftDebrief = $HUD/ShiftDebrief

var wardens: Array[Warden] = []
var cameras: Array[Node] = []
var lasers: Array[Node] = []
var warden_states: Dictionary = {} # warden instance_id -> current state name
var player: Player
var _layout: Dictionary = {}
var _elapsed: float = 0.0
var _sample_timer: float = 0.0
var _loss_recorded: bool = false


func _ready() -> void:
	hud.game_manager = game_manager
	game_manager.game_state_changed.connect(_on_game_state_changed)
	hud.update_eagle_vision("READY", 1.0, 0.0)
	_layout = level_generator.generate_layout(seed_override)
	level_generator.build_tiles(generated_tiles)
	game_manager.required_cores = (_layout["core_spawns"] as Array).size()
	ShiftIntel.begin_shift(
		int(_layout["seed"]),
		_layout["player_cell"],
		_layout["adjacency"],
		int(level_generator.warden_count)
	)
	if hud.has_method("set_seed_display"):
		hud.call("set_seed_display", int(_layout["seed"]))

	await get_tree().physics_frame
	nav_region.bake_navigation_mesh(true)
	await nav_region.bake_finished
	await get_tree().physics_frame

	_spawn_and_wire_entities(_layout)


func _process(delta: float) -> void:
	if game_manager.current_state != GameManager.GameState.PLAYING or player == null:
		return
	_elapsed += delta
	_sample_timer += delta
	if _sample_timer >= 0.25:
		_sample_timer = fmod(_sample_timer, 0.25)
		_record_telemetry_sample()


func _on_warden_state_changed(state_name: String, warden_id: int) -> void:
	warden_states[warden_id] = state_name
	var best_state: String = "Patrol"
	var best_priority: int = -1
	for current in warden_states.values():
		var current_name: String = str(current)
		var priority: int = _alert_priority(current_name)
		if priority > best_priority:
			best_priority = priority
			best_state = current_name
	if hud.has_method("update_alert_status"):
		hud.call("update_alert_status", best_state)


func _alert_priority(state_name: String) -> int:
	match state_name.to_lower():
		"chase":
			return 3
		"search":
			return 2
		"investigate":
			return 1
		_:
			return 0


func _on_camera_alarm_triggered(pos: Vector3, _radius: float) -> void:
	for warden in wardens:
		(warden as Warden).on_security_alarm(pos)
	if hud.has_method("show_status_message"):
		hud.call("show_status_message", "SECURITY CAMERA ALERT!", 2.5)


func _on_laser_gate_tripped(pos: Vector3, _radius: float) -> void:
	for warden in wardens:
		(warden as Warden).on_security_alarm(pos)
	if hud.has_method("show_status_message"):
		hud.call("show_status_message", "LASER TRIPWIRE TRIGGERED!", 2.5)


func _on_game_state_changed(new_state: int) -> void:
	hud.on_game_state_changed(new_state)
	if new_state != GameManager.GameState.WON and new_state != GameManager.GameState.LOST:
		return
	_clear_eagle_vision()
	if new_state == GameManager.GameState.LOST and not _loss_recorded and player != null:
		_record_telemetry_sample()
		var death_pos: Vector3 = player.global_position
		var death_cell: Vector2i = level_generator.world_to_grid_cell(death_pos)
		ShiftIntel.finish_shift_loss(_elapsed, death_pos, death_cell)
		_loss_recorded = true
		shift_debrief.open(_layout)


func _on_eagle_vision_updated(alpha: float, player_pos: Vector3, max_range: float) -> void:
	hud.set_eagle_vision_tint(alpha)
	for warden_node in wardens:
		var warden := warden_node as Warden
		var effect_alpha: float = _range_falloff(alpha, player_pos.distance_to(warden.global_position), max_range)
		warden.set_xray_highlight(effect_alpha, warden.get_xray_state_color())
	for camera_node in cameras:
		var camera := camera_node as SecurityCamera
		camera.set_xray_highlight(_range_falloff(alpha, player_pos.distance_to(camera.global_position), max_range))
	for laser_node in lasers:
		var laser := laser_node as LaserGate
		laser.set_xray_highlight(_range_falloff(alpha, player_pos.distance_to(laser.global_position), max_range))


func _on_eagle_vision_started(_duration: float, _max_range: float) -> void:
	hud.set_eagle_vision_tint(0.0)


func _on_player_takedown(warden_node: Node3D) -> void:
	var warden := warden_node as Warden
	if warden != null:
		warden.diverged = true
		ShiftIntel.record_signal_window(level_generator.world_to_grid_cell(warden.global_position), _elapsed)


func _on_carried_body_seen(warden_node: Node3D) -> void:
	var warden := warden_node as Warden
	if warden != null:
		ShiftIntel.record_signal_window(level_generator.world_to_grid_cell(warden.global_position), _elapsed)


func _on_eagle_vision_ended() -> void:
	_clear_eagle_vision()


func _range_falloff(alpha: float, distance: float, max_range: float) -> float:
	if max_range <= 0.0:
		return alpha
	if distance > max_range:
		return 0.0
	if distance > max_range - 3.0:
		return alpha * clampf((max_range - distance) / 3.0, 0.0, 1.0)
	return alpha


func _clear_eagle_vision() -> void:
	for warden_node in wardens:
		(warden_node as Warden).set_xray_highlight(0.0)
	for camera_node in cameras:
		(camera_node as SecurityCamera).set_xray_highlight(0.0)
	for laser_node in lasers:
		(laser_node as LaserGate).set_xray_highlight(0.0)
	hud.clear_eagle_vision()


func _record_telemetry_sample() -> void:
	if player == null or not is_instance_valid(player):
		return
	var player_cell: Vector2i = level_generator.world_to_grid_cell(player.global_position)
	if player_cell != _layout["player_cell"]:
		ShiftIntel.has_left_spawn = true
	ShiftIntel.record_observation(player_cell, _layout["adjacency"], _elapsed)
	if player.is_eagle_vision_active():
		for warden_node in wardens:
			var warden := warden_node as Warden
			var distance: float = player.global_position.distance_to(warden.global_position)
			if Player.EAGLE_VISION_RANGE <= 0.0 or distance <= Player.EAGLE_VISION_RANGE:
				ShiftIntel.record_signal_window(level_generator.world_to_grid_cell(warden.global_position), _elapsed)
	var wardens_data: Array[Dictionary] = []
	for warden_node in wardens:
		var warden := warden_node as Warden
		wardens_data.append({
			"cell": level_generator.world_to_grid_cell(warden.global_position),
			"pos": warden.global_position,
			"diverged": warden.diverged,
			"status": warden.get_current_state_name().to_upper(),
			"knockout_timer": warden.knockout_timer,
		})
	ShiftIntel.record_sample(_elapsed, player.global_position, player_cell, wardens_data)


func _spawn_and_wire_entities(layout: Dictionary) -> void:
	# Exit
	var exit: Exit = exit_scene.instantiate() as Exit
	exit.position = layout["exit_spawn"] as Vector3
	exit.rotation.y = float(layout["exit_rotation_y"])
	interactables_root.add_child(exit)
	exit.player_exited.connect(game_manager.win_game)
	exit.locked_interaction_attempted.connect(Callable(hud, "on_locked_exit_attempted"))
	game_manager.all_cores_collected.connect(exit.unlock)

	# Energy cores
	var core_spawns: Array = layout["core_spawns"]
	for i in core_spawns.size():
		var core: EnergyCore = energy_core_scene.instantiate() as EnergyCore
		core.position = core_spawns[i] as Vector3
		interactables_root.add_child(core)
		core.collected.connect(game_manager.collect_core)

	# Player
	player = player_scene.instantiate() as Player
	player.position = layout["player_spawn"] as Vector3
	player.game_manager = game_manager
	player.eagle_vision_started.connect(_on_eagle_vision_started)
	player.eagle_vision_updated.connect(_on_eagle_vision_updated)
	player.eagle_vision_ended.connect(_on_eagle_vision_ended)
	player.eagle_vision_hud_changed.connect(hud.update_eagle_vision)
	player.interaction_prompt_changed.connect(hud.set_interaction_prompt)
	player.carried_status_updated.connect(hud.set_carried_status)
	player.takedown_performed.connect(_on_player_takedown)
	player.body_picked_up.connect(_on_carried_body_seen)
	player.body_dropped.connect(_on_carried_body_seen)
	entities_root.add_child(player)

	# Warden(s)
	var warden_spawns: Array = layout["warden_spawns"]
	var patrol_routes: Array = layout["warden_routes"]
	for i in warden_spawns.size():
		var route: Array[Vector2i] = []
		for cell_value in patrol_routes[i]:
			route.append(cell_value as Vector2i)
		var warden: Warden = warden_scene.instantiate() as Warden
		warden.position = warden_spawns[i] as Vector3
		if not route.is_empty():
			warden.position = level_generator.grid_to_world(route[0])
		warden.player_path = NodePath("../../Player")
		var warden_seed: int = int(layout["seed"]) + (i + 1) * 7919
		var player_cell: Vector2i = layout["player_cell"]
		warden.set_patrol_route(route, layout["adjacency"], float(layout["tile_size"]), warden_seed, player_cell)
		enemies_root.add_child(warden)
		wardens.append(warden)
		warden.player_captured.connect(game_manager.lose_game)
		warden.state_changed.connect(_on_warden_state_changed.bind(warden.get_instance_id()))

	# Security cameras on tile HazardSlots
	var camera_cells: Array = layout["camera_cells"]
	for cell_value in camera_cells:
		var cell: Vector2i = cell_value
		var tile_node: Node = generated_tiles.get_node_or_null("Tile_%d_%d" % [cell.x, cell.y])
		if tile_node == null:
			continue
		var slot: Node3D = tile_node.get_node_or_null("Markers/HazardSlot") as Node3D
		var center: Node3D = tile_node.get_node_or_null("Markers/CenterPoint") as Node3D
		if slot == null or center == null:
			continue
		var cam: SecurityCamera = security_camera_scene.instantiate() as SecurityCamera
		hazards_root.add_child(cam)
		cameras.append(cam)
		cam.global_position = slot.global_position
		var look_target := Vector3(center.global_position.x, cam.global_position.y, center.global_position.z)
		cam.look_at(look_target, Vector3.UP)
		cam.set_target_player(player)
		cam.alarm_triggered.connect(_on_camera_alarm_triggered)

	# Timed laser gates on straight corridors
	var laser_gate_cells: Array = layout["laser_gate_cells"]
	for i in laser_gate_cells.size():
		var laser_cell: Vector2i = laser_gate_cells[i]
		var laser_tile: Node = generated_tiles.get_node_or_null("Tile_%d_%d" % [laser_cell.x, laser_cell.y])
		if laser_tile == null:
			continue
		var laser_slot: Node3D = laser_tile.get_node_or_null("Markers/HazardSlot") as Node3D
		if laser_slot == null:
			continue
		var gate: LaserGate = laser_gate_scene.instantiate() as LaserGate
		hazards_root.add_child(gate)
		lasers.append(gate)
		gate.global_position = laser_slot.global_position
		gate.global_rotation.y = laser_tile.global_rotation.y
		gate.start_offset = float(i) * 1.3
		gate.laser_tripped.connect(_on_laser_gate_tripped)

	# Player noise reaches every warden
	player.known_wardens = wardens
	for warden in wardens:
		warden.set_other_wardens(wardens)
		player.noise_emitted.connect((warden as Warden).on_noise_heard)
