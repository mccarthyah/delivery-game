# Sometime Between 11 and 3

A 2.5D delivery game, built in **Godot 4.7.2**. You are a courier in a small
grid city: pick up parcels, deliver them before the day runs out, and spend the
takings on your next set of wheels.

> **Play in the browser:** <https://mccarthyah.github.io/delivery-game/>
>
> Or run it locally: `tools/build_web.sh && python3 build/web/serve.py`, then
> open <http://localhost:8080>.

## Current build

- **Responsive menus** with sharp MSDF text, larger touch targets, stacked portrait
  layouts, scrolling panels, and desktop layouts that adapt to short screens.
  Pause and shift summaries use the same accessible sizing.
- **Detailed low-poly city** with individual window panes, warm shop windows,
  striped awnings, glazed entrances, rooftop equipment, crosswalks and street lamps.
- **Five rides**: on foot, bicycle, car, drone and semi. The bicycle has proper
  wheels and a frame; powered rides have headlights, roof details and livery.
  Drones fly over buildings and traffic; returning to a ground vehicle lands
  safely at a street crossing.
- **Delivery routes** change after each job. Reachable street crossings keep all
  vehicles useful, and pay reflects distance plus a capped experience bonus.
- **Three city sizes**: Compact, Downtown and Sprawl are configured before any
  geometry is generated. Physical traffic follows that same grid and pauses
  with the courier. Losing application focus pauses gameplay.
- **Free play or timed shifts**: the 11:00–15:00 working day takes 5, 10 or 15
  real minutes, selected in Settings. Default is 10 minutes with the clock off.
- **Progression and statistics**: deliveries pay for automatic vehicle unlocks.
  Shift earnings, shift deliveries and best shift are tracked separately from
  the persistent wallet and lifetime delivery count.
- **Silhouettes and HUD**: buildings frost over when they hide the courier;
  the courier keeps a readable outline in the open. HUD text and controls adapt
  to phone screens, including portrait layouts.

## Controls revision

The default point-to-steer model now preserves analogue stick travel: small movements creep,
full travel cruises. Bikes, cars and semis have separate turning rates; walking and the drone
remain free-moving. Vehicles slow for sharp corners, and cars/semis reverse at parking speed
when you point behind them after stopping. Cruise speeds are calmer than the earlier build.

On touchscreens, a smaller 112–156-point stick sits at the left. Labelled **BRAKE** and **BOOST**
buttons sit at the right, with **Ride** and **Pause** in the header. Sizes account for screen density.
Keyboard **Space** and controller **B/Circle** brake; **Shift** and **A/Cross** boost.

Pause offers **Point to steer** and **Direct movement** so both can be compared on the same route.
The preference also appears under Controls and survives a restart. Automated checks cover
partial-stick speeds, bounded turns, reverse, braking and Retina-sized touch targets. A playtest
still decides which handling feels right. The control pass passes 208 functional and 110 development
checks, plus the eight-size layout sweep and focused small-phone/landscape overlap checks.

## Development update

- Standard, express, fragile and freight jobs alternate after an introductory standard delivery.
  Express tips reward timely delivery; fragile tips reward avoiding hard impacts. Late or damaged
  parcels still earn their base pay. Select your ride before collecting: it stays assigned until delivery.
- Each ride has separate braking and acceleration. The bicycle specialises in fragile parcels,
  the car in standard routes, the drone in express, and the semi in freight. The drone trades its
  former universal payout advantage for a specific job bonus.
- Traffic uses local neighbour sensing, timed crossroads with visible signals, intersection
  reservations, queues and a blocked-lane recovery. Pausing freezes its simulation clock.
- New days roll a city seed. Set a positive seed in Settings to replay it; the pause panel shows
  the active seed. Old Town, Market Quarter and Depot District have colour accents and landmarks.
- The minimap highlights the current route. Objective text shows the job type, payout, district
  and tip status. Pickups, payouts and hard impacts have brief visual feedback.
- Controller defaults: left stick/D-pad moves, A/Cross boosts, X/Square switches rides, shoulders
  zoom and Start pauses. Controls supports saved keyboard/button remapping, conflict detection,
  stick deadzone and toggle turbo. Escape and controller menu buttons stay available.
