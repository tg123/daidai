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
- Space — Pause
- Enter — Restart
- Mobile: swipe to steer freely through 360°; pause is always available, with mute and language controls shown while paused
- Gamepad: left stick steers freely through 360°, D-pad supports eight directions; A pause/start; B restart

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

### 📅 Daily Challenge

Press **📅 Daily Challenge** (keyboard Q / gamepad L3) on the start or game-over screen. The run is seeded with your local date (e.g. `20261204`), so everyone gets the same starting bean layout and sky-drop timings that day, plus one rule modifier picked from the date. To keep scores comparable, daily runs always have 1 life and no 1UP mushrooms, whatever mode is selected:

| Modifier | Effect |
| -------- | ------ |
| 🔴🔵 Duo | Only red and blue beans |
| 📏 Long | Start at length 30 (molting also returns you to 30) |
| 🌧️ Rain all game | Every bean scores the rain bonus (+10) |
| 🐍 Fast molt | Molt every 10 beans |
| 🚫🟣 No purple | No purple beans — no halving to save yourself |

Your best score per day and your consecutive-day streak are tracked locally (no online leaderboard). Game over produces a copyable share line such as `DaiDai Worm 12/04 daily: 380 pts 🔴🔴🟠🟢` (the emoji are the magics you triggered, in order); **📋 Copy result** (keyboard C / gamepad R3) puts it on the clipboard. Press **🐛 Classic** to return to the normal game.

### 🏆 Achievements

20 local achievements cover onboarding (first molt, first magic), skill (stack red to ×8, convert 10+ objects with one laser, turn 5 skins back into beans with one green magic, halve with purple while your heart is racing, eat a sky-dropped bean within 1s of landing, score 200 without any magic, …) and collection (trigger all five magics, eat 1000 beans in total, a 7-day daily streak), plus one secret. A toast pops up on unlock, and **🏆 Achievements** (keyboard E / gamepad RB) on the start/pause/game-over screen opens the achievements wall with progress. IDs are stable strings so they can later map onto Google Play Games / Xbox / Microsoft Store achievements. Achievements are suspended while the god-mode cheat is active, and score/length/survival goals do not count in Daidai Mode (unlimited lives).

Daily records and achievement progress are stored next to the high score in `user://settings.cfg`.

## Differences from the Original

The remake keeps the core 1999 gameplay intact, with some extensions and modern touches:

- **3D rendering** — The original was 2D pixel art; this version is rewritten in Godot 4 as a top-down 3D world (reflective metallic gold beans, pond ripples, weather effects, etc.).
- **🔴 Red speed boost, enhanced** — Original: speed up + 5 bonus per bean. This version: 15-second speed boost, and re-triggering during the boost doubles the multiplier (×2 → ×4 → ×8 …), rewarding combos.
- **🟠 Orange holy light** — Original used an "aura" that radiated outward to convert nearby objects into gold beans. This version uses a directed laser fired from the worm's head along the current direction; both beans and shed skin segments hit by the beam convert into gold beans (matches the original where any nearby object — including sloughed-off skin — could be transmuted; the +30 gold-bean reward is preserved).
- **🟢 Green vitality** — Old shed skins turn back into edible beans (with a new random color), so old skins don't just clutter the field.
- **🔵 Blue rain** — Screen enters a heavy-rain mode; all beans grant +10 bonus during it.
- **🟣 Purple shrink** — Length is halved (rounded up); use it to save yourself.
- **🌧️ Rain of beans** — Replaces the original "delete a random bean every 60s" rule. Starting 60–120s in, 0–3 beans drop from the sky at random times (at most once every 60s), complete with splash ripples.
- **🐍 Molting** — Every 20 beans you molt; shed skin stays on the map permanently and kills you on contact (same as the original). The orange holy light/laser can convert shed into gold beans, and the green vitality magic can convert up to 5 random shed segments back into normal beans (both match the original).
- **🎵 Audio / music** — Fully rebuilt with Godot's audio system and played through the Web Audio API in browsers.
- **🎮 Multi-input** — Keyboard / touch swipe / Xbox & PlayStation gamepads all supported, with automatic detection and matching on-screen prompts.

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
godot --headless --path godot --script res://tests/regression_test.gd
godot --headless --path godot --script res://tests/progression_test.gd
godot --headless --path godot --script res://tests/performance_test.gd
godot --headless --path godot --quit-after 120
```

Godot is the repository's only runtime implementation; `legacy/` preserves the original 1999 source archive. [`.github/workflows/deploy.yml`](.github/workflows/deploy.yml) publishes the WebAssembly build to GitHub Pages, PR previews, and itch.io.
