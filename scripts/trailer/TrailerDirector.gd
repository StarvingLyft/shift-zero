class_name TrailerDirector
extends Node3D

const FLYCAM_MIN_SPEED: float = 1.0
const FLYCAM_MAX_SPEED: float = 12.0
const FLYCAM_DEFAULT_SPEED: float = 3.5
const FLYCAM_WHEEL_STEP: float = 0.5
const FLYCAM_SPEED_SMOOTHING: float = 10.0
const FLYCAM_VELOCITY_SMOOTHING: float = 8.0
const FLYCAM_ROTATION_SMOOTHING: float = 14.0
const FLYCAM_MOUSE_SENSITIVITY: float = 0.0025
const FLYCAM_PITCH_LIMIT: float = 1.55

@export var main_scene_path: NodePath = NodePath("../Main")
@export var ceiling_path: NodePath = NodePath("../FilmingCeiling")
@export var corridor_cam_path: NodePath = NodePath("../CorridorWallCam")

var _birdseye_cam: Camera3D = null
var _player_ots_cam: Camera3D = null
var _warden_ots_cam: Camera3D = null
var _corridor_cam: Camera3D = null
var _hud: CanvasLayer = null
var _ceiling: Node3D = null
var _main_node: Node = null
var _warden: Node3D = null
var _player: Node3D = null
var _selected_camera: int = 1
var _targets_bound_announced: bool = false

var _freecam_velocity: Vector3 = Vector3.ZERO
var _freecam_yaw: float = 0.0
var _freecam_pitch: float = 0.0
var _freecam_target_yaw: float = 0.0
var _freecam_target_pitch: float = 0.0
var _fly_speed: float = FLYCAM_DEFAULT_SPEED
var _target_fly_speed: float = FLYCAM_DEFAULT_SPEED
var _esc_was_down: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ceiling = get_node_or_null(ceiling_path) as Node3D
	_corridor_cam = get_node_or_null(corridor_cam_path) as Camera3D

	if _corridor_cam != null:
		_corridor_cam.fov = 55.0
		_sync_freecam_state_from_camera()

	_main_node = get_node_or_null(main_scene_path)
	if _main_node == null:
		push_warning("[TrailerDirector] Main scene instance not found.")
		return

	_hud = _main_node.get_node_or_null("HUD") as CanvasLayer
	_try_bind_entities()
	_apply_selected_camera()
	print("[TrailerDirector] Ready. Keys: [1] Bird's-Eye | [2] Player OTS | [3] Warden OTS | [4] FreeCam | [H] Toggle HUD | [C] Toggle Ceiling")


func _exit_tree() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if _player != null and is_instance_valid(_player):
		_player.set_physics_process(true)
		_player.set_process_unhandled_input(true)


func _process(delta: float) -> void:
	if _main_node == null:
		return

	if not _entities_resolved():
		_try_bind_entities()

	var esc_down := Input.is_key_pressed(KEY_ESCAPE)
	if _selected_camera == 4 and esc_down and not _esc_was_down:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_esc_was_down = esc_down

	if _selected_camera == 4 and _corridor_cam != null and _corridor_cam.current:
		_process_freecam(delta)


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		if _selected_camera == 4 and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			_freecam_target_yaw -= motion.relative.x * FLYCAM_MOUSE_SENSITIVITY
			_freecam_target_pitch = clampf(
				_freecam_target_pitch - motion.relative.y * FLYCAM_MOUSE_SENSITIVITY,
				-FLYCAM_PITCH_LIMIT,
				FLYCAM_PITCH_LIMIT
			)
		return

	if event is InputEventMouseButton:
		var mouse_button := event as InputEventMouseButton
		if _selected_camera == 4 and mouse_button.pressed:
			if mouse_button.button_index == MOUSE_BUTTON_WHEEL_UP:
				_target_fly_speed = clampf(
					_target_fly_speed + FLYCAM_WHEEL_STEP,
					FLYCAM_MIN_SPEED,
					FLYCAM_MAX_SPEED
				)
			elif mouse_button.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_target_fly_speed = clampf(
					_target_fly_speed - FLYCAM_WHEEL_STEP,
					FLYCAM_MIN_SPEED,
					FLYCAM_MAX_SPEED
				)
		return

	if not (event is InputEventKey) or not event.pressed or event.echo:
		return

	var key_event := event as InputEventKey
	match key_event.keycode:
		KEY_1:
			_select_camera(1)
		KEY_2:
			_select_camera(2)
		KEY_3:
			_select_camera(3)
		KEY_4:
			_select_camera(4)
		KEY_H:
			if _hud != null:
				_hud.visible = not _hud.visible
		KEY_C:
			if _ceiling != null:
				_ceiling.visible = not _ceiling.visible
		KEY_TAB:
			if _selected_camera == 4:
				_toggle_mouse_capture()
		KEY_T:
			if _selected_camera == 4:
				_snap_freecam_to_player()
		KEY_ESCAPE:
			if _selected_camera == 4:
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _select_camera(slot: int) -> void:
	_selected_camera = slot
	if slot == 4:
		_sync_freecam_state_from_camera()
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		print("[TrailerDirector] FreeCam: Mouse Look | WASD Fly | E/Space Up | Q/Ctrl Down | Wheel Speed | Shift Slow | T Snap to Player | Tab Toggle Mouse | Esc Release Mouse")
	else:
		_freecam_velocity = Vector3.ZERO
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_apply_selected_camera()


