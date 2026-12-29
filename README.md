# RUSHWING — FPV drone game (Godot 4: Windows, Android, iPhone)

Race, explore and dive with an FPV quadcopter. All geometry and audio are generated
in the project, with no third-party assets.

- **Compatibility renderer (`gl_compatibility`)**, so it runs on modest laptops and phones.
- **120 Hz physics ticks, no interpolation** — crisp, low-latency rate control.

## Controls

| Action | Desktop | Gamepad (Mode 2) | Mobile |
|---|---|---|---|
| Up / down (ANGLE), throttle (ACRO) | `Space` / `C` (ACRO: also `W` / `S`) | Left stick Y or RT/LT | Left stick Y |
| Yaw | `Q` / `E` or mouse X | Left stick X | Left stick X |
| Pitch | `W` / `S` or mouse Y | Right stick Y | Right stick Y |
| Roll | `A` / `D` | Right stick X | Right stick X |
| Controls: EASY / ANGLE / ACRO | `F` | Y | menu |
| Boost | `Shift` | RB | — |
| Camera tilt | — | D-pad up/down | — |
| Night vision | `V` | LB | eye button |
| Start / pause | click / `ESC` | Start | tap |
| Reset drone | `R` | Back | "RESTART" in the pause menu |
| Toggle analog static | `H` | — | — |

Click **CLICK TO FLY** to arm, unlock the pointer (desktop), and enable audio.
`ESC` pauses. The game starts in **ANGLE**: the drone leans to move, carries its momentum
and banks into turns, but levels itself and holds height when you let go. With a mouse you
also aim up and down, and forward flight follows the crosshair. **ACRO** is flown like a
real drone (Mode 2): left stick = throttle and yaw, right stick = pitch and roll. On a keyboard
`W`/`S` is throttle and `A`/`D` yaw, the mouse or the arrow keys are the right stick. The middle
of the throttle just carries the drone. Two boxes on screen show both sticks. **EASY** has no tilting: it flies where you
look (controller: left stick moves, right stick looks, triggers go up and down).

Controllers can be plugged in at any time and also work the menus (D-pad or left stick,
A to press, B to close the physics panel). RC radios in USB joystick mode are read as
AETR channels.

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

**TIME** switches between day and night. `V` turns on the thermal night vision:
white is hot, so people, engines and fire stand out from walls, water and metal.

Soldiers in and between the ruined blocks search the sky when they hear the drone, warn each other, shoot, then run for cover, hide and reload.
They cannot be hurt. **SETTINGS > SOLDIERS** disarms them.

**FLYING LESSONS** in the menu teaches the controls in ten short steps on an open field:
climb, hover, sink, turn, stop in a circle, slide sideways, gates, boost and landing. Each
step ends when you have done it, a looping animation shows
the move with the keys, mouse or sticks that cause it, a crash only repeats
the current step, and `N` / D-pad right skips one.

Fly through the **cyan** gate; the on-screen marker points to the next one.

## Run and export

Open `project.godot` in Godot 4.8 and press F5. `export_presets.cfg` holds the Android and
iPhone presets. Pushing to `playable-fixes` makes GitHub build an unsigned iPhone app
(`.github/workflows/ios.yml`); it has to be signed with an Apple ID when installed.

## Project layout

- `scripts/flight_input.gd` — keyboard / pointer-lock mouse / gamepad / touch normalization
- `scripts/drone.gd` — flight model (motor lag, prop unloading, per-axis drag, prop wash), collisions, battery, gates, sound
- `scripts/world.gd` — base map and the simple training course
- `scripts/factory.gd` — the abandoned factory map; `scripts/mesh_kit.gd` — its geometry builder
- `scripts/valley.gd` — the free roam valley, built from the same parts
- `scripts/lessons.gd` — the flying lessons; `scripts/lesson_card.gd` — their animated
  instructions; `scripts/school.gd` — their practice field
- `scripts/blocks.gd` — ruined housing blocks; `scripts/people.gd` — the soldiers in them; `tools/make_soldier.py` sculpts their model
- `scripts/wreck.gd` — the crash scene of the normal mode
- `scripts/strike.gd` — kamikaze mode: targets, enemy fire, scoring, explosions, hit camera
- `scripts/vehicles.gd` — models and weapons of the kamikaze targets
- `scripts/lens.gd` + `shaders/fpv_lens.gdshader` — fisheye, motion blur, vignette, grain
- `scripts/hud.gd` — menus, analog FX, quality tiers, settings
- `scripts/pad_diagram.gd` — labelled controller drawing in the settings
- `scripts/osd.gd` — vector OSD drawing, artificial horizon, notices
- `scripts/touch_controls.gd` — thumb sticks and buttons for phones; `scripts/touch_diagram.gd` — their settings picture
- `shaders/analog_fx.gdshader` — scanlines/static/vignette analog feed look
- `tools/make_sounds.py`, `tools/make_textures.py` — regenerate everything in `assets` (needs numpy, Pillow)
