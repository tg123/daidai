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
- Tab — Switch between single-player and two-player versus on the start / pause / game-over screen
- Mobile: swipe to steer freely through 360°; pause is always available, with mute and language controls shown while paused
- Gamepad: left stick steers freely through 360°, D-pad supports eight directions; A pause/start; B restart; RB switch 1P / 2P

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

### 🆚 Two-Player Versus

Desktop and console (keyboard or gamepad) support same-screen two-player versus. Press Tab on the start, pause, or game-over screen (RB on a gamepad, or the 1P / 2P button on the right) to switch; mobile / touch stays single-player. Lives, 1UP mushrooms and difficulty modes are single-player only; in versus every crash loses the round.

- Controls: P1 uses WASD, P2 uses the arrow keys; with gamepads, the first pad controls P1 and the second controls P2. P2 is the pink worm.
- Best of 3 rounds: hitting the opponent's body or the opponent's shed skin loses the round. In a head-on collision the longer worm wins; equal lengths knock each other out (a draw).
- Shed skin still stays in the pond as a wall (your own skin kills you too), so you can use it to trap your opponent; each player's skin has its own color.
- Scores add up over the whole match and never touch the single-player high score. The top bar shows both players' scores, lengths, same-color combo progress, and the round score.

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
godot --headless --path godot --script res://tests/performance_test.gd
godot --headless --path godot --quit-after 120
```

Godot is the repository's only runtime implementation; `legacy/` preserves the original 1999 source archive. [`.github/workflows/deploy.yml`](.github/workflows/deploy.yml) publishes the WebAssembly build to GitHub Pages, PR previews, and itch.io.
