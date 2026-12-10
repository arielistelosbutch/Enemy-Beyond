shader_type spatial;
// (2026-12-10) the thin smoke / steam off a hot barrel (GunWear BarrelWisp): a soft round puff, never a
// square - the edge fades out by the distance from the middle of the quad, broken up by a little noise.
render_mode blend_mix, unshaded, depth_draw_never, cull_disabled, shadows_disabled;

void vertex() {
	// face the camera, keep the particle's scale (as BILLBOARD_PARTICLES does)
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(
		vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
		vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0),
		vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
		vec4(0.0, 0.0, 0.0, 1.0));
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}

float n2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = fract(sin(dot(i, vec2(12.9898, 78.233))) * 43758.5453);
	float b = fract(sin(dot(i + vec2(1.0, 0.0), vec2(12.9898, 78.233))) * 43758.5453);
	float c = fract(sin(dot(i + vec2(0.0, 1.0), vec2(12.9898, 78.233))) * 43758.5453);
	float d = fract(sin(dot(i + vec2(1.0, 1.0), vec2(12.9898, 78.233))) * 43758.5453);
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void fragment() {
	vec2 d = UV * 2.0 - 1.0;
	float r = length(d);
	float soft = 1.0 - smoothstep(0.25, 1.0, r);
	float wob = 0.65 + 0.35 * n2(UV * 4.0 + vec2(TIME * 0.6, -TIME * 0.9));
	float a = COLOR.a * soft * soft * wob;
	if (a < 0.004) {
		discard;
	}
	ALBEDO = COLOR.rgb;
	ALPHA = a;
}
