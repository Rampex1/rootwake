shader_type canvas_item;
render_mode unshaded;
// The upper sky dissolves into the rendered ocean above the far coast.
uniform sampler2D board : hint_screen_texture, repeat_disable, filter_linear;
uniform float clock = 0.0;

float hash21(vec2 p) {
	vec3 q = fract(p.xyx * vec3(.1031,.1030,.0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.x+q.y)*q.z);
}
float noise2(vec2 p) {
	vec2 f = fract(p);
	f = f*f*(3.0-2.0*f);
	vec2 i = floor(p);
	return mix(mix(hash21(i),hash21(i+vec2(1,0)),f.x),
	           mix(hash21(i+vec2(0,1)),hash21(i+vec2(1)),f.x),f.y);
}
float cloud(vec2 p) {
	return noise2(p)*.56 + noise2(p*2.1)*.27 + noise2(p*4.3)*.12 + noise2(p*9.1)*.05;
}
void fragment() {
	vec2 uv = SCREEN_UV;
	float aspect = SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;
	vec2 p = (uv-vec2(.677,.167))*vec2(aspect,1.);
	float d = length(p);
	float t = clock*.013;
	vec3 rgb = texture(board,uv).rgb;
	// Cool shadows, honey-coloured highlights, distant salt haze.
	float luminance = dot(rgb, vec3(.2126,.7152,.0722));
	vec3 water = rgb*vec3(.86,.95,.96) + vec3(.005,.025,.04);
	water = mix(water,vec3(1.,.78,.46),.27*smoothstep(.51,.99,luminance));
	water *= 1.0 - .31*smoothstep(.67,1.,uv.y);
	vec3 color = water;
	if (uv.y < .42) {
		vec3 sky = mix(vec3(.095,.185,.29),vec3(.86,.46,.32),smoothstep(-.04,.25,uv.y));
		sky = mix(sky,vec3(1.,.803,.50),smoothstep(.09,.29,uv.y));
		float gold = exp(-d*3.6);
		sky += vec3(.85,.41,.12)*gold;
		float veil = cloud(vec2(p.x*3.4-t, p.y*18.0+t));
		sky = mix(sky, vec3(.22,.22,.34)+gold*vec3(.54,.24,.11), smoothstep(.43,.84,veil)*.78);
		sky += vec3(.55,.38,.15)*exp(-d*11.);
		sky = mix(sky, vec3(1.,.973,.79), 1.-smoothstep(.064,.0655,d));
		// Two headlands and a narrow glimmer of sea between them.
		float ridge = .271 + .043*exp(-abs(p.x)*6.) - .061*cloud(vec2(p.x*8.,3.));
		float near_ridge = .307 + .047*exp(-abs(p.x)*7.) - .073*cloud(vec2(p.x*12.,17.));
		sky = mix(sky, vec3(.38,.32,.39)+gold*vec3(.58,.3,.10), smoothstep(ridge,ridge+.003,uv.y)*.76);
		sky = mix(sky, vec3(.12,.24,.31)+gold*vec3(.64,.29,.13), smoothstep(near_ridge,near_ridge+.002,uv.y)*.83);
		color = mix(sky,water,smoothstep(.281,.394,uv.y));
	}
	float ripple = noise2(vec2(p.x*74.,uv.y*395.+clock*.8));
	color += vec3(1.,.67,.28)*exp(-abs(p.x)*16.)*smoothstep(.273,.31,uv.y)*(1.-smoothstep(.31,.46,uv.y))*(.17+.58*ripple);
	color += vec3(.27,.15,.04)*exp(-d*4.);
	float edge = smoothstep(.56,1.04,length((uv-.5)*vec2(1.34,1.6)));
	color *= 1.-edge*.47;
	float shade = 1.-smoothstep(.19,.57,uv.x);
	color = mix(color,vec3(.012,.061,.069)+vec3(.014,.043,.042)*uv.y,shade*.95);
	COLOR = vec4(color,1.);
}
