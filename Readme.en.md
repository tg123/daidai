# "DAIDAI" Worm

> A childhood favorite of mine (author: **Fan Yipeng**, developed in 1999, released in 2004).
>
> Baidu Baike: <https://baike.baidu.com/item/%E5%91%86%E5%91%86%E8%99%AB%E4%B9%8B%E8%B1%86%E8%B1%86%E6%BD%AD/265011>
>
> A tribute to the old-school programmers 🙏 — you wrote our childhood joy line by line in C++/DirectX.
>
> I've long wanted to recreate it but never had the skill. Thanks to AI, this long-held wish finally came true.

A nostalgic 3D remake of _"DAIDAI" Worm_, built with Godot 4 for browsers and native platforms.

🎮 **Play online:** <https://tg123.github.io/daidai/> · <https://farmer1992.itch.io/daidai>

<a href="https://play.google.com/store/apps/details?id=io.github.tg123.daidai"><img src="https://play.google.com/intl/en_us/badges/static/images/badges/en_badge_web_generic.png" alt="Get it on Google Play" width="199" height="77" align="middle"></a>
<a href="https://apps.microsoft.com/detail/9MV7XJPTM52D"><img src="https://get.microsoft.com/images/en-us%20dark.svg" alt="Get it from Microsoft" width="190" height="52" align="middle"></a>
<a href="https://farmer1992.itch.io/daidai"><img src="https://static.itch.io/images/badge-color.svg" alt="Play on itch.io" width="169" height="52" align="middle"></a>

The Xbox edition on Microsoft Store is now a native Godot build, not a PWA or WebView wrapper.

📖 [中文说明](README.md)

## How to Play

- Arrow keys / WASD — Move the worm (hold two direction keys at once to move diagonally)
- Mouse — Hold the left button to start and steer toward the cursor; release to keep the current heading (in versus, only for the player who picked the mouse)
- Space — Pause
- Enter — Restart
- Tab — Switch between single-player and two-player versus on the start / pause / game-over screen
- F1 / F2 — Change P1's / P2's input device on the versus start / pause / game-over screen
- Mobile: swipe to steer freely through 360°; pause is always available, with mute and language controls shown while paused
- Gamepad: left stick steers freely through 360°, D-pad supports eight directions; A pause/start; B restart; Select / View switch 1P / 2P; LB claims the gamepad on versus menus

Movement speed is the same in every direction. Releasing the stick or ending a swipe keeps the current heading; direct reversals are blocked.

Each bean eaten grows you by one segment and gives 5 points; every 20 beans you molt.
Eating 5 beans of the same color in a row triggers a magic effect:

| Color     | Magic      | Effect                                 |
| --------- | ---------- | -------------------------------------- |
| 🔴 Red    | Speed      | Run blazing fast; +5 per bean          |
| 🟠 Orange | Holy Light | Turn objects into gold beans; +30 each |
| 🟢 Green  | Vitality   | Shed skins turn back into beans        |
| 🔵 Blue   | Rain       | Sudden downpour; +10 per bean          |
| 🟣 Purple | Shrink     | Length halved                          |

Beyond five of a kind, the **order of colors** you eat forms mixed-color chain recipes (only the last 5 beans count; the info bar shows this color sequence live):

| Recipe           | Pattern (last 5 beans)               | Effect                                                    |
| ---------------- | ------------------------------------ | --------------------------------------------------------- |
| 🌈 Rainbow       | One of each color, any order         | Every bean turns gold for 10s (uneaten ones revert afterwards); the 5 beans' score is doubled |
| 🎶 Duet          | A B A B A alternating two colors     | Both A's and B's magic at half strength (7.5s boost, half rain, half laser range, 3 skins, shrink by 1/4) |
| 🎲 Three + Two   | A A A B B                            | A's magic at half strength, +20 bonus                     |

Any chain (same-color or mixed) clears the color history and same-color counter, so each bean counts toward at most one chain and nothing double-triggers.
While paused, open the **Recipe Book** with the 📖 button (keyboard R / gamepad RB): same-color magic is always listed, while mixed recipes unlock only once you discover them (31 variants in total, saved locally).

A few neighbours share the pond. Most are harmless and just keep things lively:

