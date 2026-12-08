shader_type spatial;
// Terrain ground: blends the painted layers of the (warped) owner hex and its neighbors with the same
// weights as the mesh heights, then adds the rock and snow layers by relief and height, color variation, the hex grid and the
// hover/select tint. Grid and tint use the TRUE hex grid (what picking returns).
// CUSTOM0: xy = warped xz, z = rock weight, w = large-scale color variation.

global uniform ivec2 hover_hex;
global uniform ivec2 selected_hex;

uniform sampler2D layers_tex : filter_nearest;  // R8, one texel per hex at (q + 12, r + 12)
uniform sampler2DArray ground_tex : source_color, filter_linear_mipmap, repeat_enable;  // painted layers
uniform vec3 layer_color[12];                   // linear per-layer tint colors
uniform float tex_scale = 0.35;                 // texture repeats per world unit
uniform bool show_grid = true;

const ivec2 NB[6] = { ivec2(1, 0), ivec2(1, -1), ivec2(0, -1), ivec2(-1, 0), ivec2(-1, 1), ivec2(0, 1) };

varying vec3 wp;
varying vec4 c0;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	c0 = CUSTOM0;
}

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

vec2 hex_center(ivec2 h) {
	return vec2(1.7320508 * (float(h.x) + float(h.y) * 0.5), 1.5 * float(h.y));
}

int layer_of(ivec2 h) {
	if (any(greaterThan(abs(h), ivec2(12)))) return 0;  // outside the texture: seabed
	return int(texelFetch(layers_tex, h + ivec2(12), 0).r * 255.0 + 0.5);
}

void fragment() {
	vec2 p = c0.xy;
	ivec2 o = hex_round(p);
	vec2 uv = wp.xz * tex_scale;
	vec2 uv_dx = dFdx(uv);  // explicit gradients: sampling happens in divergent branches
	vec2 uv_dy = dFdy(uv);
	vec3 col = vec3(0.0);
	float ws = 0.0;
	for (int k = 0; k < 7; k++) {
		ivec2 h = k == 0 ? o : o + NB[k - 1];
		float a = 1.25 - distance(p, hex_center(h));
		if (a > 0.0) {
			float w = a * a * a;
			int l = layer_of(h);
			vec3 tint = layer_color[l] / max(dot(layer_color[l], vec3(0.3333)), 0.05);
			vec3 tex = textureGrad(ground_tex, vec3(uv, float(l)), uv_dx, uv_dy).rgb;
			col += tex * mix(vec3(1.0), tint, 0.25) * w;
			ws += w;
		}
	}
	col /= max(ws, 1e-4);
	float rock = clamp(c0.z, 0.0, 1.0);  // steep relief shows the rock layer
	if (rock > 0.0) col = mix(col, textureGrad(ground_tex, vec3(uv, 6.0), uv_dx, uv_dy).rgb, rock);
	col *= 1.0 + c0.w;
	float snow = smoothstep(1.05, 1.25, wp.y);
	if (snow > 0.0) col = mix(col, textureGrad(ground_tex, vec3(uv, 7.0), uv_dx, uv_dy).rgb, snow);

	// true grid: distance to the edge of the true hex
	ivec2 th = hex_round(wp.xz);
	vec2 d = abs(wp.xz - hex_center(th));
	float e = 0.8660254 - max(d.x, dot(d, vec2(0.5, 0.8660254)));
	float line = 1.0 - smoothstep(0.0, max(fwidth(e) * 1.2, 0.012), e);
	float land = smoothstep(0.0, 0.05, wp.y);
	if (show_grid) col *= 1.0 - 0.28 * line * land;
	if (th == selected_hex) col = mix(col, vec3(1.0, 0.72, 0.2), 0.35 + 0.4 * line);
	else if (th == hover_hex) col = mix(col, vec3(1.0), 0.22);

	ALBEDO = col;
	ROUGHNESS = 0.92;
}
