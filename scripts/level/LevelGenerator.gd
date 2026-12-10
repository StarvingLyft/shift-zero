class_name LevelGenerator
extends Node3D
## Seeded grid facility generator.
##
## API notes (for Step 5 integration):
## - resolve_tile_for_mask() returns {"scene": PackedScene, "rotation_y": float}.
## - exit_rotation_y points the Exit scene's local +Z (its front) toward the
##   first open direction of the exit cell (priority order N, E, S, W).
## - World positions are uncentered: cell (x, z) sits at (x * 6.0, 0, z * 6.0).

const TILE_SIZE: float = 6.0
const DIR_N: int = 1 # (0, -1)
const DIR_E: int = 2 # (1, 0)
const DIR_S: int = 4 # (0, 1)
const DIR_W: int = 8 # (-1, 0)

@export var grid_width: int = 6
@export var grid_height: int = 6
@export var level_seed: int = 0 # 0 = pick a random non-zero seed at runtime
@export_range(0.0, 0.5, 0.05) var loop_chance: float = 0.25
@export var required_cores: int = 3
@export var tile_dead_end: PackedScene = preload("res://scenes/level/tiles/Tile_DeadEnd.tscn")
@export var tile_straight: PackedScene = preload("res://scenes/level/tiles/Tile_Straight.tscn")
@export var tile_corner: PackedScene = preload("res://scenes/level/tiles/Tile_Corner.tscn")
@export var tile_t_junction: PackedScene = preload("res://scenes/level/tiles/Tile_TJunction.tscn")
@export var tile_cross: PackedScene = preload("res://scenes/level/tiles/Tile_Cross.tscn")

var last_layout: Dictionary = {}


func generate_layout(seed_override: int = -1) -> Dictionary:
	var active_seed: int = 0
	if seed_override > 0:
		active_seed = seed_override
	elif level_seed > 0:
		active_seed = level_seed
	else:
		active_seed = randi_range(100000, 999999999)

	var rng := RandomNumberGenerator.new()
	rng.seed = active_seed

	var grid: Array = []
	var visited: Array = []
	for x in grid_width:
		var column: Array = []
		column.resize(grid_height)
		column.fill(0)
		grid.append(column)
		var visited_column: Array = []
		visited_column.resize(grid_height)
		visited_column.fill(false)
		visited.append(visited_column)

	var offsets := _neighbor_offsets()
	var bits := _neighbor_bits()
	var opposite_bits := _opposite_bits()

	# Step B: iterative recursive-backtracker spanning tree.
	var perimeter: Array[Vector2i] = []
	for x in grid_width:
		for z in grid_height:
			if x == 0 or z == 0 or x == grid_width - 1 or z == grid_height - 1:
				perimeter.append(Vector2i(x, z))
	var start := perimeter[rng.randi_range(0, perimeter.size() - 1)]
	visited[start.x][start.y] = true
	var stack: Array[Vector2i] = [start]
	while not stack.is_empty():
		var curr: Vector2i = stack.back()
		var candidates: Array[Vector2i] = []
		var candidate_dirs: Array[int] = []
		for i in offsets.size():
			var n: Vector2i = curr + offsets[i]
			if n.x < 0 or n.y < 0 or n.x >= grid_width or n.y >= grid_height:
				continue
			if visited[n.x][n.y]:
				continue
			candidates.append(n)
			candidate_dirs.append(i)
		if candidates.is_empty():
			stack.pop_back()
			continue
		var pick: int = rng.randi_range(0, candidates.size() - 1)
		var next_cell: Vector2i = candidates[pick]
		var dir_index: int = candidate_dirs[pick]
		grid[curr.x][curr.y] = int(grid[curr.x][curr.y]) | bits[dir_index]
		grid[next_cell.x][next_cell.y] = int(grid[next_cell.x][next_cell.y]) | opposite_bits[dir_index]
		visited[next_cell.x][next_cell.y] = true
		stack.append(next_cell)

	# Step C: carve controlled loops (never open the outer boundary).
	for x in grid_width - 1:
		for z in grid_height:
			if int(grid[x][z]) & DIR_E == 0 and rng.randf() < loop_chance:
				grid[x][z] = int(grid[x][z]) | DIR_E
				grid[x + 1][z] = int(grid[x + 1][z]) | DIR_W
	for x in grid_width:
		for z in grid_height - 1:
			if int(grid[x][z]) & DIR_S == 0 and rng.randf() < loop_chance:
				grid[x][z] = int(grid[x][z]) | DIR_S
				grid[x][z + 1] = int(grid[x][z + 1]) | DIR_N

	# Open-neighbour graph for runtime roaming (Vector2i -> Array[Vector2i]).
	var adjacency: Dictionary = {}
	for x in grid_width:
		for z in grid_height:
			var cell_neighbors: Array[Vector2i] = []
			var cell_mask: int = int(grid[x][z])
			for i in offsets.size():
				if cell_mask & bits[i] == 0:
					continue
				var n: Vector2i = Vector2i(x, z) + offsets[i]
				if n.x < 0 or n.y < 0 or n.x >= grid_width or n.y >= grid_height:
					continue
				cell_neighbors.append(n)
			adjacency[Vector2i(x, z)] = cell_neighbors

	# Step F: gameplay placement (uses BFS + rng from the same seeded stream).
	var player_cell := _pick_player_cell(grid, rng)
	var dist_from_player := _compute_bfs_distances(grid, player_cell)
	var exit_cell := _pick_exit_cell(grid, dist_from_player, rng)
	var core_cells := _pick_core_cells(grid, player_cell, exit_cell, dist_from_player, rng)
	var route_cells := _pick_warden_route(grid, player_cell, exit_cell, dist_from_player, rng)

	var core_spawns: Array[Vector3] = []
	for cell in core_cells:
		core_spawns.append(grid_to_world(cell))
	var route_world: Array[Vector3] = []
	for cell in route_cells:
		route_world.append(grid_to_world(cell))

	last_layout = {
		"seed": active_seed,
		"grid_width": grid_width,
		"grid_height": grid_height,
		"cells": grid,
		"player_spawn": grid_to_world(player_cell),
		"exit_spawn": grid_to_world(exit_cell),
		"exit_rotation_y": _exit_rotation_for_cell(grid, exit_cell),
		"core_spawns": core_spawns,
		"warden_spawns": [route_world[0]] if not route_world.is_empty() else [],
		"warden_patrol_routes": [route_world],
		"adjacency": adjacency,
		"tile_size": TILE_SIZE,
	}
	return last_layout


