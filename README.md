# Sometime Between 11 and 3

A 2.5D delivery game, built in **Godot 4.7.2**. You are a courier in a small
grid city: pick up parcels, deliver them before the day runs out, and spend the
takings on your next set of wheels.

> Playable in the browser: run `python3 build/web/serve.py` and open
> <http://localhost:8080> (or use the live preview).

## What's in this first build

- **Main menu** — a live 3D city diorama, Play / Your Ride / How to Play /
  Settings, city-size picker (Compact / Downtown / Sprawl) and an optional
  delivery clock.
- **2.5D city** — grid streets (originally a simple grid, still is), blocks of
  buildings at varied heights, parks, low traffic, an orthographic-ish camera
  that looks down the streets.
- **Progression** — On Foot → Bicycle → Car → Drone → Semi. The bicycle is
  included; every delivery pays out, and the car, drone and semi unlock
  automatically as the money comes in (`Tab` cycles rides you own).
- **Silhouette behind buildings** — when a building stands between the camera
  and the courier, the block frosts over to pale paper and the courier flips to
  a flat ink silhouette on top, so you never lose track of yourself. The
  camera rig already exposes `instant_silhouette` / `fade_time`, so the
  *timed* silhouette is a switch away — it is instant for now, per the brief.
- **HUD** — cash, delivery count, current ride, optional 11:00–15:00 clock,
  live minimap, objective line and toasts.

## Running it

Needs Godot 4.7.2 (a stable Linux build lives in the project's Drive folder;
locally it is dropped at `tools/godot`, which is git-ignored).

```bash
tools/godot --path .            # play
tools/godot --path . -e         # open the editor
```

Headless tests (they generate the city, drive the courier into a wall, run a
delivery, build all five vehicles and exercise the silhouette):

```bash
tools/godot --headless --path . --script res://tests/run_tests.gd
```

## Project layout

```
scenes/            main_menu, game, run_summary
scripts/
  game_state.gd    autoload: progression, save/load, settings
  game/            game loop, player (5 tiers), camera rig + silhouettes
  world/           procedural city, traffic, environment
  ui/              theme, main menu, HUD, summary
  audio/           SFX synthesized at runtime (no audio files needed)
tests/             headless functional tests + scene data export
tools/preview/     offline preview renders (see docs/preview)
docs/preview/      rendered preview images
```

## Controls

| Input | Action |
| --- | --- |
| WASD / arrows | drive |
| Shift | turbo (car, drone, semi) |
| Tab | cycle rides |
| Mouse wheel | zoom |
| Esc | pause |

## Notes / next steps

- The silhouette effect currently treats *anything in front of the courier* as
  cover, which is the right 2.5D feel and needs no shaders.
- The city is generated from a seed in `City.generate()`; change the seed for
  a new layout, or move `pickup_spot` / `dropoff_spot` to re-route the job.
- Preview images under `docs/preview/` are rendered by
  `tools/preview/render.js` from scene data exported by Godot; they are
  documentation, not screenshots from the engine.
