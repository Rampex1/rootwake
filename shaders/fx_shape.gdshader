shader_type spatial;
// Soft shapes for card-effect particles and ground marks: a glow, a ring, a leaf, a petal, a droplet,
// a spark or a crack. Colour comes from the vertex / particle colour times `tint`; particles turn to
// face the camera (keeping their spin and size), ground marks lie flat.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

uniform int shape = 0;  // 0 glow, 1 ring, 2 leaf, 3 petal, 4 droplet, 5 spark, 6 crack
uniform bool billboard = true;
instance uniform vec4 tint : source_color = vec4(1.0);
instance uniform float fade = 1.0;

void vertex() {
	if (billboard) {
		float a = INSTANCE_CUSTOM.x;  // the particle's spin
		mat4 w = mat4(normalize(INV_VIEW_MATRIX[0]), normalize(INV_VIEW_MATRIX[1]), normalize(INV_VIEW_MATRIX[2]), MODEL_MATRIX[3]);
		w = w * mat4(vec4(cos(a), -sin(a), 0.0, 0.0), vec4(sin(a), cos(a), 0.0, 0.0), vec4(0.0, 0.0, 1.0, 0.0), vec4(0.0, 0.0, 0.0, 1.0));
		MODELVIEW_MATRIX = VIEW_MATRIX * w * mat4(vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
			vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0), vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0), vec4(0.0, 0.0, 0.0, 1.0));
		MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
	}
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float a = 0.0;
	vec3 col = COLOR.rgb * tint.rgb;
	if (shape == 0) {  // glow: a bright core in a soft halo
		a = pow(max(0.0, 1.0 - r), 2.2) + 0.6 * pow(max(0.0, 1.0 - r * 2.5), 2.0);
		col = mix(col, vec3(1.0), 0.5 * pow(max(0.0, 1.0 - r * 2.5), 2.0));
	} else if (shape == 1) {  // ring: a soft band with a faint inner wash
		a = smoothstep(0.55, 0.78, r) * (1.0 - smoothstep(0.82, 1.0, r)) + 0.12 * (1.0 - smoothstep(0.0, 0.8, r));
	} else if (shape == 2) {  // leaf: pointed ends, a lighter midrib, darker edges
		float w = 0.58 * (1.0 - p.y * p.y) * (1.0 - 0.25 * p.y);
		a = 1.0 - smoothstep(w - 0.07, w, abs(p.x));
		a *= 1.0 - smoothstep(0.92, 1.0, abs(p.y));
		col *= 0.78 + 0.22 * (1.0 - smoothstep(0.0, w, abs(p.x)));
		col = mix(col, col * 1.35, 1.0 - smoothstep(0.0, 0.05, abs(p.x)));
	} else if (shape == 3) {  // petal: a rounded teardrop, pale at its base
		float y = (p.y + 1.0) * 0.5;
		float w = 0.85 * sqrt(max(y, 0.0)) * (1.0 - y * 0.55);
		a = (1.0 - smoothstep(w - 0.08, w, abs(p.x))) * (1.0 - smoothstep(0.9, 1.0, y));
		col = mix(col, vec3(1.0), 0.35 * (1.0 - y));
	} else if (shape == 4) {  // droplet: a bead of water with a highlight
		a = 1.0 - smoothstep(0.5, 0.75, length(p * vec2(1.0, 0.8) + vec2(0.0, 0.1)));
		col = mix(col * 0.85, vec3(1.0), (1.0 - smoothstep(0.0, 0.22, length(p - vec2(-0.18, -0.25)))));
	} else if (shape == 5) {  // spark: a four-point star
		a = max(0.0, 1.0 - abs(p.x * p.y) * 30.0 - r * 0.9) + pow(max(0.0, 1.0 - r * 2.0), 3.0);
	} else {  // crack: a molten core in a dark fissure, ragged along its length
		float edge = 0.55 + 0.25 * sin(p.y * 23.0) * sin(p.y * 7.0 + 1.3);
		float x = abs(p.x) / edge;
		a = 1.0 - smoothstep(0.75, 1.0, x);
		a *= 1.0 - smoothstep(0.85, 1.0, abs(p.y));
		col = mix(vec3(0.12, 0.08, 0.06), col * 1.4, exp(-x * x * 9.0));
	}
	ALBEDO = col;
	ALPHA = clamp(a, 0.0, 1.0) * COLOR.a * tint.a * fade;
}