| Creature      | Behavior                                                                                          |
| ------------- | ------------------------------------------------------------------------------------------------- |
| 🐟 Fish       | Swims past and bumps beans somewhere else                                                         |
| 🪰 Dragonfly  | Perches on a bean; eat that bean while it is there for +20 bonus                                  |
| 🐸 Frog       | Pops out of the water and snatches a bean with its tongue; get close to scare it away             |
| 🐢 Turtle     | An orange warning ring marks where it will enter, then it slowly crosses the pond; bumping it is fatal |

A turtle stops and waits when the worm blocks its way, so it never walks into you.

### ⚠️ Hazard Beans

Once your score climbs, a few hazard beans start popping up. They are not colors: they never count as eaten beans and never feed same-color combos or mixed-color recipes. Each lasts only a few seconds and blinks faster and faster before it vanishes; a dark disc underneath sets them apart from normal beans.

| Hazard        | Effect                                                                                                                                                         |
| ------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| ⚫ Poison     | Instantly grow 3 segments and lose all same-color and color-sequence progress                                                                                  |
| 🧊 Ice        | Slowed for 5s (an ice ring circles your head); an active red boost and its multiplier are frozen off. Red magic or molting thaws the ice early             |
| 🔄 Reverse    | Controls flip for 3s — keys, stick, swipe and mouse alike (the mouse pushes the worm away from the cursor). Holding your current direction never U-turns you into yourself; a pink ring spins above your head |
| 💣 Bomb       | Its red blast radius is drawn on the ground from the moment it appears; it explodes after 6s (counting down for the last 3). The blast clears all shed skin inside the ring, and a worm head inside counts as a crash (one life). Eat it first to defuse it for +10 |

They come more often as your score rises:

| Mode   | First hazards at | Gap between hazards (shrinks with score) | Max at once |
| ------ | ---------------- | ---------------------------------------- | ----------- |
| Daidai | 150 pts          | 28s → 16s                                | 1           |
| Normal | 100 pts          | 22s → 10s                                | 2           |
| Hard   | 50 pts           | 16s → 7s                                 | 3           |

Poison and ice beans come first, bombs join 60 points later and reverse beans 250 points later (late game). Hazards never appear right next to the worm's head (bombs keep an even wider berth), and pond creatures leave them alone: frogs don't snatch them, fish don't bump them or push beans onto them. The daily challenge draws its hazards from the day's own seeded stream on play time (Normal pacing), so the day's hazard rolls are the same for everyone; like normal beans, a hazard skips cells that are already taken, so exactly where they land still depends on your route.

### 📅 Daily Challenge

Press **📅 Daily Challenge** (keyboard Q / gamepad L3) on the start or game-over screen. The run is seeded with your local date (e.g. `20261204`), so everyone gets the same starting bean layout, sky-drop timings and pond creature (fish, dragonfly, frog, turtle) appearances that day, plus one rule modifier picked from the date. To keep scores comparable, daily runs always have 1 life and no 1UP mushrooms, whatever mode is selected:

| Modifier | Effect |
| -------- | ------ |
| 🔴🔵 Duo | Only red and blue beans |
| 📏 Long | Start at length 30 (molting also returns you to 30) |
| 🌧️ Rain all game | Every bean scores the rain bonus (+10) |
| 🐍 Fast molt | Molt every 10 beans |
| 🚫🟣 No purple | No purple beans — no halving to save yourself |
| 🐸 Pond party | Creatures visit twice as often (turtles included) |

Your best score per day and your consecutive-day streak are tracked locally (no online leaderboard). Game over produces a copyable share line such as `DaiDai Worm 12/04 daily: 380 pts 🔴🔴🟠🟢` (the emoji are the magics and mixed-color chains you triggered, in order: 🌈 rainbow / 🎶 duet / 🎲 three-plus-two); **📋 Copy result** (keyboard C / gamepad RT) puts it on the clipboard. Press **🐛 Classic** to return to the normal game.

### 🎯 Per-Run Missions

Every single-player run rolls 3 small missions from different categories. The start, pause and game-over screens show them in full with their rewards in the top-left corner; during play they shrink to a compact "icon + progress" list. Missions nudge you toward mechanics that are easy to overlook:

| Category | Examples |
| -------- | -------- |
| Basics | ⭐ score 400, 🐍 shed your skin once, 💰 eat 4 gold beans |
| Magic | 🌧️ eat 8 beans in the blue rain, 🔥 stack red to ×4, 💫 turn 6 things gold with the laser, 🌿 regrow 5 skins into beans, 💜 halve with purple while your heart races, ✨ cast 3 different magics |
| Recipes | 🎶 Duet, 🎲 Three + Two, 🌈 Rainbow, 🎨 trigger 3 mixed-color chains |
| Pond | 🪰 eat 2 dragonfly beans, 🐸 scare off a frog, 🐟 eat a bean a fish bumped |

