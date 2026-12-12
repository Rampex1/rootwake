shader_type spatial;
// Painted fog and dust: billboards (or a flat ground layer) of drifting noise wisps with soft edges,
// lighter on top, fading where they meet the ground. `speed` 0 holds them still (Reduced motion).
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

uniform bool billboard = true;
uniform float speed = 1.0;
uniform float soft = 0.5;  // how far (world units) the fog fades in from the ground behind it
uniform sampler2D noise : repeat_enable, filter_linear_mipmap;
uniform sampler2D depth_tex : hint_depth_texture, filter_linear_mipmap;
instance uniform vec4 tint : source_color = vec4(0.92, 0.94, 0.97, 1.0);
instance uniform float seed = 0.0;
instance uniform float fade = 1.0;

void vertex() {
	if (billboard) {
		MODELVIEW_MATRIX = VIEW_MATRIX * mat4(normalize(INV_VIEW_MATRIX[0]), normalize(INV_VIEW_MATRIX[1]),
			normalize(INV_VIEW_MATRIX[2]), MODEL_MATRIX[3]) * mat4(vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
			vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0), vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0), vec4(0.0, 0.0, 0.0, 1.0));
		MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
	}
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float edge = 1.0 - smoothstep(0.25, 1.0, length(p));
	float t = TIME * speed;
	vec2 s = vec2(seed * 0.37, seed * 0.61);
	float n1 = texture(noise, UV * 0.55 + s + vec2(t * 0.018, t * 0.011)).r;
	float n2 = texture(noise, UV * 1.25 - s * 1.7 + vec2(-t * 0.027, t * 0.019)).r;
	float n = n1 * 0.62 + n2 * 0.38;
	float wisps = smoothstep(0.32, 0.72, n * (0.55 + 0.45 * edge) + edge * 0.3) * edge;

	float depth = texture(depth_tex, SCREEN_UV).r;
	vec4 behind = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	behind.xyz /= behind.w;
	float near_ground = clamp((VERTEX.z - behind.z) / soft, 0.0, 1.0);

	ALBEDO = tint.rgb * (0.86 + 0.14 * n) * mix(0.92, 1.06, 1.0 - UV.y);
	ALPHA = clamp(wisps * near_ground * tint.a * fade, 0.0, 1.0);
}
