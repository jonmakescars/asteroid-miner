// Night-side city lights for a body sprite: shows the body's glow layer (for example
// earth_glow.png) only where its normal map says the Sun does not light it.
// Works for any body that has a glow layer.
// NOT YET TESTED IN GODOT: written for Godot 4.x, Compatibility renderer.
//
// Use it on its own Sprite2D that shows the glow layer, placed exactly like the
// body sprite (same position, scale, rotation and pivot; the glow layer has the
// same size and pivot as the body image). Draw order on Earth:
//   earth  ->  earth_snow  ->  city lights (this shader)  ->  atmo_day  ->  atmo_twilight
// Drawing the lights after the snow overlay keeps cities visible in winter.
//
// Give it the same normal map and the same sun_dir / sun_elevation as the body
// sprite's sprite_lit material, so the lights switch on exactly where that sprite
// turns dark. The lights are added on top (additive), unlit.
//
// All directions are in the sprite's own local space: x to the right, y down.
shader_type canvas_item;
render_mode blend_add;

// The body's normal map (for Earth, earth_n.png).
uniform sampler2D normal_map : hint_normal, filter_linear;

// Direction from the sprite towards the sun, and its elevation in radians.
// Use the same values as the body's sprite_lit material (elevation 0.0 for planets).
uniform vec2 sun_dir = vec2(1.0, 0.0);
uniform float sun_elevation = 0.0;

// Where the lights fade in, measured as how far the surface faces away from the sun
// (0 = exactly on the terminator, 1 = the middle of the night side).
// Slightly below 0 lets the first lights appear in the dusk just before the terminator.
uniform float fade_start = -0.02;
uniform float fade_full = 0.15;

// Overall brightness of the lights, 0 to 1 and above.
uniform float strength = 1.0;

varying vec4 modulate;

vec3 dir3(vec2 d, float elevation) {
	vec2 n = vec2(1.0, 0.0);
	if (length(d) > 0.0001) {
		n = normalize(d);
	}
	return vec3(n * cos(elevation), sin(elevation));
}

void vertex() {
	// Keeps fading with the sprite: when the body sprite fades in, fade this one too.
	modulate = COLOR;
}

void fragment() {
	vec4 lights = texture(TEXTURE, UV);
	// Normal maps are stored with green = up (the usual convention); local space has y down.
	vec3 n = texture(normal_map, UV).rgb * 2.0 - 1.0;
	n.y = -n.y;
	n = normalize(n);

	float away = -dot(n, dir3(sun_dir, sun_elevation));
	float night = smoothstep(fade_start, fade_full, away);

	COLOR = vec4(lights.rgb, lights.a * night * strength) * modulate;
}
