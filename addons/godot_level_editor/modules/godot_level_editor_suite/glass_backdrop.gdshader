shader_type canvas_item;
render_mode unshaded;

void fragment() {
	vec2 uv = UV;
	vec3 color = vec3(0.935, 0.955, 0.982);
	float blue = exp(-dot((uv - vec2(0.84, 0.08)) * vec2(1.8, 2.4), (uv - vec2(0.84, 0.08)) * vec2(1.8, 2.4)) * 2.3);
	float violet = exp(-dot((uv - vec2(0.08, 0.75)) * vec2(2.6, 1.9), (uv - vec2(0.08, 0.75)) * vec2(2.6, 1.9)) * 2.0);
	float pearl = exp(-dot((uv - vec2(0.35, 0.12)) * vec2(2.0, 2.0), (uv - vec2(0.35, 0.12)) * vec2(2.0, 2.0)) * 3.0);
	color = mix(color, vec3(0.75, 0.87, 0.98), blue * 0.52);
	color = mix(color, vec3(0.85, 0.83, 0.96), violet * 0.34);
	color = mix(color, vec3(1.0), pearl * 0.62);
	COLOR = vec4(color, 1.0);
}
