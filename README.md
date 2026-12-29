# RUSHWING — FPV drone game (Godot 4: desktop, mobile, browser)

A self-contained FPV quadcopter prototype built specifically for **Godot 4 WebGL2**
on **desktop and mobile browsers**. All geometry and audio are generated locally,
so the exported web build is small and loads fast.

## Why this setup

- **Compatibility renderer (`gl_compatibility`) / WebGL2** — the only 3D rendering
  method Godot 4 supports on the web (no Forward+, Mobile renderer, or WebGPU).
- **Single-threaded Web export** (`variant/thread_support=false`) — no
  `SharedArrayBuffer`, no COOP/COEP headers required, works on iOS/Safari and
  itch.io-style hosts.
- **GDScript only** — Godot 4 C# cannot export to Web.
- **Web Audio "Sample" mode** (`audio/general/default_playback_type.web=0`) —
  low-latency motor sound without audio effects (no reverb/doppler/effects buses).
- **120 Hz physics ticks, no interpolation** — crisp, low-latency rate control.

## Controls

| Action | Desktop | Gamepad (Mode 2) | Mobile |
|---|---|---|---|
| Up / down (ANGLE), throttle (ACRO) | `Space` / `C` | Left stick Y or RT/LT | Left stick Y |
| Yaw | `Q` / `E` or mouse X | Left stick X | Left stick X |
| Pitch | `W` / `S` or mouse Y | Right stick Y | Right stick Y |
| Roll | `A` / `D` | Right stick X | Right stick X |
| Controls: EASY / ANGLE / ACRO | `F` | Y | menu |
| Boost | `Shift` | RB | — |
| Camera tilt | — | D-pad up/down | — |
| Start / pause | click / `ESC` | Start | tap |
| Reset drone | `R` | Back | "RESTART" in the pause menu |
| Toggle analog static | `H` | — | — |

Click **CLICK TO FLY** to arm, unlock the pointer (desktop), and enable audio.
`ESC` pauses. The game starts in **ANGLE**: the drone leans to move, carries its momentum
and banks into turns, but levels itself and holds height when you let go. With a mouse you
also aim up and down, and forward flight follows the crosshair. In **ACRO** everything is
manual and hover is around **41%** throttle. **EASY** has no tilting: it flies where you
look (controller: left stick moves, right stick looks, triggers go up and down).

Controllers can be plugged in at any time and also work the menus (D-pad or left stick,
A to press, B to close the physics panel). RC radios in USB joystick mode are read as
AETR channels. Browsers only show a controller after one of its buttons is pressed, and
need one click or key press before they allow sound.

The menu switches between three maps: **FACTORY** (abandoned plant with halls, chimneys you
can dive, silos, pipes and a pond) **FREE ROAM** (an open valley
with a lake, canyon, village, viaduct and wind turbines; no gates or battery limit) and
**TRAINING** (open field). **SETTINGS** in the menu lists all
controls and holds the flight mode, picture quality and **PHYSICS**, which
has live sliders for gravity, air density, prop load, drag, rates, camera tilt and
motion blur; changes apply at once and **SAVE** keeps them.

**MODE: KAMIKAZE** works on every map: destroy 8 unmanned targets (tanks, gun trucks,
cars with mounted guns, a missile launcher, fuel depots) with 8 one-way drones. They
stay parked but shoot back, so keep moving and use cover. `G` or controller X detonates early, burning
fuel takes out its neighbours, and unused drones give bonus points.

**FLYING LESSONS** in the menu teaches the controls in ten short steps on an open field:
climb, hover, sink, turn, stop in a circle, slide sideways, gates, boost and landing. Each
step ends when you have done it, a looping animation shows
the move with the keys, mouse or sticks that cause it, a crash only repeats
the current step, and `N` / D-pad right skips one.

Fly through the **cyan** gate; the on-screen marker points to the next one.

If a browser or embed blocks Pointer Lock (common in iframes), mouse look falls
back to **drag-to-look** (hold left mouse button) instead of failing.

