# Prototype body data: notes

Files:

- `data/bodies.json` – Sun, Earth, Moon, Mars, Phobos, Deimos and Ceres, following the data model in the design document.
- `data/facilities.json` – the Ceres propellant plant (exists from the start in this prototype).
- `scripts/kepler.gd` – Kepler orbit maths (position of a body on rails at any date).
- `scripts/system_view.gd` – a small test view that draws one system at a time and has time warp (build order step 4).

## Using them in the Godot project

1. Copy the three files into the project, keeping the folders (`res://data/`, `res://scripts/`).
2. Create a new scene with a **Node2D** as root, attach `system_view.gd`, save it as `main.tscn` and set it as the main scene. Bodies are plain circles, so no graphics are needed.
3. Run it. Tab (or a tap on the top half of the screen) switches between the Sun, Earth and Mars systems, Space pauses, and `+` / `-` (or a tap on the bottom right / left) change the time warp.
4. **Android export:** Godot only packs `.json` files if told to. In Project, Export, Resources, add `*.json` to "Filters to export non-resource files/folders". Without it the phone build shows an empty screen and logs "Cannot read res://data/bodies.json".

These scripts were not run in Godot (it is not available where they were written). The orbit maths was mirrored line by line in Python and checked (see below), but expect to fix a typo or two the first time you press Play. Send me the error text if so.

## Units and conventions

Kilometres, days (Julian Date), degrees, GM in km³/s², mass in kg. The game starts on 2035-01-01 00:00 (JD 2464328.5). Dates are treated as a plain continuous day count, with no leap-second or time-scale corrections.

## Sources

