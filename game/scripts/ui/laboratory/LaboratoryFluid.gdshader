shader_type canvas_item;

uniform vec4 tint : source_color = vec4(0.46, 0.82, 0.86, 1.0);
uniform bool cut_glass = false;
uniform float flow_time = 0.0;
uniform float pressure : hint_range(0.0, 1.0) = 0.0;
uniform float shock : hint_range(0.0, 1.0) = 0.0;
uniform float shock_strength : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	vec2 p = UV;
	float time = flow_time;
	vec2 offset = p - vec2(0.5);
	float wave_edge = (length(offset) - mix(0.12, 0.82, shock)) * 15.0;
	float pulse = exp(-wave_edge * wave_edge) * sin(shock * 3.14159265) * shock_strength;
	p -= offset * pulse * 0.19;
	float wave = sin(p.x * 13.0 - time * 2.6) * 0.58
		+ sin(p.x * 27.0 + time * 3.4) * 0.27
		+ sin(p.x * 48.0 - time * 4.1) * 0.15;
	float surface = 0.062 + wave * mix(0.009, 0.037, pressure);
	float depth = max(p.y - surface, 0.0);

	// Interference between two currents gives the back wall its moving caustics.
	vec2 current = p + vec2(
		sin(p.y * 19.0 + time * 1.5) * mix(0.022, 0.048, pressure),
		sin(p.x * 11.0 - time * 1.3) * 0.031
	);
	float streaks = sin(current.x * 34.0 + current.y * 12.0 - time * 2.4);
	float crossing = sin(current.x * 22.0 - current.y * 31.0 + time * 2.1);
	float caustics = pow(1.0 - abs(streaks + crossing) * 0.5, 6.0);
	float layers = sin(depth * 41.0 + sin(current.x * 9.0 + time) * 2.1
		+ time * 3.1) * 0.5 + 0.5;
	float eddies = pow(layers, 5.0) * (0.32 + crossing * 0.12);

	float wall = exp(-p.x * 13.0) + exp(-(1.0 - p.x) * 13.0);
	float bottom = smoothstep(0.67, 1.0, p.y);
	float meniscus = exp(-abs(p.y - surface) * 210.0);
	float bounce = exp(-abs(p.y - surface - 0.015 - wave * 0.004) * 95.0);
	float volume = smoothstep(surface - 0.003, surface + 0.008, p.y);
	float luminance = 0.33 + exp(-depth * 3.4) * 0.16 + bottom * 0.12
		+ wall * 0.10 + pulse * 0.23 + caustics * (0.12 + pressure * 0.11) + eddies * (0.12 + pressure * 0.13);
	vec3 liquid = tint.rgb * luminance + vec3(0.027, 0.031, 0.044);
	vec3 reflection = mix(tint.rgb, vec3(0.85, 0.94, 1.0), 0.50);
	// The liquid follows the fixed chamfer of the glass, even during the shockwave.
	vec2 glass_edge = min(UV, 1.0 - UV);
	float bevel = glass_edge.x / 0.12 + glass_edge.y / 0.082 - 1.0;
	float mask = cut_glass ? smoothstep(-fwidth(bevel), fwidth(bevel), bevel) : 1.0;
	float specular = exp(-abs(glass_edge.x - 0.024) * 145.0) * smoothstep(0.09, 0.25, glass_edge.y);
	COLOR = vec4(mix(liquid, reflection, meniscus * 0.68 + bounce * 0.18 + specular * 0.22),
		max(volume * 0.96, meniscus * 0.87) * mask);
}