func _toggle_mouse_capture() -> void:
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _sync_freecam_state_from_camera() -> void:
	if _corridor_cam == null:
		return
	var euler := _corridor_cam.global_rotation
	_freecam_yaw = euler.y
	_freecam_pitch = euler.x
	_freecam_target_yaw = _freecam_yaw
	_freecam_target_pitch = _freecam_pitch
	_freecam_velocity = Vector3.ZERO
	_fly_speed = _target_fly_speed


func _process_freecam(delta: float) -> void:
	var speed_alpha := 1.0 - exp(-FLYCAM_SPEED_SMOOTHING * delta)
	_fly_speed = lerpf(_fly_speed, _target_fly_speed, speed_alpha)

	var rotation_alpha := 1.0 - exp(-FLYCAM_ROTATION_SMOOTHING * delta)
	_freecam_yaw = lerp_angle(_freecam_yaw, _freecam_target_yaw, rotation_alpha)
	_freecam_pitch = lerpf(_freecam_pitch, _freecam_target_pitch, rotation_alpha)
	_corridor_cam.rotation = Vector3(_freecam_pitch, _freecam_yaw, 0.0)

	var effective_speed := _fly_speed
	if Input.is_key_pressed(KEY_SHIFT):
		effective_speed *= 0.5

	var basis := _corridor_cam.global_transform.basis
	var forward := -basis.z
	var right := basis.x
	var move_dir := Vector3.ZERO
	if Input.is_key_pressed(KEY_W):
		move_dir += forward
	if Input.is_key_pressed(KEY_S):
		move_dir -= forward
	if Input.is_key_pressed(KEY_D):
		move_dir += right
	if Input.is_key_pressed(KEY_A):
		move_dir -= right
	if Input.is_key_pressed(KEY_E) or Input.is_key_pressed(KEY_SPACE):
		move_dir += Vector3.UP
	if Input.is_key_pressed(KEY_Q) or Input.is_key_pressed(KEY_CTRL):
		move_dir -= Vector3.UP
	if move_dir.length_squared() > 1.0:
		move_dir = move_dir.normalized()

	var target_velocity := move_dir * effective_speed
	var velocity_alpha := 1.0 - exp(-FLYCAM_VELOCITY_SMOOTHING * delta)
	_freecam_velocity = _freecam_velocity.lerp(target_velocity, velocity_alpha)
	_corridor_cam.global_position += _freecam_velocity * delta


func _snap_freecam_to_player() -> void:
	if _selected_camera != 4 or _corridor_cam == null:
		return
	if _player == null or not is_instance_valid(_player):
		return

	var facing_node: Node3D = _player.get_node_or_null("Visuals") as Node3D
	if facing_node == null:
		facing_node = _player
	var player_forward := -facing_node.global_transform.basis.z
	player_forward.y = 0.0
	if player_forward.length_squared() < 0.0001:
		player_forward = Vector3.FORWARD
	player_forward = player_forward.normalized()

	var snap_position: Vector3 = _player.global_position + Vector3.UP * 1.8 - player_forward * 3.0
	var look_target: Vector3 = _player.global_position + Vector3.UP * 1.1 + player_forward * 2.5
	var look_direction := look_target - snap_position
	if look_direction.length_squared() < 0.0001:
		return
	look_direction = look_direction.normalized()

	_corridor_cam.global_position = snap_position
	_freecam_yaw = atan2(-look_direction.x, -look_direction.z)
	_freecam_pitch = asin(clampf(look_direction.y, -1.0, 1.0))
	_freecam_target_yaw = _freecam_yaw
	_freecam_target_pitch = _freecam_pitch
	_freecam_velocity = Vector3.ZERO
	_corridor_cam.rotation = Vector3(_freecam_pitch, _freecam_yaw, 0.0)