- Settings includes reduced camera motion and adjustable shake. Modal focus stays inside the
  panel and returns to its opener. Resetting progression asks for confirmation.
- Saves use a temporary write, last-good backup, version stamp and legacy migration. A corrupt
  primary falls back to backup; a newer save version is protected from older builds.
- Vehicle and job definitions live in `data/vehicles/` and `data/jobs/` as editable Godot Resources.

Run all automated checks with a matching Godot executable:

```bash
python tools/verify.py --godot /path/to/godot
```

The runner uses isolated player data, enforces timeouts, catches engine errors even when the
engine exits zero, and compares a 200-seed/4,000-route sweep across two separate processes.
`tests/profile_game.gd` supplies a repeatable Sprawl CPU benchmark. It does not measure mobile GPU performance.

Validation after the 2026-12-09 refresh: 208 functional checks and 96 development checks pass. The 200-seed,
4,000-route sweep passes in two processes with matching digests. Rendered layout checks pass
at eight sizes from 320x568 through 2560x1080 and 1080x2340. The web release exports and its
packed menu/game scenes start without script errors. Physical iOS devices and controllers still
need a playtest; the screenshots here were rendered using Windows ANGLE software graphics.

On this Windows host, the headless Sprawl/seed-11 benchmark with 10 cars measured median traffic
work of 82.526 microseconds/tick before and 49.873 after (about 40% less). Each figure is the
median across three runs, each containing five 1,800-tick samples. This measures CPU simulation,
not browser or device frame rate.


## Verification and actual engine screenshots

The functional suite redirects save writes into a test-only file, preserves
player progression, and checks city sizes, varied routes, payout persistence,
shift timing, statistics, collision layers, traffic pause and touch input.

To capture and check phone, tablet and desktop layouts with the graphical
Compatibility renderer:

```bash
tools/godot --path . --rendering-method gl_compatibility \
  --script res://tests/capture_layouts.gd
```

These captures are written to `docs/preview/`: `menu_390x844.png`,
`menu_320x568.png`, `menu_844x390.png`, `menu_768x1024.png`,
`menu_1440x900.png`, the portrait modal/pause/summary images, and gameplay
screenshots. Unlike the older offline previews, these come directly from Godot.

## Publishing (GitHub Pages)

`.github/workflows/pages.yml` runs on every push to `main` (and to the Arena
working branch): it installs Godot 4.7.2, downloads the official web export
templates, runs the headless tests, exports `HTML5`, and deploys the result to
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
| Shift | boost (car, drone, semi) |
| Space | brake |
| Tab | cycle rides |
| Mouse wheel | zoom |
| Esc | pause |

### On a phone or tablet

The pads appear on their own on a touchscreen (and can be forced on or off
under **Settings → Touch controls**), so the game is playable in a mobile
browser with no keyboard:

| Touch | Action |
| --- | --- |
| Stick (left) | steer; slide from the centre, with a small deadzone |
| **BRAKE / BOOST** (bottom right) | hold to brake or boost |
| Ride button (header) | cycle rides |
| Pause button (header) | pause / resume |
| Pinch with two fingers | zoom (fingers on the pads are ignored) |

Look points the pads handle:

- the pads are drawn by the game (`scripts/ui/touch_controls.gd`), not by the
  web page, so they scale with the canvas and work in any browser;
- the left pad defaults to an analogue stick. The existing D-pad alternative remains available
  to developers through `touch.input_mode = "dpad"`;
- the pad is sized from the *window*, not the canvas. A 390x844 phone gets a
  1600x3462 stretch canvas, so a size fixed in canvas units drew a quarter-size
  control; it now measures the real screen (112–156-point stick, 64-point pedals and 48-point
  header actions, with display-density correction). If a release ever gets lost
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
- The city is generated from a seed in `City.generate()`; `City.next_route()`
  updates both stops and their world markers between jobs.
- Older `city_overview`, `silhouette`, `transport_tiers` and `touch_controls`
  images are offline documentation renders. The new layout captures are actual
  engine screenshots; regenerate them after visual changes.