- Difficulty: Daidai Mode has smaller goals, Hard mode bigger goals with doubled rewards, and a run never repeats the previous run's missions.
- Rewards: each mission pays bonus score (50–150, ×2 in Hard) with a toast; finishing all three pays a 🍄 1UP in Normal mode (+50 at full lives), or +150 score (+300 in Hard) in the modes whose lives are fixed or unlimited.
- Daily challenge missions come from the date, so everyone gets the same three, and they skip goals the daily rule makes impossible (no rainbow on the two-color day); they pay score only, never lives, so daily scores stay comparable.
- Versus has no missions, and the god-mode cheat pauses mission progress.

### 🏆 Achievements

28 local achievements cover onboarding (first molt, first magic, first mixed-color chain), skill (stack red to ×8, convert 10+ objects with one laser, turn 5 skins back into beans with one green magic, halve with purple while your heart is racing, eat a sky-dropped bean within 1s of landing, score 200 without any magic or chain, 500 in Hard mode, …), the pond (eat a bean a dragonfly is perched on, scare off a frog, collect a 1UP mushroom) and collection (trigger all five magics, a rainbow chain, discover 10 recipes, eat 1000 beans in total, a 7-day daily streak, complete all three missions in one run), plus one secret. A toast pops up on unlock, and **🏆 Achievements** (keyboard E / gamepad R3) on the start/pause/game-over screen opens the achievements wall with progress. IDs are stable strings so they can later map onto Google Play Games / Xbox / Microsoft Store achievements. Achievements are suspended while the god-mode cheat is active, and score/length/survival goals do not count in Daidai Mode (unlimited lives).

Daily records and achievement progress are stored next to the high score in `user://settings.cfg`.

### 🆚 Two-Player Versus

Desktop and console (keyboard, gamepad or mouse) support same-screen two-player versus. Press Tab on the start, pause, or game-over screen (the Select / View button on a gamepad, or the 1P / 2P button on the right) to switch; phones and other small screens (720 px wide or less, or under 480 px tall) and touch devices are single-player only, and shrinking the window to that size returns to single-player. Lives, 1UP mushrooms, difficulty modes, pond creatures, the daily challenge, per-run missions and achievements are single-player only: in versus every crash loses the round, and the 2P screens hide the daily challenge and achievements buttons (Q / E and gamepad L3 / R3 do nothing in versus) so nothing there drops you back to single-player.

- Controls: each player picks their own input device — keyboard WASD, keyboard arrow keys, gamepad 1, gamepad 2 or the mouse (hold the left button to steer toward the cursor). P1 starts on WASD and P2 on the arrow keys. On the start / pause / game-over screen, click the P1 / P2 button (or press F1 / F2) to cycle to the next device; both players can never hold the same one, and the choice is saved locally. Each player steers only with their own device, and a chosen gamepad that is not connected shows ⚠ on its button. Controllers alone work too: on those screens, press LB (L1 on PlayStation) to claim that gamepad — an unclaimed pad goes to P1 (or to P2 when P1 already uses a gamepad), and pressing it again hands it to the other player, swapping their devices; two players pressing LB once each get P1 = gamepad 1 and P2 = gamepad 2. Menu buttons such as A / B / Select work from any gamepad. P2 is the pink worm.
- Best of 3 rounds: hitting the opponent's body or the opponent's shed skin loses the round. In a head-on collision the longer worm wins; equal lengths knock each other out (a draw).
- Shed skin still stays in the pond as a wall (your own skin kills you too), so you can use it to trap your opponent; each player's skin has its own color.
- Scores add up over the whole match and never touch the single-player high score. The top bar shows both players' scores, lengths, same-color combo progress, color sequences, and the round score.
- Mixed-color chains track each player's own eaten colors, and the magic they fire targets the opponent too; a rainbow turns every bean gold for whoever eats them first.
- Hazard beans still appear (Normal pacing, driven by the higher of the two scores): effects hit only the worm that eats them, a bomb that catches a worm's head loses that worm the round, and bombs can blast open your opponent's shed-skin walls.

In versus, magic targets your opponent:

