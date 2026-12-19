# Architecture — Containment: Shift Zero

This document describes how the vertical slice is put together, what each script owns, and why the main technical decisions were made.

## 1. Scene tree

`scenes/ui/MainMenu.tscn` is the entry scene (`run/main_scene` in `project.godot`). It presents the title screen and an optional facility seed field, then loads `scenes/main/Main.tscn`; `Main.tscn` can still be run directly (and is what the trailer rig instantiates), in which case its pinned `seed_override = 80085` applies.

```
Main (Node3D)                          scripts/main/Main.gd
├── GameManager (Node)                 scripts/core/GameManager.gd
├── Sfx (Node)                         scripts/core/Sfx.gd
├── WorldEnvironment (WorldEnvironment)
├── DirectionalLight3D (DirectionalLight3D)
├── LevelGenerator (Node3D)            scripts/level/LevelGenerator.gd
├── NavigationRegion3D
│   ├── NavigationMesh (runtime baked, collision shapes, mask 1, radius 0.75)
│   └── GeneratedTiles (Node3D)        tile instances spawned at runtime
├── Entities (Node3D)
│   ├── Interactables (Node3D)         spawned: 1 × Exit, 3 × EnergyCore
│   ├── Player (CharacterBody3D)       spawned: scenes/player/Player.tscn
│   └── Enemies (Node3D)               spawned: 1 × Warden
└── HUD (CanvasLayer)                  scenes/ui/HUD.tscn, scripts/ui/HUD.gd
```

The player is spawned as `Entities/Player`, and the Warden resolves it through `player_path = NodePath("../../Player")` relative to `Entities/Enemies/Warden`.

### Startup sequence (`Main._ready`)

1. `hud.game_manager = game_manager`; connect `game_manager.cores_updated → hud.update_cores` and `game_manager.game_state_changed → Main._on_game_state_changed`.
2. Resolve the requested seed: a pending seed queued via `Main.queue_seed()` (from the main menu or a seed-restart) wins, otherwise `seed_override` from the scene (default `80085`). A requested value of `0` means random. Then `level_generator.generate_layout(requested_seed)` — uses the requested seed when > 0, otherwise `level_generator.level_seed`, otherwise a random non-zero seed.
3. `level_generator.build_tiles(generated_tiles)`.
4. `game_manager.required_cores` is set from the number of core spawns; HUD seed label is updated.
5. Wait one physics frame, then `nav_region.bake_navigation_mesh(true)` and await `bake_finished`.
6. `_spawn_and_wire_entities(layout)` instantiates the Exit, three cores, the Player, and one Warden, and wires their signals.

## 2. Responsibilities

| Script | Owns | Does not own |
|---|---|---|
| `scripts/core/GameManager.gd` | Game state (`PLAYING`, `PAUSED`, `WON`, `LOST`), collected/required core counts, win/lose/pause flow, same-seed or custom-seed restart, return to main menu. | Player movement, AI, UI layout, level generation. |
| `scripts/ui/MainMenu.gd` | Title screen, seed validation/filtering, queuing the chosen seed on `Main`, starting the game or quitting. | Gameplay rules, scene wiring. |
| `scripts/main/Main.gd` | Composition root: generation, navmesh bake, spawning, signal wiring, audio/GUI reaction to state changes. | Gameplay rules or movement logic. |
| `scripts/player/Player.gd` | Movement/acceleration/friction, interactable proximity (`InteractionArea`), interaction prompt text, noise emitter cooldown + pulse spawn + `noise_emitted`. | Objective tracking, Warden detection. |
| `scripts/enemy/Warden.gd` | Vision/proximity/LOS detection, `last_known_player_pos` / `investigate_pos`, movement helpers, randomized grid patrol (`pick_next_patrol_target`), capture area, status light colour, state-machine relay. | State-specific timers/sweeps (delegated to state scripts). |
| `scripts/enemy/WardenStateMachine.gd` | Instantiating state references, running `physics_update` on the current state, switching states by name. | Detection or movement policies. |
| `scripts/enemy/states/*.gd` | One behaviour per state (`Patrol`, `Investigate`, `Chase`, `Search`). | Cross-state data or wiring. |
| `scripts/interactables/EnergyCore.gd` | Bob/spin animation, one-shot `collected` signal, interaction prompt. | Core counting. |
| `scripts/interactables/Exit.gd` | Locked/unlocked visual state, `player_exited` / `locked_interaction_attempted` signals, prompt text. | Win state itself. |
| `scripts/interactables/NoiseEmitter.gd` | Expanding/fading ring VFX and self-cleanup after `duration`. | Hearing checks or Warden state changes. |
| `scripts/level/LevelGenerator.gd` | Seeded grid generation, tile mask → tile/rotation resolution, BFS gameplay placement, Warden spawn selection. | Instantiating gameplay entities or precomputing patrol routes. |
| `scripts/ui/HUD.gd` | Labels, status toast, interaction prompt, overlays, pause/restart input, overlay seed entry/validation, button actions. | Game rules or direct scene loading (delegates to `GameManager`). |
| `scripts/core/Sfx.gd` | One `AudioStreamPlayer` per cue, cue lookup/play, volume offsets. | Which gameplay event triggers which cue (wired in `Main`). |

