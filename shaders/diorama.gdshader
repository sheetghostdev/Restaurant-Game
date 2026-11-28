shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Shared material for nearly every model in the game.
// Vertex COLOR.rgb  = authored sRGB colour
// Vertex COLOR.a    = baked ambient occlusion (see MeshBuilder)
// UV.x              = what the surface is made of (MeshBuilder.Surf): wood,
//                     steel, tile... drawn here as procedural detail, no images
// UV.y              = grain axis in the mesh's own space (0 x, 1 y, 2 z),
//                     plus 10 for outdoor surfaces (they get wet in the rain)
// Meshes without UVs (people, most food) draw exactly as plain colour.
// Per-instance uniforms let cooking, spoilage and feedback recolour a mesh
// without breaking material sharing.

uniform float roughness_value : hint_range(0.0, 1.0) = 0.82;
uniform float specular_value : hint_range(0.0, 1.0) = 0.28;
uniform float rim_strength : hint_range(0.0, 1.0) = 0.06;
uniform float saturation : hint_range(0.0, 2.0) = 1.0;
// Surface detail, set from the quality preset (WorldLook): 0 plain colour,
// 1 the broad patterns only (Low), 2 everything (fine grain, speckle, wear).
uniform int detail_level = 2;
// 0..1: how wet outdoor surfaces are (the Morning Paper's rain).
uniform float wetness : hint_range(0.0, 1.0) = 0.0;
// 0..1: shadows of clouds drifting over the ground on a sunny day.
uniform float cloud_shadow : hint_range(0.0, 1.0) = 0.0;

instance uniform vec4 tint = vec4(1.0, 1.0, 1.0, 0.0);   // mix toward rgb by a
instance uniform vec3 mult = vec3(1.0, 1.0, 1.0);        // multiply (cooking)
instance uniform float flash = 0.0;                       // white feedback flash

varying vec3 v_pos;
varying vec3 v_nrm;
varying vec3 v_world;

