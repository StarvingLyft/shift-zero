class_name Main
extends Node3D

@export var seed_override: int = 0 # Set > 0 in Inspector to lock a seed
@export var player_scene: PackedScene = preload("res://scenes/player/Player.tscn")
@export var warden_scene: PackedScene = preload("res://scenes/enemy/Warden.tscn")
@export var energy_core_scene: PackedScene = preload("res://scenes/interactables/EnergyCore.tscn")
@export var exit_scene: PackedScene = preload("res://scenes/interactables/Exit.tscn")

@onready var game_manager: GameManager = $GameManager
@onready var level_generator: LevelGenerator = $LevelGenerator
@onready var nav_region: NavigationRegion3D = $NavigationRegion3D
@onready var generated_tiles: Node3D = $NavigationRegion3D/GeneratedTiles
@onready var entities_root: Node3D = $Entities
@onready var interactables_root: Node3D = $Entities/Interactables
@onready var enemies_root: Node3D = $Entities/Enemies
@onready var hud: HUD = $HUD
@onready var sfx: Sfx = $Sfx


func _ready() -> void:
	hud.game_manager = game_manager
	game_manager.cores_updated.connect(hud.update_cores)
	game_manager.game_state_changed.connect(_on_game_state_changed)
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


func _on_game_state_changed(new_state: int) -> void:
	hud.on_game_state_changed(new_state)
	match new_state:
		GameManager.GameState.WON:
			sfx.play_win()
		GameManager.GameState.LOST:
			sfx.play_lose()


func _on_warden_state_changed(state_name: String) -> void:
	match state_name.to_lower():
		"investigate", "search":
			sfx.play_suspicious()
		"chase":
			sfx.play_alert()


func _spawn_and_wire_entities(layout: Dictionary) -> void:
	# Exit
	var exit: Exit = exit_scene.instantiate() as Exit
	exit.position = layout["exit_spawn"] as Vector3
	exit.rotation.y = float(layout["exit_rotation_y"])
	interactables_root.add_child(exit)
	exit.player_exited.connect(game_manager.win_game)
	exit.locked_interaction_attempted.connect(Callable(hud, "on_locked_exit_attempted"))
	exit.locked_interaction_attempted.connect(sfx.play_locked)
	game_manager.all_cores_collected.connect(exit.unlock)
	game_manager.all_cores_collected.connect(sfx.play_unlock)

	# Energy cores
	var core_spawns: Array = layout["core_spawns"]
	for i in core_spawns.size():
		var core: EnergyCore = energy_core_scene.instantiate() as EnergyCore
		core.position = core_spawns[i] as Vector3
		interactables_root.add_child(core)
		core.collected.connect(game_manager.collect_core)
		core.collected.connect(sfx.play_pickup)

	# Player
	var player: Player = player_scene.instantiate() as Player
	player.position = layout["player_spawn"] as Vector3
	player.game_manager = game_manager
	player.interaction_prompt_changed.connect(hud.set_interaction_prompt)
	player.noise_emitted.connect(func(_origin: Vector3, _radius: float) -> void: sfx.play_noise())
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
		var warden_seed: int = int(layout["seed"]) + (i + 1) * LevelGenerator.WARDEN_SEED_OFFSET
		var player_cell: Vector2i = layout["player_cell"]
		warden.set_patrol_route(route, layout["adjacency"], float(layout["tile_size"]), warden_seed, player_cell)
		enemies_root.add_child(warden)
		warden.player_captured.connect(game_manager.lose_game)
		warden.state_changed.connect(hud.update_alert_status)
		warden.state_changed.connect(_on_warden_state_changed)
		player.noise_emitted.connect(warden.on_noise_heard)