## 3. Signal map

| Signal | Emitter | Receivers (wired in `Main` unless noted) |
|---|---|---|
| `cores_updated(collected, required)` | `GameManager` | `HUD.update_cores` |
| `all_cores_collected` | `GameManager` | `Exit.unlock`, `Sfx.play_unlock` |
| `game_state_changed(new_state)` | `GameManager` | `Main._on_game_state_changed` → `HUD.on_game_state_changed` + `Sfx.play_win` / `play_lose` |
| `collected` | `EnergyCore` | `GameManager.collect_core`, `Sfx.play_pickup` |
| `player_exited` | `Exit` | `GameManager.win_game` |
| `locked_interaction_attempted` | `Exit` | `HUD.on_locked_exit_attempted`, `Sfx.play_locked` |
| `player_captured` | `Warden` | `GameManager.lose_game` |
| `state_changed(state_name)` | `WardenStateMachine` → `Warden.state_changed` | `HUD.update_alert_status`, `Main._on_warden_state_changed` (audio) |
| `noise_emitted(origin, radius)` | `Player` | `Warden.on_noise_heard`, lambda → `Sfx.play_noise` |
| `interaction_prompt_changed(prompt_text)` | `Player` | `HUD.set_interaction_prompt` |

Internal signals:

- `HUD` handles `pause` / `restart` input actions and delegates to `GameManager` (`toggle_pause`, `restart_game`, `return_to_main_menu`). `R` restarts with the current seed; the overlay seed field restarts with the entered seed or a random one when blank.
- `Exit` / `EnergyCore` / `NoiseEmitter` never reference the Warden or `GameManager` directly; `Main` connects them.
- `Warden.on_noise_heard(origin, radius)` checks distance to the noise origin and transitions to `Investigate` (or re-enters `Investigate` to retarget if already investigating); it ignores noise while in `Chase`.

## 4. Warden AI

### State machine

`WardenStateMachine` is a child `Node` of `Warden` with one child node per state (`Patrol`, `Investigate`, `Chase`, `Search`). `setup(warden_ref)` injects the Warden and machine references into every `WardenState`, then enters `initial_state` (`Patrol`). Transitions go through `transition_to("StateName", msg)`: it looks up the state by lowercase name, calls `exit()` on the current state, `enter(msg)` on the next state, and emits `state_changed`.

```mermaid
stateDiagram-v2
    [*] --> PATROL
    PATROL --> INVESTIGATE : noise heard
    PATROL --> CHASE : player seen
    INVESTIGATE --> CHASE : player seen
    INVESTIGATE --> PATROL : wait timeout 2.5 s
    SEARCH --> CHASE : player seen
    SEARCH --> PATROL : search timeout 4.0 s
    CHASE --> SEARCH : LOS lost 0.9 s and chase elapsed 1.2 s
    INVESTIGATE --> INVESTIGATE : new noise retarget
```

