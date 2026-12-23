# Godot test coverage

The retired browser suite defined 40 test bodies (52 runs after expanding the 13 locale cases). Its test intent is retained as follows:

| Previous suite | Migrated coverage |
| --- | --- |
| `gameplay.spec.ts` | `gameplay_test.gd` and `regression_test.gd`: scoring, growth, collisions, torus wrapping, all five magics, projectiles, shedding, rain bonus, and pause blocking |
| `i18n.spec.ts` | `regression_test.gd` and `web_e2e.py`: actual window/browser-title updates for all 13 locales plus exported-browser propagation |
| `pause.spec.ts` | `integration_test.gd` and `regression_test.gd`: keyboard pause, touch pause visibility, game-over input guard, and localized messages |
| `timer.spec.ts` | `regression_test.gd` and `integration_test.gd`: idle/active/paused clocks plus focus-loss pause |
| `mobile-touch.spec.ts` | `regression_test.gd`, `integration_test.gd`, and `web_e2e.py`: initial tap start, mid-game tap guard, DPR3 canvas sizing, responsive HUD, and touch-only pause controls |
| `gamepad.spec.ts` | `gameplay_test.gd` and `integration_test.gd`: gamepad start/actions, prompt selection, badges, and no-gamepad UI |
| `tribute.spec.ts` | `regression_test.gd`: full/partial sequence and once-per-process behavior |
| `smoke.spec.ts` | `integration_test.gd`, `regression_test.gd`, `web_e2e.py`, and the `dist` workflow: real WASM startup, scene/HUD assets, Web shell, loading progress, icons, preview files, and the production PWA artifact |

The old game-specific DOM selectors and mutable `window.__test` bridge are not retained. `Web Preview + ?e2e=1` exposes a read-only state snapshot for exported-browser assertions; production exports expose nothing.

Shed upgrades have their own suite, `upgrades_test.gd`: weighted distinct offers, max levels and exclusions, seeded daily offers, freezing play while picking, keyboard/gamepad/mouse picks, the auto-pick countdown and pause, responsive card layout, versus/Daidai rules, every card's effect, and translations.

`progression_test.gd` covers features added after the migration: date-seeded daily challenge rules, reproducible layouts, daily best/streak records, share text, achievements (unlocking, persistence, god-mode suspension), the achievements wall, per-run missions (rolls, daily seeding, mode scaling, rewards, versus/god-mode handling, panel layout), and translations for every locale. Missions pay bonus score, so they stay off under `DAIDAI_TEST=1` unless a test sets `missions_enabled`.

`ghost_test.gd` covers the daily-challenge ghost replay: path encoding round trips (cardinal and free headings, wrapping, growth, cuts, speed changes), storage rules and size caps, wrapped rendering and fade-out, segment-by-segment parity with the live worm on the game clock, the pace line, the toggle and the `ghost_beaten` achievement.

`timed_test.gd` covers Time Attack: the countdown and its pause behavior, clock bean spawning/expiry/pickup, crash time penalties, the low-time warning, S/A/B/C ranks, the separate high score, its achievements, the T / LT menu shortcuts, exclusivity with the daily challenge and versus, and that classic runs are unchanged.

`catfish_test.gd` covers the Catfish King boss: its schedule and per-mode difficulty, the harmless shadow telegraph, never landing on or in front of the worm, lethal contact, swimming between waves (path clear of the worm, waiting for it, re-aimed rows, mid-swim hits), telegraphed waves that hurt a worm inside them, enrage on each hit, the orange/blue/red row cycle with laser crits, rain lightning stuns and boosted rams, bean-swallowing waves and the spat orange row (including aiming the laser by eating it), laser hits, the gold-pile reward and achievements, the penalty-free timeout, pause/reset, daily seeding, versus exclusion, the debug key, and translations.

Hazard beans change exact spawns and scores, so `DAIDAI_TEST=1` keeps them off (`DaiDaiGame.hazards_enabled`) in every other suite. `hazards_test.gd` switches them on and covers per-mode score scaling, fair spawn placement, each hazard's effect, bomb telegraphing/blast/lives/defusing, frame-split timing of fuses, immunity and thawing ice, blasts against the hard shell, Time Attack and the daily ghost, reversed 360° steering, expiry blinking, the daily hazard stream, and versus.

`performance_test.gd` runs effect regressions before the render benchmark, including in CI: 60 storm samples of 40 simultaneous burst/rain triggers plus particle/ripple updates must have p95 CPU time below 16 ms, with no new nodes, timers, meshes, materials, or shaders. It also checks bounded cosmetic budgets, slot reuse, reset cancellation, sustained-low-FPS quality reduction, and uncapped playable falling beans. The headless CPU budget is not a GPU FPS guarantee.

CI requires the explicit `Godot performance regression test passed` marker as well as a successful exit, so a script compilation failure cannot silently skip the regression checks. CI applies the same safeguard to `ghost_test.gd` (`Godot ghost replay test passed`) and `timed_test.gd` with the `Godot timed mode test passed` marker.

Run without `--headless` to additionally exercise the real renderer: after idle shader warmup, first and repeated bursts/rain/ripples must trigger zero draw-time pipeline compilations and keep node/resource counts stable. It then triggers the first gold magic, rain magic, mushroom, each pond creature, the Catfish King (shadow and landing), and the first daily ghost draw: each frame must stay under 100 ms, and on Forward+/Mobile each must compile zero draw/surface pipelines. The pipeline check matters because GPU driver shader caches can hide a cold-start compile in frame times on a developer machine. The test reports first-effect frame times without enforcing a hardware-dependent FPS threshold. Pipeline compilation counters are supported by Forward+/Mobile; Compatibility runs still exercise shader rendering, frame times, and resource stability.

`hitch_scan.gd` is a diagnostic, not a pass/fail test. Run `godot --path godot --script res://tests/hitch_scan.gd` (add `--rendering-method gl_compatibility` for the web/mobile renderer) to trigger every magic, combo, creature, the Catfish King, mushroom, delayed creature reveals (dragonfly halo, frog tongue, turtle body), a real achievement unlock (disk save, sound, toast), and the achievement wall twice each, and print call time, frame time, and pipeline compilations, flagging first-only hitches (NO-OP marks a trigger that did nothing). Driver shader caches make repeat runs faster; the first run after a driver or shader change is the honest cold measurement.
