shader_type spatial;
// (2026-12-10) a hot, sooty barrel: material_overlay on a gun model (GunWear). The vertex stage is the
// world material's (the same PS1 jitter and z_clip), so the overlay lies exactly on the gun.
render_mode blend_mix, depth_draw_never, cull_back, diffuse_lambert, specular_schlick_ggx;

uniform float jitter = 1.0;
uniform vec2 snap_res = vec2(320.0, 180.0);
uniform float z_clip = 1.0;
uniform float heat = 0.0;                    // 0..1
uniform float soot = 0.0;                    // 0..1
uniform vec3 tip = vec3(0.0);                // the muzzle, world space
uniform vec3 axis = vec3(0.0, 0.0, -1.0);    // where the barrel points, world space
uniform float reach = 0.24;                  // how far back from the muzzle it shows
uniform vec3 glow_col : source_color = vec3(1.0, 0.32, 0.08);

varying vec3 w_pos;

void vertex() {
	Z_CLIP_SCALE = z_clip;
	w_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec4 clip = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(VERTEX, 1.0));
	if (jitter > 0.0 && clip.w > 0.0) {
		vec2 ndc = clip.xy / clip.w;
		vec2 res = snap_res / jitter;
		ndc = floor(ndc * res + 0.5) / res;
		clip.xy = ndc * clip.w;
	}
	POSITION = clip;
}

float h3(vec3 p) {
	return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
}

void fragment() {
	vec3 rel = w_pos - tip;
	float back = -dot(rel, axis);                       // metres behind the muzzle
	float side = length(rel + axis * back);             // off the barrel's line
	// only the barrel itself: near the line, not the sights above it or a magazine below
	float on_line = 1.0 - smoothstep(reach * 0.16 + 0.022, reach * 0.24 + 0.036, side);
	float near_mouth = 1.0 - smoothstep(0.0, reach, back);
	float grain = h3(floor(w_pos * 220.0));
	// soot: black at the mouth, thinning back along the barrel, patchy
	float sm = soot * on_line * smoothstep(-0.01, 0.005, back) * pow(1.0 - smoothstep(0.0, reach * 0.85, back), 1.2);
	sm = min(1.0, sm * 1.35) * (0.7 + 0.3 * grain);
	// heat: the glow sits a little back from the mouth (where the gas burns the bore), dull red to orange
	float hg = smoothstep(0.5, 1.0, heat) * on_line * near_mouth * smoothstep(-0.005, 0.02, back);
	vec3 gc = mix(glow_col * vec3(0.6, 0.35, 0.35), glow_col, smoothstep(0.75, 1.0, heat));
	// below glowing, a hot barrel only darkens and loses its shine (blued, burnt)
	float burn = smoothstep(0.25, 0.7, heat) * on_line * near_mouth * 0.45;
	float ring = soot * on_line * (1.0 - smoothstep(0.004, 0.02 + reach * 0.06, abs(back)));
	float a = clamp(max(max(max(sm * 0.95, ring), burn), hg), 0.0, 1.0);
	if (a < 0.003) {
		discard;
	}
	// soot on dark steel shows as a dull powdery grey-brown film (no shine), black only in a ring at the mouth
	vec3 film = mix(vec3(0.17, 0.15, 0.13), vec3(0.025, 0.022, 0.02), clamp(ring * 1.2 + grain * 0.25, 0.0, 1.0));
	ALBEDO = mix(film, vec3(0.08, 0.06, 0.07), burn * (1.0 - sm));
	ROUGHNESS = mix(0.55, 1.0, max(sm, burn));
	SPECULAR = mix(0.5, 0.05, sm);
	METALLIC = 0.2;
	EMISSION = gc * hg * (1.6 + 1.4 * heat) * (0.85 + 0.15 * sin(TIME * 7.0 + grain * 6.28));
	ALPHA = a;
}