### State behaviour

| State | Movement | Entry / update details | Exit conditions |
|---|---|---|---|
| **Patrol** | Chooses an adjacent open room on the tile adjacency graph and follows the navmesh there at 4.3 m/s. Never immediately backtracks and avoids the player's spawn room when another option exists; 20% of choices are uniformly random, otherwise ties among least-visited rooms are broken randomly. If no grid adjacency is supplied, falls back to legacy `patrol_points` or a slow scan. | `can_see_player()` → Chase; `on_noise_heard` → Investigate. |
| **Investigate** | Navmesh path to the reported noise origin at 4.2 m/s. | On arrival, sweeps facing ±45° at 1.8 rad/s for 2.5 s. Re-entering retargets the investigation point. | `can_see_player()` → Chase; wait timer ends → Patrol. |
| **Chase** | Navmesh path to `last_known_player_pos` at 6.3 m/s. | While `can_see_player()` is true, resets the lost-LOS timer and updates the move target each frame. When sight is lost, waits `los_grace_time` (0.9 s) and requires `min_chase_time` (1.2 s) before giving up, preventing rapid state flicker. | Grace and minimum chase elapsed → Search. |
| **Search** | Navmesh path to `last_known_player_pos` at 4.2 m/s. | On arrival, sweeps facing ±55° at 2.2 rad/s for 4.0 s. | `can_see_player()` → Chase; timer ends → Patrol (resumes grid wander from the current cell). |

### Patrol selection (`Warden.pick_next_patrol_target`)

`Main` calls `warden.set_patrol_grid(layout["adjacency"], layout["tile_size"], layout["player_cell"])` before adding the Warden to the tree, so the Warden knows every room's open neighbours and the player's spawn cell (which it avoids as a patrol destination when alternatives exist). `Warden._ready()` calls `patrol_rng.randomize()`, so the patrol path differs on every run regardless of the fixed level seed.

When `PatrolState` enters (initially and after returning from Investigate/Chase/Search) it resets `previous_patrol_cell` and asks for the next target from the Warden's current grid cell. Each call:

1. Maps `global_position` to a grid cell (nearest cell if the Warden is between cells).
2. Increments `cell_visit_counts` for the current cell.
3. Builds a candidate list from open neighbours, excluding `previous_patrol_cell` and `forbidden_patrol_cell` (the player spawn cell). If that empties the list, backtracking is allowed before ever entering the forbidden cell.
4. With 20% probability picks uniformly from the candidates; otherwise picks uniformly among candidates with the lowest `cell_visit_counts` value. This keeps the patrol unpredictable while avoiding repetitive two-room ping-pong.
5. Records `previous_patrol_cell` / `current_patrol_cell` and returns the chosen cell's world centre.

`PatrolState.physics_update` moves along the navmesh at 4.3 m/s and requests the next cell when `NavigationAgent3D` finishes or the Warden is within 0.9 m of the target. Because the grid graph only connects rooms through open walls, every patrol target is reachable through the tile layout; if the Warden is off-grid (for example after a nav quirk) it snaps to the nearest grid cell before choosing.

### Detection (`Warden.can_see_player`)

1. If the player is null or invalid → false.
2. Horizontal distance > `vision_range` (10.5 m) → false.
3. If distance > `proximity_detect_radius` (2.0 m): the direction to the player must be within half of `vision_angle_deg` (35°) of the Warden's forward vector (`-visuals.global_transform.basis.z`, flattened to the XZ plane). Within 2 m, facing is ignored.
4. A `PhysicsRayQueryParameters3D` ray from the Warden's chest (`+1 m`) to the player's chest (`+1 m`) uses collision mask `3` (World + Player layers) and excludes the Warden itself. Detection succeeds only if the first hit collider is the player — walls block sight.
5. On success, `last_known_player_pos` is updated and used by Chase/Search.

### Capture

`Warden/CaptureArea` (`Area3D`, mask 2 = Player layer, sphere radius 1.0) emits `player_captured` once when the player enters; `Main` connects that to `GameManager.lose_game`.

