class_name WardenStateMachine
extends Node

signal state_changed(state_name: String)

@export var initial_state: NodePath

var current_state: WardenState
var _states: Dictionary = {}
var warden: Warden


func setup(warden_ref: Warden) -> void:
	warden = warden_ref
	_states.clear()
	for child in get_children():
		if child is WardenState:
			child.warden = warden_ref
			child.state_machine = self
			_states[child.name.to_lower()] = child

	if not initial_state.is_empty():
		var start_node := get_node_or_null(initial_state)
		if start_node is WardenState:
			current_state = start_node
			current_state.enter()
			state_changed.emit(current_state.name)


func _physics_process(delta: float) -> void:
	if current_state != null:
		current_state.physics_update(delta)


func transition_to(target_state_name: String, msg: Dictionary = {}) -> void:
	var key := target_state_name.to_lower()
	if not _states.has(key):
		push_warning("[WardenStateMachine] State not found: %s" % target_state_name)
		return
	var next_state: WardenState = _states[key]
	if next_state == current_state:
		return
	if current_state != null:
		if current_state.name.to_lower() == "patrol" and next_state.name.to_lower() != "patrol":
			warden.diverged = true
		current_state.exit()
	current_state = next_state
	current_state.enter(msg)
	state_changed.emit(current_state.name)
