// (2026-12-10, Ari: "vlající prádlo a vlajky ve větru") cloth that moves with the mission's wind.
// mode 0 = laundry: hangs from the line at cloth_top (model space), swings out with the wind across the
//          sheet (model Z) and ripples along the line.
// mode 1 = flag: hoist along the pole; the rest shape is the cloth hanging from the pole (hang), the wind
//          swings it out sideways (side) and sends waves from the pole to the fly end. UV.x = from the pole
//          (0..1), UV.y = along the hoist. Purely visual: no collision, the same on every machine (TIME).
shader_type spatial;
render_mode diffuse_lambert, specular_disabled, cull_disabled;

uniform vec4 albedo : source_color = vec4(1.0);
uniform sampler2D flag_tex : source_color, filter_nearest, repeat_disable;
uniform bool use_flag = false;
uniform float mode = 0.0;
uniform float cloth_top = 1.76;
uniform float cloth_len = 1.15;
uniform vec3 hang = vec3(0.0, -0.819, -0.574);
uniform vec3 side = vec3(1.0, 0.0, 0.0);
uniform vec3 pole_axis = vec3(0.0, 0.574, -0.819);
uniform float fly_len = 1.5;
uniform vec2 wind_dir = vec2(1.0, 0.0);     // world XZ, unit (WeatherFx.wind)
global uniform float wind_strength;         // the mission's wind (also bends the trees)
uniform float wet = 0.0;                    // rain: heavier, darker cloth
uniform float jitter = 1.0;
uniform vec2 snap_res = vec2(320.0, 180.0);

void vertex() {
	float ws = clamp(wind_strength, 0.12, 3.0) * (1.0 - 0.35 * wet);
	vec3 o = NODE_POSITION_WORLD;
	float ph = o.x * 0.37 + o.z * 0.21;
	vec3 wl = (inverse(MODEL_MATRIX) * vec4(wind_dir.x, 0.0, wind_dir.y, 0.0)).xyz;
	wl = length(wl) > 0.001 ? normalize(wl) : vec3(1.0, 0.0, 0.0);
	float gust = 0.75 + 0.25 * sin(TIME * 0.9 + ph) * sin(TIME * 0.37 + ph * 1.7);
	if (mode < 0.5) {
		float d = VERTEX.y - cloth_top;                       // <0 under the line
		float h = clamp(-d / cloth_len, 0.0, 1.0);
		float push = dot(wl, vec3(0.0, 0.0, 1.0));
		float a = clamp(push * ws * 0.42 * gust, -0.85, 0.85) + 0.05 * sin(TIME * 1.3 + VERTEX.x * 1.1 + ph) * ws;
		// swing the hanging part about the line (rigid near the pegs)
		float y0 = VERTEX.y;
		VERTEX.y = cloth_top + d * cos(a * h);
		VERTEX.z -= d * sin(a * h);
		float wave = sin(VERTEX.x * 3.2 - TIME * (2.2 + ws) + ph) * 0.045 + sin(VERTEX.x * 7.3 + TIME * 4.1 + ph) * 0.014;
		VERTEX.z += wave * ws * gust * pow(h, 1.3);
		VERTEX.y += abs(wave) * ws * 0.25 * h;
		NORMAL = normalize(NORMAL + vec3(0.0, 0.0, wave * 2.0 * h));
	} else {
		float v = UV.x;
		float s = UV.y;
		vec3 pole_pt = VERTEX - hang * (v * fly_len);
		float push = dot(wl, side);
		float along = dot(wl, pole_axis);
		// a calm flag hangs; a breeze swings it out towards where the wind goes and it streams
		float out_a = clamp(push * ws * 0.9 * gust, -1.35, 1.35) + 0.1 * sin(TIME * 0.8 + ph) * min(ws, 1.0);
		vec3 dir = normalize(hang * cos(out_a) + side * sin(out_a) + pole_axis * along * 0.25 * min(ws, 1.5));
		vec3 n = normalize(cross(pole_axis, dir));
		float k = 0.05 + 0.07 * min(ws, 2.0);
		float wv = sin(v * 7.5 - TIME * (3.2 + 2.0 * ws) + s * 1.6 + ph);
		float wave = wv * k * v;
		// the free end droops a little under its own weight
		vec3 sag = vec3(0.0, -1.0, 0.0) * v * v * 0.12 * (1.2 - min(ws, 1.2));
		VERTEX = pole_pt + dir * (v * fly_len * (1.0 - 0.04 * abs(wv) * v)) + n * wave + sag;
		NORMAL = normalize(n - dir * cos(v * 7.5 - TIME * (3.2 + 2.0 * ws) + s * 1.6 + ph) * k * 7.5 * v);
	}
	vec4 clip = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(VERTEX, 1.0));
	if (jitter > 0.0 && clip.w > 0.0) {
		vec2 ndc = clip.xy / clip.w;
		vec2 res = snap_res / jitter;
		ndc = floor(ndc * res + 0.5) / res;
		clip.xy = ndc * clip.w;
	}
	POSITION = clip;
}

void fragment() {
	vec3 c = use_flag ? texture(flag_tex, UV).rgb : albedo.rgb;
	c *= mix(1.0, 0.72, clamp(wet, 0.0, 1.0));
	ALBEDO = c;
	ROUGHNESS = 1.0;
}
