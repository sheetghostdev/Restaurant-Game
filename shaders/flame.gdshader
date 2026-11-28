shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

// A tongue of fire drawn on one upright quad that turns to face the camera
// (around the vertical only, so it stands on its stove). The shape comes
// from scrolling noise: no images. Colours run hotter than white so the glow
// picks the core up.

uniform float intensity : hint_range(0.0, 2.0) = 1.0;
uniform float seed = 0.0;
// 1 = lively; lowered when the player asked for less flashing.
uniform float flicker_speed = 1.0;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), u.x),
			mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), u.x), u.y);
}

void vertex() {
	// Face the camera around the vertical axis, keeping the node's scale.
	vec3 up = MODEL_MATRIX[1].xyz;
	vec3 right = normalize(cross(up, INV_VIEW_MATRIX[2].xyz)) * length(MODEL_MATRIX[0].xyz);
	vec3 fwd = normalize(cross(right, up)) * length(MODEL_MATRIX[2].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(vec4(right, 0.0), vec4(up, 0.0), vec4(fwd, 0.0), MODEL_MATRIX[3]);
}

void fragment() {
	vec2 p = vec2(UV.x - 0.5, 1.0 - UV.y);
	float t = TIME * flicker_speed + seed;
	float n1 = vnoise(vec2(p.x * 3.5 + seed, p.y * 2.6 - t * 2.4));
	float n2 = vnoise(vec2(p.x * 8.0 + 3.1, p.y * 5.5 - t * 4.1));
	float d = n1 * 0.65 + n2 * 0.35;
	float sway = (d - 0.5) * 0.32 * p.y + sin(t * 1.7 + p.y * 3.0) * 0.03 * p.y;
	float w = mix(0.4, 0.02, pow(clamp(p.y, 0.0, 1.0), 0.75)) * (0.75 + 0.55 * d);
	float x = abs(p.x - sway);
	float body = 1.0 - smoothstep(w * 0.55, w, x);
	body *= smoothstep(0.0, 0.06, p.y);
	body *= 1.0 - smoothstep(0.45 + 0.4 * d, 0.98, p.y);
	float core = (1.0 - smoothstep(w * 0.12, w * 0.6, x)) * (1.0 - smoothstep(0.05, 0.5 + 0.15 * d, p.y));
	vec3 col = mix(vec3(0.85, 0.16, 0.04), vec3(1.0, 0.5, 0.08), smoothstep(0.1, 0.8, body));
	col = mix(col, vec3(1.0, 0.9, 0.55), core);
	ALBEDO = col * (1.1 + 1.8 * core) * (0.6 + 0.4 * intensity);
	ALPHA = clamp(body * (0.75 + 0.25 * core), 0.0, 1.0) * clamp(intensity * 1.5, 0.0, 1.0);
}