func grid_to_world(cell: Vector2i) -> Vector3:
	return Vector3(float(cell.x) * TILE_SIZE, 0.0, float(cell.y) * TILE_SIZE)


func resolve_tile_for_mask(mask: int) -> Dictionary:
	match mask:
		1: # N
			return {"scene": tile_dead_end, "rotation_y": deg_to_rad(0.0)}
		8: # W
			return {"scene": tile_dead_end, "rotation_y": deg_to_rad(90.0)}
		4: # S
			return {"scene": tile_dead_end, "rotation_y": deg_to_rad(180.0)}
		2: # E
			return {"scene": tile_dead_end, "rotation_y": deg_to_rad(270.0)}
		5: # N + S
			return {"scene": tile_straight, "rotation_y": deg_to_rad(0.0)}
		10: # E + W
			return {"scene": tile_straight, "rotation_y": deg_to_rad(90.0)}
		3: # N + E
			return {"scene": tile_corner, "rotation_y": deg_to_rad(0.0)}
		9: # N + W
			return {"scene": tile_corner, "rotation_y": deg_to_rad(90.0)}
		12: # S + W
			return {"scene": tile_corner, "rotation_y": deg_to_rad(180.0)}
		6: # S + E
			return {"scene": tile_corner, "rotation_y": deg_to_rad(270.0)}
		11: # N + E + W
			return {"scene": tile_t_junction, "rotation_y": deg_to_rad(0.0)}
		13: # N + S + W
			return {"scene": tile_t_junction, "rotation_y": deg_to_rad(90.0)}
		14: # E + S + W
			return {"scene": tile_t_junction, "rotation_y": deg_to_rad(180.0)}
		7: # N + E + S
			return {"scene": tile_t_junction, "rotation_y": deg_to_rad(270.0)}
		15: # N + E + S + W
			return {"scene": tile_cross, "rotation_y": deg_to_rad(0.0)}
		_:
			push_warning("[LevelGenerator] Unknown mask %d, falling back to Tile_DeadEnd at 0 deg" % mask)
			return {"scene": tile_dead_end, "rotation_y": deg_to_rad(0.0)}


