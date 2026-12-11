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

var wardens: Array[Node] = []
var cameras: Array[Node] = []
var lasers: Array[Node] = []
var warden_states: Dictionary = {} # warden instance_id -> current state name


func _ready() -> void:
	hud.game_manager = game_manager
	var layout: Dictionary = level_generator.generate_layout(seed_override)
	level_generator.build_tiles(generated_tiles)
	game_manager.required_cores = (layout["core_spawns"] as Array).size()
	if hud.has_method("set_seed_display"):
		hud.call("set_seed_display", int(layout["seed"]))

	await get_tree().physics_frame
	nav_region.bake_navigation_mesh(true)
	await nav_region.bake_finished
	await get_tree().physics_frame

	_spawn_and_wire_entities(layout)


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
	var player: Player = player_scene.instantiate() as Player
	player.position = layout["player_spawn"] as Vector3
	player.game_manager = game_manager
	entities_root.add_child(player)

	# Warden(s)
	var warden_spawns: Array = layout["warden_spawns"]
	var patrol_routes: Array = layout["warden_patrol_routes"]
	for i in warden_spawns.size():
		var route: Array[Vector3] = []
		for point in patrol_routes[i]:
			route.append(point as Vector3)
		var warden: Warden = warden_scene.instantiate() as Warden
		warden.position = warden_spawns[i] as Vector3
		warden.patrol_points = route
		warden.player_path = NodePath("../../Player")
		var warden_seed: int = int(layout["seed"]) + (i + 1) * 7919
		var player_cell: Vector2i = layout["player_cell"]
		if warden.has_method("set_patrol_grid"):
			warden.set_patrol_grid(layout["adjacency"], float(layout["tile_size"]), warden_seed, player_cell)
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
	for warden in wardens:
		player.noise_emitted.connect((warden as Warden).on_noise_heard)