## 5. Level generation and navigation

`LevelGenerator` (6×6 cells, 6.0 m tile spacing, world cell `(x, z)` at `(x * 6, 0, z * 6)`):

1. **Spanning tree** — iterative recursive-backtracker starts from a random perimeter cell and opens walls between cells; each cell stores a 4-bit mask (`N=1, E=2, S=4, W=8`).
2. **Loops** — internal east/south edges open with probability `loop_chance` (0.25) for alternate routes; the outer boundary is never opened.
3. **Adjacency graph** — dictionary `Vector2i → Array[Vector2i]` used for BFS placement and passed to the Warden for its randomized grid patrol (`pick_next_patrol_target`).
4. **Placement (BFS + same RNG stream)** — player cell, exit cell farthest from the player, three core cells, and a Warden spawn cell distributed through the graph.
5. **Tile resolution** — `resolve_tile_for_mask()` maps each 4-bit mask to a tile scene (`Tile_DeadEnd`, `Tile_Straight`, `Tile_Corner`, `Tile_TJunction`, `Tile_Cross`) and a Y rotation.

No patrol routes are precomputed. `Main` passes the adjacency graph, tile size, and player spawn cell to each Warden via `set_patrol_grid`; the Warden picks its own randomized path at runtime, so the pinned layout seed keeps the level reproducible while the patrol stays non-deterministic. The layout dictionary exposes `adjacency`, `player_cell`, `warden_spawns`, and `tile_size` alongside the objective spawns.

Navigation uses `NavigationRegion3D` with a runtime-baked `NavigationMesh`: `geometry_parsed_geometry_type = 1` (static colliders instead of rendered meshes), `geometry_collision_mask = 1` (World), `agent_height = 2.0`, `agent_radius = 0.75`. Baking happens once per scene load after tiles are spawned and before entities are spawned. Warden states move with `NavigationAgent3D.target_position` + `get_next_path_position()`, while patrol cell arrival uses a 0.9 m distance threshold.

## 6. Physics and collision layers

| Layer | Name | Used by |
|---|---|---|
| 1 | World | Tile floors/walls (`StaticBody3D`) |
| 2 | Player | Player body (`collision_layer = 2`, mask `5` = World + Enemy); Warden capture area mask; Warden LOS ray mask includes it |
| 3 | Enemy | Warden body (`collision_layer = 4`, mask `3` = World + Player) — bit value 4 corresponds to layer 3 |
| 4 | Interactables | `EnergyCore`/`Exit` interaction `Area3D`s (`collision_layer = 8`, mask `0`); Player `InteractionArea` has mask `8` |

Note: Godot's layer numbers are 1-based while collision masks/layers are bitmasks. Layer 3 ("Enemy") is bit value `4`.

## 7. Game flow and pause model

- `GameManager._ready()` unpauses the tree, resets state to `PLAYING`, and defers an initial `cores_updated` emit so the HUD starts in sync with the actual required core count.
- `collect_core()` increments the count, emits `cores_updated`, and emits `all_cores_collected` once the threshold is reached.
- `win_game()` / `lose_game()` ignore calls when not `PLAYING`, set `current_state`, pause the tree (`get_tree().paused = true`), then emit `game_state_changed`.
- `toggle_pause()` flips between `PLAYING` and `PAUSED` (also using `get_tree().paused`).
- `restart_game(seed_value)` queues `seed_value` on `Main` (when >= 0), unpauses, and calls `reload_current_scene()`, so the reloaded run uses that seed; `return_to_main_menu()` clears any pending seed, unpauses, and changes to `res://scenes/ui/MainMenu.tscn`.
- The main menu validates the optional seed field (digits only, 1–999999999, blank = random), calls `Main.queue_seed()`, then changes to `Main.tscn`. `Main` consumes the pending seed once in `_ready()`.
- `HUD` and `Sfx` set `process_mode = PROCESS_MODE_ALWAYS` so input, overlays, and win/lose cues keep working while the tree is paused. `Player._physics_process` and interaction input early-return unless `game_manager.current_state == PLAYING`, and Warden/state physics stops with the paused tree.