func build_tiles(parent_node: Node3D) -> void:
	if last_layout.is_empty() or not last_layout.has("cells"):
		generate_layout()
	var cells: Array = last_layout["cells"]
	for child in parent_node.get_children():
		child.queue_free()
	for x in grid_width:
		for z in grid_height:
			var resolved := resolve_tile_for_mask(int(cells[x][z]))
			var tile := (resolved["scene"] as PackedScene).instantiate() as Node3D
			tile.name = "Tile_%d_%d" % [x, z]
			tile.position = Vector3(float(x) * TILE_SIZE, 0.0, float(z) * TILE_SIZE)
			tile.rotation.y = float(resolved["rotation_y"])
			parent_node.add_child(tile)


func debug_print_ascii_map() -> void:
	if last_layout.is_empty() or not last_layout.has("cells"):
		generate_layout()
	var cells: Array = last_layout["cells"]
	print("=== LevelGenerator layout ===")
	print("Seed: %d | Grid: %d x %d | Loops chance: %.2f" % [int(last_layout["seed"]), grid_width, grid_height, loop_chance])
	for z in grid_height:
		var hline := "+"
		for x in grid_width:
			hline += "   +" if int(cells[x][z]) & DIR_N != 0 else "---+"
		print(hline)
		var vline := ""
		for x in grid_width:
			vline += " " if int(cells[x][z]) & DIR_W != 0 else "|"
			vline += "   "
		vline += " " if int(cells[grid_width - 1][z]) & DIR_E != 0 else "|"
		print(vline)
	var bottom := "+"
	for x in grid_width:
		bottom += "   +" if int(cells[x][grid_height - 1]) & DIR_S != 0 else "---+"
	print(bottom)
	print("Player spawn: %s | Exit spawn: %s (rot_y %.1f deg)" % [str(last_layout["player_spawn"]), str(last_layout["exit_spawn"]), rad_to_deg(float(last_layout["exit_rotation_y"]))])
	print("Core spawns: %s" % str(last_layout["core_spawns"]))
	print("Warden spawns: %s" % str(last_layout["warden_spawns"]))
	print("Warden patrol routes: %s" % str(last_layout["warden_patrol_routes"]))
	print("=============================")


func _compute_bfs_distances(grid: Array, start: Vector2i) -> Dictionary:
	var dist: Dictionary = {}
	if grid.is_empty():
		return dist
	var size := _grid_size(grid)
	if start.x < 0 or start.y < 0 or start.x >= size.x or start.y >= size.y:
		return dist
	var offsets := _neighbor_offsets()
	var bits := _neighbor_bits()
	var queue: Array[Vector2i] = [start]
	dist[start] = 0
	var head: int = 0
	while head < queue.size():
		var curr: Vector2i = queue[head]
		head += 1
		var mask: int = int(grid[curr.x][curr.y])
		for i in offsets.size():
			if mask & bits[i] == 0:
				continue
			var n: Vector2i = curr + offsets[i]
			if n.x < 0 or n.y < 0 or n.x >= size.x or n.y >= size.y:
				continue
			if dist.has(n):
				continue
			dist[n] = int(dist[curr]) + 1
			queue.append(n)
	return dist


func _pick_player_cell(grid: Array, rng: RandomNumberGenerator) -> Vector2i:
	var size := _grid_size(grid)
	var candidates: Array[Vector2i] = []
	for x in size.x:
		for z in size.y:
			var on_perimeter: bool = x == 0 or z == 0 or x == size.x - 1 or z == size.y - 1
			if on_perimeter and _popcount(int(grid[x][z])) == 1:
				candidates.append(Vector2i(x, z))
	if candidates.is_empty():
		var corners: Array[Vector2i] = [Vector2i(0, 0), Vector2i(size.x - 1, 0), Vector2i(0, size.y - 1), Vector2i(size.x - 1, size.y - 1)]
		for corner in corners:
			if corner.x >= 0 and corner.y >= 0 and not candidates.has(corner):
				candidates.append(corner)
	if candidates.is_empty():
		return Vector2i.ZERO
	_shuffle_array(candidates, rng)
	return candidates[0]


