# Containment: Shift Zero

A compact single-player 3D stealth vertical slice built in Godot 4.7: collect three energy cores, distract the patrolling Warden with a noise emitter, unlock the exit, and escape before you are captured.

**Play the Windows build:** [Download Containment: Shift Zero v1.0.0](https://github.com/StarvingLyft/shift-zero/releases/tag/v1.0.0)

## Gameplay capture



https://github.com/user-attachments/assets/14be2516-fe91-4d31-ace2-e602b844109a





## Controls

| Action | Input |
|---|---|
| Move | `W` `A` `S` `D` or arrow keys |
| Interact (collect a core / use the exit) | `E` |
| Noise emitter | `Space` or `Q` (12 m radius, 4 s cooldown) |
| Pause / Resume | `Esc` |
| Restart (same seed) | `R` |
| Custom seed | Main menu seed field, or the seed field on the pause / win / lose overlay (blank = random) |

## How to run

1. Install **Godot 4.7.x** (verified with 4.7.2 stable, GL Compatibility renderer).
2. Open `project.godot` in the Godot editor and press **F5**, or run from a terminal:

   ```sh
   godot --path .
   ```

   The entry scene is `res://scenes/ui/MainMenu.tscn` (title screen with seed entry). Starting the shift loads `res://scenes/main/Main.tscn`.
3. **Play the prebuilt Windows build:** download the ZIP from the [v1.0.0 release](https://github.com/StarvingLyft/shift-zero/releases/tag/v1.0.0), extract it, and run the executable. Export builds are not checked into this repository; to rebuild from source, use **Project → Export...** in Godot.

## How to play

- Explore the facility and collect all **three energy cores**.
- The exit stays red and locked until every core is collected, then turns green.
- Stand at the exit and press `E` to escape and win.
- The Warden patrols the facility on its own, choosing a new adjacent room at each junction; its route is randomized every run even though the layout seed is fixed. It detects you within a **10.5 m, 70° vision cone** with a line-of-sight check, plus a **2 m proximity radius** that ignores facing.
- If spotted, the Warden chases at **6.3 m/s** while you move at **6.5 m/s**, so you can outrun it on a straight line. If it loses sight, it stays committed for at least **1.2 s** before searching your last known position for **4 s**.
- Press `Space` or `Q` to emit a noise pulse. A Warden within **12 m** investigates the pulse origin — useful for pulling it away from a core or a corridor.
- If the Warden touches you, you are captured. `R` restarts from any state (playing, paused, won, lost) with the same seed. On the pause, win, and lose overlays you can instead type a different seed and press **Restart with Seed** (leave it blank for a random layout), or return to the **Main Menu**.

## Main features

- **Seeded facility generator with seed entry** — 6×6 grid built with an iterative recursive-backtracker spanning tree, optional loops, and BFS-based gameplay placement. Enter a seed (1–999999999) on the main menu or on the pause/result overlay to replay a layout, leave it blank for a random one, or run `Main.tscn` directly to use the pinned showcase seed (`80085`). The Warden's patrol path is randomized every run regardless of seed.
- **Single-Warden finite state machine** — `PATROL → INVESTIGATE → CHASE → SEARCH → PATROL`, with one script per state, named transitions, and a randomized room-to-room patrol that changes each run.
- **Readable detection** — colour-coded Warden status/vision lights, HUD alert label, and distinct suspicious/alert audio cues.
- **Noise emitter distraction** — expanding ring VFX, audio cue, 12 m hearing radius, 4 s cooldown, and signal-driven notification to the Warden.
- **Complete objective loop** — 3 cores → exit unlocks → escape; locked-exit feedback when interacted with too early.
- **Reliable game flow** — title/main menu with seed entry, `PLAYING / PAUSED / WON / LOST` states, pause/win/lose overlays, same-seed and custom-seed restart buttons, Main Menu return, and `R` restart from every state.
- **Audio feedback** — eight synthesized one-shot SFX cues (pickup, unlock, locked, noise, alert, suspicious, win, lose) with no external asset dependencies.
- **Decoupled wiring** — signals between gameplay systems, `Main` as the composition root, and **no autoload singletons**.

## Architecture overview

```
Main (Node3D)                         composition root + runtime bake/spawn/wiring
├── GameManager (Node)                game state + core progress
├── Sfx (Node)                        one-shot audio cue players
├── LevelGenerator (Node3D)           seeded layout generation
├── NavigationRegion3D                navmesh baked at runtime from collision shapes
│   └── GeneratedTiles (Node3D)       instantiated tile scenes
├── Entities (Node3D)
│   ├── Interactables (Node3D)        runtime: Exit + 3 × EnergyCore
│   ├── Player (CharacterBody3D)      runtime: movement, interaction, noise emitter
│   └── Enemies (Node3D)              runtime: 1 × Warden
└── HUD (CanvasLayer)                 objective/alert/prompt labels + overlays
```

`Main._ready()` generates the layout, builds the tiles, bakes the navigation mesh, spawns all entities, and then connects their signals. Gameplay systems never reach into each other's internals:

- **GameManager** owns core count and the `PLAYING / PAUSED / WON / LOST` state machine; it does not know about player movement, AI, or UI nodes.
- **Player** moves, finds the closest interactable via its `InteractionArea`, emits `interaction_prompt_changed`, and emits `noise_emitted(origin, radius)`.
- **Warden** owns detection, navigation, capture, and delegates behaviour to its `StateMachine` (`PatrolState`, `InvestigateState`, `ChaseState`, `SearchState`).
- **HUD** is driven by signals (`cores_updated`, `game_state_changed`, `state_changed`, `interaction_prompt_changed`, locked-exit signal).
- **Sfx** is a passive listener wired from `Main` to the same gameplay signals.

### Warden AI state machine

```mermaid
stateDiagram-v2
	[*] --> PATROL
	PATROL --> INVESTIGATE : noise heard within radius
	PATROL --> CHASE : player seen
	INVESTIGATE --> CHASE : player seen
	INVESTIGATE --> PATROL : sweep timeout (2.5 s)
	SEARCH --> CHASE : player seen
	SEARCH --> PATROL : search timeout (4.0 s)
	CHASE --> SEARCH : LOS lost for 0.9 s (min chase 1.2 s)
	INVESTIGATE --> INVESTIGATE : new noise (retarget)
```

| State | Behaviour | Exits |
|---|---|---|
| **PATROL** | Wanders the grid adjacency graph: picks a random adjacent room (avoiding immediate backtracking and the player's spawn room when possible, preferring least-visited rooms) and moves there on the navmesh at 4.3 m/s. Re-entering patrol after investigate/chase/search simply picks the next room from the Warden's current cell. | Sees player → CHASE; hears noise → INVESTIGATE |
| **INVESTIGATE** | Moves to the noise origin at 4.2 m/s, then sweeps ±45° for 2.5 s. | Sees player → CHASE; timer ends → PATROL |
| **CHASE** | Pursues the latest known player position at 6.3 m/s, updating it while LOS holds. | LOS lost ≥ 0.9 s and chase ≥ 1.2 s → SEARCH |
| **SEARCH** | Moves to the last known position, then sweeps ±55° for 4 s. | Sees player → CHASE; timer ends → PATROL |

See [`docs/Architecture.md`](docs/Architecture.md) for the full scene tree, signal map, navigation details, and design trade-offs, and [`docs/KnownIssues.md`](docs/KnownIssues.md) for limitations and future work.

## Technical decisions

- **One script per FSM state** (`scripts/enemy/states/`) keeps each behaviour small and readable; a dictionary keyed by lowercase state name avoids hard-coded node paths. The trade-off is string-keyed transitions, which is acceptable for four states.
- **Signals + composition root instead of autoloads.** `Main` is the only place that wires systems together. This keeps `GameManager`, `HUD`, `Player`, and `Warden` independently testable and easy to reason about.
- **Runtime navmesh bake from collision shapes** (`geometry_parsed_geometry_type = 1`, `agent_radius = 0.75`) avoids runtime mesh parsing, works headlessly, and produces a clean bake with no warnings.
- **Randomized grid walk instead of a fixed route** keeps each run unpredictable while the tile adjacency graph constrains choices to legal room-to-room moves and avoids dead-end jitter. The visit-count bias and 20% exploration roll prevent repetitive two-room loops; the trade-off is that patrol coverage is not scripted, so the Warden may spend stretches away from the objectives.
- **Pause via `get_tree().paused`** with `HUD` and `Sfx` set to `PROCESS_MODE_ALWAYS` so overlays and win/lose cues keep working while gameplay is frozen.
- **Synthesized WAV cues** (generated offline by a small local script, checked in as `assets/audio/*.wav`) keep the project self-contained and easy to replace with recorded audio later.

## Project layout

```
scripts/
├── core/          GameManager.gd, Sfx.gd
├── enemy/         Warden.gd, WardenStateMachine.gd
│   └── states/    WardenState.gd, PatrolState.gd, InvestigateState.gd, ChaseState.gd, SearchState.gd
├── interactables/ EnergyCore.gd, Exit.gd, NoiseEmitter.gd
├── level/         LevelGenerator.gd
├── main/          Main.gd
├── player/        Player.gd
└── ui/            MainMenu.gd, HUD.gd
scenes/
├── main/          Main.tscn
├── enemy/         Warden.tscn
├── player/        Player.tscn
├── interactables/ EnergyCore.tscn, Exit.tscn, NoiseEmitter.tscn
├── level/         tiles/*.tscn, Facility.tscn (manual fallback, unused)
└── ui/            MainMenu.tscn, HUD.tscn
assets/audio/      pickup, unlock, locked, noise, alert, suspicious, win, lose (.wav)
docs/              Architecture.md, KnownIssues.md
```
