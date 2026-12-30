# Asteroid Miner sprites

153 sprites (241 PNG files) made from the approved sample canvas, plus new sprites for the Sun, all eight planets, Ceres and 20 moons, the step 11 additions (Earth's city lights and the atmosphere halo), and the lift-off pieces of 30 December 2026: a new top-down lifting body, the launch site, taller skies, two exhaust effects, and `liftoff.json` with the timings of the lift-off scenes.

`overview.png` shows every sprite from the first package (its lifting body is the old one). `overview_step11.png` shows the step 11 additions on Earth and Mars, lit as the game should light them. `overview_liftoff.png` shows the lift-off additions, with the new lifting body lit. The ships, asteroids and bodies in it are shown lit by their normal maps, the way the shader will light them.

## Installing

Copy the `sprites` and `shaders` folders into the Godot project folder (next to `project.godot`). They become `res://sprites/` and `res://shaders/`. Godot imports the PNG files by itself. Leave `README.md` and `overview.png` out of the project.

For the Android export, PNG files are packed automatically. `sprites.json` is only packed if `*.json` is in the export filter. The data notes in the project already ask for that filter, so check it is set.

## What each file is

| File | What it is |
| --- | --- |
| `name.png` | The sprite in flat colours, with no light or shadow baked in. |
| `name_n.png` | Normal map for the lighting shader. Only for sprites that have relief. |
| `name_glow.png` | Parts that give off their own light (windows, the tanker's red light). Draw it unlit, on top, same position. On Earth it holds the city lights, which are shown only on the night side (see `bodies/`). |

`sprites/sprites.json` lists every sprite with its files, its size in pixels, its pivot in pixels and its scale.

## Conventions

- **Direction:** every ship, flame and parachute is drawn with the nose pointing right, which is rotation 0 in Godot.
- **Scale:** `px_per_unit` in `sprites.json` is how many pixels one drawing unit takes: 3 for ships, parts, asteroids, effects and parachutes; 2 for bodies and scenery; 1 for the plain skies. All measurements quoted in the notes are in drawing units.
- **Pivot:** the point a sprite should rotate about and be placed by, measured in pixels from the top-left corner of its image. On a Sprite2D: set `centered = false` and `offset = -pivot`.
- **Normal maps:** green channel is up, the usual convention.

## Lighting

`shaders/sprite_lit.gdshader` lights a sprite from its normal map. It has not been run in Godot yet, so expect to fix a detail or two on first use.

- **Ships and asteroids:** set `sun_dir` to the direction of the sun in the sprite's own space (the shader file shows how), and leave `sun_elevation` at about 0.56.
- **Planets and moons:** set `sun_elevation` to 0. That gives a half-lit disc whose dark side faces away from the sun.
- **Reflected light:** `fill_dir` and `fill_strength` add a weak second light, for example from the Moon's bright side.
- **Atmospheric heating:** `heat` (0 to 1) and `heat_dir` (direction of travel) add the orange glow on surfaces facing the flow.
- **City lights:** `shaders/city_lights.gdshader` shows `earth_glow.png` only on the night side. Put the lights on their own Sprite2D, placed exactly like the earth sprite, and give its material the same normal map and the same `sun_dir` and `sun_elevation` as the earth sprite's `sprite_lit` material. The lights then switch on where the earth sprite turns dark: they start just before the terminator, are at full strength a little way into the night side, and are hidden on the day side. They are added on top, unlit. `fade_start`, `fade_full` and `strength` tune where they fade in and how bright they are. For example:

  ```gdscript
  # Once, when the earth sprite is set up (after the snow overlay, so the lights draw on top of it):
  var lights := Sprite2D.new()
  lights.texture = load("res://sprites/bodies/earth_glow.png")
  lights.centered = false
  lights.offset = -Vector2(195, 195)           # same pivot as earth.png
  var mat := ShaderMaterial.new()
  mat.shader = load("res://shaders/city_lights.gdshader")
  mat.set_shader_parameter("normal_map", load("res://sprites/bodies/earth_n.png"))
  lights.material = mat
  earth_sprite.add_child(lights)               # follows the earth sprite's position, scale and fade

  # Every frame, with the same value given to the earth sprite's own material:
  mat.set_shader_parameter("sun_dir", to_sun_local)
  ```

  Draw order on Earth: `earth`, `earth_snow`, the city lights, `atmo_day`, `atmo_twilight`.
- **Mirrored sprites:** flipping a sprite with a negative scale also flips its lighting. Mirror `sun_dir` on that axis to compensate.

## Folders

### `ships/`
The nine hull types, seen from above. Pivot is the middle of the hull.

`lifting_body` is new: a double-delta wing, payload bay doors as line detail, one tail fin seen edge-on and two main engines, matching the side view in `ships/ssto_side/`. It is larger than the old one (224 units long instead of about 180), so check how the game scales it. `lifting_body_fin_shadow` is the fin's shadow as its own layer, shaped like the fin's side profile and falling to the ship's right. Draw it over the hull with the same position, rotation and scale; set `scale.y = -1` when the sun is on the ship's right side and its opacity to `abs(sun_dir.y)` in the sprite's own space, so it is strongest with the sun abeam and gone with the sun ahead or behind.

### `ships/habitat_parts/`
For the rotating habitat with turning rings. Draw in this order:
1. `habitat_aft`
2. Ring 1: `habitat_ring_body`, then `habitat_ring_face`
3. `habitat_mid`
4. Ring 2: `habitat_ring_body`, then `habitat_ring_face`
5. `habitat_fore` and its glow

Ring 1 sits 20 units aft of the ship pivot and ring 2 sits 44 units forward. Draw each `habitat_ring_face` with `scale.x = 0.22` and rotate it; the two faces turn in opposite directions. `ships/rotating_habitat.png` is the same ship in one piece with the rings not turning.

### `ships/lander_parts/`
`lander_body` has no legs. `lander_leg` is one leg with its pivot on the hinge. The hinge is 32 units aft and 50 units to the side of the lander pivot. Use it twice, the second mirrored. Stowed is the leg rotated 185 degrees and drawn under the body. `ships/lander.png` is the lander in one piece with legs out.

### `ships/ssto_side/`
The lifting body from the side, with `gear_main` and `gear_nose` as separate parts (pivot on the hinge; stowed is rotated 90 degrees and drawn under the hull). Hinges: main gear 68 units aft and 12 below the pivot, nose gear 65 units forward and 12 below.

### `parachutes/`
Each canopy comes with its lines, and its pivot is where the lines meet. Swaying is a small rotation about the pivot. Breathing is a small change of `scale.y`. A packed or limp canopy is `scale.y` between about 0.15 and 0.3. The parachutes have normal maps but no baked shadow.

### `asteroids/` and `comets/`
Four compositions in four sizes. Comet tails are drawn at full size pointing left, with the pivot on the nucleus. Rotate them to point away from the sun, and scale and fade them with sun distance.

### `bodies/`
The Sun, the eight planets, Ceres, and the Moon, Phobos and Deimos. The other 17 moons are in `bodies/moons/`: Io, Europa, Ganymede, Callisto; Mimas, Enceladus, Tethys, Dione, Rhea, Titan, Iapetus; Miranda, Ariel, Umbriel, Titania, Oberon; Triton.

- **Size:** every round body has a disc radius of 192 px, so to draw a body with a radius of `radius_px`, scale the sprite by `radius_px / 192`. Phobos and Deimos are irregular and slightly smaller than their image.
- **Sun:** draw it unlit. Its image includes the corona glow around the disc.
- **View:** every body is seen from above the plane of the orbits, looking down on its northern half.
- **Axial tilt:** on Earth, Mars, Saturn, Uranus and Neptune the north pole is shifted toward the top of the image by the planet's tilt. Keep these sprites pointing the same way in space as the planet orbits; do not turn them with the orbit. Then the lit side sweeps across the pole over the year, which shows the seasons.
- **Ice caps:** Earth has the Arctic cap and Greenland; Mars has its north polar cap. The south caps are on the far side and cannot be seen from this view.
- **Earth's seasons:** `earth` is the northern summer state, with a small, soft-edged ice cap. `earth_snow` is a winter overlay with snow on the northern continents and a larger ice cap. Draw it over `earth` with the same position, scale, rotation and lighting, and set its opacity from the season: `snow = 0.5 - 0.5 * dot(direction_to_sun, tilt_direction)`, where `tilt_direction` is the way the north pole leans (the top of the sprite). That gives 0 when the pole leans toward the sun and 1 when it leans away. Real snow cover lags the sun by a month or so; delay the value if you want that.
- **Rings:** `saturn_rings` and `uranus_rings` are separate sprites. Draw them at the same position and scale as the planet, unlit. Saturn's rings clear the disc, so order does not matter. Draw Uranus's rings over the planet; the part behind it is already cut away.
- **Moons:** drawn without tilt, as they are tiny on screen.
- **City lights:** `earth_glow.png` has the same size and pivot as `earth.png`. It is warm light clusters at real locations in the Americas, Africa, Europe, the Middle East and India. East Asia lies past the edge of this fixed view and is left dark. Show it only on the night side with `shaders/city_lights.gdshader`, as described under Lighting.
- **Atmosphere:** bodies with an atmosphere have an `atmosphere` entry in `sprites.json` with `day_tint`, `twilight_tint` and `strength`. Draw `effects/atmo_day` and then `effects/atmo_twilight` over the body (and over the city lights), as described under `effects/`. The tints are starting values to tune: Earth blue with orange twilight, Mars butterscotch with blue twilight (Martian sunsets are blue), and Venus, Titan and the four giant planets with their own colours.

### `effects/`
- **Flames:** `flame_vacuum`, `flame_atmosphere` and `flame_white`, pivot at the engine bell exit. Cross-fade between them with altitude as in the design document. The atmosphere flame is also stretched 1.5 times in length low down.
- **Heating:** `plasma_pointed`, `plasma_blunt` and `plasma_wide` are the shock front, hot gas and streaks in one image, pivot at the tip of the shock. Fade them with `heat`.
- **Burn-up:** `fireball`, eight `fragments/fragment_*` and `fragments/fragment_flame` (drawn over a fragment).
- **Generic:** `glow_white` and `puff_white` are white so they can be tinted. Use them for flashes, sparks, dust, smoke and tyre smoke.
- **Landing:** `dust_sheet`, `splash_spray` and `ripple_ring`.
- **Lift-off:** `exhaust_trail` is a white smoke column (pivot at its foot): place it on the pad, stretch `scale.y` up to the vehicle's engines, widen it as it ages, and tint it (white on Earth, dusty on Mars). `dust_spray_side` is a flat sheet of dust blown along airless ground (pivot at its inner end under the engine), drawn spraying right; mirror it for the left. The billowing clouds use `puff_white`, tinted.
- **Atmosphere halo:** `atmo_day` (haze over the sunlit half, brightening toward the limb, plus a soft glow just above the day-side limb) and `atmo_twilight` (a glow along the day/night terminator, strongest where it meets the limb). Both are white with the strength in alpha, 460 x 460 px with the pivot in the middle and the same 192 px disc radius as the bodies. For each body with an `atmosphere` entry, draw both at the body's position and scale, with a `CanvasItemMaterial` set to additive blending, `modulate` set to the tint and `modulate.a` set to `strength`. They are drawn with the Sun to the right: set their rotation to the direction of the Sun on screen. They do not turn with the body or its tilt, because seen from above the terminator is always a straight line through the centre.

### `scenery/`
Layers for the side-view landing scenes: `sky/`, `background/`, `props/`, `buildings/` and `ground/`. Backgrounds, ground tiles and the runway repeat seamlessly every 800 units (1600 px). The Moon ground is a fixed 640-unit piece. Pivots are at the bottom left, on the horizon or ground line.

For the lift-off scenes:
- `sky/sky_earth_tall`, `sky/sky_mars_tall` and `sky/sky_stars_tall` are 698 units tall: the bottom 178 units match the normal sky and the rest goes on above it, darker on Earth and Mars, so the view can pan up.
- `buildings/launch_tower` is the service tower without a vehicle (pivot the middle of its base). `props/swing_arm` is one arm, pivot on its hinge; stretch it with `scale.x` to reach the vehicle and turn it to -62 degrees to swing it away. `props/launch_pad` is the deck with the flame trench (pivot the middle of the deck top, where the engines stand). `props/lightning_mast` stands beside the pad.
- The existing `buildings/launch_gantry_with_launch_stack` stays as a distant background piece.

## Lift-off scenes

`sprites/liftoff.json` holds the numbers behind the "Lift-off" board of the sample canvas: the lander leaving the Moon with no infrastructure, the launch stack leaving the pad on Earth, the Moon and Mars, and the lifting body standing on its tail on Earth. Positions are in the same 640 x 240 unit frame as the landing scenes, with the horizon at y 176.

- **Timing:** a 6.5 second loop. The engines start at 0.6 s, the lander lifts off at 0.75 s and the gantry vehicles at 0.95 s, and each has left the top of the frame by 5.75 s.
- **Motion:** the rise is `s = v0 * tau + acceleration * tau^2 / 2` after lift-off. The camera follows by moving everything on the ground down by `pan_factor * s`, so the vehicle still climbs out of the frame; stars and high clouds move less.
- **Lander:** starts from the last frame of the lunar landing. Its legs fold (to 185 degrees, as stowed) from 1.0 to 1.8 s, the landing dust grows and fades under it, and its shadow fades as it rises.
- **Gantry:** the arms swing away from 0.15 to 0.55 s, before ignition. Draw the vehicle behind the tower and arms, and the flames clipped at the deck top so they go down into the trench. The launch stack is drawn nose up at 0.46 of its drawing units, the lifting body at 0.5, both with their engine exits on the deck.
- **Exhaust by world:** Earth has the atmosphere flame, two sets of white `puff_white` clouds billowing out of the trench and a white `exhaust_trail`. Mars has the atmosphere flame, smaller red-brown clouds and a faint dusty trail. The Moon has the vacuum flame, no clouds or trail, and two `dust_spray_side` sheets with grit particles that fall straight back.

## What is not here

The motion itself. The canvas samples animate these pieces; in the game that motion has to be driven by code or an AnimationPlayer. Timings and distances for the lift-off scenes are in `liftoff.json`; for the other animations they are in the captions on the sample canvas.
