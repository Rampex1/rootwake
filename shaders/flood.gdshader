shader_type spatial;
// Flood water lying on the land: muddy shallows with ripples and glints, foam along the flood's edge
// (vertex alpha: 0 at the edge, 1 inside) and on crests. `fill` (instance) rises it from the
// centre out (UV2.x: 0 at the centre, 1 at the far edge) and drains it back; `speed` 0 holds it still.
render_mode blend_mix, depth_draw_never, cull_disabled, specular_schlick_ggx;

uniform vec3 shallow : source_color = vec3(0.18, 0.62, 0.66);  // the river's colours
uniform vec3 deep : source_color = vec3(0.1, 0.42, 0.55);
uniform vec3 muddy : source_color = vec3(0.45, 0.45, 0.32);  // silt stirred up, in patches
uniform vec3 foam_color : source_color = vec3(0.93, 0.96, 0.97);
uniform float speed = 1.0;
uniform sampler2D noise : repeat_enable, filter_linear_mipmap;
uniform sampler2D ripples : hint_normal, repeat_enable, filter_linear_mipmap;
instance uniform float fill = 1.0;

varying float edge;
varying float wet;
varying vec3 world;

void vertex() {
	edge = COLOR.a;
	wet = clamp(fill * 1.7 - UV2.x * 0.7, 0.0, 1.0);
	VERTEX.y -= (1.0 - wet) * 0.08;
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float t = TIME * speed;
	vec2 uv = world.xz;
	float n = texture(noise, uv * 0.22 + vec2(t * 0.012, -t * 0.009)).r;
	vec3 n1 = texture(ripples, uv * 0.45 + vec2(t * 0.035, t * 0.021)).rgb;
	vec3 n2 = texture(ripples, uv * 0.7 - vec2(t * 0.027, -t * 0.033)).rgb;
	NORMAL = (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;  // flat water faces up whatever the winding
	NORMAL_MAP = normalize(n1 + n2 - 1.0) * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 0.9;

	float shore = edge + (n - 0.5) * 0.5;  // a ragged shoreline, not the hexes' straight edges
	float rim = smoothstep(0.02, 0.12, shore) * (1.0 - smoothstep(0.12, 0.32, shore));  // foam along it
	float crest = smoothstep(0.74, 0.84, n) * 0.18;
	float foam = clamp(rim * (0.6 + 0.4 * sin(t * 2.2 + uv.x * 4.0 + uv.y * 3.0)) + crest, 0.0, 1.0);
	vec3 water = mix(mix(shallow, deep, smoothstep(0.3, 0.9, edge)), muddy, smoothstep(0.55, 0.75, n) * 0.35);
	ALBEDO = mix(water, foam_color, foam * 0.7);
	ROUGHNESS = mix(0.12, 0.5, foam);
	SPECULAR = 0.6;
	ALPHA = clamp(smoothstep(0.06, 0.3, shore) * 0.85 + foam * 0.45, 0.0, 0.92) * smoothstep(0.0, 0.06, shore) * wet;
}
