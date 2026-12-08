shader_type spatial;
// River ribbon: opaque, ocean-colored, with ripples scrolling downstream (UV.y = distance downstream).
render_mode cull_disabled;

uniform vec3 water_color : source_color = vec3(0.18, 0.62, 0.66);  // the sea's shallow color
uniform vec3 deep_color : source_color = vec3(0.1, 0.42, 0.55);
uniform vec3 ripple_color : source_color = vec3(0.62, 0.86, 0.88);
uniform float speed = 0.6;

varying float world_y;

void vertex() {
	world_y = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
}

void fragment() {
	if (world_y < -0.005) discard;  // under the sea: the sea (and its shore foam) draws the mouth
	vec2 p = vec2(UV.x * 1.5, UV.y * 4.0 - TIME * speed);
	float ripple = sin(p.y * 6.0 + sin(p.x * 5.0 + p.y * 1.7) * 1.6) * 0.5 + 0.5;
	float center = 1.0 - abs(UV.x * 2.0 - 1.0);  // deeper toward the middle
	vec3 c = mix(water_color, deep_color, smoothstep(0.2, 0.9, center));
	ALBEDO = mix(c, ripple_color, smoothstep(0.75, 1.0, ripple) * 0.25);
	NORMAL = (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;  // flat water faces up whatever the winding
	ROUGHNESS = 0.12;
	SPECULAR = 0.6;
}
