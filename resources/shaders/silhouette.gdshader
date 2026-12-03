shader_type canvas_item;
// A figure hidden behind a tree or bush, seen through it (owner, 2026-12-01:
// "draw an outline of the contour of the characters and enemies as they run
// into the shadow or cover of trees"). Draws the sprite's contour in the
// colour it is modulated with, and a faint wash of that colour inside, so the
// figure reads through the foliage without the foliage disappearing.

uniform float width_texels = 2.0;
uniform float fill_alpha = 0.2;

// The modulate colour alone: in fragment() COLOR already has the texture
// multiplied in, which drew every outline in the sprite's own dark colours.
varying vec4 tint;

void vertex() {
	tint = COLOR;
}

void fragment() {
	float centre = texture(TEXTURE, UV).a;
	vec2 step = TEXTURE_PIXEL_SIZE * width_texels;
	float around = 0.0;
	for (int i = 0; i < 8; i++) {
		float a = float(i) * 0.785398;
		around = max(around, texture(TEXTURE, UV + vec2(cos(a), sin(a)) * step).a);
	}
	if (centre < 0.5 && around >= 0.5) {
		COLOR = vec4(tint.rgb, 0.95);
	} else if (centre >= 0.5) {
		COLOR = vec4(tint.rgb, fill_alpha);
	} else {
		COLOR = vec4(0.0);
	}
}
