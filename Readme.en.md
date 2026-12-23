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
- Gamepad: left stick steers freely through 360°, D-pad supports eight directions; A pause/start; B restart; Select / View switch 1P / 2P; LB claims the gamepad on versus menus and toggles the ghost on daily menus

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

#### 👑 The Catfish King (boss)

About every 3 minutes of single-player play (game time — it freezes while paused) a crowned Catfish King visits the pond, giving each run a climax:

- **Telegraphed arrival**: a growing underwater shadow and an orange warning ring mark the landing spot for about 3 seconds. It only picks spots well away from the worm with room to spit a row of beans, and it hovers and waits while the worm is near the shadow or heading straight at it, so it never lands on you.
- **Bean-swallowing waves**: when it lands, and every few seconds after (it rears up and shows the wave ring first as a warning), it raises a wave that swallows the beans around it (they are replaced elsewhere) and spits a row of 5 same-color beans pointing straight at itself. Row colors cycle 🟠 → 🔵 → 🟠 → 🔴, and each color is a different attack. Uneaten beans from the last row wash back with the next wave, so the pond never floods.
- **It swims**: between waves it swims to a new spot 4-8 cells away (its path avoids the worm, and it stops while the worm is in the way), then rears up there and spits a fresh row. The laser hits it mid-swim too, and bumping it still costs a life.
- **Three ways to attack**: the 5 orange lights above its head are its HP; empty them and it flees, dropping 10 gold beans (+30 each).
  - 🟠 **Laser**: eat the orange row toward it and the five-of-a-kind Holy Laser fires right at it for 1 damage (half-range duet / three-plus-two lasers count too; a laser that strikes it is used up).
  - 💥 **Critical hit**: a laser that lands while it rears up (belly exposed) or while it is stunned deals 2 damage and cancels that wave. The HP lights pulse when a crit is possible.
  - 🔵 **Lightning**: eat the blue row to make it rain; lightning strikes the Catfish King wherever it is for 1 damage and stuns it for 4 s (no swimming, no waves, stay timer paused). Follow up with a laser crit!
  - 🔴 **Ram**: eat the red row to boost; while boosted, ramming it costs no life and deals 1 damage instead. It reels for 1 s and the worm passes through.
- **Bumping it costs a life**: once landed it is a lethal obstacle like the turtle (on your last life the game ends); the shadow and the departing catfish are harmless.
- **Its waves hurt**: before each wave it rears up for about 1.2 s over a **red wave ring**; if the worm's head is still inside when the wave crashes, you lose a life (the landing splash is harmless). It never swims to a spot where the ring would already cover the head.
- **It gets angrier**: each point of damage shortens the time between waves by about 15% and makes it swim faster, so each row gives you less time.
- **No penalty for missing**: if its stay runs out it simply swims off (its HP lights blink for the last few seconds) — no points or lives lost.

| Mode | First visit | Stay | Wave every | Wave radius |
| ---- | ----------- | ---- | ---------- | ----------- |
| 💤 Daidai | ~2 min | 90 s | 11 s | 3 cells |
| ❤️ Normal | ~3 min | 60 s | 9 s | 3.5 cells |
| 💀 Hard | ~2.5 min | 45 s | 7 s | 4 cells |

It returns about 3 minutes after each visit (about 2.5 minutes in Hard). The daily challenge always uses Normal difficulty with timing and spots from the day's own seeded stream so scores stay comparable; it skips Duo days, which have no orange beans. The Catfish King never appears in two-player versus.

### 🎴 Shed Upgrades (pick 1 of 3)

Every time you shed, the game stops and deals 3 random upgrade cards. Pick one and it lasts for the rest of the run, so every run grows a different build:

| Card | Effect | Max level |
| ---- | ------ | --------- |
| 🧲 Magnet | Pulls in beans beside your path; reaches further each level | 2 |
| 🛡️ Hard shell (rare) | Shrugs off one crash (shed skin, your own body, a turtle, the Catfish King and its waves, or a bomb blast); regrows after every shed | 1 |
| 🔥 Afterburner | 🔴 Boost lasts 5s longer | 3 |
| 🌧️ Monsoon | 🔵 Rain drops 2 more waves of beans | 2 |
| 💫 Long laser | 🟠 The holy laser flies 50% farther | 2 |
| 🌿 Green thumb | 🟢 Regrowth turns 3 more skins into beans | 2 |
| 🍯 Sweet tooth | +2 base points per bean (before boost multipliers) | 3 |
| 🐸 Slippery beans | Frog tongues slip off, so frogs can't snatch your beans | 1 |
| 🪰 Dragonfly lure | Dragonflies visit much more often (×0.55 wait per level) | 2 |
| 🐌 Steady pace | Shedding no longer speeds you up | 1 |
| ✨ Quick magic (rare) | Same-color magic needs only 4 in a row | 1 |

