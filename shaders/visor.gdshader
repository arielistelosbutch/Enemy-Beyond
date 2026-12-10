shader_type canvas_item;
// (2026-12-10) GfxFx "visor": rain drops and snowflakes on the eyes' view (only outdoors, more when you
// look up into it), and the mist at the edges after coming in from the cold (WeatherFx.lens_fog), which
// clears from the middle out. Each drop bends the picture behind it a little, has a dark rim and a
// glint. Only drawn while there is something to show (GfxFx hides the layer otherwise).

uniform sampler2D screen : hint_screen_texture, filter_linear_mipmap;
uniform vec4 drops[24];        // xy = centre (uv), z = radius (uv, height), w = strength 0..1
uniform float snowy[24];       // 1 = a snowflake (white, does not bend the picture)
uniform int count = 0;
uniform float fog = 0.0;       // 0..1
uniform float aspect = 1.7778;

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 off = vec2(0.0);
	float rim = 0.0;
	float glint = 0.0;
	float flake = 0.0;
	for (int i = 0; i < 24; i++) {
		if (i >= count) { break; }
		vec4 d = drops[i];
		vec2 v = (uv - d.xy) * vec2(aspect, 1.0);
		// a drop is a little longer than wide (it starts to run)
		v.y *= 0.82;
		float r = d.z;
		float q = length(v) / r;
		if (q >= 1.0) { continue; }
		if (snowy[i] > 0.5) {
			float s = (1.0 - smoothstep(0.35, 1.0, q)) * d.w;
			flake = max(flake, s * 0.85);
			continue;
		}
		float lens = sqrt(1.0 - q * q);
		// the picture behind it, upside down and squeezed (a drop is a tiny lens)
		off += -v / vec2(aspect, 1.0) * lens * 0.9 * d.w;
		rim = max(rim, smoothstep(0.72, 0.97, q) * (1.0 - smoothstep(0.97, 1.0, q)) * d.w);
		vec2 g = v / r - vec2(-0.32, -0.38);
		glint = max(glint, (1.0 - smoothstep(0.0, 0.22, length(g))) * d.w);
	}
	vec3 c;
	if (off != vec2(0.0)) {
		c = textureLod(screen, uv + off, 1.0).rgb;
	} else {
		c = texture(screen, uv).rgb;
	}
	c *= 1.0 - rim * 0.45;
	c += vec3(0.85, 0.9, 1.0) * glint * 0.5;
	c = mix(c, vec3(0.92, 0.94, 0.97), flake);
	if (fog > 0.01) {
		vec2 dd = (uv - 0.5) * vec2(aspect, 1.0);
		float rr = length(dd) / (0.5 * aspect);
		// the clear middle grows as the glass warms up
		float clear_r = clamp(1.15 - fog * 1.3, 0.0, 0.95);
		float m = smoothstep(clear_r, clear_r + 0.35, rr) * clamp(fog * 1.4, 0.0, 1.0);
		if (m > 0.003) {
			vec3 b = textureLod(screen, uv, 3.0).rgb;
			c = mix(c, mix(b, vec3(0.78, 0.8, 0.82), 0.45), m * 0.68);
		}
	}
	COLOR = vec4(c, 1.0);
}
