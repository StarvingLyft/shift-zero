# Known Issues and Limitations — Containment: Shift Zero

This is a deliberately small portfolio vertical slice. The list below records what is intentionally out of scope, what is a genuine limitation, and what was verified.

## Not implemented / out of scope

- **No exported build in this repository.** The Windows export is produced locally from Godot via **Project → Export...**; the `build/` and `builds/` folders are gitignored.
- **No gameplay GIF or screenshots committed yet.** Add one (suggested: `docs/media/gameplay.gif`) to the README section reserved for it.
- **Single level, single Warden, three cores.** Multi-Warden layouts, cameras, laser gates, takedowns/carry, x-ray/eagle vision, FPS camera mode, and ShiftIntel/ShiftDebrief were cut to freeze the scope. The cut systems are preserved on the `experimental/full-systems` branch.
- **No save/progress persistence, settings menu, key rebinding, or gamepad bindings.** Input actions are defined in `project.godot`; only keyboard controls were tested.
- **No music.** Only one-shot SFX cues are implemented; there is no ambient loop or volume slider.

## Gameplay limitations

- **Detection is instant on first sight.** There is no suspicion meter or short wind-up before `CHASE` starts. Mitigations are the 70° cone, 10.5 m range, wall occlusion, the 2 m proximity radius, HUD/light/audio cues, and the fact that the player (6.5 m/s) is slightly faster than the Warden's chase speed (6.3 m/s). A short detection delay would be the first fairness improvement.
- **Random patrol coverage is not guaranteed.** The Warden roams by picking adjacent rooms at random (biased toward less-visited rooms), so its path is different every run. It can spend a long stretch away from the cores or exit, and there is no scripted guarantee that it crosses every objective area; the visit-count bias prevents short two-room loops but not long dry spells. A future version could add objective weighting while keeping the randomness.
- **Noise emitter cooldown is silent.** The 4 s cooldown blocks re-use but has no HUD meter, sound, or toast when the player presses the key during cooldown; the controls hint does not show cooldown state.
- **Noise is omnidirectional and not occluded.** Any noise within 12 m reaches the Warden through walls. This is intentional for a simple distraction gadget, but it is not physically modelled.
- **Warden search is a local sweep.** On losing the player, the Warden walks to the last known position and sweeps ±55° for 4 s; it does not check adjacent rooms or expand the search. If the last known position is unreachable on the navmesh, the Warden still transitions on the timer.
- **Warden is ground-plane only.** Navigation is a single 2D navmesh on the floor; there are no doors, stairs, or elevation changes in the tile set.
- **Capture is a proximity check.** `CaptureArea` (sphere radius 1.0 m on the player layer) triggers `CAPTURED`; there is no grab animation or timing window.
- **No character animation.** The player and Warden are capsule/box primitives; feedback comes from rotation, coloured lights, UI, and audio. Cores bob and spin, then disappear on pickup.
- **Procedural layouts vary by seed.** `Main.tscn` pins `seed_override = 80085` for a reproducible showcase layout. Changing it (or setting it to 0 together with `LevelGenerator.level_seed = 0`) produces a random layout; because the layout is generated rather than hand-authored, some seeds can feel more corridor-heavy or less curated than others. The outer boundary is never opened, and objective placement is BFS-reachable from the player cell. Even with the layout seed pinned, the Warden's patrol path is randomized every run.
- **Fixed angled camera.** The camera is a static `TacticalCamera` offset in `Player.tscn`; there is no mouse-look, orbit, or zoom.

## Technical / repository notes

- **Automated tests are not committed.** Verification was done with temporary headless Godot harnesses and removed after use. Re-running the project headless (`godot --headless --path . --quit-after 200`) is the quickest smoke check; it currently exits 0 with no warnings or script errors.
- **Unused leftovers:**
  - `scenes/level/tiles/Tile_*.tscn` still contain `HazardSlot` `Marker3D` nodes from the cut hazard system; they are harmless and unused.
  - `scenes/level/Facility.tscn` is a manual fallback scene that `Main` does not load.
  - `Warden.gd` retains legacy waypoint fallback support (`patrol_points_parent`, `_load_patrol_points`, `patrol_points`) that is only used when no patrol grid is supplied (for example if a Warden scene is dropped into a hand-built level); the generated level uses the randomized grid patrol instead.
  - `project.godot` uses the GL Compatibility renderer; the earlier `d3d12` driver override was removed as unused.
- **Audio exit cleanup quirk:** Godot may print a console warning about resources still in use if the process exits while a one-shot SFX is still mid-playback (for example, quitting during the win/lose fanfare). It has no gameplay effect and does not occur in a normal idle headless smoke run.
- **HUD pause input** is handled in `HUD._input` with `PROCESS_MODE_ALWAYS`; there is no focus-loss auto-pause (`NOTIFICATION_APPLICATION_FOCUS_OUT`) if the window loses focus. The game keeps running in the background unless paused manually.

## Possible next improvements

1. Add a short suspicion wind-up (e.g. 0.3–0.5 s visual/audio warning) before `CHASE` to give the player a reaction window.
2. Add noise-emitter cooldown UI feedback (HUD readiness pip or a soft "not ready" blip) and optionally an "emit noise" prompt.
3. Add a settings overlay (master volume, fullscreen) and an audio bus layout.
4. Consider a light objective-weighting bias (or optional patrolled hotspots) for the random Warden patrol so it crosses near cores/exit more reliably without becoming predictable.
5. Add 2–3 hand-authored layout variants or a reviewed seed gallery on top of the existing tile set.
6. Replace placeholder capsule visuals with low-poly models and simple movement animations.
7. Add lightweight automated tests (headless scene test script) covering the core loop, FSM transitions, pause/restart, and audio wiring.
8. If desired, reintroduce selected systems from `experimental/full-systems` (e.g. extra Wardens, cameras) behind a clean opt-in design rather than direct wiring.
