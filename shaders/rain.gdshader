shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

// A falling raindrop streak (one particle): faces the camera, fades at both
// ends, and is not drawn over the rooms (they have roofs, as far as the rain
// is concerned, even though the diorama cuts them away).

uniform vec4 color : source_color = vec4(0.82, 0.88, 0.95, 0.42);
// Up to 24 room rectangles (x, z, end x, end z) kept dry.
uniform vec4 dry[24];
uniform int dry_count = 0;

varying vec3 v_center;

void vertex() {
	v_center = MODEL_MATRIX[3].xyz;
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * length(MODEL_MATRIX[0].xyz), INV_VIEW_MATRIX[1] * length(MODEL_MATRIX[1].xyz), INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}

void fragment() {
	for (int i = 0; i < dry_count; i++) {
		vec4 r = dry[i];
		if (v_center.x > r.x && v_center.x < r.z && v_center.z > r.y && v_center.z < r.w) {
			discard;
		}
	}
	float along = 1.0 - abs(UV.y - 0.5) * 2.0;
	float across = 1.0 - abs(UV.x - 0.5) * 2.0;
	ALBEDO = color.rgb;
	ALPHA = color.a * smoothstep(0.0, 0.6, along) * smoothstep(0.0, 0.5, across);
}
