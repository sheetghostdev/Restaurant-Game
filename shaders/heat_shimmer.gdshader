shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

// Hot air over the street in a heatwave: what lies behind wobbles a little,
// in slow rising ripples, with a faint warm haze.

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float strength = 0.0035;

void fragment() {
	vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float t = TIME;
	vec2 off = vec2(sin(wp.z * 7.0 - t * 3.1 + sin(wp.x * 1.3) * 2.0), sin(wp.x * 6.0 + t * 2.3)) * strength;
	vec3 behind = texture(screen_tex, SCREEN_UV + off).rgb;
	ALBEDO = mix(behind, vec3(1.0, 0.93, 0.8), 0.05);
	ALPHA = 1.0;
}