| Data | Source |
| --- | --- |
| Earth and Mars orbits | [JPL, Approximate Positions of the Planets](https://ssd.jpl.nasa.gov/planets/approx_pos.html), Table 1 (valid 1800–2050), base values at J2000 |
| Moon, Phobos, Deimos orbits | [JPL, Planetary Satellite Mean Elements](https://ssd.jpl.nasa.gov/sats/elem/sep.html), epoch 2000-01-01.5 |
| Ceres orbit | [Space Reference](https://spacereference.org/asteroid/1-ceres-a801-aa), which lists the JPL Small-Body Database elements for epoch JD 2460200.5 (rounded values) |
| GM of Sun, Earth, Moon, Mars | [JPL, Astrodynamic Parameters](https://ssd.jpl.nasa.gov/astro_par.html) (DE440); astronomical unit 149 597 870.7 km |
| Radius and GM of Moon, Phobos, Deimos | [JPL, Planetary Satellite Physical Parameters](https://ssd.jpl.nasa.gov/sats/phys_par) |
| Mass, radius, atmosphere of Earth, Mars; Sun mass and radius | NASA fact sheets: [Earth](https://nssdc.gsfc.nasa.gov/planetary/factsheet/earthfact.html), [Mars](https://nssdc.gsfc.nasa.gov/planetary/factsheet/marsfact.html), [Sun](https://nssdc.gsfc.nasa.gov/planetary/factsheet/sunfact.html) |
| Moon mass | NASA Moon fact sheet (archived copy) |
| Ceres mass and radius | [Wikipedia, Ceres](https://en.wikipedia.org/wiki/Ceres_(dwarf_planet)) infobox (mass from Dawn) |

## Derived values (computed, not copied)

- **Earth and Mars elements:** semi-major axis = a (AU) × AU; argument of periapsis = long.peri. − long.node; mean anomaly = L − long.peri.; mean motion = rate of L ÷ 36525 (gives 365.256 d and 686.980 d, matching the NASA fact sheets).
- **Phobos and Deimos mean motion:** Kepler's third law from a and GM (Mars + moon). Periods come out at 0.31898 d and 1.26243 d.
- **Ceres mean motion and GM:** mean motion from Kepler's third law (period 1681 d); GM = mass × G (62.63 km³/s²).
- **Phobos and Deimos mass:** GM ÷ G.
- **Moon mean motion:** from JPL's period of 27.322 d. Kepler's law with the mean semi-major axis would give 27.285 d (the Sun perturbs the Moon's orbit), which would drift the phase noticeably over decades.

## Simplifications to keep in mind

- **2D map:** inclination is ignored. Each orbit is an ellipse in the map plane, rotated by the longitude of periapsis (node + argument of periapsis).
- **Apsides held fixed:** only the mean anomaly advances over time. Against JPL's own formula with precession rates, the Earth ends up about 10 000 km off in 2035 and Mars about 77 000 km (about 0.0005 AU), which is invisible on a map and irrelevant to transfer planning.
- **Earth** is placed on the Earth-Moon barycentre orbit from Table 1. The offset between the barycentre and Earth's centre is ignored.
- **Mars GM** is the Mars system value, including Phobos and Deimos.
- **Phobos and Deimos** use mean elements referred to Mars's local Laplace plane. JPL says these are not meant for ephemeris use, and in a 2D map their orientation angles only set the starting phase.
- **Ceres elements** come from a secondary mirror and are rounded (a to 0.001 AU, angles to 0.01°). The error is small for a game, but the exact SBDB values should replace them when convenient.
- **Orbit segments:** each body has a list. A later segment (for example after an impact) is added with its epoch set to the time of the change, and `Kepler.segment_at` picks the one that applies.

## Proposals for you to review (not from sources)

- **Resources:** each entry has `quantity_kg` (-1 = infinite) and `availability` (0 to 1, high = easy to extract). Availability sets the output per unit of time for given labour and equipment; cost differences only follow from needing more labour, equipment, life support or robots. Water (one id, `water`, for liquid and ice alike) is infinite on Earth (availability 1.0, already liquid), the Moon (0.15), Mars (0.3) and Ceres (0.4). The availability numbers are placeholders for balancing. Sun, Phobos and Deimos have none.
- **Home flag:** Earth.
- **Impact thresholds:** left as `null` until the impact system is built.
- **Atmosphere:** only surface density and scale height are set (exponential model). The altitude where an atmosphere starts to matter is left to a game constant, so it can be tuned.
- **Draw colours:** only used by the test view.

## Checks performed

- On 2035-01-01 Earth is at heliocentric longitude 99.9° and 0.9833 AU, as expected shortly before the early-January perihelion.
- On 2035-09-15 Earth and Mars are at the same heliocentric longitude (351.5° and 351.8°), which fits the Mars opposition of mid-September 2035 (the date is from memory, not from a source). This checks both orbits and their mean motions together.
- The mean motions from the table and from Kepler's third law agree to 4 × 10⁻⁶ (Earth) and 2 × 10⁻⁵ (Mars).
- After exactly one period every orbit returns to its starting position to within 0.0002 km, so the Kepler solver converges.

## Facilities and routes (build step 8)

- **Ceres propellant plant** (`facilities.json`): turns water into propellant. Output per day = peak output (1000 kg/day) x availability of water on Ceres (0.4) x conversion (1.0), so 400 kg/day. Storage 500 000 kg, starts empty at the game start. All numbers are placeholders.
- **Arrival orbit altitude** (`default_orbit_altitude_km` in `bodies.json`): Earth 400, Moon 100, Mars 400, Ceres 100, Phobos 20, Deimos 20. Placeholders.
- **Destinations** from a body: its own moons; if it is a moon, its planet and the planet's other moons; and the other planets and dwarf planets that orbit the Sun.
- **Route types** (all 2D patched conics): a moon of the body the ship orbits; from a moon to its planet (no window, leaves at once); between two bodies around the same body (two planets, or two moons of one planet); from a moon to another planet (the escape from the moon is estimated assuming the best direction, the moon's phase is not modelled). The transfer is a half ellipse between the actual distances at departure and arrival.
- **Fuel:** the ship's tank is a delta-v tank. The design screen saves the total propellant and delta-v, and the game derives an equivalent single stage from them with the rocket equation (average exhaust velocity weighted by propellant mass, and the dry mass that gives the same delta-v). So the propellant mass and the delta-v of the tank always match, and burns and refuelling move along that curve. Stage structure is ignored.

## Settings and facility types (step 8c)
- `settings.json`: start budget (EUR, placeholder 1e12) and the facilities present at game start (a shipyard at Earth).
- `facilities.json`: facility *types*. A type with a `kit` can be bought at a shipyard (cost_eur, mass_kg of the ship's payload) and deployed from orbit at a body where its resource is available. The Ceres propellant plant is no longer prebuilt.

## Aerobraking (step 9)
- `atmosphere` in bodies.json (Earth, Mars): surface_density_kg_m3, scale_height_km, min_periapsis_altitude_km (placeholder floor for the planner). Exponential atmosphere; a pass starts where the density is 1e-8 kg/m3.
- Pass physics: RK4 in the orbit plane, drag = rho v^2 / (2 beta), beta = mass / (1.5 x area); heating = Sutton-Graves (1.7415e-4 sqrt(rho / nose radius) v^3), nose radius = sqrt(area / pi); peak deceleration in g. No lift.
- Ship size: sphere of 300 kg/m3 average density (placeholder until hull types exist). Shield: 3 kg per m2 per cm of thickness, 15 MJ/m2 of heat load per cm (placeholders). Planner uses at most 80% of the remaining shield and a 10 g limit (cargo only).
- Several passes use the same periapsis altitude; the trim burns between passes are ignored.
- A pass that overloads the shield or the g limit damages ship health in proportion to the excess. `shield_cost_eur_per_kg` (settings.json) is the price of a replacement shield at a shipyard.

## Target orbit and warnings (step 9b)
- Every transfer ends in a target orbit {rp_alt_km, ra_alt_km, offset_deg} (altitudes above the surface), chosen with the `OrbitControl` (periapsis, apoapsis, axis offset) and remembered per destination body in `GameState.target_orbits`. Default: circular at the body's `default_orbit_altitude_km`. The control keeps apoapsis > periapsis by an invisible 0.001 km (lowering the apoapsis below the periapsis pulls the periapsis down; raising the periapsis above the apoapsis pushes the apoapsis up). A gap below 0.0105 km counts as circular; then the offset is greyed out.
- Capture burn = burn at the target periapsis from the arrival energy (`TransferPlanner.capture_dv`). The axis offset only turns the drawn orbit (it counts from the arrival direction, costs no delta-v, and makes the ship jump to the rotated orbit at the end); a ship leaves a non-circular orbit from its periapsis.
- Aerobraking passes aim at the target apoapsis, then burns raise the periapsis to the target and fix the apoapsis (`AeroBraking.final_dv`). The periapsis slider covers +/- 8 km around the current setting (`BAND_KM`); the number box takes any altitude.
- The shield display is the shield's capacity before the manoeuvre, saturated between that and 0%.
- Nothing is blocked: the planner only warns (plan["outcome"], plan["warning"]). Outcomes: `too_slow` (the ship slows down too much to leave the atmosphere), `escape` (still too fast), `crash` (target periapsis below the surface), `burn_up` (below `min_periapsis_altitude_km`). On arrival such a ship is lost (health 0; placeholder rules). A target periapsis inside the upper atmosphere only warns that the orbit will decay.
- Axis offset (revised): when a ship arrives from outside the sphere of influence, the arrival periapsis is assumed to be aimed at the target orbit's axis, so passes and the final apoapsis already sit where the target orbit wants them (no cost, no jump). The Moon-to-Earth transfer cannot be aimed; there the axis is turned with a burn at the crossing of the two ellipses (`AeroBraking.axis_turn_dv`, 2 e sqrt(mu/p) sin(offset/2)), added to the arrival burn.
- Departure from a non-circular parked orbit (planets/moons leaving the origin's sphere of influence): the periapsis direction needed for the escape is `TransferPlanner.escape_axis_deg`; within `AXIS_TOLERANCE_DEG` (10) the ship leaves from the periapsis at no extra cost, otherwise the plan adds a circularisation burn at the apoapsis and leaves from the apoapsis radius (included in dv_departure, shown in the plan text; plan["dv_circularize"]). Transfers to a moon of the origin body use the ship's real orbit position already; departures from a moon to another planet are unchanged (direction not modelled).
- If periapsis and apoapsis of the parked orbit differ by less than 5% of the apoapsis (`MissionPlanner.NEARLY_CIRCULAR`), the orbit's axis is ignored for departures: no circularisation, the ship leaves from the periapsis radius.
- Launch safeguards: a plan that ends badly asks for confirmation ("Launch anyway"). "Abort launch" is available between Launch and the departure burn: refunds the launch cost, uncommits the plan and keeps all its settings. A plan can still be launched up to 5 minutes after its departure time (`LATE_LAUNCH_DAYS` in orbit_view.gd).

## Course changes in flight (step 9g)
- The mission can be changed at any time during a transfer: Plan is available in flight (not during aerobraking passes). `CourseChange` solves Lambert's problem from the ship's position (on its current leg) to the chosen destination for 160 + 60 flight times and takes the cheapest burn + capture. Destinations are the bodies that orbit the body the ship is flying around. Hyperbolic/retrograde solutions and ones that dip below 1.05 x the central body's radius are skipped.
- The plan being followed is kept (`GameState.saved_plan`) while a draft is open ("Keep current course" drops the draft); time keeps running on the saved plan. Launching the change replaces the later legs; "Abort launch" before the burn restores the old plan. A course change costs no launch cost, only propellant: nothing stops the player from planning something the fuel cannot finish, and a ship left on a bad course is lost.
- Warnings about an unsafe plan are shown in an orange line above the plan text before launching; the button stays "Launch", and the confirmation dialog appears when pressing it.
- Fix (9i): course-change plans now get their capture legs/aerobraking data (`AeroBraking.setup_plan`); before, the ship never switched to the orbit around the destination.
- The destination list always includes the body the ship is at (parked) or flying around (in flight), shown as "Orbit around X". Parked: `MissionPlanner._plan_orbit_change` (two apsis burns, defaults to the current orbit). In flight around a planet/moon: `CourseChange._central_plan` finds the cheapest burn onto a path with the chosen periapsis (any periapsis direction), then the usual capture/aerobraking applies. Not offered in the Sun's frame.
- Top bar (9m): shows the ship name next to the date, and a line about the current orbit (`GameState.orbit_status_text`): periapsis/apoapsis altitude, axis angle (or "circular"), current altitude, speed relative to the body ("Airspeed" while below the atmosphere's upper limit; on-rails legs do not model the speed lost in a pass).
- Landscape/phone (9p): the top bar's content sits in a ScrollContainer whose height is limited to 70% (portrait) or 55% (landscape) of the screen; the rest scrolls (drag or scroll bar). Set the orientation in Project Settings > Display > Window > Handheld.

## Orbit decay and the launch popup (9q)
- A parked orbit whose periapsis is inside the atmosphere now decays. On first use `GameState._ensure_decay(leg)` simulates
  the passes with `AeroBraking.simulate_pass` (periapsis fixed, energy lost per pass; once there are many passes, one
  simulated pass stands for a group of them, at most 60 groups). Each group sets the leg's orbit lower at its last pass.
- Time warp drops to 1 min/s at the start of every pass (`_next_decay_entry`). Heat goes to the shield and g-load damages
  the ship via `_take_aerobraking_effects`. When the apoapsis falls to the top of the atmosphere (or a pass crashes) the
  ship is lost (placeholder: health 0 + message). Changing the orbit before that replaces the leg, so the decay stops.
- The launch warning popup wraps its text and is sized from the window width (autowrap, `wrap_controls`).

## Ship lost animation (9r)
- `art/burnup/lander_000..119.png`: 10 s, 12 fps, 480x300, transparent. Rendered from the "Burning up / Lander burning up"
  SVG of the "Ship sprite samples" canvas (Heating board) with Playwright (SMIL time stepped per frame). The lifting-body
  version can be rendered the same way when that hull exists.
- `GameState.lost_event` {text, burn} is set by `_lose_ship` (doomed arrival, or decay) and pauses time. `burn` is true when
  the loss happened at a body with an atmosphere. The orbit view shows `ShipLostOverlay` (new class_name: run
  `godot --headless --import` once): animation, tap to skip, then an AcceptDialog "Ship lost". Crashes on bodies without an
  atmosphere (Moon) show only the popup.

## Cargo mass in the delta-v (9s)
- `GameState.dry_mass_kg()` = empty ship + cargo kits. `fuel_for_dv`, `dv_for_fuel`, the aerobraking ballistic coefficient and
  `ship_mass_after_departure` use it, so loading a kit lowers the delta-v for the same propellant and deploying it raises it again.
  Propellant mass is unchanged by loading/deploying. (The shield mass is still part of the empty ship.)

## Delta-v with and without payload (9t)
- Ship design screen shows "Delta-v without payload" (only the shield on top of the stages) and "Delta-v with full payload".
  The saved design adds `dry_empty_kg` and `empty_dv_ms`. Before this the saved `dry_eff_kg` included the full payload mass,
  which made 9s count the payload twice. `GameState.ship_dry_kg` is now the EMPTY ship (older saves: dry_eff minus payload);
  `dry_mass_kg()` adds the kits actually carried. The tank capacity in the orbit screen is the delta-v of a full tank with the
  current cargo. Re-open the ship design screen once so it re-saves the design.

## Launch window search from a high orbit (9u)
- Ship in orbit around a planet, target one of its moons: the window search now covers at least 1.2 synodic periods of ship
  and moon (up to 40 ship orbits) instead of 1.5 ship orbits. Example: ship at 4000 km around Mars to Phobos (synodic
  period about 3 ship orbits) found no window when the ship was on the wrong side.

## Step 10a: automatic view switching
- The "auto" view (default) now follows the ship's distance, not only the leg it is on. Each body has a view radius =
  the distance its view shows at the edge of a portrait screen (the widest orbit of its children, or 4 body radii, or 1.5x the
  ship's orbit when it has no children; divided by VIEW_FILL 0.9). The view shows the body with the smallest view radius that
  contains the ship (Moon -> Earth -> Sun). It switches in at the radius and out at 1.15x the radius (VIEW_HYSTERESIS).
- So arriving at Mars, Ceres or Earth shows the local view as soon as the ship is that close, not at the insertion burn.
- Not done yet: the same rule for manual panning/zooming, and the transfer route is only drawn in the view of the frame it was
  planned in (so right after leaving Earth the route appears once the view has switched out to the Sun).

## Step 10b: local route, warp slowdown, orbit morph
- Local route: the model jumps from the orbit around the origin to the transfer orbit (and from it to the orbit around
  the target) at one point. `GameState.transfer_leg_for_plan` stores that jump (`from_offset`/`to_offset`, with
  `from_ref`/`to_ref`) in the transfer leg; `leg_rel_with_offsets` fades it out over 6x its size, so the ship leaves
  the parking orbit and arrives at the first orbit without a jump. The map draws the same path (`_draw_local_route`) in the
  view of the origin body (escape) and of the target body (insertion), plus the orbits the plan creates there
  (aerobraking passes faint, final orbit stronger). Course changes in flight have no escape part.
- Warp: when the ship is about to get inside the view of a smaller body (smallest_view), time is stopped at the moment it
  gets in and the warp drops to AERO_WARP_INDEX (1 min/s). Leaving a view does not change the warp.
- Morph: legs have `morph_days` = burn time of the burn (`GameState.burn_days`, from the ship's thrust: new
  `thrust_kn` in the saved design = thrust of stage 1, default 1000 kN until the design screen has been opened) or the
  time of one aerobraking pass (`aero["pass_days"]`). Around the start of such a leg (centred on it) the shown orbit goes
  linearly from the old periapsis/apoapsis/axis to the new ones (`GameState.morph_at`); the top bar numbers follow. At
  an insertion the orbit shrinks from a wide ellipse with the same periapsis. No morph for departure to another body.
- Aerobraking warnings: the planner keeps 20% of the remaining shield in reserve (HEAT_MARGIN 0.8). Below that margin it
  suggests propulsive capture (message now says so); if the player switches aerobraking on anyway, the plan shows a
  "Warning: heat shield will have only X% left" line.

## Step 10c: tangential escape/insertion, morph slowdown
- Near the origin / target body the displayed path is now a hyperbola (`GameState._hyperbola`, Kepler's equation for H) with
  its periapsis at the point where the ship leaves the parking orbit / enters the first orbit, so it joins that orbit
  tangentially, and the speed at infinity of the transfer (arrival: sqrt(2 * arrival_energy); departure: the speed of the
  transfer relative to the body). Far away the transfer's own path is used, turned about the body by `delta` so that it comes
  in / goes out along the hyperbola's asymptote; the two are blended between 3 and 12 periapsis radii (`_blend_hyperbola`). It is only
  used when the transfer starts / ends at the body itself; otherwise (for example a moon leaving for another planet) the older
  faded offset is used. The ship follows the same path, with the periapsis at the burn time.
- `_leg_rel` subtracts the body's position inside the leg's own system when the view body is a moon of the leg's parent
  (full precision for Phobos/Deimos views).
- Warp drops to 1 min/s at the start of every visible morph (burns and aerobraking passes that change the orbit), so the morph
  can be watched at high warp. Departure for another body has no morph and no slowdown.

## Orbit change from a circular orbit (10d)
- The burn happens where the ship is, so the transfer ellipse's axis is now taken from the ship's position at the burn (it was the
  circular orbit's arbitrary axis, which showed the ship on an offset ellipse until the second burn). The final circular
  orbit uses the same axis, so the ship continues from where it is. Non-circular orbits are unchanged (burns at the apsides).

## Orbit change ends with its last burn (10e)
- When only one apsis changes (second burn below 0.1 m/s), the orbit change is a single burn: the plan ends one second after it
  (the ship is at the burn point on the new orbit) instead of waiting half an orbit for a zero burn at the other apsis.

## Orbit change from a circular orbit to an orbit with an axis (10f)
- The axis offset counts from the circular orbit's axis (0 deg, as the top bar shows axes). The burns now happen where the new
  periapsis / apoapsis will be, so the ship first flies to that point (no "orbiting through the body"). No extra axis-turn burn.
- If the first burn would be zero (only the second apsis changes), it is skipped: the mission is one burn, at whichever apsis
  point of the new orbit the ship reaches first, and the plan ends with it.

## Step 10h – revert of 10g
The offset is the angle of the PERIAPSIS axis again (0 deg = right, counter-clockwise), for orbit changes and transfers alike, as in 10f.
The top bar shows "axis" again (periapsis direction). 10g and the first 10h attempt were withdrawn.

## Step 10i – approach/escape path lies on the real hyperbola line
- The far part of an insertion / escape path (the transfer's own path) used to aim at the body's centre, so near the body it
  had to bend sharply into the hyperbola ("hook"). The far path is now also moved sideways by the impact parameter
  (`hyp["shift"]`, `_asymptote_shift`), so it lies on the asymptote of the hyperbola that touches the orbit tangentially.
- The blend zone now reaches from 3 rp out to max(12 rp, 6 a), so the hyperbola takes over smoothly.

## Step 10j – view entry found at any warp
- The view-switch logic is generic (every body: view radius = widest child orbit / 0.9), but `_next_view_entry` only compared the
  views at the start and end of a time step. At a high warp the ship can fly through a small view (Mars: ~26,000 km) and out
  again within one step, so the slowdown never triggered and the view only changed when the aerobraking pass stopped the warp.
  Earth/Moon have big views, so the ship was still inside at the end of the step. The interval is now sampled (every 0.01 day, at
  most 160 samples) and the entry time is found by bisection.

## Step 10k – earliest stop event wins
- Real cause of the missed view change: `advance()` handled the stop events one after the other (aerobraking entry, morph start,
  view entry) and only looked at the next one if the previous had not already slowed the warp. At a high warp the pass/morph start
  came first, time jumped straight to it and the (earlier) view entry was never considered. Now all three are computed for the
  step and the earliest is used, so the ship stops where it enters the smaller view (the view then switches there).

## Step 10l – ship-lost texts in the past tense
- The text after a loss on arrival is built by `GameState._lost_text(outcome, target)` (crash, burn_up, too_slow, too fast) in the
  past tense; the planner's `outcome_text` (future tense) is still used for the warnings before launch. The decay message
  was already in the past tense.

## Step 10m – burn-up / crash handling
- Why the ship is lost below 25 km at Mars: `min_periapsis_altitude_km` in bodies.json (Mars 25, Earth 60) is a placeholder rule: a target
  orbit with its periapsis below it means "burn up", no matter the heat or the g-force (the heat shield display is only about the passes).
- When the target periapsis is lower than that limit the heat shield prediction is locked to 0% (`_set_target_outcome`).
- A predicted shield capacity below 20% (1 - HEAT_MARGIN) after the manoeuvre is shown in the colour of the warnings (the info label is a
  RichTextLabel now; a line starting with `WARNING_MARK` is coloured).
- The ship is lost when it blows up, not when the manoeuvre would have finished: `GameState._loss_time()` = the first arrival at the
  periapsis of the target orbit (the arrival itself for a propulsive capture). Time stops exactly there; `GameState.ship_lost` makes the
  screen draw no ship and no course, and the burn-up animation plays (not for a crash).
- A target periapsis altitude of 0 or less is a crash (also where there is no atmosphere). Text only for now: "The ship crashed into the
  surface of X and was lost." (animation later).

## Step 10n – top bar near another body
- While the ship is still on a transfer leg (Sun-centred) but inside the local view of a body, the top bar now shows
  "Approaching/Leaving X: altitude ... km | Speed ... km/s (relative to X)" instead of the periapsis, apoapsis and altitude of the
  transfer orbit around the Sun. The first aerobraking leg then takes over as before.

## Step 10o – zoom between views, double tap to focus
- Every change of the view (auto switching, the View button, a double tap) is now a zoom of `ZOOM_SECONDS` (0.7 s, real time) instead of a cut.
  `shown_frame` is the view that is drawn; `_update_zoom` starts a zoom (`zoom_from` -> `zoom_to`) when the chosen view (`_frame_id()`)
  differs. During the zoom both scenes are drawn (`_draw_scene`), the scale changes in equal ratios, the camera moves from one body to the
  other (linear in 1/scale, so it behaves like a real zoom into the point) and the scene that is left fades out, the one it goes to fades in
  (`scene_alpha`, `_fade`). If the chosen view changes during a zoom, that zoom is finished at once and the next one starts.
- Double tap (two taps within 400 ms) on a body of the shown view: the view focuses on it (View shows its name). A double tap on the body the
  view is centred on zooms out to the body it orbits (to "auto" for the Sun). A tap on a body does not change the warp any more; taps elsewhere
  in the bottom third still do.
- Not done yet: pinch zoom and panning by hand, and the automatic widening of the view when doing that.

## Step 10p – pinch zoom (camera instead of fixed frames)
- The view is now a camera: `cam_body` + `cam_offset` (km, the point at the screen centre relative to that body) + `cam_scale` (px/km).
  Zooming to a view (double tap, auto switching, View button) animates the camera (`_update_camera`, `_start_zoom`): scale in equal ratios,
  position linear in 1/scale; this replaces the two-scene cross-fade of 10o.
- Pinch with two fingers (or the mouse wheel on the PC) zooms about the point under the fingers and moves the view with them
  (`_zoom_about`); the view is then "free" (top bar: "View: free") and stays where it is. Pressing View once brings it back to the chosen
  view; a double tap on a body zooms to it; a change of the automatic view zooms there as before. Limits: MAX_PX_PER_KM (2 px/km) and
  MIN_SUN_FIT (a quarter of the scale that fits the Sun's system).
- `_draw` draws the scene of the camera's body, of its parent and of its children together (`_draw_scene`); a scene fades in when its view
  radius is more than ~16-60 px on the screen, its orbit lines fade out when it is much bigger than the screen (markers stay).
  `_rebase` moves the camera's reference body to the one whose own view has about the current scale (nothing changes on the screen).
- `GameState.body_rel_to(from, to, jd)` gives the position of one body relative to another with small numbers.
- A tap now counts when the finger is lifted, and not right after a pinch.

## Step 10q – no View button, always the automatic view
- The View button is gone (TopBar.setup with "" leaves it out); the chosen view is always the automatic one (`_frame_id()`), the camera
  follows it and zooms when it changes. Pinch / wheel / double tap move the camera by hand ("free") until the automatic view changes or until
  two quick taps on empty space bring the camera back to the automatic view.
- Double tap on a body: zoom to it (the camera then stays on it). Double tap on the body the camera is already on: zoom out to the body it
  orbits (for the Sun: back to the automatic view).

## Step 10r – drag to move, snap out to the parent's view, planner resets the view
- One finger (or the left mouse button) drags the view (`_pan`, from InputEventMouseMotion, which Godot also makes from a single touch; it is
  ignored while two fingers are down). After DRAG_START_PX the gesture is a drag, the release is not a tap.
- Zooming out by hand below SNAP_OUT (0.8) of the normal view of the body the camera is on zooms (animated) to the normal view of the body it
  orbits: Moon -> Earth -> Sun. Pinch input is ignored while a zoom to a view is running.
- Pressing Plan (a draft was made) zooms back to the automatic view.

## Step 10s – ship orbit always visible and green, smaller rings
- The ship's orbit (and the morphing orbit) is drawn in `_draw_ship_orbit`, not inside the scene of its body, so it no longer fades away when
  the scene is much bigger than the screen (zoomed in at Earth). It is hidden only when it is less than ~2 px above the body (fades in
  2-6 px) or more than 8 half-screens wide. Colour green; planned courses stay blue.
- The ring around small bodies is drawn when the body's true radius is below RING_BELOW_PX (2 px), so Earth has none in its default view
  (about 4 px), while the Moon in the Earth view and the moons of Mars still have one.

## Step 10t – snap-out threshold
- SNAP_OUT is 1/1.5: the view zooms out to the parent's view once it is 50% wider than the body's own default view (was 20%).

## Step 10u – drag delay after zooming
- One-finger dragging is blocked for PAN_DELAY_MS (0.5 s) after the last pinch / wheel movement; while blocked the drag start point follows the
  finger, so that the view does not jump when one finger leaves the screen a little before the other.

## Step 10v - body sprites (untested)
- New `scripts/sprite_library.gd` (`class_name SpriteLibrary`): finds the pack in `res://sprites/` or `res://asteroid-miner-sprites/sprites/`, loads textures, normal maps, pivots from `sprites.json` (image centre if the json is unreadable) and the shader `sprite_lit.gdshader`. **Run `godot --headless --import` once** (new class_name).
- `orbit_view.gd`: bodies are drawn as Sprite2D nodes in a layer behind the control's own drawing, scale = radius_px / 192. They fade in over the coloured disc between 2.5 and 7 px radius; the small-body ring is unchanged. No rotation (tilted planets stay fixed in space). Light direction = Sun direction on screen (planets/moons elevation 0). Sun unlit. Earth snow overlay opacity = 0.5 - 0.5 * dot(to_sun, up). Rings drawn if a `<id>_rings` sprite exists.
- Ship sprites (glow, flame) and the landing/burn-up animations are not yet integrated.

## Step 10w - sprite jitter fix
A body drawn by two scenes (e.g. Ceres by the Sun's scene and its own) used the far, 32-bit-imprecise position. Sprite requests now carry the scene rank; the camera body's own scene wins, opacity is the larger of the two.

## Step 10x - body drawn once
Bodies that two scenes both draw (e.g. Ceres in the Sun's scene and its own) now get their disc, name and sprite from one scene only (the camera's own scene if visible), with the larger opacity.

## Step 10y - capture burn at the last aerobraking pass
Before, when the passes left the apoapsis above the target apoapsis, the ship coasted out to that far apoapsis, raised the periapsis there (cheap) and came back to lower the apoapsis at the new periapsis. Not a g-limit: just the cheapest sequence in delta-v, but it takes weeks. Now `AeroBraking.burns_at_once`: if the apoapsis after the last pass is below the target periapsis or more than 0.5% above the target apoapsis, the apoapsis is set to the target apoapsis with a burn right after the last pass; the periapsis is raised half an orbit later. A few % more delta-v at most. Several passes (planner or player) work as before; the burn follows the last one.

## Step 10z - ship sprite (untested)
- The ship is drawn with `ships/modular` (constant `SHIP_SPRITE` in orbit_view.gd, until ship design picks the hull), 36 px long at every zoom, pointing along its velocity on the screen, lit by the Sun (elevation 0.56), with the `_glow` layer added on top (additive blend).
- Engine flame (`effects/flame_vacuum`) while a burn is going on: `GameState.burning_at(jd)` (morph window of a non-pass leg; capture legs now carry `is_pass`). The flame is placed at the left edge of the hull (+12 px); adjust `ship_flame.position` if it sits wrong.
- The triangle is still drawn if the sprite pack is missing. Aerobraking plasma and the other effects are not integrated yet.

## Step 10aa - ship view changes
- One-finger drag delay after a zoom: 0.25 s (`PAN_DELAY_MS`).
- The ship is the white triangle until the sprite (36 px) would cover at most 25% of the diameter of the body it orbits (body radius >= 72 px); between 48 and 72 px the two cross-fade.
- Ship lock: when the camera is on the body the ship orbits and that body's centre is farther than half the smaller screen dimension from the screen centre, `cam_offset` follows the ship. Dragging releases the lock until the body centre is in view again; zooming out by hand and the automatic view change work as before.
- Shadow: the ship is lit at 25% (`SHIP_SHADOW_LIGHT`) inside the cylinder shadow of the body it orbits (soft edge, 2% of the radius); the glow layer stays bright. Done through `sun_strength` and `ambient` of the shader.

## Step 10ab - ship focus, tap pool, lock fix
- Ship lock now needs the view to be zoomed beyond the normal view of the body the ship orbits (`_ship_locked`), works whatever body the camera is counted from, and dragging is ignored while locked (zoom out to leave). The old "released by dragging" flag (which could stay stuck after a stray drag at the end of a pinch) is gone.
- Double tap on the ship (target `"@ship"`, tappable when the view shows the ship's body in its own size) zooms to the ship (0.7 s, same animation as bodies); the ship then stays locked in the centre. Double tap again: zoom out to the body it orbits. `_ship_focus_scale()` puts the orbit at 1.5 x half the smaller screen dimension.
- Taps hit only: the camera body, its parent, and either its moons and the ship (view at least 0.7 x the body's own view) or the parent's other children (zoomed out). A tap on a planet in the solar view no longer hits the moon on top of it.

## Step 10ac - lock only near the ship, softer shadow
- `_ship_locked` also requires the ship to be within 0.6 x the larger screen dimension of the screen centre. Zooming to the Moon (ship orbits Earth) or to Mars no longer snaps to the ship.
- Shadow edge width grows with the ship's altitude: 2% of the body radius near the surface up to 62% at three radii.

## Step 10ad - time controls under big bodies
A body whose on-screen radius is over 60 px no longer takes taps in the bottom third of the screen (the tap changes the warp); before, a zoomed-in planet covering the bottom swallowed them.

## Step 10ae - aerobraking heating effect (untested)
- `GameState.heat_at(jd)` (0..1): during an aerobraking pass (morph window of a pass leg) a bell curve (sin^2) times the pass's strength, which is the plan's peak heat flux mapped logarithmically between `heat_effect_min_mw_m2` (0.1) and `heat_effect_max_mw_m2` (20) from `data/settings.json` (tuning values; the pass legs carry `heat_peak`). One strength for all passes of a plan (the largest peak flux).
- Ship: orange hull glow through the shader's `heat` uniform (hull points along its flight, so `heat_dir` stays (1,0)); `effects/plasma_wide` additive at the nose, faded and slightly pulsing with the heat; the triangle marker turns orange. Plasma variant per hull (pointed/blunt/wide) comes with the hull choice.
- Not yet: the fireball and fragments of the burn-up (the overlay still plays the old frames).

## Step 10af - ship attitude: retrograde burns and aerobraking (untested)
- The ship flies nose first. Before a retrograde burn and before every aerobraking pass it turns tail first (engine and heat shield are at the tail), and turns back afterwards. The engine flame only shows when the ship has turned the right way round. The plasma and the hull's heat glow are on the tail while it flies tail first (assumption: the heat shield is at the tail end of the hull; flip it in `_apply_ship` if the shield is at the nose).
- `GameState.attitude_at(jd)` is a pure function of time: the turn is a smooth ramp over the turning time before the burn/pass window and back after it, so it is right at any warp. Prograde or retrograde comes from the velocity just before and after the burn (cached in `leg["prograde"]`).
- Turning rate: 180 deg/s for ships up to 5,000 kg total mass, 10 deg/s from 100,000 kg, logarithmic in between (`rotation_*` in `data/settings.json`); the example ship uses 10 deg/s, a half turn takes 18 game seconds. The ramps run before the burn window, which is played at 1 min/s, so at high warp the turn is a blink.

## Step 10ag - real time for turns, burns and passes
- `advance()` now drops the warp to real time (index 0) one half-turn time (`half_turn_days()`) before every burn or aerobraking pass window (and before the atmosphere entry), so the turn and the burn/pass are played in real time. Before, it dropped to 1 min/s at the start of the window. The player can speed up again at once. Moving into a smaller view still only drops to 1 min/s. All burn windows count now, also the departure burn (its morph is not drawn, but the ship turns and the flame shows).
- Fix: the prograde/retrograde test of a burn measures the velocity relative to the lower of the two bodies (the moon at an insertion), because in the Earth frame the capture burn at the Moon came out prograde.

## Step 10ah - turn only as long as needed
- The ship keeps the attitude of its last burn or pass (nose first / tail first). `GameState.manoeuvre_windows()` lists all burns and passes with the attitude each needs and `lead` = the half-turn time if that differs from the attitude before it, else 0. The warp drops to real time at `t0 - lead` (the start of the turn; at the window start itself if no turn is needed); `attitude_at` turns the ship over the lead time. A retrograde burn after a retrograde burn needs no turn, a prograde one after it turns back.
- A new plan starts at least a half-turn time (+3 min) after now (`_min_launch_delay`), so a relaunch right after an insertion has time to turn first.
- Test sprite: `ships/ssto_side/ssto_side` (not symmetrical). The earlier modular hull is symmetrical, so its turns could not be seen.

## Step 10ai - first burn at least 20 s away, skip stops before the turn
- A plan's first burn now starts at least 20 s (`MIN_LAUNCH_DELAY_DAYS`) after now, counted from the start of the ship's turn for it: departure time >= now + 20 s + turn time + half the burn time (`_plan_with_delay`, which re-plans from a later start if the planner returned an earlier one).
- "Skip to departure" stops 5 s before the start of the turn for the first burn (before: 2 min before the departure time, which could already be inside the burn window, so the ship's attitude changed instantly).

## Step 10aj - ship heading from one leg, test line for turning
- The ship's flight direction is now measured along the leg it is on (`leg_rel_with_offsets` of that one leg at t +- 60 s) instead of `ship_rel` at both times, which could mix two legs close to a leg change.
- Test line in the info text while the ship turns: "Turning: x% of a half turn | rate .. deg/s, a half turn takes .. s" (remove when the turning is confirmed).
- The shown attitude (`retro_shown`) now follows the plan's attitude no faster than the turning rate (in game time): aborting a launch after the ship turned makes it turn back over the turn time instead of snapping, and any other jump of the plan's attitude is smoothed the same way. The flame shows only when the shown attitude is right.

## Step 10ak - route check, lander test sprite, warp-stop reason
- Test sprite for the ship: `ships/lander` (SSTO brakes nose first, the lander tail first).
- Route check: `GameState.route_conflict(plan, parked)` samples the planned route (departure to arrival, 0.5 day steps, refined near a body) and reports the first body other than the origin, the target and their ancestors whose sphere of influence (Laplace radius `soi_radius_km`; tiny moons without a real SOI are ignored) the ship enters. `_postpone_for_route` then re-plans from later starts (1 day, growing by 1.4x each try, at most 25 tries) until the route is clear, and reports the postponement (or a warning) in the message. Not done for course changes during a flight.
- Test line "Warp stopped: <reason>" for 20 s after every automatic warp drop (atmosphere entry, a burn or pass with its leg label, a smaller view), to find unexpected stops.

## Step 10al: lock fixes, gradual burns, heat shield in percent, fly-by, top third, retracted lander (version 0.1)

- **Ship view lock** (`orbit_view.gd`): the view follows the ship only after a zoom by hand (pinch, wheel) or a double tap on the ship, never from a drag. It follows only while the ship is really in orbit around the body the camera is on (leg kind `orbit` or `aero`, not a transfer). It lets go when the view is zoomed out to less than 1/1.5 of the scale at which it began to follow, or when the ship's orbit body changes, and then centres smoothly on that body (the scale stays).
- **Burns** (`game_state.gd`): propellant of the departure and the arrival burns is taken out of the tanks while the burn runs (`_burn_fuel_gradually`), by the share of the burn window that is over; the arrival burn is shared among the propulsive capture legs by their duration. The plan is finished (arrival message, plan cleared) only after the last burn or pass of its capture legs (`_plan_finish_time`), not at the middle of the burn. The time flow is no longer dropped at the arrival. The departure can be aborted until the burn starts (`departure_done` is set at the start of the burn window).
- **Warp at the atmosphere**: reaching the outer limit of the atmosphere of an aerobraking plan only slows the time flow down to 1 min/s (`AERO_WARP_INDEX`); it drops to real time at the start of the turn for the pass. (Orbit decay passes still drop to real time.)
- **Heat shield in percent**: arrival message, status line and planner show the share of the shield capacity (used / left). `GameState.aerobraking_damage(heat, peak_g)` is the damage (health share) that the arrival uses and the planner predicts: "Expected damage: health 100% -> 62%". Heat stays in MJ/m2 internally.
- **Fly-by** (`aero_braking.gd`): if the passes leave the ship too fast, the planner looks for a burn right after the last pass (`escape_capture_dv`: set the apoapsis, raise the periapsis half an orbit later) and uses it if the tanks hold enough delta-v ("burn_assist"). Otherwise the outcome is `flyby`: no capture legs, the ship stays on its transfer orbit around the Sun and is not lost. Simplifications: the energy the passes took and the deflection are not added to the heliocentric orbit; the burn is after the pass only (not before or during it).
- **Top bar**: at most the top third of the screen (`MAX_HEIGHT_*` 0.34). A drag with a finger or the left button scrolls it, and the wheel scrolls it without zooming the map.
- **Ship sprite**: `ships/lander_parts/lander_body` (legs retracted), 22.6 px long (`SHIP_LENGTH_PX`), 30% smaller than the extended lander at 36 px.
- **Start date** (`bodies.json` `game_start`): 2047-02-23 (JD 2468764.5). The first Earth to Ceres window after it (about 2047-03-19) sends the ship through the sphere of influence of the Moon (about 1,700 km from the Moon's centre in a straight-line model), to test the route check. Press Reset game to start from it.

## Step 10am: launch moved a few days to clear a body, top bar 45%
- `_postpone_for_route` (orbit_view.gd) first tries shifting the departure by 1, -1, 2, -2 ... up to 30 days (`ROUTE_SHIFT_*`): the nearest time whose route clears every sphere of influence, whose burn can still start in time and whose total delta-v (departure + propulsive arrival) is within the ship's delta-v (or 5% above the planned cost, if aerobraking is needed anyway). Message: "Optimal launch window not possible. Launch moved +x days until <Body> is out of the way." Only if nothing works the old postponement to a later window is used.
- `TransferPlanner.lambert_transfer`: conic through the origin and the target position (counter-clockwise, no full revolutions) for a departure off the window, with the same flight time as the window's transfer. The transfer stores `v_dep` / `v_arr`; `departure_velocity` / `arrival_velocity` give the tangential velocities for the Hohmann transfers, so the burn functions work for both. Checked in a Python port: the conic ends at the target position (0 km miss) for shifts of -10 to +10 days. Planets and moon-to-planet transfers only (`MissionPlanner._transfer`); other plans fall back to postponing.
- `MissionPlanner.make_plan(..., fixed_departure, quick)`: `quick` skips the aerobraking setup (cheap, for trying the shifts).
- Top bar: 45% of the screen height (`MAX_HEIGHT_*`).

## Step 10an: follow the ship through burns, release at 25%, moon departure display, route-shift test line
- Ship follow (`orbit_view.gd`): releases at 1/1.25 of the scale where it began (`FOLLOW_RELEASE_FACTOR`, before 1/1.5). It keeps following through an escape or transfer burn and while the ship is far from the body (no centring on the body, no zoom change). It lets go only when the view is zoomed out past the factor, when the player taps out (any zoom to a body) or when the ship goes into orbit around another body (then the view centres on that body, the scale stays), or when the ship is lost.
- Moon departure display (`game_state.gd`): a transfer from a moon to another planet is calculated from the planet's centre. The transfer leg now carries `anc_offsets`: for every body above the moon (the planet, the Sun) the jump between the ship's place at departure (moon position plus parking orbit point) and the transfer's own start, faded out (`_faded`) as the ship moves away. In the planet view the ship therefore leaves from the moon. Cost and timing are unchanged. A proper solution is planned for version 0.2.
- Test line (remove after the route shift works): when the launch had to be postponed, the message ends with "[Route shift test: tried N, no plan, other time, too soon, too costly (cheapest, limit), still blocked, full plan failed]".

## Step 10ao: fly-by course and heating
- A fly-by plan (outcome `flyby`, aerobraking on) now has its own local course in the target's view: `transfer_leg_for_plan` sets `to_body`, `to_ref` and `to_hyp` for it. The course is a hyperbola round the target with the periapsis at the aerobraking altitude (target radius + `aero["h_km"]`), approaching along the real direction of the transfer. The way out is turned by the swing round the body (`delta_out` / `shift_out`, used by `_blend_hyperbola` for times after the periapsis). The planned route is drawn in the target's view also for the way out (60 days at most, until the path leaves the view). The Sun-centred path is unchanged (no energy change or deflection is added to it).
- The pass of a fly-by now exists as an event of the transfer leg (`flyby_t`, `flyby_days`, `flyby_heat`, set in `set_morph_times`). `heat_at` uses it, so the triangle glows, the hull heats and the plasma shows during the pass. `manoeuvre_windows` has a window for it (tail first, turn before, warp drops to real time for it like for a normal pass). `aero["pass_days"]` is set also for a fly-by.
- Ship / triangle fade (`orbit_view.gd`): zooming in, the sprite fades in completely over the first half of the range (`SHIP_FADE_FROM` to full size) and only then the triangle fades out over the second half; zooming out is the reverse.
- Route-shift test line is still in (waiting for its result).
- The menu shows the build next to "Prototype": "Prototype, version 0.1 - Step 10 ao" (`BUILD_LABEL` in `menu_view.gd`). Update it with every new build.


## Step 10ap: precision near small bodies, approach direction

- B-014: `Kepler.position_xy` returns a position as two 64-bit floats. `GameState._leg_rel` and `body_rel_to` now add and subtract in 64-bit and convert to Vector2 only at the end (Vector2 is 32-bit: about 32 km steps at the distance of Ceres, which made the route jagged and the ship shake).
- B-015: the capture orbit stays counter-clockwise (direction of the body's rotation). After building the approach hyperbola, `transfer_leg_for_plan` samples the drawn course over the last 2 days before arrival; if it sweeps clockwise round the target it sets `leg["to_mirror"]` (the capture point's angle) and `leg_rel_with_offsets` mirrors the course about that axis. The capture point itself is on the axis, so nothing jumps. The delta-v cost of a real reversal is left for version 0.2 (target orbit direction slider).
- Build label: "version 0.1 - Step 10 ap".

Step 10ap, second round: after the first 10ap test (Ceres) the course was smooth but still came in clockwise and the ship reversed during the capture. The Ceres approach had no hyperbola (the plain faded course), so the clockwise check now runs for every capture, and the mirror is applied in both cases (hyperbola and faded course) in `leg_rel_with_offsets`.


## Step 10aq: complete package

No code change beyond the build label ("version 0.1 - Step 10 aq"). This zip holds the whole pkg folder (scripts, data, art) as of 10ap second version, so that nothing can be a mixed-up older file.

## Step 10ar: capture at the natural point of arrival

- In a planet-to-planet (or moon-to-moon) transfer the periapsis of the capture orbit used a fixed direction (0 deg), so an approach from above had to be mirrored (10ap/10aq). Now `GameState.natural_capture_axis_deg` gives the periapsis direction from the real arrival: the direction of the ship's velocity relative to the target at arrival, turned back by atan(sqrt(e^2-1)) of the arrival hyperbola (e = 1 + rp * v_inf^2 / gm). The ship passes the target on the side where it sweeps round counter-clockwise (the body's rotation). It is stored in `plan["capture_phase_deg"]` by `MissionPlanner.make_plan` for aimable arrivals.
- The delta-v does not change: `TransferPlanner.capture_dv` depends only on the arrival energy and the target orbit. The planned course still aims at the body's centre; the side the ship passes on is the display/orbit geometry (hyperbola shift) and costs nothing in this model.
- The mirror of 10ap stays as a guard (it only acts if a course would still sweep clockwise) and should not trigger any more.
- The axis offset of the target orbit still counts from the arrival direction.
- Build label: "version 0.1 - Step 10 ar".

## Step 10as: curved approach for transfers that miss the centre

- The curved approach (hyperbola round the target, `to_hyp`) was only used if the transfer missed the target's centre by less than twice the capture radius. At Earth (about 13,000 km) and at Ceres with an axis offset the transfer misses by more, so the course ran straight to the capture point, through the planet. Now the limit is `APPROACH_MAX_MISS_KM` (1e6 km). The far part of the course keeps its own miss (it is shifted by the same impact parameter as before), and near the body the hyperbola takes over.
- A line for the Godot output shows the miss distance, the capture radius and whether the curved approach was used ("approach to ...", printed when it changes).
- Build label: "version 0.1 - Step 10 as".

## Step 10at: only the local course in the target's view

- B-018: in the view of the target body (`leg_rel_with_offsets`, `to_hyp` case) the course is now the hyperbola alone (`_hyperbola_pos`), no longer blended with the transfer's own course. With an axis offset the hyperbola comes in from another direction than the transfer (which aims at the centre), which showed as a visible transition on entering the target's view. For a fly-by the way out is the other arm of the same hyperbola. The Sun view still shows the transfer itself. The departure side (`from_hyp`) still blends.
- The axis angle shown for the orbit ("axis 276 deg") is measured from the right-hand direction (0 deg, east), counter-clockwise: arrival point at 186 deg plus offset 90 deg = 276 deg. See B-019.
- Build label: "version 0.1 - Step 10 at".

## Step 10au: universal orbit axis (B-019)

- The axis of a non-circular target orbit is now measured in the frame of the whole solar system (counter-clockwise from east) and is the same for every body: `AeroBraking._axis_deg` returns `offset_deg` itself, no longer arrival angle + offset. A circular orbit has no axis and continues from the arrival.
- Option 3 (aim, then turn): the arrival aim point can turn the periapsis towards the target axis by up to `AIM_RANGE_DEG` (20 deg) for free (`_arrival_axis`). What is left (`axis_turn_deg`) is turned with a burn at the crossing point of the two ellipses (`axis_turn_dv`, included in the capture burn). Arrivals that cannot be aimed (moon to its planet, orbit changes, central-body course changes) turn the whole gap.
- Course changes during a flight (`course_change.gd`) now take the natural capture axis too (it was 0 before).
- Quick plans (used for the shifted-launch search) include the turn burn, so the cost is the same as in the full plan.
- Orbit changes: the offset is the absolute axis as well (`_plan_orbit_change`).
- The plan text has a new line: "Orbit axis: ... (solar system frame), arrival aimed at ...; turning the axis by ... costs ... m/s".
- `AIM_RANGE_DEG` is a guess; change it in aero_braking.gd if the free range should be bigger or smaller.
- Build label: "version 0.1 - Step 10 au".

## Step 10av: the orbit after capture ends at the universal axis (B-020)

- Cause of the 10au test failures: `_use_propulsive_capture` (capture without aerobraking) put the target orbit at `_arrival_axis` (the aimed axis, at most 20 deg from the natural direction) instead of `_axis_deg` (the universal axis), so the turn burn was paid but never carried out (Earth to Moon with offset 90 stayed at 260 deg; Earth to Ceres gave 166 deg). The aerobraking path already used `_axis_deg` for its last leg.
- Now, if a turn is left after aiming (more than 0.5 deg), the propulsive capture has two legs: "Capture orbit" at the arrival axis, and half an orbit later (at the apoapsis, where the turn burn is) the target orbit at the universal axis. Without a turn it is one leg at the universal axis. `t_end` is the time of the turn.
- Build label: "version 0.1 - Step 10 av".

## Step 10aw: the axis turn happens at the crossing point of the two orbits (B-021)

- 10av turned the axis at the apoapsis, where the old and the new ellipse do not meet, so the ship jumped to the new orbit (position snap during the burn). Now (`AeroBraking._append_turn_leg`) the ship coasts on the capture orbit (target shape, aimed axis) to the first of the two points where this orbit crosses the target orbit (axis universal). These lie on the line that bisects the two axes: true anomaly turn/2 or turn/2 + 180 deg on the old orbit, minus the turn on the new one. At a crossing both orbits have the same position and speed, only the radial speed changes sign, so the burn is radial and costs exactly what `axis_turn_dv` says (2 e v sin(turn/2)). No position jump.
- It is used for the propulsive capture (turn starts at the periapsis, anomaly 0) and after the last aerobraking pass (ship at the apoapsis or periapsis of the target-shaped orbit, `final_anomaly`). The label of the first leg is "Capture orbit around X" (kind aero), the leg after the turn "Orbit around X" (kind orbit). `t_end` is the time of the turn burn.
- Aiming (20 deg free, `AIM_RANGE_DEG`) is unchanged.
- Helper `_mean_anomaly_deg(e, nu)` (true to mean anomaly).
- Build label: "version 0.1 - Step 10 aw".

## Step 10ax: the axis-turn burn is shown as a rotation and stretch (B-022)

- During the burn the shown orbit (`GameState.morph_at`) was a linear blend of periapsis, apoapsis and axis between the old and the new orbit, which looks like morphing and moves the orbit away from the ship. For the legs flagged `axis_turn` (the leg after the turn, set in `AeroBraking._append_turn_leg`) `_axis_turn_orbit` is used instead: P is the crossing point, the velocity goes linearly from the old to the new one (only the radial part differs), and the orbit shown is the one through P with that velocity (`CourseChange.state_segment`). The orbit therefore turns about P and shrinks and grows a little in between, and the ship stays on it.
- `set_morph_times`: the axis turn is its own burn window (duration from `axis_turn_dv`), the other capture burn gets the rest of the delta-v (was the whole delta-v for each leg).
- Build label: "version 0.1 - Step 10 ax".

## Step 10ay: view zoom with the ship's apoapsis, slider limit, planner stays open (B-023)

- `GameState.view_extent_km`: a ship that is in orbit around the body (leg parent = the body, kind not "transfer") and whose apoapsis is inside the sphere of influence keeps its whole orbit in the view: extent = max(standard, apoapsis * 1.1). Before, a wide orbit around Mars (apoapsis 40,000 km, wider than Deimos) made the automatic view jump out to the Sun.
- `GameState.max_orbit_altitude_km(id)`: sphere of influence minus the radius (at least one radius); 100 radii for bodies without a sphere of influence. `OrbitControl.setup` uses it for the sliders and the spin boxes; an altitude can no longer be typed above it (`allow_greater` is off for the altitude boxes, and `_commit` limits the value).
- Changing the destination while the planner is open (`OrbitView._on_target_changed`): the planner stays open. The orbit (periapsis, apoapsis, offset) is kept (`_orbit_for_body`), but the periapsis is raised to the atmosphere limit of the new body if needed and the altitudes are limited to its maximum; then `_make_plan(false)` plans again, so aerobraking and the limits start fresh for the new body. Without an open planner (or during a flight) nothing changed.
- Build label: "version 0.1 - Step 10 ay".

## Step 10az: ship attitude during the axis-turn burn (B-024)

- Cause: the ship's heading is the velocity direction on the current leg (flipped for a retrograde burn). The axis-turn burn is radial at the crossing point, so `_burn_is_prograde` was practically random (it showed retrograde the whole time), and the heading followed the old course until the leg switched, then snapped to the new one.
- Now the windows of axis-turn legs (`GameState.manoeuvre_windows`, flag `fixed`) carry `fixed_angle` = direction of the velocity change at the crossing point (`_burn_heading`, cached in the leg as `burn_heading`; screen angle, the nose points along the thrust). `attitude_at` returns `fixed` (0..1) and `fixed_angle`: the ship turns from its course to that heading during the usual lead time (a half turn at the rotation rate) before the burn, keeps it fixed in space for the whole burn (`burn` = 2), and turns back to its course afterwards. `OrbitView` blends the heading with `lerp_angle`; the flame burns for `burn == 2`.
- Retro state (nose first / tail first) is not changed by this burn; the next burn uses the same previous attitude as before.
- Not changed: other burns, aerobraking passes, the line fade (still planned, B-025).
- Build label: "version 0.1 - Step 10 az".

## Step 10ba: orbit change with a new axis at the body the ship orbits (B-025)

- Seen in 10az: changing the orbit at Ceres from offset +90 to -90 made the ship jump to the old periapsis and then to the new one: no turn of the ship, no burn. Cause (`MissionPlanner._plan_orbit_change`): the two apsis burns lead to the target shape at the axis of the old orbit, but the final orbit leg was drawn at the universal target axis directly (and with zero delta-v for the burns when only the axis differs), so the ship switched orbits without any burn. `capture_phase_deg` was also the axis of the old orbit even when the first burn already put the new periapsis on the target axis (circular start).
- Now `capture_phase_deg` is the axis of the orbit the burns lead to (`middle_axis`). If a turn to the universal axis is left (`AeroBraking.axis_turn_deg` > 0.5 deg), the capture leg is the target shape at that axis, starting where the apsis burns end (`final_anomaly`), and `AeroBraking._append_turn_leg` adds the radial burn at the crossing point of the two orbits (same as after an arrival; `axis_turn_dv` is in `dv_arrival`; `t_end` is the time of the turn). The ship attitude for this burn is the one from 10az.
- Build label: "version 0.1 - Step 10 ba".

## Step 10bb: the turn to and from the axis-turn burn heading at the ship's turning rate (B-026)

- Seen in 10ba: the ship still turned instantly to the burn heading before the axis-turn burn and back afterwards. In 10az the blend between the course and the burn heading was a function of the game time only (smoothstep over one half-turn time); the other turns (retro/prograde, aerobraking) additionally go through `OrbitView._turn_towards`, which never lets the shown attitude change faster than `GameState.rotation_rate_deg_s()` in game seconds.
- Now `GameState.attitude_at` returns `fixed` as the wanted value (1 from one half-turn time before the burn until the end of the burn, otherwise 0; `burn` = 2 only inside the burn) and `OrbitView` runs it through the same `_turn_towards` (new parameter `fixed_heading`, own state `fixed_shown`/`fixed_jd`; the body of the function is the same for both). The heading is `lerp_angle(course heading, fixed_angle, fixed_shown)`; the flame burns only when `fixed_shown` has reached 1.
- The test line "Turning: ..." (top left) is now also shown during this turn.
- Build label: "version 0.1 - Step 10 bb".

## Step 10bc: the change-over from the local course to the transfer when leaving an eccentric orbit (B-027)

- Seen in 10bb: leaving an eccentric orbit of Phobos (periapsis 20 km, apoapsis 500 km) for Deimos, the blue course left the moon on a line that bent away well inside the parking orbit: the change-over from the local course (hyperbola round the moon) to the transfer's own course happened too close in.
- Cause: `GameState._blend_hyperbola` uses the periapsis radius `rp` of the local hyperbola for its sizes (pure hyperbola inside 3 rp, pure transfer course beyond max(6 a, 12 rp)). For an eccentric parking orbit the periapsis is much smaller than the orbit, and for a tiny moon `a` is a few metres, so 12 rp (about 400 km here) was less than the apoapsis.
- Now `transfer_leg_for_plan` stores `hyp["scale"]` = the apoapsis radius of the parking orbit (`a (1 + e)`), and `_blend_hyperbola` uses `max(rp, scale)` in place of rp. For circular parking orbits nothing changes (apoapsis = periapsis radius). Arrival side unchanged (it does not blend).
- Build label: "version 0.1 - Step 10 bc".

## Step 10bd: the view includes the intended and the future orbits; no warp drop inside an orbit around a tiny moon (B-028, B-029)

- Seen in 10bc: (B-028) with the planner open the view could not be zoomed out far enough to show the intended orbit (it snapped out to the Martian view); (B-029) in an orbit around Phobos (periapsis 20 km, apoapsis 500 km) the time flow dropped to 1 min/s once per orbit at about 440 km altitude ("the ship enters a smaller view").
- Cause: `GameState.view_extent_km` only counted the orbit the ship is on now, and only if its apoapsis was within the sphere of influence. Tiny moons (Phobos, Deimos) have no sphere of influence (`soi_radius_km` = 0), so their orbits were never counted; the view of a body without moons was 1.5 a (semi-major axis) which is smaller than the apoapsis (1.88 a here), so the ship left the Phobos view on every orbit and `_next_view_entry` dropped the warp when it came back.
- Now: new `GameState.max_orbit_radius_km(id)` = sphere of influence (at least two radii), 100 radii above the surface for bodies without one, infinite for the Sun. `view_extent_km` includes the apoapsis + 10% of every orbit leg round the body from the current leg on (the orbit of the ship and the orbits of a launched plan) and of the intended orbit of the plan in the planner (`plan["ra_t"]` of `plan["target_id"]`), as long as the apoapsis is within `max_orbit_radius_km`. Since the planner limits the altitude of orbits to the same value (`max_orbit_altitude_km`), an orbit always fits in its view: the altitude where the ship is "approaching" (enters the view of the body and drops the warp) is never lower than the highest orbit.
- Build label: "version 0.1 - Step 10 bd".

## Step 10be: the route leaves an eccentric orbit tangentially (B-031)

- Seen in 10bd: leaving an eccentric orbit of Phobos for Deimos, the blue route left the orbit at a sharp angle at the ship's position instead of continuing along the direction of flight.
- Cause: the local hyperbola in `GameState.transfer_leg_for_plan` had its periapsis at the departure point, so it left across the radius. That equals the direction of flight only at an apsis (or on a circular orbit). On an eccentric orbit the ship's velocity at the departure point can be tens of degrees off that.
- Now: the hyperbola is built to pass through the departure point with the same radius, the same speed at infinity and the same direction as the orbit's velocity there (angular momentum from the flight-path angle, eccentricity from it, periapsis angle and time of periapsis back-calculated from the true anomaly). Circular orbits, orbits at an apsis (angle < ~3 deg from the radius normal) and clockwise orbits keep the old construction.
- Build label: "version 0.1 - Step 10 be".

## Step 10bf: the context of the ship (B-032)

- Seen in 10bc/10bd: the time flow dropped to 1 min/s at an altitude inside the highest orbit round Phobos ("the ship enters a smaller view"), and leaving a small moon the view did not go back to the larger body. The drop and the view switch followed the size of the view, not a real boundary.
- Now every body has a context radius, `GameState.context_radius_km(id)` = `max_orbit_radius_km(id)` (the edge of the sphere of influence, at least two body radii; 100 radii above the surface for bodies without one: small moons, asteroids, comets; infinite for the Sun). The ship has a context, `GameState.ship_context_id` (a ship parameter; one ship for now), worked out by `update_ship_context(jd)` every step: the body with the smallest context radius that contains the ship. It is left at `CONTEXT_HYSTERESIS` (1.05) times the radius, so a ship on the edge does not flip.
- The warp drop to 1 min/s now happens only when the ship gets into the context of a smaller body than its own (`_next_context_entry`, message "the ship enters the space of a smaller body"), never from the view size or a zoom.
- The view of a body is only used inside its context (`smallest_view`), and the automatic view goes to the next larger body at once when the ship is beyond the context of the body it shows (`OrbitView._update_auto_frame`). The planner's altitude limit is the same value (`max_orbit_altitude_km`, from 10bd).
- Not in this build: the minimum zoom from the ship's scale (B-033), which waits for ship sprite scaling.
- Build label: "version 0.1 - Step 10 bf".

## Step 10bg: the view follows the context (B-032, second part)

- Seen in 10bf (Jon): (1) the warp no longer dropped in orbits, but after planning at Phobos, panning by hand and launching to Mars the camera stayed where it was panned (on Phobos); (2) arriving at Mars the warp dropped at the edge of the sphere of influence but the view changed only much later, at the edge of the Martian moon system's view: two different thresholds.
- Cause: (1) a pan sets `free_camera`, which only ends when the view target changes; at launch the target (Mars) did not change, so the hand-placed camera stayed. (2) The view switch used the size of the view of the body (`view_radius_km`), the warp drop the context radius.
- Now: `OrbitView._update_context_zoom` starts a zoom to the view of the moment (and ends the free camera) every time the ship's context changes (`GameState.ship_context_id`), when leaving the highest altitude of a body and when entering a smaller context. `GameState.view_extent_km` of the context body of a ship that is flying through it (transfer leg) includes the ship's distance (+10%), so the view of the body is entered at the same moment as the context, and the view fits the ship until it leaves the context.
- Build label: "version 0.1 - Step 10 bg".

## Step 10bh: the context ends at the normal view size (B-032, third part)

- Seen in 10bg (Jon): entering the space of Mars the warp dropped and the view changed, but at the extreme edge of the sphere of influence, so the view was much wider than the normal Martian view.
- Now `GameState.context_radius_km(id, jd)` = the distance the view of the body shows at the edge of the screen (`view_radius_km`, which contains the orbits of its moons and of the ship) but not more than the edge of its sphere of influence (`max_orbit_radius_km`). The warp drop, the change of the view and the leaving of a context all use it. The distance of a ship flying through is no longer added to the view size (10bg).
- Build label: "version 0.1 - Step 10 bh".

## Step 10bi: small moons with a tiny sphere of influence: Deimos (B-034)

- Seen in 10bh (Jon): after capture into a circular 20 km orbit round Deimos the view stayed in the Martian context.
- Cause: `soi_radius_km` gives Deimos a sphere of influence of 8.1 km (radius 6.2 km; Phobos: 7.2 km, below its radius 11.1 km so it counted as none). `max_orbit_radius_km` therefore gave Deimos a context limit of 2 radii = 12.4 km and `max_orbit_altitude_km` 6.2 km, so an orbit at 20 km altitude was outside its own context. Phobos was fine only because its sphere of influence is smaller than the body.
- Now a body whose sphere of influence is smaller than `TINY_SOI_RADII` (5) body radii counts as having none, like Phobos: `max_orbit_radius_km` = 101 radii, `max_orbit_altitude_km` = 100 radii (Deimos: about 620 km). Moon (38 radii), Ceres (164) and the planets are unchanged.
- Build label: "version 0.1 - Step 10 bi".

## Step 10bj: ship design screen in portrait and with the on-screen keyboard (B-012)

- Not run on a phone (cannot be tested here): the layout has to be tried on the Fairphone in portrait.
- The content scale on phones is 2.5, so a portrait screen is only about 430 units wide. The screen did not wrap anything: the long lines of the result text ("Warning: acceleration above ...", "For comparison ...") and the titles of the sliders gave the scrolled column a minimum width wider than the screen. Now the result text, the headings and the slider titles wrap (`AUTOWRAP_WORD_SMART`, minimum width 70-100 units), the text boxes are narrower (110 units, the name 180).
- The on-screen keyboard: `_process` reads `DisplayServer.virtual_keyboard_get_height()` (screen pixels, divided by the content scale) and adds it to the bottom margin of the scrolled screen, and `ScrollContainer.ensure_control_visible` scrolls the text box in focus into view when it gets the focus or when the keyboard appears.
- The start menu was not changed: it is a centred column of fixed-width buttons (320 units), which fits a portrait phone at scale 2.0 (about 540 units wide).
- Build label: "version 0.1 - Step 10 bj".

## Step 10bk: line fade (B-030), one course line near a moon (B-035 part), spacing of the text list

- Not run (no Godot here): to be tried by Jon.
- The green ship orbit now fades with the same zoom rule as the blue lines (`OrbitView._too_big_fade`, the size of the view of the body it orbits against the screen: 1.6 to 5 half-screens), next to its own fade at the tiny end (2 to 6 px above the body). `_draw_map` uses the same function for the scenes.
- While a transfer leg is flown inside the context of another body (`GameState.ship_context_id` differs from the parent of the leg: approaching or leaving the Moon, Phobos ...), the green orbit of the leg is not drawn: the blue route of that body's view is the ship's course and the ship is drawn on it (it follows `leg_rel_with_offsets`), so there are no longer two lines that disagree.
- `TopBar.STATUS_ITEM_GAP` (10 units, about half a line) is the spacing between the items of the text list (VBox separation of the bar's box).
- Not changed: the departure from a moon or a moon system to a planet is still not tangential (B-008 second part, B-035): 0.2.
- Build label: "version 0.1 - Step 10 bk".

## Step 10bl: fade distances of the orbit lines (B-030, second part)

- Not run (no Godot here): to be tried by Jon.
- Seen in 10bk (Jon): green and blue lines now fade together, but too soon: at 4000 km altitude round Earth they began to fade when Earth was about 1/10 of the screen width (should be about 1/2); zooming out they should fade about 20% later.
- The code that was meant to give the scene lines the shared `_too_big_fade` had not been applied in 10bk (the scene loop still had its own copy of the formula with the same numbers, so it behaved the same); both now use `_too_big_fade`.
- New constants in `orbit_view.gd`: `LINE_FADE_BIG_HALF_SCREENS` = (8, 25) half-screens (was 1.6 and 5: five times later when zooming in) and `LINE_FADE_SMALL_PX` = (13, 48) px (was 16 and 60: 20% smaller views keep their lines when zooming out).
- Because the lines now stay until they are up to 25 half-screens big, the green orbit is hidden only beyond 25 half-screens (was 8), and long lines get more points (`_sample_count`: the base count times the line's size in screens, at most 2048) so that no corners show: green orbit (128), the orbits of the moons (160), the capture rings (64).
- `_half_screen()` returns the half size of the map area (used by `_fit_scale` and `_draw_map`).
- Build label: "version 0.1 - Step 10 bl".

## Step 11a: city lights on the night side (shader support)

- Not run (no Godot here): to be tried by Jon. The art (`earth_glow.png`, same size as `earth.png`, in the sprite pack next to `earth.png` and `earth_n.png`) is not in the repository I can see (the last version there has no `earth_glow.png`), so it has to be in `asteroid-miner-sprites/sprites/bodies/` for the lights to show. Without it nothing changes.
- New shader `asteroid-miner-sprites/shaders/city_lights.gdshader` (copy it into the project with the zip): additive (`blend_add`) layer that shows the glow texture only where the Sun does not light the body. The lit side is worked out like in `sprite_lit.gdshader` for a planet (`sun_elevation` 0) from the body's own normal map and `sun_dir`, so the lights fade out where the daylight fades in (smoothstep from 0.04 to -0.30 of the lit value; `strength` scales the brightness).
- (23 Nov) The shader samples `TEXTURE` itself and multiplies by a `modulate` varying (like sprite_lit.gdshader) instead of reading `COLOR`.
- `SpriteLibrary.night_material(normal)` makes the material (null when the shader or the normal map is missing; then the lights are not shown at all, instead of showing all round).
- `OrbitView._place_body_sprites` asks for the layer of any body that has a `<key>_glow.png` (so far only Earth): drawn above the body and its snow, lit by the body's normal map, with the body's opacity. `_request_sprite` has a new `night_of` parameter (the key of the body whose normal map is used) and `_apply_sprites` creates the night material for such a node.
- The menu now shows only the build name: "Alpha v0.1.11.a Testing" (the word "Prototype, " in front is gone). Names from now on: Alpha v0.1.[step].[sub-step] Testing.
- Not done in this build: the atmospheric halo (11b).

## Step 11b: atmospheric halo

- Not run (no Godot here): to be tried by Jon. The art (`atmo_day.png`, `atmo_twilight.png`, two generic white layers) is in the sprite pack of 23 Nov, but not in the repository I can see, so I could not look at it: the code looks for the files in `sprites/bodies/`, `sprites/scenery/` and `sprites/effects/` (`SpriteLibrary.atmo_key`), and draws nothing when they are missing.
- Assumptions to check: both layers use the same scale as the body sprites (disc radius 192 px, pivot from sprites.json or the image centre), and the Sun is on the right of the picture (like `sun_dir` = right in the lighting shader). If the halo points the wrong way, change `ATMO_ROTATION_OFFSET_DEG` in `orbit_view.gd`.
- New file `data/atmospheres.json`: per body id the day tint, the twilight tint (RGB 0-1) and the strengths of both layers. Earth blue with orange twilight, Mars butterscotch with blue twilight, Venus, Titan, Jupiter, Saturn, Uranus and Neptune with their own colours (only Earth and Mars exist in the game so far). These are my starting values, written without seeing the `atmosphere` entries of the pack's sprites.json, which are not read.
- `OrbitView._place_body_sprites` asks for the two layers for every body listed there, with the body's position, scale and opacity times the strength; `_request_sprite` has new `tint` and `rotation_rad` parameters; `_apply_sprites` gives these nodes an additive material (`CanvasItemMaterial` blend add), the tint as colour and the rotation toward the Sun (the layers do not turn with the planet's own rotation or tilt).
- Build label: "Alpha v0.1.11.b Testing".

## Step 11b2: fix for the missing atmospheric halo

- Not run (no Godot here): to be tried by Jon.
- Seen in 11b (Jon, 24 Nov): no haze or twilight glow at Earth or Mars; the files `atmo_day.png` and `atmo_twilight.png` are in `asteroid-miner-sprites/sprites/effects/` (found by the code), both 460 x 460 px, Sun on the right.
- Cause: `SpriteLibrary._setup()` never read `data/atmospheres.json` (the edit that added the loading did not apply in 11b), so `SpriteLibrary.atmosphere(id)` was empty for every body and no layer was requested. Now `_setup()` reads it, and writes a warning to the output when the file cannot be read.
- Build label: "Alpha v0.1.11.b2 Testing".

## Step 12a: Settings screen

- Not run (no Godot here): to be tried by Jon.
- New button "Settings" on the menu (between Ship design and Quit) opens `settings.tscn` (`scripts/settings_view.gd`); Back returns to the menu. The menu shows "Alpha v0.1.12.a Testing".
- New class `UserSettings` (`scripts/user_settings.gd`): all settings are in one file, `user://user_settings.json` (on Windows `%APPDATA%/Godot/app_userdata/<project name>/`), written at every change. `UserSettings.DEFAULTS` holds the default of every setting; `get_value(key)`, `set_value(key, value)`, `reset_all()`, `is_imperial()`, and `on_changed(callable)` for screens that must apply a change at once (called with the key, or "" after a reset). A saved value of the wrong type is ignored. (`data/settings.json` is the starting conditions of a new game, a different thing.)
- The screen has one row so far: Units (Metric or Imperial, default metric whatever the device language). The choice is saved, but the screens do not show imperial units yet (step 12c); a grey note says so.
- `Reset to defaults` puts every setting back and shows the defaults in the rows.
- Rows are made by `_add_choice` (drop-down list). The slider helper (slider with its number next to it) is written with the first slider setting in 12b, so that it is tested on a real setting.
- The settings file is in `user://`, so the export filter does not matter for it.
- Build label: "Alpha v0.1.12.a Testing".

## Step 12b: visual settings

- Not run (no Godot here): to be tried by Jon. (12a: the Settings screen was blank when the game was started with Run from the project list, and fine after Edit and Run: the new files had not been imported.)
- `UserSettings` has the new settings (defaults in `DEFAULTS`): `milkyway_brightness` 1, `star_brightness` 1, `parallax_strength` 0.5 (saved only; the star background itself is 12d), `text_scale` 1 (menu and panel text), `map_label_scale` 1 (body names, ship name, numbers of the top bar), `line_brightness` 1, `line_width` 1, `effects_intensity` 1, `colour_blind` false, `show_body_names`, `show_moon_orbits`, `show_tiny_rings` (all true). New helpers: `number(key)`, `flag(key)`, `colour(name)` (palette: warning, paused, ship_orbit, course; normal and colour-blind version), `text_px(base)`, `map_text_px(base)`, `apply_text_scale(root)`, `remove_listener`.
- The settings screen has sliders (with the number next to each, two decimals), check boxes and the Units list, in sections: Background, Text size, Orbit lines, Effects, Colours, Labels, Units. Reset to defaults sets everything back and shows it.
- Menu and panel text: `apply_text_scale(self)` gives the root of the menu, the settings screen, the ship design screen and the orbit map a Theme with `default_font_size` 16 x the setting (everything without an own font size follows; the headings with their own size use `text_px`). The settings screen follows the slider at once; the other screens read it when they are opened. Map labels: `map_text_px(16)` for the body names, the ship name, and the labels of the top bar (`TopBar.refresh`).
- Orbit lines: `OrbitView._fade` multiplies the opacity by `line_brightness` (at most 1); `_lw(width)` multiplies the width by `line_width` for the orbit lines, the planned course, the capture rings and the green ship orbit.
- Effects: `effects_intensity` scales the plasma (opacity), the hull glow (`heat` of the lighting shader) and the engine flame (opacity, off at 0) in `_apply_ship`.
- Colour-blind palette: the green ship orbit and the blue planned course become yellow and sky blue, the orange warning line yellow, the red "Paused" reddish purple (`UserSettings.colour`). Colours of other panels are not changed yet. The orange heating triangle and the orange facility squares are unchanged.
- Labels: `show_body_names` hides the names of the bodies (not the ship name), `show_moon_orbits` hides the orbit lines of moons (the planets round the Sun stay), `show_tiny_rings` hides the rings round bodies smaller than 2 px.
- Build label: "Alpha v0.1.12.b Testing".

## Step 12c: behaviour and display settings (units not yet)

- Not run (no Godot here): to be tried by Jon. 12b was tested OK by Jon on 24 Nov.
- The imperial display of the Units setting is not in this build: it touches about 60 texts (distances, speeds, masses, accelerations on the map, in the planner and on the ship design screen) and the input boxes with km and kg values, so it gets its own build (12c2). The setting is only saved so far.
- New settings (defaults in `UserSettings.DEFAULTS`): `animations` true, `ship_sprites` true, `orientation` "auto", `frame_cap` 60.0, `lighting_shader` true. Settings screen: sections Behaviour (Animations, Ship sprites) and Display (Screen orientation, Frame rate limit, Lighting shader) above Units.
- Animations: `OrbitView._process` shows the burn-up animation only when `animations` is on (the "Ship lost" message is always shown).
- Ship sprites: off = the ship is always the triangle icon, never the sprite (`_draw_map`, the same as when the ship sprite is missing).
- Screen orientation and frame rate: `UserSettings.apply_display()` sets `Engine.max_fps` (30 or 60) and, on phones and tablets only (`OS.has_feature("mobile")`), `DisplayServer.screen_set_orientation` (sensor, sensor portrait or sensor landscape). It is called when the menu and the map open and when one of the two settings changes. If the Android export has its own orientation setting, this call overrides it while the game runs.
- Lighting shader: off = `SpriteLibrary.lit_material` and `night_material` return null, so planets, moons and the ship are drawn flat (no light and shadow, no city lights); the atmospheric halo (additive layers) is not affected. The nodes are made when the map opens, so the change shows after it is opened again.
- Build label: "Alpha v0.1.12.c Testing".

## Step 12c2: imperial units

- Not run (no Godot here): to be tried by Jon. (12c was split: this is the units part.)
- New class `UnitFormat` (`scripts/unit_format.gd`): the game still works in metric inside; only what is shown and typed is converted when the Units setting is imperial. Distances and altitudes km -> miles (1.609344 km), speeds km/s -> mi/s, small speeds (burns) m/s -> ft/s, masses kg -> lb, larger masses t -> US tons (907.18 kg), accelerations m/s2 -> ft/s2, areas m2 -> ft2, and in the ship design boxes kg -> lb, cm -> in, kN -> klbf (thousand pounds-force). Heat (MJ/m2, MW/m2) and g stay. Costs (EUR) and times are not touched.
- Places changed: the status texts (`GameState.orbit_status_text`, `_km_text`), the planner and info lines in `orbit_view.gd` (fuel, burns, aerobraking, cargo, facilities, refuel and buy messages), the messages of `aero_braking.gd` (crash, burn-up, decay, fly-by), the periapsis and apoapsis boxes (`OrbitControl`: the boxes show miles and the value is converted back to km when typed) and the aerobraking altitude box (`altitude_spin`), the sliders' text boxes and the result text of the ship design screen. Not changed: debug texts (the route shift test report, the approach diagnostic) and the sliders' own scales.
- The screens read the setting when they are opened (the planner boxes are made then), so a change shows when the map or ship design screen is opened again. A plan made earlier keeps the texts it was made with (outcome and warning lines) until it is planned again.
- Rounding: the altitude boxes show one decimal in the shown unit, as before for km, so a typed value in miles is converted to km with a small rounding.
- Build label: "Alpha v0.1.12.c2 Testing".

## Step 12d: star background

- Not run (no Godot here): to be tried by Jon. 12c2 was tested OK by Jon on 24 Nov. Build label: "Alpha v0.1.12.d Testing".
- Art not in the code package: `sky_milkyway.png` and `sky_stars.png` (the night sky from NASA SVS Deep Star Maps, 2048 x 2048 px, 110 degrees across). Put them in `asteroid-miner-sprites/sprites/scenery/` (or `res://sprites/scenery/`). `SpriteLibrary.sky_texture(layer)` also looks in effects, bodies, backgrounds and sky, in that order. If a file is missing, that layer is simply not drawn (no error).
- `OrbitView._update_sky()` (called every frame from `_process`): two Sprite2D nodes in a Node2D (`show_behind_parent`, first child, so behind the body sprites), additive blending (`BLEND_MODE_ADD`), linear filtering. Brightness: `modulate` = (b, b, b, 1) with b = `milkyway_brightness` / `star_brightness`; 0 hides the layer.
- ASSUMPTIONS (images not seen by the code author): opaque or black background (additive blending makes black invisible), square, any pixel size (the larger side is scaled to 1.5 x the larger screen side), no rotation (screen right = ecliptic longitude 0, up = 90 degrees, as the map's x and y).
- Parallax: shift = -strength x (camera distance from the Sun in AU x 20 px + view drag in screen pixels x 0.05), the y axis flipped like the map, limited to 20 % of the larger screen side; plus a slight zoom of the sky: scale x clamp(1 + strength x 0.02 x log10(px per km), 0.9, 1.3). Strength 0 = fixed sky.
- Settings screen: the note of the Parallax slider no longer says "saved only".

## Step 12d2: star background, first corrections

- Not run (no Godot here). Jon's 12d findings: formats and orientation of both images OK (both 2048 x 2048); the Milky Way layer had much too much grey haze; the sky shifted strongly in the last bit of zooming towards a body and the map seemed to snap sideways. Build label: "Alpha v0.1.12.d2 Testing".
- Haze: the Milky Way layer now uses a small canvas_item shader (`OrbitView.SKY_SHADER_CODE`, `blend_add`) that subtracts a black level from each colour channel and rescales: rgb = max(texel - black, 0) / (1 - black), then times the brightness. Setting `milkyway_black_level` (default 0.10, slider "Milky Way haze cut", 0 to 0.3). Measured on the image: the dark parts have a mean of about 0.065 (noise about 0.04), the haze of the band about 0.14, the bright band up to about 0.5. The stars layer is unchanged (CanvasItemMaterial add and modulate).
- Parallax default 0.25 (was 0.5). Note: a value already saved in user_settings.json (0.5) stays until "Reset to defaults" is used.
- Panning: the part of the shift that follows the view offset (`cam_offset` x `cam_scale`) is cut to 10 % (`SKY_PX_PER_SCREEN_PX` 0.05 -> 0.005) and has its own slider `pan_parallax` (0 to 1, default 1, "Background movement when panning"). Probable cause of the snap sideways: `cam_offset` is counted from `cam_body`, so the term jumps when the camera changes its body while zooming in or out. The distance-from-Sun term and the slight zoom of the sky (both scaled by the parallax strength) are continuous and unchanged.

## Step 12d3: sky panning scaled by the zoom within the body's context

- Not run (no Godot here). Jon: the snap and the strong shift come from the panning part being based on the view's position relative to the whole solar system, not on the current view context. Build label: "Alpha v0.1.12.d3 Testing".
- `OrbitView._context_zoom_fraction()`: 0 when the camera is zoomed out as far as the view of its body goes (`SNAP_OUT x _fit_scale(cam_body)`, beyond which the parent's view takes over; for the Sun `MIN_SUN_FIT x _fit_scale("sun")`), 1 at the highest zoom (`MAX_PX_PER_KM`), in between by the logarithm of the scale. `_update_sky` multiplies the panning part of the shift (view offset x scale, slider `pan_parallax`, 10 % constant of 12d2) by it. The distance-from-Sun term and the zoom of the sky are unchanged.
- Caveat: when the camera changes its body during a zoom (Moon -> Earth), the fraction is counted for the new body and can jump a little; the effect is small because it is multiplied by the already small panning constant.

## Step 12d4: sky follows the map movement seen on the screen (no more Sun-distance term)

- Not run (no Godot here). Jon on 12d3: panning in the Earth, Moon and Ceres views, even fully zoomed in, moved the sky not at all (the movement was still linked to the solar system map), and the snap when switching between the solar and a local view was still significant. Build label: "Alpha v0.1.12.d4 Testing".
- Cause: the shift was a function of the camera's absolute position (the AU term, 20 px per AU, jumps when the camera body changes and is large for the outer planets) and of `cam_offset x cam_scale x 0.005`, which is only a fraction of a pixel for a local pan.
- New: `OrbitView._update_sky` keeps an accumulated shift `sky_shift`. Every frame the movement of the camera relative to the body it is on (`cam_offset` in the frame of the previous frame's body, `body_rel_to(sky_prev_body, cam_body) + cam_offset - sky_prev_offset`, so a change of the camera's body does not move it, and neither does the orbital motion of the body being followed) is turned into the screen movement of the map (km x `cam_scale`, y flipped) and a part of it is added to the sky: `parallax_strength x pan_parallax x SKY_PAN_FACTOR (0.3) x _context_zoom_fraction()`, per frame at most 5 % of the larger screen side, the total limited to +-20 %. So a drag of 500 px at full zoom with strength 0.25 moves the sky about 37 px (strength 1: 150 px). Nothing in the formula depends on the position in the solar system, so there is no snap when the context changes (only later movement is weighted differently).
- Removed: the distance-from-Sun term (`SKY_PX_PER_AU`) and the old offset term. The slight zoom of the sky (strength x 0.02 x log10 of the scale, 0.9 to 1.3) is kept and continuous. Strength 0 = fixed sky.

## Step 12e: Credits screen (and new defaults)

- Not run (no Godot here). 12d4 was tested OK by Jon on 24 Nov (no snapping, even with the parallax at maximum). New scene `credits.tscn` with `scripts/credits_view.gd`: a new class/scene, so open the project with Edit first. Build label: "Alpha v0.1.12.e Testing".
- New defaults (Jon): `milkyway_black_level` 0.20 (was 0.10), `parallax_strength` 0.5 (was 0.25). Values already saved in user_settings.json stay until "Reset to defaults".
- Menu: a "Credits" button (third entry, after Settings) opens the Credits screen: title, a scroll list of credits (heading and text) and a Back button to the menu. The credits are the constant `CREDITS` in `credits_view.gd` (add new entries there). For now one entry: NASA, for the star background (Deep Star Maps of the Scientific Visualization Studio; public domain; NASA does not endorse this game). The NASA logo is not used.
- The text follows the text size setting (`apply_text_scale`), the heading uses `text_px`.

## Step 12f: frame rate display

- Not run (no Godot here). 12e was tested OK, and the 12c rows (animations, ship sprites, screen orientation, lighting shader) were reported OK by Jon on 24 Nov; the frame rate limit could not be checked without a display. Build label: "Alpha v0.1.12.f Testing".
- The info text of the orbit map (`OrbitView._info_text`) has a new line after the budget: "Frame rate: N fps (limit L)" with N = `Engine.get_frames_per_second()` (updated by Godot about once a second) and L the Frame rate limit setting. New setting `show_frame_rate` (default true; check box "Show frame rate" in the Display section of Settings) switches the line off.

## Step 12g: B-038 target orbit altitude when the destination changes

- Not run (no Godot here). 12f was tested OK by Jon on 24 Nov. Build label: "Alpha v0.1.12.g Testing".
- B-038 (found by Jon in 12f): with the ship in orbit of Mars, a transfer to Ceres with a target orbit of 7 km, then the destination changed to Earth: the target orbit altitude set itself to 60 km, inside the atmosphere. Cause: `OrbitView._orbit_for_body` (the orbit kept for another body) raised the periapsis only to `min_periapsis_altitude_km` (60 km at Earth), which is the lower limit for aerobraking. Now it is raised to the upper limit of the atmosphere, `AeroBraking.interface_altitude_km(atmosphere)` (about 158 km at Earth: scale height 8.5 km x ln(1.217 / 1e-8)), where the orbit does not decay.
- Not changed: `min_periapsis_altitude_km` and everything that uses it for aerobraking (`aero_braking.gd`: the aerobraking altitude limits, the burn-up check), and typed or dragged values of the target orbit (below the upper limit they still give the decay warning, as before).

## Step 12g2: B-038 rounding

- Not run (no Godot here). Jon on 12g: the periapsis came out at 158.2 km and still gave the decay warning ("below 158 km"), because the upper limit of the atmosphere is 158.17 km. Now `OrbitView._orbit_for_body` raises the periapsis to `ceil(limit) + 1` km (Earth: 160 km), so it is clearly above the limit. Build label: "Alpha v0.1.12.g2 Testing".

## Step 12h: Settings button on the orbital map

- Not run (no Godot here). B-038 was tested OK in 12g2 (Jon, 24 Nov). Build label: "Alpha v0.1.12.h Testing".
- `TopBar.SCREENS` has a new entry "Settings" (between Ship design and Menu), so the top bar of the orbit map (the only screen using `TopBar`) has a Settings button. It opens `settings.tscn` through the same `navigate` signal as the other buttons (`OrbitView._goto`, which also remembers the selected target).
- Back from Settings: new `UserSettings.settings_return` (default `res://menu.tscn`). The Settings button of the top bar sets it to the screen the bar is on (the orbit map); `SettingsView._on_back` goes there and resets it to the menu; the menu's `_ready` sets it to the menu too. So Back from Settings returns to the orbit map when opened from there, and to the menu when opened from the menu.
- Note: the orbit map is reloaded when Back is pressed (it starts again as when opened from the menu; the game state in `GameState` is kept as for the other buttons).

## Alpha v0.1 Stable

- Not run (no Godot here). The code is the same as step 12h (tested OK by Jon on 24 Nov); only the build label changes: "Alpha v0.1 Stable". All 0.1 steps (to 12h) are built and tested; the 0.1 bugs that are not fixed (B-008, B-009, B-010, B-013, B-033, B-035) and B-036, B-037 are planned for 0.2.

## Version 0.2, step 1: the course to a target joins the capture orbit (B-036)

- Not run (no Godot here): to be tried by Jon. Version 0.1 was released as "Alpha v0.1 Stable" (the code of step 12h). This code is the draft kept aside during 0.1, merged (three-way, from the 10bl base) into the 12h code.
- Seen in 10bl (Jon): Earth to Moon with the target orbit at the highest altitude (circular, 64,407 km): the course in the Earth view still aims at the centre of the Moon when the ship enters the Moon's context.
- `GameState.leg_rel_with_offsets` now also handles the view of the body the target orbits (Earth for the Moon, Sun for a planet, a planet for its moon): once the local approach position (`to_hyp`, mirrored by `to_mirror` through the new helper `_mirrored`, which the view of the target uses too) is inside the blend range, the path is stretched from the transfer's own path to the position of the target plus the local approach course. Weight 1 at the periapsis radius of the approach (the capture orbit), 0 at the larger of the context radius of the target and twice the periapsis radius (so that an orbit at the edge of the context still stretches smoothly). Fuel, timing and the view of the target itself do not change.
- `OrbitView._draw_scene` draws the planned transfer course from `leg_rel_with_offsets` of the plan's transfer leg (instead of the raw segment), so the line, the ship and the local route agree, also at the departure; with 240 points spaced by a cosine so that both ends (where the course bends) have more points (`TRANSFER_PATH_POINTS`).
- Not changed: the green orbit of the transfer leg (the full ellipse of the leg) in the Earth view, and the departure from a moon to a planet (B-008, B-035).
- Build label: "Alpha v0.2.1 Testing".


## Version 0.2, step 1b: the course blend of B-036 is taken out

The blend added in 0.2.1 (in the view of the body the target orbits, the course faded from the transfer path to the target's position plus the local approach hyperbola) made a new spline between two different curves, and the ship followed it. It is removed from `GameState.leg_rel_with_offsets`; the course and the ship path in that view are those of Alpha v0.1 Stable again. The 240-point drawing of the planned course (`TRANSFER_PATH_POINTS`) is kept. B-036 stays open: the transfer is aimed at the target's centre while the capture orbit is far from it, so the proper fix is to aim the transfer at the capture point (together with the Lambert solver).


## Version 0.2, step 2: minimum thrust for lift-off

- `ShipCalc.LIFTOFF_MIN_TWR` = 1.5: a ship leaving a surface needs a net acceleration of 1 g (to overcome the local gravity) plus 0.5 g, both in the local surface gravity (0.5 g is 4.9 m/s2 on Earth), so a thrust-to-weight ratio of at least 1.5 at lift-off. The atmosphere is ignored; lifting bodies and winged hulls get no bonus (low down the wings meet much more air resistance, high up there is little lift without extreme speeds).
- Surface gravity = GM / radius^2 from `bodies.json` (`ShipCalc.surface_gravity_ms2`): Earth 9.80 m/s2, Moon 1.62, Mars 3.71, Ceres 0.28. Phobos and Deimos have about 0.006 and 0.002 m/s2 (every body except the Sun counts as having a surface).
- `GameState.can_lift_off(body_id)` compares the first stage's thrust with the ship's weight (empty mass plus the propellant it has now). Nothing in the game departs from a surface yet, so the mission planner does not use it yet; the Ship design screen lists for every body the thrust-to-weight ratio of the design (first stage, full mass), whether it can lift off and the thrust it would need.


## Version 0.2, step 3a: leaving a moon for a planet as patched conics (physics only; B-035, B-008)

- Applies to a ship in orbit round a moon (the Moon, Phobos, Deimos) with a planet or dwarf planet as the destination. The heliocentric transfer still starts at the centre of the moon's planet; what changed is the burn and the departure time.
- `TransferPlanner.moon_escape`: the transfer needs the excess speed v_dep - v_planet relative to the planet. The ship must leave the moon on an escape orbit of the planet that passes through the moon's place (counter-clockwise, outward bound) with that excess speed and with the outgoing asymptote in the right direction. The orbit is found by trying the angle psi (0 to 90 degrees) of the velocity at the moon's place against the radius, with the speed sqrt(v_inf^2 + 2 GM/r); the root of the asymptote direction error is refined by bisection. The excess speed relative to the moon is the difference of that velocity and the moon's own velocity; the burn is the usual escape burn from the circular parking orbit (periapsis radius of the ship's orbit). Of several roots the cheapest one is used. The moon's SOI is treated as a point (zero-radius patch).
- Launch windows: the moon has to be in the right place for the escape, so with no fixed departure time `MissionPlanner.make_plan` tries `MOON_WINDOW_STEPS` + 1 = 49 departure times over one orbit of the moon around the planet's own best departure time (never before the start time), each with its own Lambert transfer (same flight time as the window's transfer), and takes the cheapest burn. A fixed departure time (the departure time control) is judged for the moon where it is then; if no escape orbit exists then, the old estimate (best direction, any moon phase) is used.
- Not changed: the drawn course (the Moon hyperbola, the Earth hyperbola, the Sun transfer) and the ship's path in the views. That is step 3b.


## Version 0.2, step 3b: the drawn course when leaving a moon for a planet (B-035, B-008)

- `MissionPlanner.make_plan` stores the escape orbit found in step 3a as `plan["moon_escape"]` (the ship's velocity round the planet at the moon's place, the excess speeds relative to the planet and to the moon). `TransferPlanner.moon_escape` now also refuses escape orbits whose periapsis round the planet is lower than the planet's radius + `MOON_ESCAPE_CLEARANCE_KM` (300 km), so the ship no longer flies through the planet (this can change a burn or the departure time of 0.2.3 a little).
- `GameState._add_moon_escape_course` gives the transfer leg two hyperbolas (built with `_escape_hyperbola`, the B-030 construction for a hyperbola through a given point with a given velocity):
  - `planet_hyp`: round the planet, through the moon's place at the departure time with the ship's velocity; far away it turns into the transfer's own path (relative to the planet; it starts at the planet's centre) like the departure from a planet. Its blend zone is made as large as the moon's orbit (`scale`).
  - `from_hyp`: round the moon, from the ship's place in its orbit, tangentially, with the excess speed relative to the moon. Its far path is the planet course seen from the moon (`_moon_far_course`: the planet course minus the moon's own position), the direction is taken over 1.5 hours after departure (not a day, because the moon moves 90,000 km a day).
- Views (`leg_rel_with_offsets`): the moon's view shows from_hyp blended into the planet course; the planet's view shows the planet course (the escape orbit through the moon's place, leaving tangentially); the Sun view is as before (the ship starts at the moon, the offset fades out).
- Plans without a moon escape (a fixed departure with no escape orbit then) keep the old display.


## Version 0.2, step 3c: a moon leaving for a higher orbit round its planet (B-039), and the aerobraking suggestion check (B-037)

- B-039: `TransferPlanner.transfer_to_central` assumed the ship always goes down (it starts at the apoapsis of the transfer ellipse). Leaving Phobos for a circular orbit at 10,000 km altitude (higher than Phobos) put the ellipse the wrong way round: it started and ended at the target orbit and never touched Phobos' orbit. Going up (r2 > r1) the ship now starts at the periapsis (`peri_longitude` = the departure direction, mean anomaly 0); going down is as before.
- B-037: `AeroBraking.setup_plan` no longer suggests aerobraking when (1) the arrival orbit has less energy than the target orbit (arrival energy <= -GM / (rp_t + ra_t); aerobraking only takes energy away), or (2) the plan with aerobraking needs as much delta-v after arrival as the propulsive capture (it is only suggested when it is cheaper). The player can still switch it on; the message says why it is off.

## Step 4: fly-by without a capture burn (0.2.6, B-013)
- No new data files. `AeroBraking._make_propulsive_flyby` runs at the end of `_use_propulsive_capture`: if the tanks hold the departure burn but not the capture burn, the plan becomes a fly-by (`flyby_propulsive`, outcome "flyby", dv_arrival 0, no capture legs).
- `GameState` draws the fly-by hyperbola (periapsis = target orbit periapsis radius `rp_t`) for propulsive fly-bys too. The ship then stays on its orbit around the Sun; a course change can be planned from there.
- Abort stays possible until the departure burn starts; after that a new course is a course change (existing mechanism).

## Step 4b: fly-by after aerobraking, course change from capture legs (0.2.7, B-040, B-041)
- No new data files. In `AeroBraking`: `run_passes` stops with "escape" when a pass that is not the last throws the ship out of the body's space (`ctx["soi_km"]`, the body's context radius); `apply` turns that into a fly-by (capture legs cleared) and resets a stale `flyby_propulsive` flag; `setup_plan` compares the aerobraking burn with the real propulsive capture burn (`dv_capture` + axis turn).
- `CourseChange` and `GameState.planner_available` accept legs of kind "aero" as well as "transfer", so a new course can be planned from a capture orbit.

## Step 4c: a course change starts at the ship's real place (0.2.8, B-042)
- No new data files. `CourseChange._position_offsets` stores, per body view, the difference between where the ship is drawn at the burn and the raw path of its leg (`plan["mid_offsets"]`); `GameState.transfer_leg_for_plan` adds it to the new leg as `anc_offsets` (faded out with the usual `_faded`), so after leaving a moon the new course starts at the ship, not at the planet's centre.

## Step 4d: aerobraking refinements (0.2.9, B-043, B-044)
- No new data files. B-043: `AeroBraking.apply` with aerobraking off shows only `aero.off_reason` (the reason it is not suggested), never the message of an earlier aerobraking calculation.
- B-044: `run_passes` takes `ctx["burn_budget_kms"]` (propellant left after the departure). A pass that is not the last and would raise the apoapsis beyond the body's context radius is followed by a retrograde burn at the periapsis down to an apoapsis of a quarter of that radius (at least the target apoapsis); the sum is `burn_dv` / `burns`, stored as `aero.assist_dv` and added to `plan.dv_arrival` (the fuel is charged with the arrival burns, not at the moment of the burn). If these burns plus the finishing burns do not fit, the plan is a fly-by as in 0.2.7.

## Step 5: target orbit direction, clockwise or counter-clockwise (0.2.10)
- Optional new body field `rotation_direction` in `bodies.json`: 1 (default, the body spins counter-clockwise) or -1 (a retrograde spinner). It sets the default direction of the target orbit (`GameState.natural_orbit_dir`). No body has it yet.
- A clockwise orbit is an ordinary orbit segment with a negative `mean_motion_deg_per_day` (and a mean anomaly that counts against the direction of travel, stored with the opposite sign). `Kepler.position_at` needs no change; `Kepler.direction(segment)` gives 1 or -1; `AeroBraking._ellipse(..., direction)` makes either kind. `CourseChange.state_segment` also returns clockwise ellipses now (mirror image).
- Target orbits carry `"dir"` (1 or -1) next to rp_alt_km, ra_alt_km and offset_deg; plans carry `orbit_dir`, `origin_dir` and `reverse_capture`. `OrbitControl` has a direction switch (CheckButton) and `orbit_changed` has a fourth argument, the direction.
- Costs (physical only, no surcharge): an aimed arrival (from outside the body's space) passes the target on the other side for the same cost, so only the capture axis (`natural_capture_axis_deg(..., direction)`) and the drawn approach (`_hyperbola(..., direction)`) change. An arrival that cannot be aimed (a moon down to its own planet) arrives counter-clockwise: a clockwise target orbit turns the ship round, so the capture burn is arrival speed + orbit speed (`TransferPlanner.capture_dv(..., reverse)`), and aerobraking is not offered. A departure from a clockwise parking orbit to a moon of the same body (`departure_dv_bound(..., reverse)`) also adds the two speeds. An orbit change that reverses the direction turns the ship round at the burn at the apoapsis (the speeds before and after add up there).
- Departure and approach hyperbolas, the moon escape round the moon and the axis-turning crossing legs all know the direction. `GameState.orbit_status_text` adds ", clockwise" to the axis text of a clockwise orbit.
- Not changed: Lambert transfers around the Sun stay counter-clockwise (all heliocentric orbits are); a fly-by hyperbola takes the side the approach really has; landing and take-off costs (the rotation bonus) do not exist yet, so a clockwise orbit costs nothing extra there.

## Step 5b: corrections to the direction costs, aerobraking for an orbit change (0.2.11)
- No new data files. The 0.2.10 "speeds add" flips that were physically wrong are replaced:
  - A moon down to its own planet into a clockwise orbit: `TransferPlanner.transfer_to_central(..., direction)` makes the transfer itself clockwise (`transfer["dir"] = -1`; `transfer_segment`, `departure_velocity` and `arrival_velocity` honour it). The turn-round is therefore part of the departure burn at the moon, at the apoapsis of the transfer, and the arrival is a normal capture. Going up, the flip stays at the arrival (the apoapsis): `reverse_capture` is only set then.
  - Leaving a clockwise orbit for a moon of the same body: the transfer is searched in the mirror image (`TransferPlanner.mirror_transfer`). The departure burn is the same as from a counter-clockwise orbit (`departure_dv_bound` lost its `reverse` parameter), the launch window differs, and the extra cost shows in the capture at the moon (head-on encounter).
  - Aerobraking is never disabled because of the direction (the guard in `AeroBraking.setup_plan` is gone).
- Aerobraking for an orbit change at the body the ship is at (e.g. a high orbit down to a low one in an atmosphere): `MissionPlanner._plan_orbit_change` stores `plan["orbit_variants"] = {propulsive, aero, aero_inputs}` when the body has an atmosphere and the apoapsis is lowered. The aero variant is a burn at the current apoapsis that lowers the periapsis to the altitude of the passes (`AeroBraking.orbit_aero_variant`; the turn-round for a direction change is in this burn), then the usual passes and final burns. `AeroBraking.select_orbit_variant` copies the fields of the chosen variant (`VARIANT_KEYS`) into the plan; `setup_plan` compares the whole plan (departure + arrival) and `apply` switches variant and rebuilds the aero variant for the chosen altitude. New plan field `capture_anomaly` (the mean anomaly the ship has at the end of the propulsive burns) is used by `_use_propulsive_capture`.

## Step 5c: turn-round at the higher apoapsis, ship attitude after a turn-round (0.2.12, B-046, B-047)
- No new data files. B-046: `MissionPlanner._plan_orbit_change` takes the order "raise the apoapsis first (burn at the periapsis), then set the periapsis" also when the direction changes and the target apoapsis is higher than the current one (`flip and ra_t > ra + 1`), so the turn-round (speeds add up) happens in the second burn at the higher apoapsis. Mars 400 km circular to 400 x 40000 km clockwise: about 2.0 km/s instead of 7.9 km/s.
- B-047: `GameState._burn_is_prograde` also stores `after_tail` (the ship points along the velocity change; tail first after the burn if that points against the new velocity). `manoeuvre_windows` uses it for the attitude after a burn (`after_retro`, `t_mid`) instead of assuming the burn's own attitude, and `attitude_at` returns retro = after_retro from the middle of the burn plus `flips` (the number of turn-round burns passed). `OrbitView` flips `retro_shown` at once when `flips` changes, so the drawn heading does not change at a turn-round.

## Step 5d: star background shift (0.2.13, B-048)
- No new data files. `OrbitView._update_sky`: the shift of the sky is now a function of the camera state (offset of the view from the centred body x zoom scale x strength x panning slider x SKY_PAN_FACTOR x zoom fraction, clamped to SKY_MAX_SHIFT), not a running sum of the camera movements. `sky_prev_body` and `sky_prev_offset` are removed. A view centred on a body has the sky at its middle position at every zoom, so the background returns to where it was after any journey.

## Step 5e: star background, second version (0.2.14, B-048 to B-050)
- No new data files. `OrbitView._update_sky`: the shift of the sky is the displacement of the view from the place where it was last centred on a body (`sky_origin_body` + `sky_origin_offset`; measured with `GameState.body_rel_to`, so it does not depend on which body the camera is counted from), times `strength x panning slider x SKY_PAN_RATE` (0.1, replaces SKY_PAN_FACTOR and the zoom fraction, so the rate is the same in every view) and the zoom scale. While a zoom to another body runs, the displacement at its start (`sky_anim_d0`) is faded out with the zoom (1 - smoothstep), and at the end of the zoom the origin is set to where the camera is, so nothing jumps. A centred view (not `free_camera`, no zoom running) sets the origin every frame: the shift is zero.

## Step 6: moons of other planets via the planet (0.2.15, option 1 of the aerobraking-to-a-moon item)
- No new data files. `MissionPlanner.destinations` also offers the moons of the other planets (e.g. Phobos and Deimos from Earth). `MissionPlanner._plan_via_planet` plans stage 1 of 2: the arrival at the moon's planet as the usual planet plan (aerobraking included) into an orbit with periapsis 0.9 x and apoapsis 1.0 x the moon's distance (`VIA_PERIAPSIS_SHARE`), so the apoapsis is at the moon's orbit. Stage 2 (planet orbit to the moon) is the usual planet-to-moon plan, made when the ship is in that orbit.
- Plan fields `via_moon_id`, `via_moon_name`, `via_moon_dv` (estimate of the capture at the moon from the apoapsis: `TransferPlanner.capture_dv` with the speed difference between the orbit's apoapsis speed and the circular speed; -1 if the apoapsis is not at the moon's orbit within `VIA_APSIS_MATCH`). `OrbitView._via_moon_line` shows it in the plan text.
- The orbit the player sets with the orbit control belongs to the planet: `OrbitView._on_target_orbit_changed` stores it in `GameState.target_orbits[moon id]` with `host` = planet id, and `_plan_via_planet` only uses it if `host` matches.

## Step 6b: orbit controls refer to the moon (0.2.16)
- No new data files. On the way to a moon of another planet (`MissionPlanner._plan_via_planet`) the orbit around the planet is now fixed by the route (periapsis 0.9 x, apoapsis 1.0 x the moon's distance) and cannot be edited. The orbit control (periapsis, apoapsis, offset, direction) is the orbit around the moon: stored in `GameState.target_orbits[moon id]` as for any destination (the `host` key of 0.2.15 is gone), kept in the plan as `via_moon_orbit`, and used for the capture estimate `via_moon_dv`. `OrbitView._control_body_id()` gives the moon for the control, the picker and `_orbit_for_body`. The aerobraking altitude slider still belongs to the planet.
- Plan text: "Plan: Earth to Phobos (via Mars)", "Arrival at Mars", and "Total mission time to Phobos" (flight + `via_wait_days`: at most one synodic period of the coast orbit and the moon's orbit, an estimate until stage 2 is planned).

## Step 6c: one plan for a moon of another planet, two stages (0.2.17)
- No new data files. The 0.2.16 plan (to the planet, ending in an orbit with the apoapsis at the moon's orbit) now carries stage 2: `MissionPlanner.update_follow_up(plan)` makes the usual planet-to-moon plan (`make_plan` from the last orbit leg of the capture, at its `t_start`, into `via_moon_orbit`) and stores it in `plan["follow_up"]`. It sets `via_moon_dv` (the real cost of stage 2, replacing the estimate), `via_wait_days` (the wait in the planet orbit for the launch window) and `via_total_days` (departure to the end of the capture at the moon), or `follow_up_error`. It is called at the end of `_plan_via_planet` and again after every change of the aerobraking settings (`OrbitView._make_plan`, `OrbitView._apply_aero`), because those change the orbit the ship ends in and when.
- At the end of stage 1 (`GameState` tick, outcome ok) `_launch_follow_up` commits stage 2: legs = [parked leg, transfer leg] + its capture legs, `plan` = the follow-up plan, time flow back to the slowest speed. From there it runs like any plan (departure burn at its window, fuel used gradually, capture at the moon). No second launch cost.
- `OrbitView._route_dv_total()` (stages 1 + 2) is used for the fuel check and the Launch button; the Burns line still shows stage 1. The plan text lists stage 2 (dates, burns, whole route) and the total mission time. Stage 2 is not drawn in the preview. A course change or abort during stage 1 drops the follow-up with the plan.

## Step 6d: clean-up of the route via a planet and B-051 (0.2.18)
- No new data files. B-051: a launched plan stores `t_launch` (`OrbitView._do_launch`; a course change keeps the one of the plan it replaces; stage 2 of a route via a planet takes it from stage 1 in `GameState._launch_follow_up`). Once the departure is past the plan text shows "Mission time: <time since launch> (launched <date>)" instead of the departure with a negative number of days.
- Stage 2 is drawn in the preview: `OrbitView._draw_local_route` adds the transfer ellipse of `plan["follow_up"]` in the view of its frame (the planet) and its capture legs (the orbit round the moon) in the moon's view.
- Fuel for stage 2: `AeroBraking.reserve_kms` (static, set only around `make_plan` in `MissionPlanner._plan_via_planet` and around `AeroBraking.apply` in OrbitView, from `plan["via_reserve_kms"]` = 1.1 x the estimated capture at the moon) is subtracted from the propellant that aerobraking may use at the planet (`AeroBraking._dv_available()`). The flyby-for-lack-of-propellant check still uses the whole of what is left.

## Step 6e: mission time counts from the departure (0.2.19)
- No new data files. The plan text has one "Mission time" line (replacing "Departure ... (in ...)" and the 0.2.18 line): zero is the departure of the plan (`OrbitView._mission_zero()`), so it counts down from the moment the plan is made ("Mission time: -300 days (launch <date>)") and up after the departure. Launching stores it as `plan["t_zero"]` (replaces `t_launch` of 0.2.18); a course change keeps the zero of the plan it replaces (`GameState.saved_plan`), and stage 2 of a route via a planet takes it from stage 1 (`GameState._launch_follow_up`).

## Step 6f: Ship design always in the menu bar (0.2.20, B-052)
- No new data files. `GameState.design_available` always returns true and `TopBar` no longer hides the Ship design button at the start, so the item is in the menu bar on every screen, in the planner and away from the shipyard. The function stays as the place where the item will be greyed out when it is restricted where and when a ship can be changed.

## Step 7: menu dead-zone for the Fairphone camera (0.2.21)
- No new data files. The first row of `TopBar` is now an HBox: the time controls (Slower, Pause, Faster, view button) wrap in the left half, the screen buttons (Map, Ship design, Settings, Menu) in the right half, and between them is a gap `TopBar.DEAD_ZONE_PX` (80 px) at the middle of the screen, where the front camera of the Fairphone sits. The gap is on all screens and in both orientations. Change the constant if it is too wide or too narrow.
- Not changed: the planner already has a Lambert solver (`TransferPlanner.lambert_transfer`, used for departures off the window, moon escapes and `CourseChange`), so the "shadow mode" step of the build plan is dropped. The next step is aiming the transfer at the capture point (B-036, B-033).

## Step 7b: camera gap setting and ship design lock (0.2.22)
- New setting `camera_blocks_center` (default true, row "Front Camera Blocks Center of Screen" in Settings; read when a screen is built). On: the first row of `TopBar` is two halves of equal width with a gap of at least `DEAD_ZONE_PX` (80 px) between them at the middle of the screen; the screen buttons are aligned to the right edge, the time controls to the left, so the gap grows with the screen. Off: the single flowing row of 0.2.20 (no gap).
- `GameState.design_lock_reason()` ("" = the design can be changed): locked unless the ship is in orbit round a body with a shipyard, not within a manoeuvre window (a burn or aerobraking pass, including the turn before it: `manoeuvre_windows()`), and no launched plan waits for its departure. The Ship design item stays enabled (`design_available`). In the designer, a locked design shows a "Locked: ..." line, all controls are disabled and `_save_design` does nothing, so the saved design is not touched. Not built: on-board rebuilding (materials, equipment, labour) and the time a change takes (0.4 and 0.5).

## Step 8: the transfer is aimed at the capture point (0.2.23, B-036)
- No new data files. `TransferPlanner.aim_offset(v_arrival, target_velocity, target_gm, rp, way)` gives the displacement of the end of a transfer from the centre of the target: the impact parameter b = rp * sqrt(1 + 2 gm / (rp v^2)) of the approach hyperbola (v the speed of the ship relative to the target), perpendicular to the relative velocity, on the side the capture orbit needs (way 1: counter-clockwise). Checked in a Python script: the hyperbola with this offset has the periapsis radius rp and the right sense of rotation, for both ways and several approach directions.
- `MissionPlanner._aimed_target` works the offset out from the transfer to the centre and returns the target position shifted by it; `make_plan` then searches the window again with the shifted target (planet to its moon, also in the mirror for a clockwise ship orbit; two moons or two planets; a moon to another planet, in every departure time tried). The ship therefore arrives on the approach to the capture point, not at the centre. The routes via a planet get it through `make_plan` (stage 1 into the Mars-side orbit, stage 2 as the usual planet-to-moon plan). `CourseChange._evaluate` does the same for a course change: a second Lambert solution to the shifted target (`aim_way` from the orbit direction).
- The plan has `aim_miss_km` (the distance of the end of the transfer from the centre); the plan text has a line "Aim: the transfer ends N km from the centre of <target>, ...". The burns change a little (the arrival speed and the transfer's ellipse, by about b over the distance). Not changed: a transfer from a moon down to its planet (no target to aim at), the aerobraking passes (the offset uses the periapsis radius of the target orbit, not of the first pass), and the old blend code in `GameState` (the course in the larger view should now meet the capture point by itself, so `to_offset` gets small).

## Step 8b: abort a mission in flight (0.2.24, B-053)
- No new data files. New button "Abort mission" in the planner row (`OrbitView.abort_mission_button`, with a confirmation dialog), visible while `GameState.can_abort_mission()`: the running plan (`running_plan()`, also while a course-change draft is open) has done its departure burn, has not ended, and the ship is not inside a burn or an aerobraking pass (`manoeuvre_windows()`).
- `GameState.abort_mission()`: the legs after the current one are dropped (the capture legs of a transfer, the later burns of an orbit change), the plan and any saved plan are cleared, and the current leg loses its approach course (`to_hyp`, `to_mirror`, `to_body`, `to_ref`, `to_offset`), so the ship stays on its present orbit or course (a transfer ellipse round the Sun goes on). The propellant used so far stays used (`_burn_fuel_gradually` is called once first); the burns still to come cost nothing; the launch cost is not refunded. An open course-change draft is dropped first (`_drop_draft`). The time flow stops, as at "Abort launch".

## Step 8c: aim at the first aerobraking pass; the planner no longer ends a running plan (0.2.25, B-054, B-055)
- No new data files. B-054: since 0.2.23 the transfer was aimed at the periapsis of the target orbit, also with aerobraking, where the ship really comes in at the first pass in the atmosphere; the old blend in `GameState` hid it until a mission was aborted. `MissionPlanner.make_plan` and `CourseChange.make_plan` now take `aim_rp`; when the plan has aerobraking enabled after `AeroBraking.setup_plan`, they run once more aimed at the radius of the first pass (body radius + `plan["aero"]["h_km"]`). Switching aerobraking off or changing the pass altitude afterwards does not aim again (the offset then differs by tens of km).
- B-055: `OrbitView._make_plan` in an orbit leg (between the burns of a running plan) no longer replaces `legs` by `[parked]`: a committed running plan is kept in `GameState.saved_plan` (as in a course change), so opening and cancelling the planner during a burn changes nothing. A plan launched from there replaces the running plan (`plan["replaces"]`, `plan["legs_before"]`, the legs start from the orbit the ship is in), and "Abort launch" brings the old plan back (and refunds the launch cost).
- Logged, not built: B-056 (burn time of a course correction: at once while falling towards the target body, at the apoapsis while rising away from it, even if that is days away; decided by Jon on 29 Nov) and B-057 (a new course to a body whose context the ship is already in, planned from the state relative to that body).

## Step 8d: burn time of a course correction, top bar layout, delta v of a delayed launch, course after an abort (0.2.26, B-056, B-059, B-058, B-061 part 1)
- No new data files. B-056: `CourseChange.burn_time(target_id, earliest)` gives the time of the course-change burn. The distance of the ship (on the segment of its present leg) to the target body (to the centre of the body it flies round when the target is that body) is looked at from `earliest`: falling (distance getting smaller) = the burn is at `earliest` ("now"); rising = the burn is at the first farthest point of that distance ("apoapsis", searched in 480 steps up to 400 days or the end of the leg minus 0.5 days, then bisected on the sign of the slope), even if it is days away; no farthest point in range = at once ("none"). `OrbitView._make_plan` calls it inside the lambda that `_plan_with_delay` uses and stores a line in `plan["burn_note"]` (`_burn_time_note`), which the plan text shows ("Course change burn: ..."). The plan's `t_dep` is the burn time, so "Skip to Departure & Launch" goes there.
- B-059: `TopBar` first row is now `top_row` = `left_group` (Slower, Pause/Resume, Faster, view button) + `gap` (expands; custom minimum width `DEAD_ZONE_PX` = 80 with the setting "Front Camera Blocks Center of Screen", 0 without) + `right_group` (screen buttons). `_fit_row()` (called from `refresh`) moves `right_group` to `wrap_row` (a line of its own, right aligned) when `left + gap + right + 2 separations` is wider than `box`, and back. The default of `camera_blocks_center` is now false (a value saved earlier in the settings file stays as it was: switch it off in Settings).
- B-058: the test line in the note about a postponed launch (cheapest km/s, limit, counters) is removed. `OrbitView._delay_cost_text(ideal_dv, plan)` adds "The delay costs N m/s of delta v." (or saves, or "no extra") to the note, where the ideal is the departure + arrival delta v of the plan at the best window before the shift. The burns line shows the delta v of the plan that is flown.
- B-061 part 1: without a plan (after "Abort mission") `OrbitView._draw_ship_course` draws the rest of the transfer leg (`GameState.leg_rel_with_offsets`, steps growing by 12 % from 60 s until the path leaves the view or 200 days) in the view of the body whose space the ship is in; the ring of the leg in its own centre's view (`_draw_ship_orbit`) is now drawn without a plan even when the ship is in another body's space. Part 2 (the aborted ship flying past a planet without being pulled in) needs hyperbolic legs and is not done.

## Step 8e: error flood in the debugger (0.2.26a, B-064)
- No new data files. `OrbitView._apply_sprites` read the lit material of a sprite with `node.get_meta("lit_material", null)`; Godot treats a null default as no default and logs "The object does not have any 'meta' values with the key 'lit_material'" for every sprite without that material, every frame (1185 errors in a short run), which hid other messages in the Debugger tab. It now asks `has_meta` first. Nothing else changed.

## Step 8f: cost of a delayed launch, shadowed variables (0.2.27, B-063, B-058, B-066)
- No new data files. B-063/B-058: `OrbitView._postpone_for_route` works out the ideal delta v with the same solver as the shifted plan: `make_plan(original_departure, original_departure, false)` (a fixed departure at the original time) and takes the smaller of that and the window-search figure. `_delay_cost_text` now returns "" when the extra cost is not above 0.0005 km/s (no message, decided by Jon); otherwise " The delay costs N m/s of extra delta v." (it never says "saves" any more).
- B-066: the three local variables called `material` in `orbit_view.gd` (a Control, which has a `material` property) are renamed `add_material`, `sprite_material` and `ship_lit`. No change of behaviour.

## Step 8g: stable build (0.2 Stable)
- No code or data changes against 0.2.27; only the label in the menu (`BUILD_LABEL` in `menu_view.gd`) reads "Alpha v0.2 Stable". Version 0.2 is closed with this build; the new trajectory and solver is version 0.3.

## Step 9a: the new trajectory core, first look (0.3.1, step 2 of the 0.3 build order)
- No new data files. New `scripts/trajectory.gd` (`Trajectory`, static, 64-bit `[x, y]` Arrays): `propagate` (universal variables, ellipse/parabola/hyperbola), `ship_state(jd)` (frame = parent of the present leg, r and v from the leg's Kepler segment, v by a central difference of +-1 s), `rel_xy`/`vel_xy` between any two bodies, and `Job`, a resumable calculation (`step(budget_ms)`, 4 ms per frame) that flies the state forward with events: enters the space of a child body (SOI crossed inward), leaves the space of the frame body (outward), hits the surface; the state is converted to the new frame at each event (up to 12 segments, 700 days, one revolution for a closed orbit).
- Nothing flies by it yet. `OrbitView._draw_new_course` draws it as a thin orange line (setting "Show the new course (test)", default on, `show_new_course`), and the info text has a line "New course (test): ..." with the first three events. It is calculated again when the leg of the ship (or the number of legs) changes, or when half the horizon has passed. It is the coast path from the present state: no future burns of a plan are included.

## Step 9b: the new course starts inside the right space, and shows in other views (0.3.1a)
- No new data files. Jon's first test showed no orange line near Mars: the ship was still on its heliocentric leg but already inside the sphere of influence of Mars, so no "enter" event ever came and the line was calculated round the Sun and sampled too coarsely to have a point in the Mars view. `Trajectory.ship_state` now calls `Trajectory.settle`, which moves the state into the smallest sphere of influence the ship is inside (or out of its own frame body's sphere if it is outside it). `Trajectory.runs_for` shortens the sample step of a segment seen from another body's view in proportion to the distance to the view's edge (30 % of it, at least 20 % of the view radius), so a line that only passes through the view still has points there.

## Step 9c: lost points of the new course (0.3.1b)
- No new data files. `Trajectory.runs_for` collected the points in `(run["pts"] as PackedVector2Array).append(...)`; the cast on a packed array stored in a Dictionary works on a copy, so the runs stayed empty and nothing was drawn. It now collects the points in plain Arrays and builds the packed arrays when a run ends. (Also in 0.3.1a: fixed the name `max_radius_km` that failed to compile.)

## Step 9d: the orange line on top (0.3.1c)
- No new data files. Jon saw the orange line near Mars only after an abort: with a plan, or in a bound orbit after aerobraking, the old blue route or the green ring of the ship's orbit covered it (`_draw_ship_orbit` is drawn after all scenes, and the orange line was drawn inside `_draw_scene`). `_draw_new_course` is now called in a second pass in `_draw_map`, after `_draw_ship_orbit`, for each scene with the scene's line alpha. Nothing else changed.

## Step 9e: ship marker far off the screen (0.3.1d, B-062)
- No new data files. Jon got "Invalid polygon data, triangulation failed" (`orbit_view.gd`, the ship's triangle in `_draw_map`) when zoomed in on Mars or in the Sun view while the ship was still near Earth: the ship's screen position is millions of pixels away and the three 32-bit corners of its 12-pixel triangle fall together. The triangle and the ship's name are now drawn only when both coordinates of the position are finite and below `SHIP_MARKER_MAX_PX` (100000). The sprite request is unchanged.

## Step 10: an aborted ship flies on from its state (0.3.2, step 3 of the 0.3 build order, B-061 part 2)
- No new data files. `Kepler` now handles open orbits: a segment with eccentricity above 1 stores the positive semi-major axis `a` (periapsis distance `a * (e - 1)`), mean anomaly `M = e sinh H - H` and `mean_motion = sqrt(mu / a^3)` (negative for a clockwise orbit, as for ellipses); `position_at`, `position_xy` and `orbit_points` (the part within 40 periapsis distances) work for both, `Kepler.is_hyperbolic(segment)`. Ellipses are calculated as before.
- `Trajectory.segment_from_state(state)` makes a segment from a state (checked against the Python propagator: differences below 1e-9 km for ellipses and hyperbolas, both directions). `Trajectory.free_flight_legs(jd)` runs the flight (`Job`, 400 days) from the ship's present state and returns legs (`parent`, `segment`, `t_start`, `label`, `kind`): "orbit" for a closed orbit round a body whose apoapsis is inside its sphere of influence and whose periapsis is above its surface, else "transfer"; the last leg gets `hit_at` and `hit_body` when the course ends on a body. It returns [] (nothing changes) when the old leg already is that course: same space and no event within 400 days.
- `GameState.abort_mission` appends those legs after the current leg. `GameState._loss_time` and `advance` lose the ship at `hit_at` ("Ship lost: it hit X"). `orbit_status_text` shows "Flyby of X (approaching/leaving): periapsis | altitude | speed" for an open orbit. `OrbitView`: no ring for an open orbit (`_draw_ship_orbit`), its course is drawn by `_draw_ship_course` also in the view of its own body, and `_make_plan` refuses to plan from an open course (message) until steps 4 and 5 can. Atmosphere drag in a flyby is not simulated (only the crash on the surface). `Trajectory.update` also recalculates when `GameState.ship_context_id` changes.

## Step 11: orbit change in flight from the state of the ship (0.3.3, step 4 of the 0.3 build order, B-065)
- No new data files. New `scripts/orbit_solver.gd` (`OrbitSolver`, 64-bit `[x, y]` Arrays): `burn_to_orbit` (one burn at a position into an orbit with a given periapsis and apoapsis, either direction, axis free, the cheaper flight path angle) and `plan(frame, t_earliest, orbit, rp_t, ra_t, leg)`, which tries a burn at 180 times within one revolution of the present orbit (at most 40 days), one burn or two (a tangential burn that puts the other apsis at one of 25 radii between the target periapsis and apoapsis, and the burn at that apsis, whose state is worked out directly), refines round the best time (25 more) and takes the cheapest. Checked against the Python prototype (same costs: 0.977 and 1.326 km/s for the B-065 raises, 0.732 km/s for one burn; clockwise costs more).
- `CourseChange.make_plan` uses it when the target is the body the ship flies round (`target_id == frame`) instead of `_central_plan` (which needed the new periapsis below the ship: "The ship is already closer than that periapsis."). The plan has the format of `MissionPlanner._plan_orbit_change` plus `midflight`: burn 1 = departure (`t_dep`, `dv_departure`), the middle ellipse = `transfer_segment`, burn 2 = arrival (`t_arr`, `dv_arrival`, none for one burn: `t_arr` = `t_dep` + 1 s), the final orbit = `capture_legs[0]` (`AeroBraking._use_propulsive_capture`; the axis the burns lead to is `capture_phase_deg`, a turn to the target axis of a non-circular orbit is added by the existing axis-turn rule). `plan["burn_note"]` tells the burn times. `OrbitView._make_plan` does not wait for an apoapsis (`CourseChange.burn_time`) for this case. No aerobraking variant for an orbit change in flight yet.
- The orbit change from a parked orbit (`MissionPlanner._plan_orbit_change`, apsis burns) is unchanged.

## Step 12: Earth to Moon and Moon to Earth with the new solver (0.3.4, step 5a of the 0.3 build order)
- No new data files. New `scripts/transfer_solver.gd` (`TransferSolver`, 64-bit `[x, y]` Arrays), a GDScript port of `solver_proto/proto2.py` (the Python mirror of it, tested for both directions and both senses of the parking orbit: Earth to Moon 3.11 km/s + 0.83 km/s, Moon to Earth about 0.80 km/s + capture, Newton converges in 3 to 5 iterations). It plans from the state of the ship in its parking orbit: (1) a grid of departure times (over 1.2 orbits of the ship) and flight times (2.5 to 6 d) with a Lambert arc (bisection on the universal variable z) in the frame of the planet, then a finer grid round the best pair; (2) the first burn: to the Moon the burn onto the Lambert arc (aimed at the impact parameter of the wanted periapsis), from the Moon `escape_burn` (cheapest time and direction within one orbit onto the asymptote the arc needs; analytic, no optimiser); (3) Newton's method on the burn vector (finite-difference Jacobian, damped) until the periapsis at the target flown through the spheres of influence by `Trajectory.Job` is the wanted one (tolerance 0.01 km) at the time of the first guess; (4) the capture burn at that periapsis (`OrbitSolver.burn_to_orbit`).
- The plan has the usual fields plus `new_solver` (true), `flight_legs` (one leg for each stretch in the space of one body up to the periapsis, for example Earth transfer + Moon hyperbola) and `mid_legs` (the legs after the first one). `GameState.transfer_leg_for_plan` returns the first flight leg as it is for such a plan (no blends, offsets or hyperbola tricks), and the three places that put a plan's legs into `legs` append `mid_legs` before the capture legs (`OrbitView._do_launch`, `GameState._launch_follow_up`, `route_conflict` is skipped for these plans). `OrbitView._draw_new_plan_flight` draws the flight legs in every view. `AeroBraking._make_propulsive_flyby` skips them.
- `MissionPlanner.make_plan` calls it for Earth <-> Moon when the setting "New solver for Earth and Moon (test)" (`new_transfers`, on by default) is on; the old planner is used otherwise (and for every other pair of bodies). Limits: no aerobraking at Earth on the way back (use the old planner), no planning in flight (a course change in flight is still the old `CourseChange`), the target orbit's axis is not aimed (a non-circular target orbit may need the old axis-turn burn), the departure time of a plan is the best one within about one orbit of the ship (or 1.2 orbits for an eccentric orbit), `fixed_departure` is ignored.
- Build label: "Alpha v0.3.4 Testing".

## Step 13: Earth to Mars and Mars to Earth with the new solver (0.3.5, step 5b of the 0.3 build order)
- No new data files. `TransferSolver` (see step 12) now also plans transfers between two planets (the frame of the transfer is the Sun): `supported` accepts Earth <-> Mars. Python mirror: `solver_proto/proto3.py` (Earth to Mars 3.39 km/s departure, Mars to Earth 1.76 km/s, both senses of the parking orbit; total about 4 to 5 s in Python, mostly the flights of the Newton stages).
- Search: departure times over 800 days (100 samples, then 16 finer ones round the best) times flight times 120 to 330 d (20 samples, then 8), one Lambert arc each, cost = escape burn estimate from the parking orbit radius + capture estimate. Then the first burn is the cheapest escape burn within one orbit (`escape_burn`) onto the asymptote of the Lambert arc aimed at the impact parameter of the wanted periapsis (2 iterations).
- Two Newton stages (the generic `_solve2`: two equations, two unknowns, finite-difference Jacobian, damped): stage 1 `_aim_newton` makes the path in the Sun's space (flown only out of the sphere of influence of the departure planet, 12 days, then continued as a pure two-body orbit, as the Lambert arc is) pass the aim point at the arrival time (tolerance 20 km); stage 2 `_newton` flies the whole route through the spheres of influence and makes the periapsis at the target the wanted one (0.01 km) at the time of the first guess. Aiming the position of the flown path at the aim point directly (without the two-body continuation) did not converge for the return to Earth: the real position inside the sphere of influence is not the asymptote point.
- Legs: Earth escape hyperbola, heliocentric transfer, Mars hyperbola (`flight_legs`, `mid_legs`) as in step 12. The via-planet first stage of a route to Phobos or Deimos still uses the old planner (`AeroBraking.reserve_kms > 0`). Limits: no aerobraking at Mars (old planner: switch the setting off), a CW orbit round Earth as the target from Mars is not always found (stage 2 stalls at 30 km), no planning in flight, planning takes a few seconds (the flights run on the main thread).
- Build label: "Alpha v0.3.5 Testing".
- 0.3.5a (fix): planning Mars did nothing in 0.3.5. Fixes: the parking orbit is propagated only for the part of a wait that is not a whole number of periods (`_phase_seconds`; propagating a 90-minute orbit over hundreds of days loses all precision); the first grid is coarser (50 x 12; the second grid refines it); `TransferSolver` prints a line for each stage with the time since the planning began (`[TransferSolver] ... ms ...` in the Godot output) so a failure can be traced.
- 0.3.6 (fix): the green orbit during a burn was wrong for the new solver's Mars plans. `GameState.morph_at` blended periapsis and apoapsis of the old and new leg, which is meaningless when one of them is an open orbit (the escape hyperbola at departure, the arrival hyperbola at capture: negative apoapsis). Now, when both legs have the same parent and one of them is hyperbolic, `_burn_state_orbit` shows the orbit through the burn point with the velocity moving from the old to the new one (as `_axis_turn_orbit` does); an open orbit has no ring, so the green line is simply not drawn while the orbit is unbound. Old planner legs (different parents) are unchanged. Planning time (about 12 s for Mars) is not changed yet: the per-stage `[TransferSolver] ... ms` lines of the Godot output are needed to see which stage takes the time.
- 0.3.7: (1) the green orbit during a burn with an open orbit (Mars departure) was anchored at the burn point, but the ship moves along its orbit during the burn window, so the ellipse did not pass through the ship. `GameState._burn_state_orbit` now takes the ship's real position at the shown time (old orbit before the burn point, new one after it) and its velocity plus the part of the burn's delta-v done so far (constant push of v_new - v_old at the burn point): the orbit passes through the ship and is tangent to its motion. (2) Planning time: from the 0.3.6 log (Earth to Mars: grid 0.3 s, stage 1 1.5 s, stage 2 9 s) stage 2 was almost all of it; `_solve2` now keeps the Jacobian (chord method, one flight per step instead of three) and measures it again only when a step with an old one fails (the step limit is max_iter + 4).
- 0.3.7a (fix): in 0.3.7 stage 1 of the Mars plan failed ("could not be aimed (stage 1)"): the chord method accepted tiny improvements and ran out of steps before the 20 km tolerance. `_solve2` now has the option `chord` (default false = plain Newton, as before 0.3.7): stage 1 (`_aim_newton`) uses plain Newton again; stage 2 (`_newton`) uses the chord method, measures the Jacobian again when a step does not cut the residual to under 0.3 of its old value, and falls back to plain Newton if the chord method fails.
- 0.3.8: (1) green orbit during a burn with an open orbit (`GameState._burn_state_orbit`): the delta-v pushed so far is turned with the direction of the ship's velocity on its orbit (attitude held relative to the orbit) instead of fixed in space; a fixed push gave periapses below the ship (the ship moves 5 degrees or so along its orbit during the burn). Still the orbit through the ship's real position, so it passes through the ship. (2) Planning (`TransferSolver`): the flights of stage 2 end one day after the periapsis at the target (`PERI_MARGIN_DAYS`; the first flight goes to the old margin, a trial that does not reach its periapsis by then is flown again to the old margin), the Newton tolerance is 0.3 km (was 0.01), and a new stage 1b (`_reaim`) flies the stage 1 burn once, compares the impact parameter reached with the wanted one, moves the aim point by the difference, runs stage 1 again from there and keeps the result only if the periapsis error got smaller; this only makes stage 2 start closer. The log shows `stage 1b: ...` lines. Note: the speed shown for low orbits (6.50 km/s at 400 km round Earth, circular speed 7.67) is wrong because `TransferPlanner.velocity_kms` uses points 0.01 d (14 min) before and after, which is too coarse for a 90-minute orbit; not changed yet.
- 0.3.9: the orange line instead of the green orbit during the new solver's burns. `GameState.burn_state_at(jd)` gives the state of the ship (its real position, the velocity of its orbit plus the part of the burn's delta-v done so far, turned with the orbit as in 0.3.8) while a burn between a closed and an open orbit of the same body is going on (the morph window of the leg after it); `Trajectory.update` then flies the course from that state every 200 ms (real time, and only when the game time moved), 8 days ahead (`BURN_HORIZON_DAYS`), with the usual `Job` (a closed orbit is one revolution; an open one is followed out of the space of the body), and keeps the line of the last finished calculation on the screen until the next is finished; when the burn is over the normal calculation restarts. `OrbitView._draw_ship_orbit` draws no green ring during such a burn (when "show new course" is on). Note: the burn of the new solver is not tangential (about 13 degrees inward from the tangent for the Mars departure), so the intermediate courses can dip into the planet; that is the course the ship would follow if the burn stopped there.
- Build label: "Alpha v0.3.9 Testing".
- 0.3.10 (fix, B-068): Earth to Mars plans in some launch windows (for example the one at JD 2470750) failed with "could not be aimed (stage 1)" or "stage 2 failed". Cause (found in the Python mirror): `Trajectory.propagate` returned garbage for some states and times (1.4e19 km after 3600 s on a Mars arrival hyperbola) because the starting guess for a hyperbola, `sqrt(-a) * log(-2 mu alpha dt / (r.v + sgn sqrt(-mu a) (1 - r alpha)))`, has an almost zero denominator for a ship falling in towards a planet, and the plain Newton loop does not recover; the periapsis search of stage 2 and the aim of stage 1 then read a wrong flight. Now `propagate` checks its result (the loop converged, the universal anomaly and the state are finite, the energy is kept within 1e-7 of the scale of the energy terms) and, if the check fails, `_propagate_backup` finds the state again with a bracketed Newton solve on the universal anomaly (the function is increasing, derivative = radius; Newton steps are kept inside the bracket, bisection otherwise; always converges). Every use of the backup prints `[Trajectory] propagate backup (bracketed Newton) used, #n: reason; dt ..., mu ..., r ..., v ...` in the Godot output (the first 100 uses, then every 100th). In the Python mirror all five failing cases plan (3.70 km/s departure burn, same planning time); 4000 random orbits: the new propagate is at least as accurate as the old one. Stage 1b (`_reaim`) is removed (it cost about 0.6 s and gave no gain); the log no longer has "stage 1b" lines.
- Build label: "Alpha v0.3.10 Testing".
- 0.3.11 (diagnostics, B-069): Mars to Earth failed in 0.3.10 with "could not be aimed (stage 1)" after about 0.75 s although the Python mirror plans it for every start phase and both orbit senses (about 2.02 km/s), so the cause is in the GDScript path and the log did not say where. Changes: (1) the log line of the propagator backup used `%g`, which GDScript does not support (it printed the raw format and an error with a stack trace); now `%.1f`. (2) `_solve2` has a `tag` argument; stage 1 (`_aim_newton`) passes "stage 1" and the solve then logs the start burn and miss, every step (`stage 1: step n, miss x km`), and the reason when it gives up (first flight did not work out, flight for the Jacobian did not work out, Jacobian nearly singular, no step made the miss smaller). (3) `_aim_newton`'s measurement records why a flight failed in `TransferSolver._diag["why"]` (velocity not finite; no stretch in the space of the Sun after 48 days with the segment frames, the `finished` flag and the first 300 characters of the events; miss not finite with the stretch's start state). (4) `plan` logs the ship state (radius, speed, period, orbit sense) and the target orbit (rp, ra, sense) after the planning line. No change to the planning itself.
- Build label: "Alpha v0.3.11 Testing".
- 0.3.12 (fix, B-069): the 0.3.11 log showed stage 1 of Mars to Earth stalling at a miss of 14918 km (steps: 1.42e6, 8.96e5, 1.49e4 km, then no step improved it). Cause: `Trajectory.vel_xy` (the velocity of a planet relative to its parent, used for every change of frame and for the first guess) took the positions at jd - 1 s and jd + 1 s, but a Julian Date near 2.47 million as a 64-bit number has a resolution of 2^-31 d (40 microseconds), so both times were rounded and the difference quotient had an error of up to about 5e-4 km/s (planet speed times rounding / 2 s); over the 200-day flight this is thousands of km of noise in the miss, far above the 18 km that the Newton Jacobian measures with a step of 1e-6 km/s. The Python mirror takes exact velocities, which is why it never failed; with its planet velocity changed to the game's 1-second quotient it fails stage 1 in most start positions (the same log pattern), and with an exact offset it plans all of them. Fix: offsets that are powers of two of a day, which are exact differences of Julian Dates: 2^-12 d (21 s) in `vel_xy`, 2^-16 d (1.3 s) for the velocity of the ship from its orbit segment in `Trajectory.ship_state`, `TransferSolver.plan`, `OrbitSolver` (the start state) and `GameState._burn_state` (display). Also helps the Moon transfers and every plan from a low orbit (the start velocity of the ship had an error of about 1e-4 km/s).
- Build label: "Alpha v0.3.12 Testing".
- 0.3.13 (B-070): Earth to Mars with a 4000 km target orbit (rp 7389.6 km) stalled in stage 1 (misses 14.6e6, 302227, 283854 km, then no step improved it). In the Python mirror (planet velocities computed as in 0.3.12; 36 cases of Earth to Mars and Mars to Earth, several dates, target altitudes and start positions) stage 1 failed in 4 of 36 cases with the Jacobian step of 1e-6 km/s and in none with 1e-4 km/s (the step still moves the miss by thousands of km, so the Jacobian is less sensitive to noise, and the flight is still linear over it). Stage 2 got worse with larger steps (4 of 24 full plans with 1e-3, 15 of 24 with 1e-4, 21 of 24 with 1e-6), so it keeps 1e-6. The remaining stage 2 failures stall at a periapsis/time residual of 20 to 30 km. Changes: `AIM_DIFF_KMS := 1e-4` for the Jacobian of stage 1; `_solve2` has the arguments `diff_h` and `accept_km`; stage 2 accepts a result up to `ACCEPT_FRACTION := 0.005` of the wanted periapsis (37 km at 4000 km altitude, 19 km at 400 km), logging "stage 2: accepted with a miss of x km (limit y km)"; both the chord and the plain Newton solve of stage 2 now log their steps with the tags "stage 2" and "stage 2 (plain Newton)".
- Build label: "Alpha v0.3.13 Testing".
- 0.3.14 (invisible course correction at the exit from the sphere of influence; written while 0.3.13 was in test): for a planet to planet transfer, `TransferSolver._correct_at_exit` flies the ship with the departure burn out of the sphere of influence of the planet it leaves, and changes its velocity there (no animation, no fuel; the legs of the plan simply start with the new velocity) so that the corrected flight passes the target at the wanted periapsis. It is a backup: it is used when stage 2 fails, and when stage 1 stalls with a miss under `STAGE1_LOOSE_KM` (3e7 km, practically any stall; the best point of stage 1 is kept in `_diag["best_x"]`, and stage 2 is then skipped). If the periapsis of the flight without a correction is already within `ACCEPT_FRACTION` of the wanted one, nothing is changed. The correction starts from a Lambert arc from the exit point to the aim point and is finished by `_newton` from the exit state (the Lambert estimate is kept if Newton stalls but is close enough); a correction larger than `CORRECTION_MAX_KMS` (200 m/s; raised from 20 m/s at Jon's request: a free correction is better than a failed plan) is refused (the plan fails as before). The log lines start with "course correction:" and give the size in m/s; the plan has the field `course_correction_ms`. Python mirror: `exp_mcc.py`, `exp_mcc2.py`, `exp_chain.py` in `solver_proto`: after a departure burn aimed to 20 km the correction is 0.002 m/s; aimed only to 2e5 km 0.2 to 1 m/s; a burn error of 0.3 to 0.6 m/s costs 0.1 to 2.5 m/s; with no stage 1 at all about 139 m/s (so refused). A check or correction midway and at the entry of the target's sphere finds nothing to change in the Python mirror (the flight is deterministic) and is not built.
- 0.3.14, when the correction is used: stages 1 and 2 of a planet transfer together get `CORRECTION_TRIGGER_MS` (10 s, measured from the start of stage 1; `_deadline_ms`, checked by `_solve2` at the start of every step). If a stage fails, or the solve has not converged when the time is up, the correction takes over: a stage 1 that gave up keeps its best burn (`_diag["best_x"]`, at most `STAGE1_LOOSE_KM` off) and goes straight to the correction; a stage 2 that failed or timed out is followed by the correction with the burn of stage 1. The correction itself has no time limit. To test the backup, set `CORRECTION_TRIGGER_MS` to 1 in `transfer_solver.gd`: stage 1 gives up at once and the correction (about 139 m/s) makes the plan. Moon plans do not use any of this (the deadline is 0).
- Build label: "Alpha v0.3.14 Testing".
- 0.3.15 (stage 2 dropped for planet transfers): Jon's 0.3.14 test: the course correction worked, stage 2 was the slowest part, and in one case stage 1 ended 17 km off, stage 2 stalled at 45 km and the fallback correction made the plan about 6 s slower than the correction alone. Python comparison (`exp_compare.py`, `exp_compare2.py` in `solver_proto`, 24 plans Earth <-> Mars at 400 and 4000 km, six start dates): after stage 1, stage 2 took 4 to 54 flights (mean 9.8), the correction alone 6.5 (at most 10); the correction was at most 0.02 m/s; with the correction always run (skipped only within 0.05 percent of the wanted periapsis) all 24 plans solved with a periapsis error of at most 1.6 km, a mean correction of 0.01 m/s and 10 to 11 flights. So for a planet to planet transfer `TransferSolver.plan` now runs stage 1 and then `_correct_at_exit` always (no stage 2); the new constant `CORRECTION_SKIP_FRACTION` (0.0005) is the "no correction needed" limit (the 0.5 percent `ACCEPT_FRACTION` is still used when Newton inside the correction stalls but the Lambert estimate is close enough). `CORRECTION_TRIGGER_MS` (10 s) now limits stage 1 only. If the correction fails and stage 1 had converged, stage 2 is tried as the last resort (as in 0.3.13). Moon plans are unchanged (stage 2).
- Build label: "Alpha v0.3.15 Testing".
- 0.3.16 (propagator speed-up): Jon's 0.3.15 log (Earth to Mars from the start of the game) shows over 1000 uses of the propagate backup, always at the radius of the Mars sphere of influence (r 577239 km, v 3.34 km/s): the ship enters the sphere on a nearly radial course (the angle between the velocity and the inward radial is about 0.65 degrees, because the periapsis aimed at is only 3790 km), where the starting guess of the fast path (the logarithm formula) is bad and Newton runs the full 100 steps before the backup solves it. Python test (`hyp.py`, `hyp2.py`, `hyp3.py` in /tmp, not kept): the fast path fails for 21 to 45 of 80 times when the velocity is within 1.5 degrees of radial (0 of 80 at 4 degrees or more); average work per call for Jon's case: 40.8 steps now, 19.0 with a cap of 20, 7.1 when such a state goes straight to the backup. Changes: `FAST_ITERATIONS` 100 -> 30; an inbound hyperbola with |v_radial|/|v| > `RADIAL_INBOUND_FRACTION` (0.999) goes directly to `_propagate_backup` (no use count and no output line for this normal case; the lines now show only the real failures of the fast path). Mars SOI random states: 6.2 steps per call instead of 6.7; broad random hyperbolas 5.9 instead of 6.1. Expect the "propagate backup" lines to be (nearly) gone from the output and the planning time of an Earth to Mars plan to drop; the result must not change.
- Build label: "Alpha v0.3.16 Testing".
- 0.3.17 (planning on another thread): a transfer of the new solver (`TransferSolver.supported`, `new_transfers` on, no aerobraking reserve) is now calculated on a `Thread` started by `OrbitView._start_plan_thread`; the old planners and the course change in transit stay on the main thread. While it runs: the game time stands still (`GameState.planning_busy`, checked at the top of `GameState.advance`, and `paused = true`), `CalcOverlay` (new `scripts/calc_overlay.gd`: dimmed full-screen control that takes all taps, a rotating arc and the text "Calculating Course.") covers the screen, `_unhandled_input` and `_make_plan` ignore input, and the game keeps drawing. `_poll_plan_thread` (called first in `_process`) takes the result with `wait_to_finish()` when the thread has set its `done` flag, removes the overlay and calls `_apply_plan_result` (the part of the old `_make_plan` after the calculation); the steps that followed planning in `_on_plan` and `_on_target_changed` (zoom) run as `on_done` callbacks. `Trajectory.warm_caches()` fills `_kids_cache` on the main thread before the start so the thread only reads it. If the thread cannot be started, or returns something other than a plan, the planner falls back (synchronous planning, or the error "The course calculation failed (see the Godot output)."). `OrbitView.PLAN_IN_THREAD := false` turns threading off (calculation as in 0.3.16). `_exit_tree` waits for a running thread. No change to the solver.
- Build label: "Alpha v0.3.17 Testing".
- 0.3.18 ("Calculate Route"): pressing Plan no longer calculates a route for a ship in orbit. It opens the planner in a new state, `GameState.route_draft` = {"target_id", "orbit"} (plan stays empty): the destination picker and the target orbit controls (periapsis, apoapsis, offset, direction) work, and `OrbitView._draw_route_draft` draws the target orbit round its body at once (the same ellipse that the plan would hold, with the axis at the offset in the frame of the body; a circular orbit has no axis) and the view goes to that body. The new button "Calculate Route" (left of Launch; greyed out unless a draft is waiting) runs the old planning (`_make_plan`, on the thread for the new solver) and turns the draft into a plan; Launch and Skip to Departure stay greyed out until then (they are disabled while `plan` is empty). Any change of the target orbit or of the destination drops the calculated plan back to a draft (nothing is calculated, the new orbit is drawn); an error from the calculation keeps the draft open so the inputs can be changed and calculated again. Cancel closes the planner from either state. A course change in flight is unchanged (calculated at once by Plan and by every change). `_frame_id` returns the draft's body while it is open, `GameState.planner_available` is true for a draft, and the screen restores the controls with `_sync_aero`/`_sync_orbit_control` in `_ready`. Not done yet (for when aerobraking comes back): turning aerobraking on or pressing Auto also has to start Calculate Route; the number of braking passes is to be a text box (default 1, maximum 20) instead of a slider.
- Build label: "Alpha v0.3.18 Testing".
- 0.3.19 (step 5c, B-057: a new course from the state of a ship in flight): new `scripts/flight_planner.gd` (`FlightPlanner.plan(target_id, t_burn, target_orbit)`, `FlightPlanner.handles(target_id, jd)`). The ship's state at the burn time is `Trajectory.ship_state(t_burn)` (frame, position, velocity as 64-bit Arrays; the frame is the smallest sphere of influence the ship is inside). Targets: Earth and Mars; frames: Earth, Mars and the Sun; anything else (the Moon in either role) returns {"fallback": true} and the old `CourseChange` planner is used as before (also when the `new_transfers` flag is off). Cases: (1) the frame is the target itself: `OrbitSolver.plan_from_state` (the old `plan` split in two; an open course is scanned over the next 2 days, `OPEN_HORIZON_DAYS`, never beyond 0.9 sphere of influence) and, on the way in (hyperbola, radial speed < 0), also "aim and capture" (`TransferSolver._newton` with a zero first guess to put the periapsis at rp_t, then the capture burn); the cheaper plan wins. (2) the frame is the Sun: a geometric grid of flight times (5 to 700 d, 60 samples) with the Lambert arc from the state to the target, the best (refined by +-8 %) flight time first and up to 3 different ones if one does not work out; the arc is aimed (`_aim_point`, two iterations), then `TransferSolver._newton` on the full flight (the Lambert burn is kept when Newton stalls but is within ACCEPT_FRACTION). (3) the frame is another planet (the ship has just left Earth or Mars): the same flight-time search (60 to 700 d, cost = escape burn estimate + capture), `TransferSolver.escape_burn` at the state itself (it now also works on an open course: no waiting, `n_t = 0`), then `TransferSolver._solve_sibling` (stage 1 aim in the space of the Sun + the invisible course correction at the exit from the sphere of influence, factored out of `plan`). `TransferSolver._assemble` (factored out of `plan`) builds the plan from the burn state, the solved flight and the correction; the in-flight plans carry `new_solver: true` and `midflight: true`, so `_do_launch` keeps the legs before the burn and replaces the later ones. In `OrbitView`: Plan in flight opens the same draft as in orbit (target orbit drawn, nothing calculated); Calculate Route (now visible also in flight) calculates the course change, on the thread when the in-flight planner applies; a change of the target orbit or destination in flight drops the plan back to a draft (no automatic replanning any more); an open course (hyperbola) no longer stops the planner when FlightPlanner handles the destination (`_open_course_blocks`). The speed display (B-057 side issue, 400 km orbit showed about 7.2 km/s instead of 7.67): `TransferPlanner.velocity_kms` takes the half window as a parameter (default 0.01 d, for planets); the speed readouts in `GameState` pass `SHORT_WINDOW_DAYS` = 2^-12 d (21 s), because a window of 0.02 d is a large part of a 90 minute orbit and the chord understates the speed.
- Build label: "Alpha v0.3.19 Testing".
- 0.3.20 (B-071): `CourseChange.destinations()` also offers every body `FlightPlanner` can plan to from the ship's present space (`FlightPlanner.case_for(frame, target)`), so a ship that has just left Earth can be sent to Mars. `FlightPlanner` now also handles the Moon: `FRAMES` and `TARGETS` include "moon"; cases: here (same body, any of earth/mars/moon), sun, sibling, down (Earth space to the Moon: Lambert in Earth's space, flight times 0.5 to 8 d geometric grid, Newton, end 4 d after the arrival; Python: a few m/s), up (Moon space to Earth: Lambert from the Moon's centre to a point at the periapsis radius, `escape_burn` from the Moon, Newton), moon_out (Moon space to Mars: `_moon_vinf` turns the velocity at infinity relative to Earth into the one relative to the Moon by finding the hyperbola of Earth at the Moon's place with that asymptote; then the same stage 1 and course correction as planet to planet; Python study of 5 December: 1.8 km/s from a 100 km Luna orbit, no correction needed). `_arc_cost`, `_tof_candidates` and `_aimed_arc` take the frame of the Lambert arc as a parameter. Not covered (old planner or error): Moon to the Moon's own children, Mars space to the Moon, Sun space to the Moon. Parked ships still use the old planners (the launch-window search is not in FlightPlanner).
- Build label: "Alpha v0.3.20 Testing".
- 0.3.21 (step 6, aerobraking in the new solver): `AeroBraking.plan_with_aero(target_id, solve)` wraps the plans of `TransferSolver.plan` (called from `MissionPlanner.make_plan`) and `FlightPlanner.plan` (called from `orbit_view._make_plan` in flight). `solve` is a Callable (aim_radius_km, propulsive_capture_dv): it is called once for the plan without aerobraking (the periapsis of the target orbit), `setup_plan` then works out the suggestion (or the player's setting from `AeroBraking.request` = {"mode": "auto" | "force_auto" | "manual" | "off", "n", "h_km"}), and with aerobraking the solver is called again with the radius of the periapsis of the passes (R + h): `TransferSolver.aero_aim_rp` (> 0 while that solve runs), `aero_orbit_rp` (the periapsis radius of the target orbit, set by the caller) and `aero_ref_dv` (the propulsive capture burn of the first plan). In `_assemble` an aero solve has no capture burn (no `burn_to_orbit`); the arrival hyperbola's periapsis state gives `capture_phase_deg` (anomaly 0) and `arrival_energy`, and `AeroBraking.setup_plan(plan, known)` / `apply()` add the passes, the burns after them and the legs as for the old planners. In "auto" mode the aero plan is kept only if it is cheaper than the propulsive one (departure + arrival); otherwise the propulsive plan is returned with the message. `AeroBraking.setup_plan(plan, known := {})` takes {"n","h_km"} in place of the suggestion search. `FlightPlanner.plan` gives its cases the aim radius (`aim_rp`) and marks "here" plans (`aero_skip`: no aerobraking there yet). The orbit view: the passes control is a text box (`passes_edit`, 1 to `AeroBraking.MAX_PASSES` = 20, default 1; `PASS_COUNTS` ends at 20); for a plan with `new_solver` the Aerobrake switch, Auto, the passes box and the altitude controls call `_replan_with_aero` (sets `AeroBraking.request`, then `_make_plan`; Auto = "auto", cheaper only; the switch = "force_auto") instead of `AeroBraking.apply`; `_apply_plan_result` resets the request to "auto". Old plans (old planners) keep the instant `apply`.
- Build label: "Alpha v0.3.21 Testing".
- 0.3.22 (aerobraking follow-ups after the 0.3.21 tests): (1) The aerobraking controls are also shown in the draft (before the first Calculate Route) when the destination has an atmosphere and the ship a shield (`_draft_aero_open()`); the settings live in `route_draft["aero"]` = {"mode": "auto" | "force_auto" | "manual" | "off", "n", "h_km"} and Calculate Route passes them as `AeroBraking.request` (`_draft_request()`). Switching on or Auto in the draft calculates at once. (2) Changing the passes (text box: Enter or losing the focus) or the periapsis altitude of a calculated plan of the new solver only runs `AeroBraking.apply` (fast); the plan gets `aero_stale` = true (altitude differs from `plan["aero_aimed_h"]`, set by `plan_with_aero`) and Calculate Route (enabled while stale) aims the course again; launching is refused while stale. The switch and Auto still calculate the whole route at once. (3) The switch ("force_auto") no longer refuses when there is no suggestion within the heat margin: it plans one pass at the altitude that reaches the target orbit, with the heat warning of the plan (as in 0.2). Auto ("auto") still uses aerobraking only when it is cheaper. (4) `SHIP_MARKER_MAX_PX` 100000 -> 30000 (an unconfirmed attempt on the "triangulation failed" error at `draw_colored_polygon` of the ship marker).
- Build label: "Alpha v0.3.22 Testing".
- 0.3.23 (after the 0.3.22 tests): `Calculate Route` is enabled whenever the planner is open (a draft or a plan that is not launched) and no calculation runs; on a calculated plan `_on_calculate` plans again with the plan's own aerobraking state in `AeroBraking.request` (off stays "off", enabled = "manual" with the plan's passes and altitude, not available = "auto"), and `_make_plan(keep_aero_off)` for old plans. While a plan is stale (`aero_stale`, aerobraking settings newer than the course) Launch and Skip to Departure & Launch are greyed out and a warning line says why. The earlier 0.3.22 stale-only enabling of the button is gone.
- Build label: "Alpha v0.3.23 Testing".
- 0.3.24 (after the 0.3.23 tests): the default of the draft aerobraking settings (`_draft_aero()`) is "force_auto": the switch shows on before the first Calculate Route (the planner's suggestion is used, also if it is not cheaper than the burn) and Calculate Route no longer turns it on by itself. The "Skip to Departure" button is hidden once the time has reached the stop before the departure burn (`_skip_target_jd()`, shared with `_skip_to_departure()`) and after the departure.
- Build label: "Alpha v0.3.24 Testing".
- 0.3.25: `_calculate_for_atmosphere()` (orbit_view.gd): opening the planner (`_open_route_draft`) or changing the destination while it is open (`_on_target_changed`) calculates the route once at once when the destination has an atmosphere, the ship has a heat shield and the destination is not the body the ship is at (`_draft_aero_open()`), with the draft's aerobraking request (default "force_auto"), so the passes and the periapsis altitude shown are the planner's suggestion. Changing the target orbit afterwards does not calculate by itself.
- Build label: "Alpha v0.3.25 Testing".
- 0.3.26 (step 7: transfers to the Moon from other spheres of influence and from the Sun, in flight): `FlightPlanner.case_for` now gives "sun" for (frame sun, target moon) and "sibling" for (frame mars, target moon), so the Moon is offered from the space of the Sun and of Mars (CourseChange.destinations uses case_for). The planners are the existing `_plan_in_sun` and `_plan_from_space_of`; the differences for the Moon: (1) `_arc_cost` works out the velocity relative to the Moon from the Earth-frame arrival (`vinf_e`, speed at the Moon's distance, minus the Moon's velocity) and drops flight times whose line to the Moon passes Earth closer than `MOON_EARTH_CLEARANCE_KM` (20000 km periapsis radius; the Moon is behind Earth); (2) `TransferSolver._aim_at_moon(start, dv0, target, aim, t_arr)` aims the real flight (all spaces, Earth's pull) at the Moon's place plus the aim offset at t_arr (2D Newton on the miss, tolerance `MOON_AIM_TOLERANCE_KM` 300 km) before stage 2 (`_newton`, periapsis at the Moon); in `_plan_in_sun` it is called after the Lambert estimate, in `_correct_at_exit` (Mars space) after the Lambert estimate from the exit point, when the target's parent is not the frame; (3) flights end `MOON_END_MARGIN_DAYS` (4) after the planned arrival. Not done: a parked ship in a Mars orbit to the Moon (TransferSolver.supported is still earth<->moon and earth<->mars only; the old planner makes the two-stage route), no Python study (the prototype was lost with the container), so the numbers are untested.
- Build label: "Alpha v0.3.26 Testing".
- 0.3.27 (after the 0.3.26 tests: the Moon approach came in on the wrong side, aiming took 27 s, three solves per plan): (1) `TransferSolver._aim_at_moon(start, dv0, target, rp_t, side, t_arr)` now takes the aim radius and the side (not a fixed aim point) and works the aim offset out again for every trial from the velocity the ship really has relative to the Moon at t_arr (`_aim_point` with `side`; 0.3.26 used the heliocentric velocity of the straight arc, which Earth's pull bends, so the ship could arrive on the wrong side and turn round at the periapsis). (2) The trial flights are computed by `_state_in_parent` (new): for a start in the space of the Sun the two-body orbit round the Sun up to Earth's sphere of influence (stepping + 40 bisections), then the two-body orbit round Earth up to t_arr, about 100 propagations instead of the event-driven `_fly` (about 0.55 s); other starts still use `_fly`. The aim result is also rejected when the flight passes Earth closer than `MOON_PLANET_CLEARANCE_KM` (500 km) above the surface. (3) `MOON_AIM_ACCEPT_KM` (3000 km): the aim is accepted at this miss when the steps stall (stage 2 closes it). (4) `FlightPlanner._wrong_sense(info, target, sgn)`: after the solve a flight to the Moon whose periapsis goes round the Moon the wrong way (cross(r, v) against sgn) is skipped and the next flight time is tried (log line "arrives at the Moon on the wrong side"). (5) No invisible correction at the entry to Earth's space for the Moon from the Sun's space (the fast aim makes it unnecessary and the burn stays honest); the Mars-space case still has the correction at the exit from Mars' space (limit 200 m/s) with the fast aim. (6) Lead time: `FlightPlanner.rough_burn_kms(target, t)` (Lambert estimate of the departure burn, case "sun" only, else -1) and `orbit_view._plan_with_delay(make_plan, rough_dv_kms)`: the lead time includes one whole burn duration for the rough burn and the precise plan is made once; the check afterwards has a tolerance of 5 minutes (`LAUNCH_DELAY_TOLERANCE_DAYS`), so the plan is repeated only when the burn really does not fit. Before, an in-flight course change was planned three times. No "burn as soon as possible" option.
- Build label: "Alpha v0.3.27 Testing".
- 0.3.28 (warm start of the plan with aerobraking; after the 0.3.27 tests, all OK): the plan with aerobraking that `AeroBraking.plan_with_aero` makes after the propulsive plan of the same departure state no longer searches from scratch. `TransferSolver._warm` (static) holds the result of the last propulsive plan ({"key", "t_dep", "tof_days", "burn_state", "dv"} from `TransferSolver.plan`, {"key", "tof_days", "dv"[, "burn_state"]} from `FlightPlanner._plan_in_sun` and `_plan_from_space_of`); the key is the departure state (origin, target, start time, speed and distance of the ship). With `aero_aim_rp > 0` and a matching key the aero solve takes that departure time and flight time (no grid search, no escape search) and starts stage 1 (or stage 2) from the cached burn: only the arrival periapsis changes (about 120 km at Mars). Log line: "warm start from the propulsive plan". If the warm start does not work out (no solution, an error or a wrong side) the cache is cleared and the plan is made again from scratch ("the warm start did not work out, planning again from scratch"). The cache is only written by propulsive plans (`aero_aim_rp <= 0`) and not for `up` (Moon to Earth) or the cases `here`, `down`, `up` of the FlightPlanner. Expected saving on Earth to Mars from orbit: about 1.4 s of the 3 s of the second solve.
- Build label: "Alpha v0.3.28 Testing".
- 0.3.29 (step 7b, first port: parked Mars to Moon and Moon to Mars with the new solver; Jon chose "port the rest first" on 7 December: next come the orbit changes round the parked body, then Phobos, Deimos and Ceres, and only then the removal of the old planners). `FlightPlanner.parked_ok(origin, target)` is true for the routes from a parking orbit that `TransferSolver.plan` does not make itself and the in-flight cases "sibling" and "moon_out" do: Mars to Moon and Moon to Mars (with the setting "new_transfers" on and no reserve). `FlightPlanner.plan_parked(target, t_start, orbit)` searches the departure time over `PARKED_WINDOW_DAYS` (800 d, 40 samples + a 16-sample refinement within one step; each departure is ranked by the cheapest estimate over 18 flight times of 80 to 600 days, `_parked_cost`; the escape from a lunar orbit is estimated as from a circular Earth orbit at the Moon's distance, only for the ranking) and then calls `plan(target, t_best, orbit, parked := true)`, which is the in-flight planner at that time: the burn is the cheapest within one orbit from there (`escape_burn`), then stage 1 / correction / `_assemble` as for a ship in flight. The result is a plan of the new solver without "midflight" and without the "Course change" burn note. Up to `PARKED_TRIES` (3) different departures are tried if one fails. `orbit_view` calls it in the parked branch of `_calculate` (through `AeroBraking.plan_with_aero`, on the planning thread: `_plan_in_thread` also accepts `parked_ok` pairs). Log lines: "plan from the parking orbit round ...", "departure search: best estimate ...". Not changed: Earth/Mars/Moon pairs of `TransferSolver.supported`, orbit changes at the parked body, Phobos/Deimos/Ceres, the in-flight cases.
- Build label: "Alpha v0.3.29 Testing".
- 0.3.30 (step 7b, second port: orbit changes round the parked body with OrbitSolver; the old `MissionPlanner._plan_orbit_change` is only the fallback if the new one returns an error). `FlightPlanner.parked_here_ok(origin, target)` (origin == target, setting "new_transfers" on, no reserve) and `FlightPlanner.plan_parked_here(body, segment, t_start, target_orbit)`: the target orbit is the stored one (the present orbit where nothing is set); `OrbitSolver.plan` tries a burn at every time of one revolution (one burn or two, the cheapest, not the fixed B-046 apsides of the old planner), the result has no "midflight" and no burn note. The axis turn leg comes from `AeroBraking._use_propulsive_capture` as before. For lowering the apoapsis in an atmosphere (`ra_t < 0.995 ra`, not raising first, periapsis radius + mid altitude below the present periapsis) the aerobraking variant is added as before: burn at the next apoapsis (`AeroBraking.orbit_aero_variant`, `plan["orbit_variants"]`, `setup_plan`). The planning thread also takes these plans (`_plan_in_thread`). Not changed: in-flight orbit changes (`FlightPlanner._plan_here`), Phobos/Deimos/Ceres.
- Build label: "Alpha v0.3.30 Testing".
- 0.3.31 (step 7b, third port: Ceres with the new solver; Phobos and Deimos are not part of it, see below). `FlightPlanner.FRAMES`, `TARGETS` and `PLANETS` now include "ceres" (sphere of influence about 77000 km, so it is planned like Mars: cases sun, sibling, moon_out for the Moon to Ceres, and from a parking orbit through `parked_ok`/`plan_parked`; no atmosphere, so no aerobraking). Jon's rule for the search window: `tof_max_days(origin, target, floor)` = 1.5 times the orbital period of the faster of the two bodies (the Moon counts as Earth; the Sun's space counts only the target): Mars to Earth 1.5 Earth years, Mars to Ceres 1.5 Mars years (1030 d), Earth to Ceres 548 d. The window of the tested Earth-Mars routes is kept as a floor (700 d in flight, 600 d from a parking orbit), so nothing changes for them. `departure_window_days` (parked ships) is PARKED_WINDOW_DAYS (800 d) or 1.05 synodic periods where that is longer (Mars to Ceres about 1170 d). Phobos and Deimos: decided with Jon on 7 December: they have no sphere of influence (7 and 8 km, under their radii), so a "orbit" round them is a RENDEZVOUS (the same idea as later docking with ships or stations): the ship arrives on a circular Mars orbit at the moon's distance (default 20 km on the Mars side, the L1 point; L2 beyond the moon), phased to meet it, with a phasing orbit where the arrival cannot be timed; at the Lagrange points station keeping is free (later, with gameplay). That needs the phasing manoeuvre and the rendezvous target in the plan format, and so is build 0.3.32; the old planners stay for the moons until then.
- Build label: "Alpha v0.3.31 Testing".
- 0.3.32 (step 7b, fourth port: Phobos and Deimos as a RENDEZVOUS; decided with Jon on 7 December). They have no sphere of influence (7 and 8 km, under their radii), so no orbit round them is flown. `FlightPlanner.rendezvous_ok(moon)` (setting "new_transfers", moon in RENDEZVOUS_MOONS); `MissionPlanner._plan_via_planet` hands such a moon to `FlightPlanner.plan_rendezvous_route(origin, segment, moon, t_start, target_orbit)` (else the old code, also for the in-flight course change, which still uses CourseChange). The altitude of the target orbit of the moon (orbit control, 20 km default) is the OFFSET of the rendezvous point from the moon towards Mars (L1); the rendezvous orbit is circular round Mars at the moon's mean semi-major axis less that offset (the moon's orbit is slightly eccentric, so the real offset varies; no station keeping yet, the ship drifts away from the point: free station keeping at the Lagrange points comes later; L2/ahead/behind offsets are not offered yet). Stage 1 (the plan itself, with `via_*` fields as in 0.2.17): a transfer to Mars into that circular orbit (`TransferSolver.plan` for Earth, `plan_parked` for the Moon and Ceres, `plan_parked_here` = an orbit change when the ship is already in a Mars orbit), through `plan_with_aero`, so aerobraking at Mars works; the propellant for stage 2 is kept back (`AeroBraking.reserve_kms` = `rendezvous_reserve_kms`, the worst phasing cost over 12 phase angles + 10 %; the reserve no longer switches the new planner off: the guards in `parked_ok` and `parked_here_ok` are gone). Stage 2 (`plan["follow_up"]`, `MissionPlanner.update_follow_up`): `FlightPlanner.plan_rendezvous(host, moon, segment, t_start)`: the angle delta the moon must move forward to reach the ship's point; for N = 1..8 revolutions of a phasing orbit and j = N-1 or N revolutions of the moon the period T = (delta + 2 pi j) / (n_moon N) follows (refined with the real moon position, 4 iterations); the phasing orbit is lower (burn at its apoapsis, periapsis at least the top of the atmosphere + 100 km above the surface) or higher (burn at its periapsis, apoapsis at most 3 times the radius), the burn is the difference of the circular speed and the speed at the burn point, twice; the cheapest is taken. The plan has the format of an orbit change (`orbit_change`, `transfer_segment` = the phasing ellipse, capture leg = the circular orbit at the moon's angle) with `rendezvous_id`; its `target_name` is the moon's name. The burn is at t_start + the time to turn the ship + 2 min. The orbit view has its own text for stage 2 (`_via_moon_line`). `_plan_in_thread` accepts the rendezvous (the whole route is calculated on the thread). Not covered: in-flight courses to the moons (old CourseChange), the clockwise orbit (error), Phobos to Deimos is Mars-orbit to Mars-orbit (the ship is in the rendezvous orbit round Mars; choose Deimos from there: stage 1 is an orbit change).
- Build label: "Alpha v0.3.32 Testing".