## Run in the Godot editor

Open `project.godot` in Godot 4.8 and press F5 (the "Run Web" button works too
if export templates are installed).

## Export to the browser

1. Install export templates for your Godot version: **Editor → Manage Export
   Templates → Download**.
2. **Project → Export → Web** (preset is preconfigured in `export_presets.cfg`):
   - `variant/thread_support=false`
   - `vram_texture_compression/for_desktop=true` and `for_mobile=true`
   - `progressive_web_app/enabled=true` (installable, landscape, offline cache)
   - `html/canvas_resize_policy=2` (Adaptive)
3. Export to `build/web/index.html`.
4. Test locally:

   ```powershell
   python tools/serve.py build/web 8080
   ```

   Then open `http://localhost:8080/`. On a phone, use your machine's LAN IP
   (or deploy to HTTPS — browsers require a secure context for gamepad, pointer
   lock, and PWA features).

## Live build

- **Play:** https://rushamv.github.io/fpv-web/
- **Repo:** https://github.com/RushAMV/fpv-web (`main` = source, `gh-pages` = build)
- After re-exporting, publish with:
  ```powershell
  git add -A; git commit -m "update build"; git push
  git branch -D gh-pages; git subtree split --prefix build/web -b gh-pages
  git push -f origin gh-pages
  ```

### Hosting checklist

- Serve over **HTTPS** (localhost is exempt).
- Deliver `.wasm` with MIME type **`application/wasm`** and `.pck` as
  `application/octet-stream`.
- Enable **Brotli or gzip** compression for `.wasm` and `.pck` (WASM shrinks to
  ~25% of its original size).
- No COOP/COEP headers needed for this single-threaded export. If you later
  enable `variant/thread_support=true`, serve:
  ```
  Cross-Origin-Opener-Policy: same-origin
  Cross-Origin-Embedder-Policy: require-corp
  ```

## Project layout

- `scripts/flight_input.gd` — keyboard / pointer-lock mouse / gamepad / touch normalization
- `scripts/drone.gd` — flight model (motor lag, prop unloading, per-axis drag, prop wash), collisions, battery, gates, sound
- `scripts/world.gd` — base map and the simple training course
- `scripts/factory.gd` — the abandoned factory map; `scripts/mesh_kit.gd` — its geometry builder
- `scripts/valley.gd` — the free roam valley, built from the same parts
- `scripts/lessons.gd` — the flying lessons; `scripts/lesson_card.gd` — their animated
  instructions; `scripts/school.gd` — their practice field
- `scripts/strike.gd` — kamikaze mode: targets, enemy fire, scoring, explosions, hit camera
- `scripts/vehicles.gd` — models and weapons of the kamikaze targets
- `scripts/lens.gd` + `shaders/fpv_lens.gdshader` — fisheye, motion blur, vignette, grain
- `scripts/hud.gd` — menus, analog FX, quality tiers, settings
- `scripts/pad_diagram.gd` — labelled controller drawing in the settings
- `scripts/osd.gd` — vector OSD drawing, artificial horizon, notices
- `scripts/touch_controls.gd` — thumb sticks and buttons for phones; `scripts/touch_diagram.gd` — their settings picture
- `shaders/analog_fx.gdshader` — scanlines/static/vignette analog feed look
- `tools/make_sounds.py`, `tools/make_textures.py` — regenerate everything in `assets` (needs numpy, Pillow)

## Known web limitations

- No `Thread`, `AudioEffect*`, reverb, doppler, or `AudioStreamGenerator` in
  single-threaded Sample audio mode.
- No low-level UDP/TCP (`ENet`); multiplayer must use `WebSocketPeer` or WebRTC.
- Background tabs pause `_physics_process`; handle disconnect/re-arm.
- `user://` persistence relies on IndexedDB/cookies (not available in incognito).
- Direct RC transmitter (CRSF/SBUS) needs a WebSerial/WebSocket JS bridge, which
  is desktop-Chromium only.
