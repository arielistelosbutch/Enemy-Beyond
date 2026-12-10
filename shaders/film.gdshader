shader_type canvas_item;
// (2026-12-09) GfxFx "film": a fine grain, a tone of the place (sodium town at night, cold snow,
// red Mars), a soft vignette, and when sprinting the edges of the picture smear outward.
// Kept light: one screen read in the middle, five taps only at the edges while sprinting.

uniform sampler2D screen : hint_screen_texture, filter_linear_mipmap;
uniform vec4 tint : source_color = vec4(1.0);
uniform float grain = 0.028;
uniform float vignette = 0.32;
uniform float edge_blur = 0.0;     // 0..1, the GfxFx sprint smoothing

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 d = uv - 0.5;
	float r2 = dot(d, d);
	vec3 c = texture(screen, uv).rgb;
	if (edge_blur > 0.01) {
		// radial smear, nothing in the middle third, strongest in the corners
		float k = smoothstep(0.04, 0.22, r2) * edge_blur;
		if (k > 0.002) {
			vec3 acc = c;
			for (int i = 1; i <= 4; i++) {
				float s = float(i) * 0.0085 * k;
				acc += textureLod(screen, uv - d * s * 2.0, 1.0).rgb;
			}
			c = mix(c, acc / 5.0, min(k * 1.6, 1.0));
		}
	}
	c *= tint.rgb;
	float lum = dot(c, vec3(0.3, 0.59, 0.11));
	float n = hash(FRAGCOORD.xy + fract(TIME * 7.13) * 113.0) - 0.5;
	c += n * grain * (1.1 - lum);
	c *= 1.0 - r2 * vignette * (1.6 + edge_blur * 0.8);
	COLOR = vec4(clamp(c, 0.0, 1.0), 1.0);
}
