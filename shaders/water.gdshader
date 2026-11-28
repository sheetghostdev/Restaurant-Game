shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, specular_schlick_ggx;

// Puddles and spills: glossy, with slow ripples that catch the light (in
// world space, so a puddle needs no UVs).
uniform vec4 color : source_color = vec4(0.55, 0.75, 0.85, 0.75);

varying vec3 v_world;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float w = sin(v_world.x * 14.0 + TIME * 2.0) * sin(v_world.z * 12.0 - TIME * 1.7);
	float w2 = sin((v_world.x + v_world.z) * 23.0 - TIME * 2.6);
	ALBEDO = color.rgb * 0.85 + vec3(w * 0.03);
	ALPHA = color.a;
	ROUGHNESS = 0.05;
	SPECULAR = 0.85;
	METALLIC = 0.0;
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(w * 0.06 + w2 * 0.03, 0.0, w2 * 0.05, 0.0)).xyz);
	RIM = 0.35;
	RIM_TINT = 0.4;
}