## 8. Audio

`Sfx` preloads eight short WAV files generated locally (sine/triangle/sweep synthesis) and creates one `AudioStreamPlayer` per cue under a dedicated node in `Main.tscn`. Cues:

| Cue | Trigger | Sound character |
|---|---|---|
| `pickup` | `EnergyCore.collected` | Two-note rising chime |
| `unlock` | `GameManager.all_cores_collected` | Rising four-note arpeggio + pad |
| `locked` | `Exit.locked_interaction_attempted` | Low double buzz |
| `noise` | `Player.noise_emitted` | Descending sonar sweep + sub thump |
| `suspicious` | Warden enters INVESTIGATE or SEARCH | Soft rising two-note blip |
| `alert` | Warden enters CHASE | Urgent three-beep warning |
| `win` | Game state WON | Bright fanfare |
| `lose` | Game state LOST | Descending minor tones |

A looping ambient drone was prototyped and removed because a permanently active loop triggers Godot's "resources still in use at exit" cleanup warning on quit; the slice ships one-shot cues only.

## 9. Why the current shape

- **No autoload singletons.** With one level, one player, one Warden, and one HUD, `Main` is a natural composition root. Signals keep the systems decoupled without a global event bus, and headless test scenes can instantiate `Main` directly. The one-shot seed handoff between the menu/restart and the next `Main` load uses a static `_pending_seed` on `Main` rather than an autoload.
- **One script per AI state.** Four behaviours are small and mutually exclusive; each state can be read in isolation and has an explicit `enter`/`physics_update`. A behaviour tree or utility AI would be over-engineering for this scope.
- **String-keyed transitions.** `transition_to("Chase")` is readable and tolerant of scene renames; the cost is losing compile-time checking. For four states this is a reasonable trade-off.
- **Procedural seed frozen for the slice.** Seeded generation was already in place and already testable, so it was kept rather than rewriting a handcrafted level under deadline pressure; the default `Main.tscn` pins seed `80085` so the showcase layout is reproducible. The Warden's patrol is intentionally not seed-bound: its RNG is randomized on every load, so the same layout still produces a different patrol each run. The manual `scenes/level/Facility.tscn` scene is retained as an unused fallback.
- **Hybrid navmesh + grid graph.** `NavigationAgent3D` handles corner-following along corridors; the tile adjacency graph constrains the randomized patrol to legal room-to-room moves and avoids the player spawn room, which keeps the non-deterministic patrol sensible without hand-authored waypoints.
- **Pause semantics.** Pausing via `SceneTree.paused` is simple and reliable; only UI/audio nodes opt out with `PROCESS_MODE_ALWAYS`.
- **Cut systems.** Eagle vision/x-ray, takedowns/carry, multi-Warden support, cameras/laser gates, FPS toggle, and meta-progression were cut from the vertical slice to keep the loop tight; they remain preserved on the `experimental/full-systems` branch for future work.

## 10. Scaling notes

- **More gadgets:** add a player signal like `noise_emitted` (e.g. `decoy_deployed(origin)`) and connect it in `Main`; the Warden already exposes an `on_noise_heard(origin, radius)` entry point that does not depend on the emitter.
- **Multiple Wardens:** `Main._spawn_and_wire_entities` already loops over `layout["warden_spawns"]` and gives each Warden the same `layout["adjacency"]` / `layout["player_cell"]`; each Warden owns its own randomized `patrol_rng`, so multiple Wardens would naturally take different paths. The old `LevelGenerator.warden_count` was set to 1 for the slice. The HUD alert label currently assumes a single Warden and would need an aggregator.
- **More states:** add a script under `scripts/enemy/states/`, add the node under `Warden/StateMachine`, and transition by name; no changes to `WardenStateMachine` are required beyond the new scene node.
- **Handcrafted level:** replace `LevelGenerator.build_tiles`/layout with `Facility.tscn` and supply explicit spawn points and either an adjacency graph or waypoint nodes; the rest of the wiring stays the same.
