shader_type canvas_item;
// Dread on a visitor's face: the head's rows slowly slide sideways in whole pixels, and now
// and then one row jumps for a moment. Every part of the portrait (body, face, clothes, hair,
// and the shadow) uses the same material, so the layers stay lined up while they bend.
// `amount` is GameState.dread() (0..1), set by npc_portrait.gd.

uniform float amount : hint_range(0.0, 1.0) = 0.0;
uniform float seed = 0.0;          // Per visitor, so faces don't all bend the same way
uniform float head_bottom = 66.0;  // Rows above this are the head (on the 90x110 canvas)...
uniform float neck_fade = 12.0;    // ...fading out over this many rows below it
uniform float wave_px = 2.0;       // Most a row slides at full dread
uniform float glitch_chance = 0.05; // Share of head rows that jump at once at full dread
uniform float glitch_px = 3.0;     // How far a jumping row moves

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 canvas = 1.0 / TEXTURE_PIXEL_SIZE;
	vec2 px = floor(UV * canvas);                                    // Whole texels
	float head = 1.0 - clamp((px.y - head_bottom) / neck_fade, 0.0, 1.0);
	float a = amount * head;
	// Slow sideways bend, row by row
	float wave = sin(px.y * 0.41 + TIME * 1.1 + seed) * sin(px.y * 0.11 - TIME * 0.37 + seed * 1.7);
	float shift = round(wave * wave_px * a);
	// Now and then a row jumps (changes a few times a second)
	float tick = floor(TIME * 5.0);
	float h = hash(vec2(px.y + seed * 13.0, tick));
	if (h < glitch_chance * a) {
		shift += (hash(vec2(tick, px.y)) < 0.5 ? -1.0 : 1.0) * round(glitch_px * (0.5 + 0.5 * a));
	}
	COLOR = texture(TEXTURE, (px - vec2(shift, 0.0) + 0.5) / canvas);
}