func _entities_resolved() -> bool:
	return (
		_player != null
		and is_instance_valid(_player)
		and _warden != null
		and is_instance_valid(_warden)
		and _birdseye_cam != null
		and _player_ots_cam != null
		and _warden_ots_cam != null
	)


func _try_bind_entities() -> void:
	if _main_node == null or not is_instance_valid(_main_node):
		return

	var player_was_missing := _player == null or not is_instance_valid(_player)
	if player_was_missing:
		_player = _main_node.get_node_or_null("Entities/Player") as Node3D
	if _player != null and (_birdseye_cam == null or _player_ots_cam == null):
		_bind_player_cameras(_player)

	var warden_was_missing := _warden == null or not is_instance_valid(_warden)
	if warden_was_missing:
		_warden = _main_node.get_node_or_null("Entities/Enemies/Warden") as Node3D
		if _warden == null:
			var enemies := _main_node.get_node_or_null("Entities/Enemies")
			if enemies != null and enemies.get_child_count() > 0:
				_warden = enemies.get_child(0) as Node3D
	if _warden != null and _warden_ots_cam == null:
		_bind_warden_camera(_warden)

	if player_was_missing or warden_was_missing:
		_apply_selected_camera()

	if (
		not _targets_bound_announced
		and _player != null
		and is_instance_valid(_player)
		and _warden != null
		and is_instance_valid(_warden)
	):
		_targets_bound_announced = true
		print("[TrailerDirector] Bound Player and Warden targets.")


func _bind_player_cameras(player: Node3D) -> void:
	_birdseye_cam = player.find_child("TacticalCamera", true, false) as Camera3D
	if _player_ots_cam == null:
		var mount: Node3D = player.get_node_or_null("Visuals") as Node3D
		if mount == null:
			mount = player
		_player_ots_cam = _create_ots_camera(
			mount,
			"OTS_PlayerCam",
			Vector3(0.55, 1.35, 0.0),
			2.4,
			55.0
		)


func _bind_warden_camera(warden: Node3D) -> void:
	if _warden_ots_cam != null:
		return
	var mount: Node3D = warden.get_node_or_null("Visuals") as Node3D
	if mount == null:
		mount = warden
	_warden_ots_cam = _create_ots_camera(
		mount,
		"OTS_WardenCam",
		Vector3(-0.65, 1.65, 0.0),
		2.6,
		55.0
	)


func _apply_selected_camera() -> void:
	_sync_player_control()
	var cam: Camera3D = null
	var show_ceiling := false
	match _selected_camera:
		1:
			cam = _birdseye_cam
			show_ceiling = false
		2:
			cam = _player_ots_cam
			show_ceiling = true
		3:
			cam = _warden_ots_cam
			show_ceiling = true
		4:
			cam = _corridor_cam
			show_ceiling = true
	if cam != null:
		_activate_camera(cam, show_ceiling)


func _sync_player_control() -> void:
	if _player == null or not is_instance_valid(_player):
		return
	var enabled := _selected_camera != 4
	_player.set_physics_process(enabled)
	_player.set_process_unhandled_input(enabled)


func _create_ots_camera(
	parent_node: Node3D,
	cam_name: String,
	offset: Vector3,
	spring_length: float,
	fov_deg: float
) -> Camera3D:
	var arm := SpringArm3D.new()
	arm.name = cam_name + "_SpringArm"
	arm.position = offset
	arm.spring_length = spring_length
	arm.collision_mask = 1
	arm.margin = 0.25
	parent_node.add_child(arm)

	var cam := Camera3D.new()
	cam.name = cam_name
	cam.fov = fov_deg
	cam.rotation_degrees = Vector3(-8.0, 0.0, 0.0)
	arm.add_child(cam)
	return cam


func _activate_camera(cam: Camera3D, show_ceiling: bool) -> void:
	if cam == null:
		return
	cam.current = true
	if _ceiling != null:
		_ceiling.visible = show_ceiling
