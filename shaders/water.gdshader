shader_type spatial;
render_mode blend_mix, cull_back;

uniform vec3 shallow_color : source_color = vec3(0.18, 0.62, 0.66);
uniform vec3 deep_color : source_color = vec3(0.03, 0.18, 0.36);
uniform vec3 foam_color : source_color = vec3(0.96, 0.98, 1.0);
uniform float depth_fade = 1.4;
uniform float foam_width = 0.22;
uniform sampler2D depth_tex : hint_depth_texture, filter_linear_mipmap;

global uniform ivec2 hover_hex;     // set by board_view; tints ocean hexes under the cursor
global uniform ivec2 selected_hex;

varying vec3 world_pos;

ivec2 hex_round(vec2 p) {
	float q = 0.57735027 * p.x - p.y / 3.0;
	float r = 2.0 / 3.0 * p.y;
	vec3 cube = vec3(q, r, -q - r);
	vec3 rc = round(cube);
	vec3 df = abs(rc - cube);
	if (df.x > df.y && df.x > df.z) rc.x = -rc.y - rc.z;
	else if (df.y > df.z) rc.y = -rc.x - rc.z;
	return ivec2(rc.xy);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX.y += sin(world_pos.x * 0.7 + TIME * 1.1) * 0.025 + cos(world_pos.z * 0.6 + TIME * 0.9) * 0.025;
}

void fragment() {
	// How much water lies between this surface and whatever is behind it.
	float depth = texture(depth_tex, SCREEN_UV).r;
	vec4 behind = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	behind.xyz /= behind.w;
	float water_depth = max(VERTEX.z - behind.z, 0.0);

	float t = clamp(water_depth / depth_fade, 0.0, 1.0);
	float foam = 1.0 - smoothstep(0.0, foam_width, water_depth);
	foam *= 0.75 + 0.25 * sin(TIME * 2.0 + world_pos.x * 3.0 + world_pos.z * 2.0);

	ALBEDO = mix(mix(shallow_color, deep_color, t), foam_color, foam);
	ivec2 h = hex_round(world_pos.xz);
	if (h == selected_hex) ALBEDO = mix(ALBEDO, vec3(1.0, 0.72, 0.2), 0.3);
	else if (h == hover_hex) ALBEDO = mix(ALBEDO, vec3(1.0), 0.18);
	ALPHA = clamp(mix(0.8, 0.97, t) + foam, 0.0, 1.0);
	ROUGHNESS = 0.1;
	SPECULAR = 0.6;
}
