shader_type spatial;
// A growing tube: a root's bark or a vine's green skin, revealed from its base to `grow` (UV.x: 0 at
// the base, 1 at the tip) with a glowing tip while it grows; `fade` thins it away (dithered, so the
// tube stays opaque and draws its own sides in depth order).
render_mode cull_disabled;

uniform vec3 skin : source_color = vec3(0.36, 0.27, 0.19);
uniform vec3 vein : source_color = vec3(1.0, 0.82, 0.42);  // the sap's glow along the root
uniform float glow = 0.6;
uniform float grow = 0.0;
uniform float fade = 1.0;
uniform sampler2D noise : repeat_enable, filter_linear_mipmap;

void fragment() {
	if (UV.x > grow || fade < fract(sin(dot(FRAGCOORD.xy, vec2(12.9898, 78.233))) * 43758.5453)) {
		discard;
	}
	float bark = texture(noise, vec2(UV.x * 6.0, UV.y)).r;
	ALBEDO = skin * (0.75 + 0.5 * bark);
	float tip = 1.0 - smoothstep(0.0, 0.12, grow - UV.x);  // the growing tip glows
	EMISSION = vein * glow * (tip + 0.25 * smoothstep(0.6, 0.85, bark));
	ROUGHNESS = 0.85;
}
