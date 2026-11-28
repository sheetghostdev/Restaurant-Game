shader_type spatial;
render_mode unshaded, cull_front, blend_mix, depth_draw_never, shadows_disabled, fog_disabled;

// A thin ink outline around people (package V1), so a person reads against
// the floor and furniture from the gameplay camera. An inverted hull grown
// along the (already skinned) normals; drawn in the transparent pass so it
// casts no shadow and writes no depth.

uniform vec4 color : source_color = vec4(0.16, 0.12, 0.1, 0.9);
uniform float width = 0.028;

void vertex() {
	VERTEX += NORMAL * width;
}

void fragment() {
	ALBEDO = color.rgb;
	ALPHA = color.a;
}
