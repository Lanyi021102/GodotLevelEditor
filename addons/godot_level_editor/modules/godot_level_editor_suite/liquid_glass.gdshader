shader_type canvas_item;
render_mode unshaded;

uniform sampler2D backdrop : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform vec2 surface_size = vec2(100.0);
uniform vec4 corners = vec4(12.0);
uniform vec4 tint : source_color = vec4(1.0, 1.0, 1.0, 0.6);
varying vec2 surface_position;

void vertex() {
	surface_position = VERTEX;
}

void fragment() {
	vec2 half_size = max(surface_size * 0.5, vec2(0.5));
	vec2 p = surface_position - half_size;
	float radius = p.y < 0.0 ? (p.x < 0.0 ? corners.x : corners.y) : (p.x < 0.0 ? corners.w : corners.z);
	radius = clamp(radius, 0.0, min(half_size.x, half_size.y));
	vec2 q = abs(p) - half_size + radius;
	float distance = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - radius;
	float aa = max(fwidth(distance), 0.5);
	float mask = 1.0 - smoothstep(-aa, aa, distance);
	vec2 uv = surface_position / max(surface_size, vec2(1.0));
	vec2 normal = normalize(p / max(half_size, vec2(1.0)) + vec2(0.0001));
	float rim = exp(-abs(distance) / 3.2);
	// A single screen capture is shared by these surfaces. Only the background
	// is sampled: labels, icons and graph ports are drawn afterwards, unfiltered.
	vec2 sample_uv = SCREEN_UV - normal * rim * SCREEN_PIXEL_SIZE * 2.8;
	vec3 soft = textureLod(backdrop, sample_uv, 2.4).rgb;
	vec3 clear = textureLod(backdrop, sample_uv, 0.0).rgb;
	vec3 glass = mix(clear, soft, 0.82);
	glass = mix(glass, tint.rgb, tint.a);
	float top_light = pow(1.0 - clamp(uv.y, 0.0, 1.0), 3.0);
	float reflection = exp(-pow((uv.x + uv.y * 0.38 - 0.22) * 4.0, 2.0));
	glass = mix(glass, vec3(1.0), top_light * 0.14 + reflection * 0.045);
	float fresnel = rim * (0.12 + 0.36 * max(dot(normal, normalize(vec2(-0.45, -0.9))), 0.0));
	glass = mix(glass, vec3(1.0), fresnel);
	glass -= vec3(0.10, 0.075, 0.035) * rim * max(normal.y, 0.0) * 0.12;
	COLOR = vec4(glass, mask);
}