func _pick_exit_cell(grid: Array, dist_from_player: Dictionary, rng: RandomNumberGenerator) -> Vector2i:
	var size := _grid_size(grid)
	var cells: Array[Vector2i] = []
	for x in size.x:
		for z in size.y:
			cells.append(Vector2i(x, z))
	cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		var da: int = int(dist_from_player.get(a, 0))
		var db: int = int(dist_from_player.get(b, 0))
		if da != db:
			return da > db
		if a.x != b.x:
			return a.x < b.x
		return a.y < b.y
	)
	var top_count: int = maxi(1, int(ceil(float(cells.size()) * 0.25)))
	var pool: Array[Vector2i] = []
	for i in top_count:
		var cell: Vector2i = cells[i]
		if _popcount(int(grid[cell.x][cell.y])) == 1:
			pool.append(cell)
	if pool.is_empty():
		pool = [cells[0]]
	_shuffle_array(pool, rng)
	return pool[0]


func _exit_rotation_for_cell(grid: Array, cell: Vector2i) -> float:
	# The Exit scene's front is its local +Z; rotation.y = atan2(dir.x, dir.z)
	# points +Z along the first open direction (priority N, E, S, W).
	var offsets := _neighbor_offsets()
	var bits := _neighbor_bits()
	var mask: int = int(grid[cell.x][cell.y])
	for i in offsets.size():
		if mask & bits[i] != 0:
			var d: Vector2i = offsets[i]
			return atan2(float(d.x), float(d.y))
	return 0.0


func _pick_core_cells(grid: Array, player_cell: Vector2i, exit_cell: Vector2i, dist_from_player: Dictionary, rng: RandomNumberGenerator) -> Array[Vector2i]:
	var size := _grid_size(grid)
	var selected: Array[Vector2i] = []
	var bfs_maps: Array[Dictionary] = []

	# Two phases: preferred pool (BFS >= 2 from player), then relaxed pool.
	for phase in 2:
		if selected.size() >= required_cores:
			break
		var tiers: Array = [[], [], []]
		for x in size.x:
			for z in size.y:
				var cell := Vector2i(x, z)
				if cell == player_cell or cell == exit_cell or selected.has(cell):
					continue
				if phase == 0 and int(dist_from_player.get(cell, 0)) < 2:
					continue
				var tier_index: int = clampi(_popcount(int(grid[x][z])), 1, 3) - 1
				(tiers[tier_index] as Array).append(cell)
		for tier in tiers:
			_shuffle_array(tier, rng)
			while selected.size() < required_cores and not (tier as Array).is_empty():
				var best: Vector2i = (tier as Array)[0]
				var best_score: int = -1
				for cand in tier:
					var cand_cell: Vector2i = cand
					if selected.has(cand_cell):
						continue
					var score: int = 999
					for map in bfs_maps:
						score = mini(score, int((map as Dictionary).get(cand_cell, 999)))
					if score > best_score:
						best_score = score
						best = cand_cell
				selected.append(best)
				(tier as Array).erase(best)
				bfs_maps.append(_compute_bfs_distances(grid, best))
	return selected


