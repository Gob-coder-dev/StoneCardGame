shader_type canvas_item;

uniform vec4 essence : source_color = vec4(0.55, 0.85, 0.92, 1.0);
uniform float formation : hint_range(0.0, 1.0) = 0.0;
uniform float transparency : hint_range(0.0, 1.0) = 1.0;
uniform float phase = 0.0;
uniform float shear : hint_range(0.0, 1.0) = 0.0;
uniform bool molting = false;

float grain(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float tissue(vec2 p) {
	vec2 cell = floor(p);
	vec2 blend = fract(p);
	blend = blend * blend * (3.0 - 2.0 * blend);
	return mix(
		mix(grain(cell), grain(cell + vec2(1.0, 0.0)), blend.x),
		mix(grain(cell + vec2(0.0, 1.0)), grain(cell + vec2(1.0, 1.0)), blend.x),
		blend.y
	);
}

void fragment() {
	vec2 specimen_uv = UV;
	float edges = smoothstep(0.0, 0.10, UV.x) * (1.0 - smoothstep(0.90, 1.0, UV.x));
	specimen_uv.x += sin(UV.y * 28.0 - phase * 25.0) * 0.032 * shear * edges;
	vec4 art = texture(TEXTURE, specimen_uv);
	float cells = tissue(specimen_uv * vec2(8.0, 11.0));
	float fibers = tissue(specimen_uv * vec2(30.0, 16.0));
	float threshold = (molting ? UV.y : 1.0 - UV.y) * 0.53 + cells * 0.32 + fibers * 0.15;
	float front = mix(-0.15, 1.12, formation) - threshold;
	float developed = smoothstep(-0.06, 0.017, front);
	float rim = smoothstep(-0.10, -0.02, front) * (1.0 - smoothstep(-0.02, 0.08, front));
	vec3 silhouette = essence.rgb * (0.09 + cells * 0.14);
	vec3 lit_art = mix(silhouette, art.rgb, developed) + essence.rgb * rim * 0.55;
	float body = molting ? developed : mix(0.32, 1.0, developed);
	COLOR = vec4(lit_art, art.a * body * transparency);
}
