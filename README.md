# Sometime Between 11 and 3

A 2.5D delivery game, built in **Godot 4.7.2**. You are a courier in a small
grid city: pick up parcels, deliver them before the day runs out, and spend the
takings on your next set of wheels.

> **Play in the browser:** <https://mccarthyah.github.io/delivery-game/>
>
> Or run it locally: `tools/build_web.sh && python3 build/web/serve.py`, then
> open <http://localhost:8080>.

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

## Publishing (GitHub Pages)

`.github/workflows/pages.yml` runs on every push to `main` (and to the Arena
working branch): it installs Godot 4.7.2, downloads the official web export
templates, runs the headless tests, exports `Web`, and deploys the result to
GitHub Pages at <https://mccarthyah.github.io/delivery-game/>.

The page uses the branded shell in `web/index.html` (set as
`html/custom_html_shell` in `export_presets.cfg`). Threads are off, so no
COOP/COEP headers are required and any static host will do.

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

The web export runs on the **Compatibility** renderer (WebGL2); the project
also tests green under it locally:

```bash
tools/godot --headless --path . --rendering-method gl_compatibility \
  --script res://tests/run_tests.gd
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

### On a phone or tablet

The pads appear on their own on a touchscreen (and can be forced on or off
under **Settings → Touch controls**), so the game is playable in a mobile
browser with no keyboard:

| Touch | Action |
| --- | --- |
| D-pad (left) | drive; press a cell or slide a thumb across it for diagonals |
| **TURBO** (right, lowest) | hold to boost |
| Bike button | cycle rides |
| Pause button | pause / resume |
| Pinch with two fingers | zoom (fingers on the pads are ignored) |

Look points the pads handle:

- the pads are drawn by the game (`scripts/ui/touch_controls.gd`), not by the
  web page, so they scale with the canvas and work in any browser;
- the left pad is a **D-pad**, not a thumb stick: on a phone a definite press
  with no travel is easier to control than an analogue stick you have to find
  the centre of. Four separate boxes in a cross (85 CSS px each on a 390-wide
  phone, with a 14 px gutter so they never read as one block), and sliding the
  thumb retargets without lifting. A thumb that lands between two buttons takes
  the nearest, so it never goes dead. Set `touch.input_mode = "stick"` on the
  layer for the analogue version (it suits a tablet or a mouse);
- the pad is sized from the *window*, not the canvas. A 390x844 phone gets a
  1600x3462 stretch canvas, so a size fixed in canvas units drew a quarter-size
  control; it now measures the real screen (182px pad, 64px buttons on a
  phone - well clear of the 48px accessibility floor). If a release ever gets lost
  (window blur, app switch, a swallowed `touchcancel`) the pad releases itself
  rather than pinning the courier in motion;
- the HUD lifts its bottom line and stacks the minimap above the cluster so
  nothing sits under a thumb;
- the camera keeps a minimum *horizontal* view (62 world units, about three
  road cells), so a portrait phone is not squeezed into a two-cell slot;
- the camera does **not** clamp its focus inside the map: it keeps the courier
  centred even at the city edge. Clamping used to park the courier off to one
  side of a screen full of empty grass;
- the camera centres the courier itself, not the ground at its feet, so the
  playfield is symmetric at every aspect ratio;
- the playfield slab is the city's own rectangle, not a square, **and the city
  is generated from that same rectangle**. These used to disagree: the street
  grid counted down from the origin while `bounds()` claimed to be centred on
  it, so the ground sat 56 units right and 49 units south of the streets it was
  supposed to underline. Tests now assert buildings, playfield and spawn all lie
  inside `bounds()`;
- a ground plane runs ~10 screens past the city, so the world never ends in sky;
- the camera follows tightly enough that the courier stays put on screen (it
  lags by ~7% of the screen height at full bike speed, not 15%);
- Godot's `emulate_mouse_from_touch` echo is filtered, so one tap is one tap.

![Touch controls over the city](docs/preview/touch_controls.png)

## Notes / next steps

- The silhouette effect currently treats *anything in front of the courier* as
  cover, which is the right 2.5D feel and needs no shaders.
- The city is generated from a seed in `City.generate()`; change the seed for
  a new layout, or move `pickup_spot` / `dropoff_spot` to re-route the job.
- Preview images under `docs/preview/` are rendered by
  `tools/preview/render.js` from scene data exported by Godot; they are
  documentation, not screenshots from the engine.
