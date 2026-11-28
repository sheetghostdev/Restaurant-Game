shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

// Soft pools of light laid on the floor (RestaurantBuilder): sunlight falling
// through a window (shape 0: UV.x across, UV.y away from the wall, with the
// mullion's shadow down the middle) or a warm round pool under a lamp
// (shape 1). Added on top of whatever is lit there; `level` 0 hides it.

uniform vec3 color : source_color = vec3(1.0, 0.85, 0.6);
uniform float level = 0.0;
uniform int shape = 0;

void fragment() {
	float a;
	if (shape == 0) {
		float across = abs(UV.x - 0.5) * 2.0;
		float edge = 1.0 - smoothstep(0.7, 1.0, across);
		float mullion = smoothstep(0.035, 0.08, abs(UV.x - 0.5));
		float sill = smoothstep(0.0, 0.1, UV.y);
		float fade = 1.0 - smoothstep(0.3, 1.0, UV.y);
		a = edge * mullion * sill * fade;
	} else {
		float r = length(UV - vec2(0.5)) * 2.0;
		a = 1.0 - smoothstep(0.0, 1.0, r);
		a *= a;
	}
	ALBEDO = color * a * level;
}
