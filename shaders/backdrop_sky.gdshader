shader_type sky;

// The backdrop behind the diorama. Colours are driven by the lighting rig to
// follow the time of day and the weather. The gameplay camera looks down, so
// what shows is mostly the lower half: a haze the far ground fades into on
// Earth, and in orbit a field of stars with a faint nebula (no images: the
// stars are hashed from the view direction).
uniform vec3 top_color : source_color = vec3(0.93, 0.88, 0.78);
uniform vec3 horizon_color : source_color = vec3(0.98, 0.93, 0.84);
uniform vec3 bottom_color : source_color = vec3(0.55, 0.62, 0.60);
uniform float energy = 1.0;
// 0 none .. 1 a full starfield (space, or a clear night).
uniform float stars = 0.0;
uniform vec3 nebula_color : source_color = vec3(0.32, 0.2, 0.55);
uniform vec3 nebula_color_b : source_color = vec3(0.1, 0.35, 0.5);

float hash13(vec3 p3) {
	p3 = fract(p3 * 0.1031);
	p3 += dot(p3, p3.zyx + 31.32);
	return fract((p3.x + p3.y) * p3.z);
}

float noise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	vec3 u = f * f * (3.0 - 2.0 * f);
	float a = mix(mix(hash13(i), hash13(i + vec3(1, 0, 0)), u.x), mix(hash13(i + vec3(0, 1, 0)), hash13(i + vec3(1, 1, 0)), u.x), u.y);
	float b = mix(mix(hash13(i + vec3(0, 0, 1)), hash13(i + vec3(1, 0, 1)), u.x), mix(hash13(i + vec3(0, 1, 1)), hash13(i + vec3(1, 1, 1)), u.x), u.y);
	return mix(a, b, u.z);
}

void sky() {
	float y = EYEDIR.y;
	vec3 c = mix(horizon_color, top_color, smoothstep(0.0, 0.8, y));
	c = mix(c, bottom_color, smoothstep(0.0, -0.6, y));
	if (stars > 0.0 && !AT_CUBEMAP_PASS) {
		// Nebula: two soft clouds of colour.
		float n = noise3(EYEDIR * 2.2) * 0.6 + noise3(EYEDIR * 5.0 + 7.0) * 0.4;
		float m = noise3(EYEDIR * 1.6 + 19.0);
		c += nebula_color * smoothstep(0.5, 0.95, n) * 0.35 * stars;
		c += nebula_color_b * smoothstep(0.55, 0.9, m) * 0.25 * stars;
		// Stars: one chance per cell of a fine grid on the sphere of views.
		for (int k = 0; k < 2; k++) {
			float scale = k == 0 ? 160.0 : 380.0;
			vec3 d = EYEDIR * scale;
			vec3 cell = floor(d);
			float h = hash13(cell + float(k) * 13.1);
			vec3 f = fract(d) - 0.5;
			float r = length(f);
			float star = step(k == 0 ? 0.992 : 0.982, h) * smoothstep(0.32, 0.0, r);
			vec3 tintc = mix(vec3(0.75, 0.85, 1.0), vec3(1.0, 0.9, 0.75), fract(h * 37.0));
			c += tintc * star * stars * (k == 0 ? 1.6 : 0.8);
		}
	}
	COLOR = c * energy;
}
