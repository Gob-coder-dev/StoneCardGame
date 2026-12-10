shader_type canvas_item;

uniform vec4 tint : source_color = vec4(0.46, 0.82, 0.86, 1.0);
uniform float timepoint : hint_range(0.0, 1.0) = 0.0;

float cloud(vec2 p) {
	return sin(p.x + sin(p.y * 1.7)) * cos(p.y - p.x * 0.9);
}

void fragment() {
	vec2 p = UV - vec2(0.5, 0.56);
	float edge = 1.0 - smoothstep(0.32, 0.52, length(p * vec2(1.0, 0.93)));
	float rise = smoothstep(0.04, 0.57, timepoint);
	float cooldown = 1.0 - smoothstep(0.73, 1.0, timepoint);
	float field = cloud(UV * vec2(12.0, 14.0) + vec2(timepoint * 7.0, -timepoint * 16.0));
	float haze = cloud(UV * 30.0 + vec2(4.0, timepoint * 6.0));
	float surface_y = mix(0.36, 0.16, rise) + field * 0.025;
	float liquid = smoothstep(surface_y - 0.03, surface_y + 0.07, UV.y);
	float line = exp(-abs(UV.y - surface_y) * 29.0) * rise;
	float glow = exp(-length(p * vec2(2.8, 2.3)) * 2.8);
	float volume = (0.18 + field * 0.055 + haze * 0.045) * liquid + line * 0.14;
	float alpha = edge * (liquid * (0.46 + field * 0.09) + glow * 0.12 + (volume + glow * 0.18) * rise * cooldown);
	COLOR = vec4(tint.rgb * (0.62 + glow + line * 0.4), alpha);
}
