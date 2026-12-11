// A trading-card holo shine for the enlarged card's art: a soft rainbow band with a few sparkles
// sweeps diagonally across it. speed 0 (Reduced motion) holds the band still.
shader_type canvas_item;

uniform float speed = 0.22;     // sweeps per second
uniform float strength = 0.2;   // how bright the band is

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec4 c = COLOR;  // the texture times the node's modulate
	float d = (UV.x + UV.y) * 0.5;                                  // along the diagonal
	float t = speed > 0.0 ? fract(TIME * speed) : 0.55;
	float pos = mix(-0.5, 1.5, t);                                  // off the card part of the time
	float band = 1.0 - smoothstep(0.0, 0.2, abs(d - pos));
	vec3 rainbow = 0.5 + 0.5 * cos(6.2832 * (d * 2.0 + vec3(0.0, 0.33, 0.67)));
	vec2 cell = UV * vec2(48.0, 38.0);
	float h = hash(floor(cell));
	vec2 f = abs(fract(cell) - 0.5);                                // a soft four-point star in the cell
	float star = max(1.0 - smoothstep(0.0, 0.5, f.x * 6.0 + f.y), 1.0 - smoothstep(0.0, 0.5, f.y * 6.0 + f.x));
	float twinkle = speed > 0.0 ? 0.5 + 0.5 * sin(TIME * 5.0 + h * 40.0) : 0.7;
	float sparkle = step(0.988, h) * star * band * twinkle;
	c.rgb += (rainbow * band * strength + vec3(sparkle * 0.55)) * c.a;
	COLOR = c;
}