Picking a card again levels it up (★ shows the level) until it is maxed and leaves the pool; rare cards show up less often. Choose with ←/→ (or A/D) and Enter, or press 1/2/3; on a gamepad use the D-pad or left stick and A; with a mouse or touch screen just tap a card. If nothing is picked within 10 seconds the highlighted card (the middle one by default) is taken; Space still pauses, which also pauses the countdown. Owned upgrades are listed in the bottom-left corner (🛡️💤 means the shell is regrowing).

- Daidai Mode has unlimited lives, so it never offers the shell; Normal and Hard share the same pool (in Hard the shell is your only second chance).
- In the daily challenge the cards come from the date seed: the same picks always see the same cards, so scores stay comparable.
- Two-player versus has no shed upgrades.

### ⚠️ Hazard Beans

Once your score climbs, a few hazard beans start popping up. They are not colors: they never count as eaten beans and never feed same-color combos or mixed-color recipes. Each lasts only a few seconds and blinks faster and faster before it vanishes; a dark disc underneath sets them apart from normal beans.

| Hazard        | Effect                                                                                                                                                         |
| ------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| ⚫ Poison     | Instantly grow 3 segments and lose all same-color and color-sequence progress                                                                                  |
| 🧊 Ice        | Slowed for 5s (an ice ring circles your head); an active red boost and its multiplier are frozen off. Red magic or molting thaws the ice early             |
| 🔄 Reverse    | Controls flip for 3s — keys, stick, swipe and mouse alike (the mouse pushes the worm away from the cursor). Holding your current direction never U-turns you into yourself; a pink ring spins above your head |
| 💣 Bomb       | Its red blast radius is drawn on the ground from the moment it appears; it explodes after 6s (counting down for the last 3). The blast clears all shed skin inside the ring, and a worm head inside counts as a crash (one life; 10 seconds in Time Attack; the hard shell absorbs it). Eat it first to defuse it for +10 |

They come more often as your score rises:

| Mode   | First hazards at | Gap between hazards (shrinks with score) | Max at once |
| ------ | ---------------- | ---------------------------------------- | ----------- |
| Daidai | 150 pts          | 28s → 16s                                | 1           |
| Normal | 100 pts          | 22s → 10s                                | 2           |
| Hard   | 50 pts           | 16s → 7s                                 | 3           |

Poison and ice beans come first, bombs join 60 points later and reverse beans 250 points later (late game). Hazards never appear right next to the worm's head (bombs keep an even wider berth), and pond creatures leave them alone: frogs don't snatch them, fish don't bump them or push beans onto them. Time Attack always uses Normal pacing. The daily challenge draws its hazards from the day's own seeded stream on play time (Normal pacing), so the day's hazard rolls are the same for everyone; like normal beans, a hazard skips cells that are already taken, so exactly where they land still depends on your route.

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

**👻 Ghost replay**: every daily run is recorded. When you play the same day's challenge again, a translucent pale-cyan ghost worm replays your best run of the day on the same game clock, so you race against yourself. The ghost is playback only: it never eats beans, collides, scores or disturbs the pond creatures, so it cannot change your run. The top-left pace line shows the ghost's live score and length and how far ahead or behind you are (green ahead, red behind); when the ghost's run ends it sinks and fades out where it died, and the pace line then compares against its final score. Beating it adds the margin to the game-over message and unlocks the "Ghostbuster" achievement. **👻 Ghost: On / Off** (keyboard G / gamepad LB) on the daily menus hides the ghost (it is still recorded). Only today's best run is kept (a run-length-encoded path, usually a few KB) and it is discarded once the date changes; if the pond grid differs (a different window size), only the pace line is shown. Classic and versus have no ghost.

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
- Versus and Time Attack have no missions, and the god-mode cheat pauses mission progress.

### ⏱️ Time Attack

Press **⏱️ Time Attack** (keyboard T / gamepad LT; on Android builds with the Google Play Games leaderboard, LT stays with the leaderboard) on the start or game-over screen: score as much as you can in 2 minutes — a good fit for a quick session on your phone.

