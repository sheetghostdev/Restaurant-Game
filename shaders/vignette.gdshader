shader_type canvas_item;

// The edges of the screen fall away into the dark (a train tunnel). The
// node's colour sets the tint and, in its alpha, how strong it is.

void fragment() {
	vec2 d = (UV - vec2(0.5)) * vec2(1.25, 1.0);
	float v = smoothstep(0.28, 0.78, length(d));
	COLOR = vec4(COLOR.rgb, COLOR.a * v * 1.6);
}