| Color     | Versus effect                                                               |
| --------- | --------------------------------------------------------------------------- |
| 🔴 Red    | Speeds up only you to grab beans; the score multiplier is yours alone       |
| 🟠 Orange | A laser that hits the opponent cuts its body; the severed tail becomes gold |
| 🟢 Green  | Turns the opponent's shed skin back into beans                              |
| 🔵 Blue   | The rain bonus applies only to the caster                                   |
| 🟣 Purple | Halves the opponent's length                                                |

## Differences from the Original

The remake keeps the core 1999 gameplay intact, with some extensions and modern touches:

- **3D rendering** — The original was 2D pixel art; this version is rewritten in Godot 4 as a top-down 3D world (reflective metallic gold beans, pond ripples, weather effects, etc.).
- **🔴 Red speed boost, enhanced** — Original: speed up + 5 bonus per bean. This version: 15-second speed boost, and re-triggering during the boost doubles the multiplier (×2 → ×4 → ×8 …), rewarding combos.
- **🟠 Orange holy light** — Original used an "aura" that radiated outward to convert nearby objects into gold beans. This version uses a directed laser fired from the worm's head along the current direction; both beans and shed skin segments hit by the beam convert into gold beans (matches the original where any nearby object — including sloughed-off skin — could be transmuted; the +30 gold-bean reward is preserved).
- **🟢 Green vitality** — Old shed skins turn back into edible beans (with a new random color), so old skins don't just clutter the field.
- **🔵 Blue rain** — Screen enters a heavy-rain mode; all beans grant +10 bonus during it.
- **🟣 Purple shrink** — Length is halved (rounded up); use it to save yourself.
- **🌈 Mixed-color chains + recipe book** — The original only had five-of-a-kind combos. This version adds color-order recipes (Rainbow / Duet / Three + Two) that reward planning a route, and a recipe book in the pause menu that records the ones you've discovered.
- **🌧️ Rain of beans** — Replaces the original "delete a random bean every 60s" rule. Starting 60–120s in, 0–3 beans drop from the sky at random times (at most once every 60s), complete with splash ripples.
- **🐍 Molting** — Every 20 beans you molt; shed skin stays on the map permanently and kills you on contact (same as the original). The orange holy light/laser can convert shed into gold beans, and the green vitality magic can convert up to 5 random shed segments back into normal beans (both match the original).
- **🐸 Pond creatures** — New fish, dragonflies, frogs, and turtles visit at random intervals of play time (they freeze while paused). Fish move beans, frogs steal them, and dragonfly beans pay a bonus; only turtles are lethal, and their entry is always telegraphed.
- **⚠️ Hazard beans** — New poison, ice, bomb, and reverse beans appear more often as your score rises and last only a few seconds; bombs are dangerous but also clear shed skin, and their blast radius is drawn on the ground from the start.
- **🎵 Audio / music** — Fully rebuilt with Godot's audio system and played through the Web Audio API in browsers.
- **🎮 Multi-input** — Keyboard / mouse / touch swipe / Xbox & PlayStation gamepads all supported, with automatic detection and matching on-screen prompts.

## Credits

- Original game (C++/DirectX): Fan Yipeng
- Original source archive: <https://github.com/StellaJiangChina/daidaiworm>
- Preserved in this repo under [`legacy/`](legacy/) as a tribute.

## Local Development

The canonical implementation requires Godot 4.7 or newer. Import `godot/project.godot` and press **F5** to run it.

Export the browser build:

```sh
mkdir -p dist
godot --headless --path godot --export-release Web "$PWD/dist/index.html"
```

Web builds must be served over HTTP. For example, use Python:

```sh
python -m http.server 8080 --directory dist
```

## Build & Test

```sh
godot --headless --path godot --script res://tests/rules_test.gd
godot --headless --path godot --script res://tests/gameplay_test.gd
godot --headless --path godot --script res://tests/integration_test.gd
godot --headless --path godot --script res://tests/creatures_test.gd
godot --headless --path godot --script res://tests/regression_test.gd
godot --headless --path godot --script res://tests/progression_test.gd
godot --headless --path godot --script res://tests/performance_test.gd
godot --headless --path godot --quit-after 120
```

Godot is the repository's only runtime implementation; `legacy/` preserves the original 1999 source archive. [`.github/workflows/deploy.yml`](.github/workflows/deploy.yml) publishes the WebAssembly build to GitHub Pages, PR previews, and itch.io.
