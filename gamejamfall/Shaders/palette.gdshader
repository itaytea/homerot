shader_type canvas_item;
// The whole screen, snapped to the game's 16-colour palette, then shown on an old CRT
// (Scripts/palette.gd draws this over everything). Sprites keep their own colours on disk;
// only what reaches the screen changes.
// 1. Every pixel is snapped to the nearest palette colour ("redmean" distance, closer to how
//    eyes see it than plain RGB).
// 2. The glass: a slight bulge, soft rounded scanlines (one per row of game pixels), a glow
//    (a little blur everywhere, and light spilling from bright colours into darker ones),
//    dark corners, a faint flicker, and a soft refresh bar rolling down the screen.
// Everything is measured in the game's own 240x135 pixels (this rect's UV), so it lines up
// whatever the window size, black bars or screen density.

uniform sampler2D screen_texture : hint_screen_texture, filter_nearest;
uniform sampler2D screen_soft : hint_screen_texture, filter_linear;
uniform bool crt = true;
uniform float curvature = 0.012;        // How much the glass bulges (0 = flat)
uniform float scanline = 0.16;          // How dark the gap between rows of game pixels gets
uniform float glow = 0.22;              // How much light spills from bright colours into darker neighbours
uniform float softness = 0.06;          // How much of that blur shows everywhere
uniform float glow_radius = 0.9;        // ...how far, in game pixels
uniform float vignette = 0.18;          // How dark the corners get
uniform float flicker = 0.005;          // Brightness wobble
uniform float roll_speed = 0.07;        // The refresh bar rolling down the screen (screens per second)
uniform float roll_strength = 0.06;     // How much brighter the glass is just behind it
uniform vec2 game_size = vec2(240.0, 135.0);

const vec3 PALETTE[16] = vec3[16](
	vec3(0.1216, 0.1412, 0.1608),
	vec3(0.1804, 0.2235, 0.1529),
	vec3(0.2784, 0.1412, 0.0784),
	vec3(0.2706, 0.1569, 0.2353),
	vec3(0.3020, 0.2667, 0.2431),
	vec3(0.3804, 0.3020, 0.2275),
	vec3(0.1373, 0.1373, 0.3098),
	vec3(0.2431, 0.2824, 0.2980),
	vec3(0.4745, 0.4196, 0.3843),
	vec3(0.4039, 0.4745, 0.4314),
	vec3(0.4588, 0.6039, 0.6471),
	vec3(0.6549, 0.6549, 0.6000),
	vec3(0.6039, 0.5922, 0.7255),
	vec3(0.8118, 0.8314, 0.6941),
	vec3(0.7725, 0.7804, 0.8667),
	vec3(0.9333, 0.9373, 0.8549)
);

vec3 nearest(vec3 c) {
	float best = 1e9;
	vec3 pick = c;
	for (int i = 0; i < 16; i++) {
		vec3 p = PALETTE[i];
		vec3 d = c - p;
		float rm = (c.r + p.r) * 0.5;
		float dist = (2.0 + rm) * d.r * d.r + 4.0 * d.g * d.g + (3.0 - rm) * d.b * d.b;
		if (dist < best) {
			best = dist;
			pick = p;
		}
	}
	return pick;
}

void fragment() {
	// Screen UV per game UV (this rect spans the game area; the screen texture spans the window)
	vec2 ratio = vec2(dFdx(SCREEN_UV.x) / dFdx(UV.x), dFdy(SCREEN_UV.y) / dFdy(UV.y));
	vec2 cc = UV - 0.5;
	vec2 uv = crt ? 0.5 + cc * (1.0 + curvature * dot(cc, cc) * 4.0) : UV;
	if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
		COLOR = vec4(0.0, 0.0, 0.0, 1.0);    // Past the edge of the glass
	} else {
		vec2 base = SCREEN_UV - UV * ratio;              // Screen UV of the game area's corner
		vec2 at = base + uv * ratio;
		vec3 c = nearest(textureLod(screen_texture, at, 0.0).rgb);
		if (crt) {
			// Glow: a soft blur of what's around, its bright parts added back on top
			vec2 r = glow_radius / game_size * ratio;
			vec3 soft = vec3(0.0);
			soft += textureLod(screen_soft, at + vec2(r.x, 0.0), 0.0).rgb;
			soft += textureLod(screen_soft, at - vec2(r.x, 0.0), 0.0).rgb;
			soft += textureLod(screen_soft, at + vec2(0.0, r.y), 0.0).rgb;
			soft += textureLod(screen_soft, at - vec2(0.0, r.y), 0.0).rgb;
			soft += textureLod(screen_soft, at + r * 0.7, 0.0).rgb;
			soft += textureLod(screen_soft, at - r * 0.7, 0.0).rgb;
			soft += textureLod(screen_soft, at + vec2(r.x, -r.y) * 0.7, 0.0).rgb;
			soft += textureLod(screen_soft, at + vec2(-r.x, r.y) * 0.7, 0.0).rgb;
			soft /= 8.0;
			// Scanlines: brightest across the middle of each row, dimmer toward the gap
			float row = sin(3.14159 * fract(uv.y * game_size.y));
			c *= mix(1.0 - scanline, 1.0, row * row);
			c = mix(c, soft, softness);                  // A little of the blur everywhere: no hard tiles
			c += glow * max(soft - c, vec3(0.0));        // Light spills into darker neighbours
			c *= 1.0 - vignette * pow(clamp(length(cc) * 1.35, 0.0, 1.0), 3.0);
			c *= 1.0 - flicker * (0.5 + 0.5 * sin(TIME * 60.0));
			// The refresh bar: a soft bright band rolling down, fading out behind it
			float behind = fract(TIME * roll_speed - uv.y);
			c *= 1.0 + roll_strength * exp(-pow(behind * 7.0, 2.0));
		}
		COLOR = vec4(min(c, vec3(1.0)), 1.0);
	}
}