func _pick_warden_route(grid: Array, player_cell: Vector2i, exit_cell: Vector2i, dist_from_player: Dictionary, rng: RandomNumberGenerator) -> Array[Vector2i]:
	var size := _grid_size(grid)
	var candidates: Array[Vector2i] = []
	for x in size.x:
		for z in size.y:
			var cell := Vector2i(x, z)
			if cell == player_cell or cell == exit_cell:
				continue
			if int(dist_from_player.get(cell, 0)) >= 3:
				candidates.append(cell)
	if candidates.is_empty():
		for x in size.x:
			for z in size.y:
				var cell := Vector2i(x, z)
				if cell != player_cell and cell != exit_cell and int(dist_from_player.get(cell, 0)) >= 2:
					candidates.append(cell)
	if candidates.is_empty():
		for x in size.x:
			for z in size.y:
				var cell := Vector2i(x, z)
				if cell != player_cell and cell != exit_cell:
					candidates.append(cell)
	if candidates.is_empty():
		return [player_cell]

	var preferred: Array[Vector2i] = []
	for cell in candidates:
		if _popcount(int(grid[cell.x][cell.y])) >= 3:
			preferred.append(cell)
	if preferred.is_empty():
		preferred = candidates

	var center := Vector2(float(size.x - 1) * 0.5, float(size.y - 1) * 0.5)
	var min_center_dist: int = 2147483647
	for cell in preferred:
		var d: int = int(abs(float(cell.x) - center.x) + abs(float(cell.y) - center.y))
		min_center_dist = mini(min_center_dist, d)
	var start_pool: Array[Vector2i] = []
	for cell in preferred:
		var d2: int = int(abs(float(cell.x) - center.x) + abs(float(cell.y) - center.y))
		if d2 == min_center_dist:
			start_pool.append(cell)
	_shuffle_array(start_pool, rng)
	var start: Vector2i = start_pool[0]

	var desired_len: int = rng.randi_range(4, 6)
	var route: Array[Vector2i] = [start]
	var current: Vector2i = start
	var previous := Vector2i(-999, -999)
	var steps: int = 0
	while route.size() < desired_len and steps < 200:
		steps += 1
		var neighbors := _open_neighbors(grid, current, player_cell)
		if neighbors.is_empty():
			break
		_shuffle_array(neighbors, rng)
		var next_cell: Vector2i = neighbors[0]
		var found_unvisited := false
		for n in neighbors:
			if not route.has(n):
				next_cell = n
				found_unvisited = true
				break
		if not found_unvisited:
			for n in neighbors:
				if n != previous:
					next_cell = n
					break
		previous = current
		current = next_cell
		if not route.has(current):
			route.append(current)

	# Fallback for cramped/stuck walks: pad with nearest reachable cells.
	if route.size() < 4:
		var dist_from_start := _compute_bfs_distances(grid, start)
		var fill: Array[Vector2i] = []
		for x in size.x:
			for z in size.y:
				var cell := Vector2i(x, z)
				if cell != player_cell and not route.has(cell):
					fill.append(cell)
		fill.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
			var da: int = int(dist_from_start.get(a, 999))
			var db: int = int(dist_from_start.get(b, 999))
			if da != db:
				return da < db
			if a.x != b.x:
				return a.x < b.x
			return a.y < b.y
		)
		for cell in fill:
			if route.size() >= 4:
				break
			route.append(cell)
	return route


func _open_neighbors(grid: Array, cell: Vector2i, exclude: Vector2i = Vector2i(-999, -999)) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var size := _grid_size(grid)
	var offsets := _neighbor_offsets()
	var bits := _neighbor_bits()
	var mask: int = int(grid[cell.x][cell.y])
	for i in offsets.size():
		if mask & bits[i] == 0:
			continue
		var n: Vector2i = cell + offsets[i]
		if n == exclude:
			continue
		if n.x < 0 or n.y < 0 or n.x >= size.x or n.y >= size.y:
			continue
		result.append(n)
	return result


func _grid_size(grid: Array) -> Vector2i:
	if grid.is_empty():
		return Vector2i.ZERO
	var first_column: Array = grid[0]
	return Vector2i(grid.size(), first_column.size())


func _neighbor_offsets() -> Array[Vector2i]:
	return [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]


func _neighbor_bits() -> Array[int]:
	return [DIR_N, DIR_E, DIR_S, DIR_W]


func _opposite_bits() -> Array[int]:
	return [DIR_S, DIR_W, DIR_N, DIR_E]


func _popcount(mask: int) -> int:
	var count: int = 0
	var m: int = mask
	while m > 0:
		count += m & 1
		m >>= 1
	return count


func _shuffle_array(arr: Array, rng: RandomNumberGenerator) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp: Variant = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp
