shader_type canvas_item;
// Dread: the whole picture slowly drains of colour, darkens, and a dark border closes in.
// `amount` goes 0..1 (GameState.dread()). The border is worked out on the game's 240x135
// pixel grid and dithered, so it steps in whole pixels like the art: each game pixel is either
// darkened or left alone. It comes in a few clean bands (a sparse grid of dots, a checkerboard,
// then dense, then solid) rather than a smooth fade, and the pattern is mirrored so the left
// and right (and top and bottom) edges match.

uniform sampler2D screen_tex : hint_screen_texture, filter_nearest;
uniform float amount : hint_range(0.0, 1.0) = 0.0;
uniform float desaturate = 0.5;    // How much colour is lost at full dread
uniform float darken = 0.08;       // How much darker the whole screen gets
uniform float border_reach = 0.8;  // How far in the border starts at full dread (1 = the screen's edge, 0 = the middle)
uniform float border_soft = 0.32;  // How wide the dithered band is, from its first dots to solid
uniform float border_dark = 0.6;   // How dark a border pixel is (1 = the shadow colour)
uniform float bands = 4.0;         // Steps from the first dots to solid (4: 25%, 50%, 75%, 100%)
uniform vec2 hole_pos = vec2(-999.0);  // The mouse, in game pixels: the border pulls back around it...
uniform float hole_radius = 20.0;      // ...clear within this many pixels...
uniform float hole_soft = 12.0;        // ...and back to normal this much further out
uniform float hole_strength = 0.0;     // 0..1, eased in and out by dread_overlay.gd
uniform vec3 shadow = vec3(0.06, 0.055, 0.07);
uniform vec2 game_size = vec2(240.0, 135.0);

// 4x4 ordered dither: the order in which a block's 16 pixels darken
const float BAYER[16] = float[16](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);

void fragment() {
	vec3 c = texture(screen_tex, SCREEN_UV).rgb;
	float grey = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(c, vec3(grey), desaturate * amount);
	c *= 1.0 - darken * amount;

	ivec2 px = ivec2(floor(UV * game_size));                  // Whole game pixels
	vec2 d = abs((vec2(px) + 0.5) / game_size - 0.5) * 2.0;   // 0 in the middle, 1 at an edge
	float dist = pow(pow(d.x, 4.0) + pow(d.y, 4.0), 0.25);    // Squarish, so the border follows the screen's edges
	float start = mix(1.05, border_reach, amount);            // Creeps in from the corners as dread grows
	float cover = clamp((dist - start) / border_soft, 0.0, 1.0);
	float push = clamp((length(vec2(px) + 0.5 - hole_pos) - hole_radius) / hole_soft, 0.0, 1.0);
	cover *= mix(1.0, push, hole_strength);                   // Moved aside around the mouse
	cover = ceil(cover * bands - 0.0001) / bands;             // Whole bands, each one clean pattern
	ivec2 size = ivec2(game_size);
	ivec2 m = ivec2(px.x < size.x / 2 ? px.x : size.x - 1 - px.x,   // Mirrored at the middle, so the
	                px.y < size.y / 2 ? px.y : size.y - 1 - px.y);  // pattern matches on opposite edges
	float threshold = (BAYER[(m.x & 3) + (m.y & 3) * 4] + 0.5) / 16.0;
	if (cover > threshold) {
		c = mix(c, shadow, border_dark);
	}
	COLOR = vec4(c, 1.0);
}