vec3 to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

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
	v_pos = VERTEX;
	v_nrm = NORMAL;
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 col = mix(COLOR.rgb, tint.rgb, tint.a) * mult;
	float lum = dot(col, vec3(0.299, 0.587, 0.114));
	col = mix(vec3(lum), col, saturation);
	float rough = roughness_value;
	float spec = specular_value;
	int kind = int(UV.x + 0.5);
	if (kind > 0 && detail_level > 0) {
		int code = int(UV.y + 0.5);
		bool outside = code >= 10;
		int axis = code - (outside ? 10 : 0);
		vec3 n = normalize(v_nrm);
		vec3 an = abs(n);
		// The face's own 2D coordinates: (along the grain, across it).
		vec2 st;
		if (an.y >= an.x && an.y >= an.z) {
			st = axis == 2 ? v_pos.zx : v_pos.xz;
		} else if (an.x >= an.z) {
			st = axis == 1 ? v_pos.yz : v_pos.zy;
		} else {
			st = axis == 1 ? v_pos.yx : v_pos.xy;
		}
		// How big a pixel is here: fine patterns fade out before they shimmer.
		float px = length(fwidth(v_pos));
		float fine = detail_level > 1 ? 1.0 - smoothstep(0.004, 0.016, px) : 0.0;
		float broad = 1.0 - smoothstep(0.03, 0.12, px);
		float k = 1.0;
		if (kind == 1) {          // paint: soft mottling, worn top edges
			k += (vnoise(st * 2.3) - 0.5) * 0.05 * broad;
			k += (hash12(floor(st * 90.0)) - 0.5) * 0.035 * fine;
		} else if (kind == 2) {   // wood: grain lines, darker figure, plank tone
			float warp = vnoise(vec2(st.x * 1.7, st.y * 9.0)) * 2.4;
			float g = sin((st.y * 34.0 + warp) * 3.14159);
			float figure = vnoise(vec2(st.x * 0.8, st.y * 11.0));
			k += (g * 0.05 * (0.4 + 0.6 * fine) + (figure - 0.5) * 0.16) * broad;
			k += (vnoise(vec2(st.x * 3.0, st.y * 120.0)) - 0.5) * 0.08 * fine;
			rough = min(rough, 0.7);
		} else if (kind == 3) {   // glazed tile: faint clouding, glossy
			k += (vnoise(st * 6.0) - 0.5) * 0.06 * broad;
			k += (hash12(floor(st * 70.0)) - 0.5) * 0.03 * fine;
			rough = 0.32;
			spec = 0.55;
		} else if (kind == 4) {   // brushed steel: streaks along the grain
			float br = vnoise(vec2(st.x * 2.5, st.y * 160.0));
			k += (br - 0.5) * 0.12 * fine + (vnoise(st * 1.5) - 0.5) * 0.08 * broad;
			rough = 0.38;
			spec = 0.62;
		} else if (kind == 5) {   // fabric: a weave and soft folds
			float w = sin(st.x * 260.0) * sin(st.y * 260.0);
			k += w * 0.05 * fine + (vnoise(st * 4.0) - 0.5) * 0.1 * broad;
			rough = 0.95;
			spec = 0.12;
		} else if (kind == 6) {   // stone and concrete: speckle and blotches
			k += (hash12(floor(st * 60.0)) - 0.5) * 0.09 * fine;
			k += (vnoise(st * 1.6) - 0.5) * 0.12 * broad;
			rough = 0.9;
		} else if (kind == 7) {   // carpet: a soft pile
			k += (hash12(floor(st * 45.0)) - 0.5) * 0.08 * fine;
			k += (vnoise(st * 3.0) - 0.5) * 0.08 * broad;
			rough = 1.0;
			spec = 0.08;
		} else if (kind == 8) {   // grass: mown stripes, clumps, drier patches
			float patch = vnoise(st * 0.45) * 0.6 + vnoise(st * 1.7) * 0.4;
			col = mix(col, col * vec3(1.06, 1.04, 0.86), smoothstep(0.6, 0.9, patch) * 0.5 * broad);
			k += (patch - 0.5) * 0.18 * broad + (hash12(floor(st * 40.0)) - 0.5) * 0.1 * fine;
			k += (step(0.5, fract(st.x * 0.25)) - 0.5) * 0.08 * broad;
			rough = 0.95;
		} else if (kind == 9) {   // asphalt: aggregate and patched repairs
			k += (hash12(floor(st * 55.0)) - 0.5) * 0.16 * fine;
			k += (vnoise(st * 0.7) - 0.5) * 0.18 * broad;
			rough = 0.85;
		} else if (kind == 10) {  // brick: courses with mortar joints
			vec2 b = vec2(st.x / 0.24, st.y / 0.08);
			b.x += step(1.0, mod(floor(b.y), 2.0)) * 0.5;
			vec2 f = fract(b);
			float mortar = 1.0 - step(0.06, f.y) * step(0.03, f.x);
			k += (hash12(floor(b)) - 0.5) * 0.22 * broad;
			col = mix(col, vec3(0.78, 0.74, 0.68), mortar * 0.75 * broad);
			rough = 0.92;
		} else if (kind == 11) {  // ceramic: glossy
			rough = 0.22;
			spec = 0.6;
		} else if (kind == 12) {  // rubber and dark plastic: matt
			k += (vnoise(st * 8.0) - 0.5) * 0.06 * broad;
			rough = 0.96;
			spec = 0.15;
		} else if (kind == 13) {  // leaves: lighter and darker clumps
			k += (vnoise(v_pos.xz * 4.0 + v_pos.y * 3.0) - 0.5) * 0.3 * broad;
		}
		// Edges worn bright where hands and mops catch them: the chamfers on
		// top of boxes (painted, wooden and metal pieces).
		if ((kind == 1 || kind == 2 || kind == 4) && an.y > 0.3 && an.y < 0.95 && n.y > 0.0) {
			k += 0.1 * broad;
		}
		col *= k;
		// Clouds drifting over: big soft shadows sliding across the ground.
		if (outside && cloud_shadow > 0.0) {
			vec2 cp = v_world.xz * 0.035 + vec2(TIME * 0.018, TIME * 0.006);
			float cl = vnoise(cp) * 0.65 + vnoise(cp * 2.3 + 5.0) * 0.35;
			col *= 1.0 - 0.32 * cloud_shadow * smoothstep(0.42, 0.62, cl);
		}
		// Rain: outdoor surfaces darken and turn glossy, with puddles.
		if (outside && wetness > 0.0) {
			float puddle = smoothstep(0.58, 0.68, vnoise(v_pos.xz * 0.55)) * step(0.9, n.y);
			col *= mix(1.0, 0.6 - puddle * 0.12, wetness);
			rough = mix(rough, mix(0.22, 0.03, puddle), wetness);
			spec = mix(spec, 0.75, wetness);
		}
	}
	col = to_linear(clamp(col, 0.0, 1.0)) * COLOR.a;
	ALBEDO = col;
	ROUGHNESS = rough;
	SPECULAR = spec;
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	EMISSION = col * fres * rim_strength + vec3(flash) * 0.6;
}
