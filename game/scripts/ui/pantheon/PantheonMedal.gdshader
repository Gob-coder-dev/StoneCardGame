// Le logement et la pièce partagent exactement le même contour.
shader_type canvas_item;
render_mode unshaded;

uniform vec4 accent : source_color;
uniform vec4 secondary : source_color;
uniform bool earned = false;
uniform float glint = -1.0;

// Replie les six secteurs sur la face droite, puis arrondit ses extrémités.
float hexagon(vec2 p, float apothem, float radius) {
	vec2 q = abs(p);
	vec2 axis = vec2(-0.5, 0.8660254);
	q -= 2.0 * max(dot(axis, q), 0.0) * axis;
	float inner = apothem - radius;
	q = vec2(q.x - inner, max(abs(q.y) - 0.57735027 * inner, 0.0));
	return length(q) * sign(q.x) - radius;
}

float inside(float distance_to_edge, float aa) {
	return 1.0 - smoothstep(-aa, aa, distance_to_edge);
}

void fragment() {
	vec2 p = vec2(UV.x - 0.5, UV.y * 1.4 - 0.54);
	float aa = 0.65 * fwidth(p.x);
	float edge = hexagon(p, 0.414, 0.143);
	vec3 ink;
	float alpha;
	if (!earned) {
		// Feutre creusé : ombre portée en haut, lumière sur la lèvre inférieure.
		float light = smoothstep(-0.25, 0.27, p.y + p.x * 0.24);
		vec3 lip = mix(vec3(0.035, 0.027, 0.047), vec3(0.32, 0.29, 0.35), light);
		float depth = smoothstep(-0.114, 0.016, hexagon(p - vec2(0.012, 0.056), 0.414, 0.143));
		vec3 felt = vec3(0.089, 0.076, 0.106) * (1.0 - 0.72 * depth);
		ink = mix(lip, felt, inside(edge, aa));
		alpha = inside(edge - 0.026, aa);
	} else {
		// Deux pans symétriques, inclinés et découpés en V.
		vec2 q = vec2(abs(p.x), p.y);
		float u = dot(q, vec2(0.93, -0.368)) - 0.02;
		float v = dot(q, vec2(0.368, 0.93));
		float tail = max(abs(u) - 0.148, max(0.24 - v, v - 0.65 - abs(u) * 0.9));
		float cloth = inside(tail, aa);
		float shade = smoothstep(-0.024, 0.126, edge);
		vec3 silk = accent.rgb * (0.46 + 0.36 * shade + 0.1 * sign(u));
		silk *= 1.0 - 0.24 * smoothstep(0.115, 0.127, abs(u));

		// Argent poli légèrement teinté de la couleur secondaire du dieu.
		float d = p.x * 0.58 + p.y;
		float polish = 0.54 + 0.32 * cos(13.0 * d + 1.6) - 0.28 * d;
		vec3 silver = mix(vec3(0.52, 0.55, 0.62), vec3(1.0), polish);
		silver = mix(silver, secondary.rgb, 0.20);
		vec3 rim = silver * (1.0 - 0.24 * smoothstep(-0.027, 0.0, edge));
		vec3 band = accent.rgb * (1.0 - 0.22 * d);
		float center = hexagon(p, 0.170, 0.068);
		vec3 face = silver + 0.07 * cos(20.0 * d + 1.6);
		face = mix(face, vec3(1.0), 0.6 * (1.0 - smoothstep(0.0, 0.060, abs(d + 0.08))));
		face *= 1.0 - 0.23 * smoothstep(-0.030, 0.0, center);
		vec3 medal = mix(rim, band, inside(hexagon(p, 0.290, 0.088), aa));
		medal = mix(medal, face, inside(center, aa));
		medal += 0.46 * (1.0 - smoothstep(0.0, 0.17, abs(p.x + 0.43 * p.y - glint)));
		float shadow = inside(hexagon(p - vec2(0.0, 0.043), 0.422, 0.143), aa * 1.9);
		ink = mix(silk, vec3(0.02, 0.012, 0.03), 1.0 - cloth + 0.52 * cloth * shadow);
		ink = mix(ink, medal, inside(edge, aa));
		alpha = max(max(cloth, 0.67 * shadow), inside(edge, aa));
	}
	COLOR *= vec4(ink, alpha);
}
