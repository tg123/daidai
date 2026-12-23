# DaiDai — Godot 4

> Godot 4 is the sole implementation for browser and native releases.

## Implemented parity

- Dynamic 22-cell-short-side pond layout, responsive orthographic oblique camera, 360° movement, torus wrapping, self/skin collision, pause, restart, game over, timer, and persisted high score
- Area-scaled free-cell bean density, canonical five-color palette with power-themed bean designs (red spiral shell, blue raindrop, green sprouting seed, orange gold gem, purple split orb), scoring, growth, body segments that wear the eaten bean's design, length-25 shedding, permanent shed-skin collision, and heartbeat
- Five-bean combo magic: red boost/stacked multiplier, blue rain/bonus beans, green skin recovery, orange gold projectile, and purple length halving
- Shed upgrades: every single-player shed pauses for a pick of 3 weighted cards (11 stackable passives, 2 rare), with keyboard/gamepad/mouse/touch picking, a 10s auto-pick, a bottom-left build strip, and daily offers drawn from the date seed
- Gold beans, falling beans, random sky drops, particles, ripples, rain, boost expiry, god mode, `daidai` meteor shower, Konami code, and heart-sequence tribute
- Distinct animated head/body visuals with eyes, blinking, bean gaze, hands, toss/chew animation, death eyes, boost tint, and rainbow god mode
- Advanced native 3D pond with smooth terrain, organic animated caustics with drifting sun pools, a sun-glinting wave surface, instanced shaded ripples and rain-splash rings, refraction, depth fog, filmic grading with glow, curved ribbon-grass clusters, floating long leaves, notched pond leaves, flower buds, pebbles, rim-lit wobbling bubbles, bean bubble trails, drifting suspended particles, and underwater color grading
- Keyboard, mouse, swipe/tap, Xbox/PlayStation gamepad controls and glyphs, responsive HUD, pause/restart/mute/language controls
- All 13 web locales with the same fallback and placeholder rules
- Original music and sound effects, with persisted mute state
- Date-seeded daily challenge (shared layout/sky drops/pond creatures, one daily rule modifier, local best/streak, copyable share text, a translucent ghost replay of today's best run with a live pace line) and 33 local achievements with toasts and an achievements wall
- Per-run missions: three small goals per single-player run outside Time Attack (date-seeded in the daily challenge), scaled per difficulty mode, paying bonus score and a sweep reward
- 2-minute Time Attack (countdown with low-time warning, +5s clock beans, -10s crash penalty, S/A/B/C rank, separate high score)
- Hazard beans (poison growth, ice slow-down, telegraphed bombs that clear shed skin, reversed steering) that ramp up with score per difficulty, with their own seeded daily stream

The same Godot scenes and scripts power WebAssembly and every native export.

## Project layout

```text
godot/
├── project.godot
├── export_presets.cfg
├── web_shell.html
├── scenes/Main.tscn
├── scripts/
│   ├── game.gd              # Canonical game loop and state transitions
│   ├── game_rules.gd        # Pure wrapping, direction, and scoring rules
│   ├── snake.gd             # Worm model and animated rendering
│   ├── bean_spawner.gd      # Bean model, spawning, and rendering
│   ├── bean_visuals.gd      # Power-themed bean meshes and shader
│   ├── effects.gd           # Pond environment and gameplay effects
│   ├── pond_creatures.gd    # Fish, dragonflies, frogs, and turtles
│   ├── catfish_boss.gd      # Catfish King boss: telegraph, waves, laser HP, gold pile
│   ├── hazards.gd           # Poison, ice, bomb, and reverse hazard beans
│   ├── hud.gd               # HUD, controls, locale menu, overlays
│   ├── i18n.gd              # Locale selection and translation
│   ├── audio_manager.gd     # Music, SFX, loops, and mute state
│   ├── daily_challenge.gd   # Date seeds, daily modifiers, best/streak records
│   ├── ghost_replay.gd      # Daily ghost: compact run recording and translucent playback
│   ├── timed_mode.gd        # Time Attack countdown, clock beans, ranks
│   ├── achievements.gd      # Achievement definitions, tracking, persistence
│   ├── missions.gd          # Per-run mission pool, rolls, progress, rewards
│   ├── mission_panel.gd     # Top-left mission tracker
│   ├── progress_store.gd    # Shared user://settings.cfg section storage
│   ├── upgrades.gd          # Shed-upgrade card pool, offers, picked levels
│   ├── upgrade_picker.gd    # Shed-upgrade card picker and owned-upgrade strip
│   └── meta_ui.gd           # Daily/ghost/Time Attack/achievement menu, ghost pace, toasts, achievements wall
├── assets/
│   ├── i18n.json
│   ├── fonts/*              # Noto UI fonts, multilingual fallbacks, and color emoji
│   └── audio/*.ogg
└── tests/
	├── rules_test.gd
	├── gameplay_test.gd
	├── integration_test.gd
	├── creatures_test.gd
	├── catfish_test.gd
	├── regression_test.gd
	├── progression_test.gd
	├── ghost_test.gd
	├── upgrades_test.gd
	├── timed_test.gd
	├── hazards_test.gd
	└── performance_test.gd
```

## Run

1. Install Godot 4.7 or newer.
2. Import `godot/project.godot` in the project manager.
3. Press **F5**.

Controls are consistent across targets:

- Keyboard: arrows/WASD steer, including diagonals; Space pauses; Enter restarts
- Mouse: hold the left button to start and steer toward the cursor through 360°; release to keep the current heading. Keyboard/gamepad direction input takes priority. Use Space to resume a mid-game pause.
- Touch: tap or swipe starts; swipes steer freely through 360°; on-screen buttons pause, mute, and change language
- Gamepad: left stick steers freely through 360°, D-pad supports eight directions; A/Cross or Start pauses; B/Circle or Back restarts; X/Square mutes; Y/Triangle opens languages

All headings use the same movement speed. Releasing direction input keeps the current heading. Direct reversals and backward turns into the segment immediately behind the head are ignored, preserving the last valid heading or pending turn. Other body and shed-skin collisions still end the game. Movement, body following, pickups, and collisions use floating-point positions with wraparound at the pond edges.

Debug builds also expose direct effect testing: `1`–`5` trigger the five color powers, `6` adds one growth unit, `7`/`8`/`9` fire a rainbow, red-blue duet, or red-purple three-plus-two sequence combo without recording a recipe discovery, and `Shift`+`1`/`2`/`3`/`4`/`5` summon a fish, dragonfly, frog, turtle, or the Catfish King, and `Shift`+`6`/`7`/`8`/`9` drop a poison, ice, bomb, or reverse hazard bean. Release exports disable these shortcuts.

The Catfish King (`catfish_boss.gd`) runs on the game clock in single-player only. Per-mode timing lives in `DaiDaiCatfishBoss.DIFFICULTY`; daily runs use the normal settings with `seed_for("catfish")` (spots and spat-row lanes) and `seed_for("catfish_schedule")` (visit timing), and skip days whose bean colors exclude orange. Between waves it swims to a new spot (`SWIM_*` constants); waves after a rear-up emit `wave_crashed`, which costs a life when the head is inside, each point of damage scales the wave interval and swim speed (`ENRAGE_*`), and its rows cycle `ROW_CYCLE` colors: `take_laser_hit` crits while it rears or is stunned, `strike_lightning` (rain magic) stuns it, and `try_ram` (a boosted head in `_step_players`) damages it instead of costing a life, so collisions and laser hits use its live `pos` while waves and the spat row use its settled `cell`. `game.gd` hooks it into movement collisions, laser steps (`take_laser_hit`), bean occupancy, and the gold-pile reward. Headless tests (`DAIDAI_TEST=1`) keep it off unless a test sets `catfish_enabled = true` and resets the game.

Burst particles and rain reuse prebuilt instanced renderers instead of creating meshes, materials, and GPU particle systems during play. Transparent idle instances submit their shaders during startup, before the first effect. Cosmetic bursts and ripples have fixed budgets; playable falling beans are never capped.

GL Compatibility (web and mobile) compiles each new material, light, and canvas shader combination synchronously on first draw, which froze the first gold magic for up to ~0.8 s and the first mushroom, turtle, or rain for 40-550 ms. During startup the game draws one of each lazily compiled visual (gold projectile with its light and glow, mushroom, shed skin, every pond creature, turtle warning marker, hazard beans, rain filter) under the opaque pond floor for a few frames, then frees the nodes but keeps their materials so the compiled shaders stay cached. The achievement wall builds its rows once and only updates them on reopen.

Native builds start at full quality and automatically simplify pond shaders, decoration, rain, shadows, and glow after sustained rendering below 45 FPS. Startup and suspension stalls are ignored, and quality stays reduced for the session rather than oscillating. To override effect quality, launch with `-- --quality=low` or `-- --quality=high`; forced high quality disables automatic reduction.

## Browser export

The `Web` preset produces a single-threaded WebAssembly build that works on GitHub Pages and itch.io without cross-origin-isolation headers:

```sh
mkdir -p dist
godot --headless --path godot --export-release Web "$PWD/dist/index.html"
```

The preset uses the Compatibility renderer on the web, resizes the canvas to the browser viewport, supports desktop and mobile texture formats, and emits an installable offline PWA. `.github/workflows/deploy.yml` publishes this build to GitHub Pages, PR previews, and itch.io.

Web quality is selected automatically from pointer type, WebGL renderer, device memory, CPU count, and texture limits. Append `?quality=high` or `?quality=low` to override detection while testing.

## Native release artifacts

Publishing a GitHub Release builds and uploads:

- `DaiDai-windows-x64.zip` — contains the single native `.exe`
- `DaiDai-windows-arm64.zip` — contains the single native `.exe`
- `DaiDai-macos-arm64.zip` — Apple Silicon only
- `DaiDai-android-arm64.apk`
- `DaiDai-android-arm64.aab` — Google Play upload
- `DaiDai-windows.msixbundle` — Microsoft Store upload (when configured, see below)

The workflow thins Godot's universal template to ARM64 and then ad-hoc signs the app. It is not Apple-notarized.

Signed Android releases require these repository secrets:

- `ANDROID_KEYSTORE_BASE64`
- `ANDROID_KEYSTORE_ALIAS`
- `ANDROID_KEYSTORE_PASSWORD`

To also publish the AAB to the Google Play internal testing track, add a `PLAY_SERVICE_ACCOUNT_JSON` secret containing a Google Cloud service account JSON key. The service account must be invited in Play Console with release permissions for `io.github.tg123.daidai`. The upload step is skipped when the secret is not set.

The Android version code is derived from the release tag as `major * 1000000 + minor * 1000 + patch` (for example `v2.0.1` → `2000001`), continuing the scheme of the earlier Tauri build (`0.1.0` → `1000`).

To re-upload an existing release's AAB or push it to another track, run the **Google Play Upload** workflow manually.

## Leaderboard and achievements

`scripts/online_services.gd` (`DaiDaiOnlineServices`) is a platform-agnostic facade for online leaderboards and achievements.

- **Leaderboard:** the game submits each normal-mode solo run's score (not Daidai/Hard mode, versus, daily, or god-mode runs) and, at startup, the saved best of those eligible runs (kept separately from the local hi-score, which can include god-mode runs). The HUD shows a trophy button while paused or after game over; `L` or LT also opens it.
- **Achievements:** every local unlock from `DaiDaiAchievements` (which already applies the mode and god-mode rules) is mirrored, and achievements unlocked earlier are sent again once per launch so existing players are backfilled. The achievements wall shows a Play Games trophy button in its header; `L` or LT also opens it while the wall is open.

| Platform | Backend |
| --- | --- |
| Android AAB (Gradle build) | Google Play Games Services |
| Android APK (non-Gradle), Windows, macOS, Web, Xbox | None yet: local hi-score and local achievements only, Play Games buttons hidden |

To enable Google Play Games:

1. In Play Console, set up Play Games Services for `io.github.tg123.daidai` and link the Android OAuth client for the upload and app-signing certificates.
2. Create a leaderboard (integer score, larger is better) and one achievement per entry in `DaiDaiAchievements.DEFINITIONS` (mark `secret_meteor` hidden). Published achievements cannot be deleted, so test with Play Games testers first.
3. Set the IDs in `project.godot`; none are secret. Each feature is enabled only when its IDs are set, and unmapped achievements are skipped:
   ```ini
   [daidai]
   play_games/app_id="123456789012"
   play_games/leaderboard_id="CgkI..."
   play_games/achievements={
   "first_bean": "CgkI...",
   "score_500": "CgkI..."
   }
   ```
4. Update `PRIVACY.md` and `public/privacy.html` (all locales): the policy currently states the game transmits nothing and uses no third-party SDKs.
5. Release as usual. `addons/daidai_play_games` packages the plugin only for Gradle exports with a non-empty `app_id`, because the Play Games SDK needs its `APP_ID` manifest entry.

The bundled AARs are from [godot-play-game-services](https://github.com/godot-sdk-integrations/godot-play-game-services) v3.4.0 (MIT, see `addons/daidai_play_games/LICENSE`). Players are signed in automatically if Play Games already knows them; otherwise, the first Play Games button tap prompts sign-in. Scores and unlocks earned while signed out are kept in memory (best score only) and sent after sign-in. Failed requests are retried on the next sign-in, new score or unlock, or Play Games button tap.

## Microsoft Store (Windows)

When the `MSSTORE_PUBLISHER` repository variable (or secret) is set, publishing a release also packages the x64 and ARM64 executables into `DaiDai-windows.msixbundle` (identity `62505tgic.daidaiworm`) and attaches it to the release. Copy the value from Partner Center > Product identity > `Package/Identity/Publisher`; `scripts/package_msix.ps1` rejects any value that does not match the listing's package family name.

With these secrets configured, the bundle is also submitted to product `9MV7XJPTM52D`:

- `PARTNER_CENTER_TENANT_ID`
- `PARTNER_CENTER_SELLER_ID`
- `PARTNER_CENTER_CLIENT_ID`
- `PARTNER_CENTER_CLIENT_SECRET`

The client must be a Microsoft Entra app added in Partner Center > Account settings > User management with the Manager role. Like the Google Play internal track, releases are submitted automatically only to the package flight in the `MSSTORE_FLIGHT_ID` variable. Use the **Microsoft Store Upload** workflow to submit a release as a draft or to production; both replace any pending Partner Center submission, including manual listing or Xbox package edits.

The package uses the `runFullTrust` restricted capability, so the first MSIX submission needs a capability justification in Partner Center. It replaces the listing's previous PWA package for Windows desktop only; the Xbox package still comes from the private GDK pipeline.

Store listing titles come from the package display name in each language, so `scripts/package_msix.ps1` builds a `resources.pri` with the product's reserved names (for example `呆呆虫之豆豆潭` for `zh-cn`). A localized name must be reserved in Partner Center before it is used. Draft and production uploads also limit the submission to the Windows desktop device family, because the earlier PWA enabled HoloLens, which the native package does not support. They also copy the listing titles from the published submission, because new API submissions reset every title to the primary product name.

## Native Xbox release

The Microsoft Store Xbox edition is a native Godot console build, not a PWA or WebView wrapper. Xbox export modules use the NDA-protected Microsoft GDK and remain outside this public repository.

For each Xbox update:

1. Check out the same Git tag used by the public native release.
2. Run `pwsh scripts/set_release_version.ps1 -Version <tag>`.
3. Export and sign with the private GDK/W4 template on the NDA-compliant Windows runner.
4. Upload the package to Partner Center and complete Xbox certification.

Public CI validates the shared Godot gameplay through Windows native exports. Xbox templates, signing material, and packages remain private.

## Tests

From the repository root:

```sh
godot --headless --path godot --script res://tests/rules_test.gd
godot --headless --path godot --script res://tests/gameplay_test.gd
godot --headless --path godot --script res://tests/integration_test.gd
godot --headless --path godot --script res://tests/creatures_test.gd
godot --headless --path godot --script res://tests/catfish_test.gd
godot --headless --path godot --script res://tests/regression_test.gd
godot --headless --path godot --script res://tests/progression_test.gd
godot --headless --path godot --script res://tests/ghost_test.gd
godot --headless --path godot --script res://tests/upgrades_test.gd
godot --headless --path godot --script res://tests/timed_test.gd
godot --headless --path godot --script res://tests/hazards_test.gd
godot --headless --path godot --script res://tests/performance_test.gd
godot --headless --path godot --quit-after 120
```

Translations are maintained directly in `assets/i18n.json`. Audio assets use Ogg Vorbis so the same files work in native and Web exports.

The bundled Noto fonts are licensed under the SIL Open Font License 1.1. Their source license notices are retained in `assets/fonts/*-OFL.txt`.

## Remaining distribution work

- [ ] Sign the Windows executables and notarize macOS
