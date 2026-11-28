shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// The countryside around the train, drawn on one big ground plane: a
// patchwork of fields (pasture, wheat, ploughed earth, rows of crops) with
// hedgerows between them and a few copses. It slides past by `scroll`
// metres (TrainLine's own scroll), so it rushes by between stations and
// slows to a stop at the platform. No images: hashed noise only.

uniform float scroll = 0.0;
uniform float detail = 1.0;
uniform float darkness = 0.0;

varying vec3 v_world;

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

vec3 to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = v_world.xz + vec2(scroll, 0.0);
	vec2 warp = vec2(vnoise(p * 0.035), vnoise(p * 0.035 + 17.0)) - 0.5;
	vec2 q = p / vec2(16.0, 10.0) + warp * 0.7;
	vec2 cell = floor(q);
	vec2 f = fract(q);
	float h = hash12(cell);
	vec3 col;
	if (h < 0.34) {
		col = vec3(0.50, 0.70, 0.36);           // pasture
	} else if (h < 0.55) {
		col = vec3(0.86, 0.74, 0.42);           // wheat
	} else if (h < 0.7) {
		col = vec3(0.56, 0.43, 0.30);           // ploughed
	} else if (h < 0.86) {
		col = vec3(0.42, 0.62, 0.30);           // crops in rows
	} else {
		col = vec3(0.62, 0.76, 0.42);           // meadow
	}
	col *= 0.92 + 0.16 * hash12(cell + 3.0);
	float px = length(fwidth(v_world.xz));
	float fine = (1.0 - smoothstep(0.03, 0.09, px)) * detail;
	// Furrows and crop rows run one way per field.
	if (h >= 0.55 && h < 0.86) {
		float ang = hash12(cell + 9.0) * 3.14159;
		vec2 dir = vec2(cos(ang), sin(ang));
		float rows = sin(dot(p, dir) * 5.0);
		col *= 1.0 + rows * 0.08 * fine;
	}
	col *= 0.94 + 0.12 * vnoise(p * 0.6);
	// Hedgerows on the field edges, with copses here and there.
	float e = min(min(f.x, 1.0 - f.x) * 16.0, min(f.y, 1.0 - f.y) * 10.0);
	float hedge = 1.0 - smoothstep(0.35, 0.9, e + (vnoise(p * 0.8) - 0.5) * 0.6);
	float copse = smoothstep(0.72, 0.8, vnoise(p * 0.09 + 41.0));
	vec3 green = vec3(0.24, 0.42, 0.2) * (0.85 + 0.3 * vnoise(p * 1.7));
	col = mix(col, green, max(hedge, copse) * 0.92);
	col *= 1.0 - 0.9 * darkness;
	ALBEDO = to_linear(clamp(col, 0.0, 1.0));
	ROUGHNESS = 0.95;
	SPECULAR = 0.15;
}