- The countdown (⏳) sits in the top bar and stops while paused or when the window loses focus; in the last 10 seconds it turns red and pulses with a tick every second.
- ⏰ **Clock beans** appear about 8 seconds in and then every 12–18 seconds (at most one at a time; each lasts 10 seconds and blinks for its last 3). Eating one adds +5 seconds but scores nothing and does not grow the worm, so you decide whether the detour is worth it.
- Time Attack has no lives: whatever difficulty is selected, crashing into your body, shed skin, a turtle or the Catfish King (or getting caught in its wave or a bomb blast) never ends the run, it costs 10 seconds instead (followed by the usual 2 seconds of invincibility); a crash with less than 10 seconds left ends it. There are no 1UP mushrooms or per-run missions, and the difficulty picker is hidden.
- When time runs out your score earns a rank: **S** ≥ 2000, **A** ≥ 1200, **B** ≥ 600, otherwise **C** (a simple greedy nearest-bean bot mostly lands in A; S takes deliberate chains, rainbow gold and clock beans).
- Time Attack keeps its own high score (`hi_score_timed`) apart from classic and the difficulty modes, and the game-over screen offers a copyable result such as `DaiDai Worm ⏱️ Time Attack: 1350 pts · Rank A`.
- Time Attack is single-player only and excludes the daily challenge and versus (picking one leaves the other). Press **🐛 Classic** to return to the normal game.

### 🏆 Achievements

33 local achievements cover onboarding (first molt, first magic, first mixed-color chain), skill (stack red to ×8, convert 10+ objects with one laser, turn 5 skins back into beans with one green magic, halve with purple while your heart is racing, eat a sky-dropped bean within 1s of landing, score 200 without any magic or chain, 500 in Hard mode, an S rank in Time Attack, 5 clock beans in one Time Attack run, …), the pond (eat a bean a dragonfly is perched on, scare off a frog, collect a 1UP mushroom, drive off the Catfish King, drive it off 3 times in total) and collection (trigger all five magics, a rainbow chain, discover 10 recipes, eat 1000 beans in total, a 7-day daily streak, complete all three missions in one run, beat your daily ghost), plus one secret. A toast pops up on unlock, and **🏆 Achievements** (keyboard E / gamepad R3) on the start/pause/game-over screen opens the achievements wall with progress. IDs are stable strings so they can later map onto Google Play Games / Xbox / Microsoft Store achievements. Achievements are suspended while the god-mode cheat is active, and score/length/survival goals do not count in Daidai Mode (unlimited lives).

Daily records, the Time Attack high score and achievement progress are stored next to the high score in `user://settings.cfg`.

### 🆚 Two-Player Versus

Desktop and console (keyboard, gamepad or mouse) support same-screen two-player versus. Press Tab on the start, pause, or game-over screen (the Select / View button on a gamepad, or the 1P / 2P button on the right) to switch; phones and other small screens (720 px wide or less, or under 480 px tall) and touch devices are single-player only, and shrinking the window to that size returns to single-player. Lives, 1UP mushrooms, difficulty modes, pond creatures, the Catfish King, the daily challenge, per-run missions, Time Attack and achievements are single-player only: in versus every crash loses the round, and the 2P screens hide the daily challenge, Time Attack and achievements buttons (Q / T / E and gamepad L3 / LT / R3 do nothing in versus) so nothing there drops you back to single-player.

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
- **🎴 Shed upgrades** — New: every molt offers a pick of 3 upgrade cards, so each run builds a different combination.
- **🐸 Pond creatures** — New fish, dragonflies, frogs, and turtles visit at random intervals of play time (they freeze while paused). Fish move beans, frogs steal them, and dragonfly beans pay a bonus; only turtles are lethal, and their entry is always telegraphed.
- **👑 Catfish King boss** — A new boss visits about every 3 minutes: its waves swallow beans and spit out a row of beans; the rows cycle orange, blue and red for three attacks (laser with belly crits, stunning lightning, boosted ram), and 5 damage drives it off for a pile of gold beans.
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
godot --headless --path godot --script res://tests/catfish_test.gd
godot --headless --path godot --script res://tests/regression_test.gd
godot --headless --path godot --script res://tests/progression_test.gd
godot --headless --path godot --script res://tests/upgrades_test.gd
godot --headless --path godot --script res://tests/timed_test.gd
godot --headless --path godot --script res://tests/performance_test.gd
godot --headless --path godot --quit-after 120
```

Godot is the repository's only runtime implementation; `legacy/` preserves the original 1999 source archive. [`.github/workflows/deploy.yml`](.github/workflows/deploy.yml) publishes the WebAssembly build to GitHub Pages, PR previews, and itch.io.
