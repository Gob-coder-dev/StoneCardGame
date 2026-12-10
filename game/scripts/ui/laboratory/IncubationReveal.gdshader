shader_type canvas_item;

uniform vec4 essence : source_color = vec4(0.55, 0.85, 0.92, 1.0);
uniform float formation : hint_range(0.0, 1.0) = 0.0;
uniform float transparency : hint_range(0.0, 1.0) = 1.0;

float grain(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec4 art = texture(TEXTURE, UV);
	float noise = grain(floor(UV * vec2(86.0, 107.0)));
	float front = mix(-0.2, 1.2, formation) - (1.0 - UV.y + (noise - 0.5) * 0.25);
	float revealed = smoothstep(-0.07, 0.025, front);
	float rim = (1.0 - smoothstep(0.01, 0.13, abs(front))) * smoothstep(0.0, 0.12, formation);
	vec3 silhouette = essence.rgb * (0.13 + noise * 0.17);
	vec3 lit_art = mix(silhouette, art.rgb, revealed);
	COLOR = vec4(lit_art + essence.rgb * rim * 0.72, art.a * transparency);
}
