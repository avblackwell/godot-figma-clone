// One pass of a layer effect. EffectsRenderer chains several of these, each
// in its own SubViewport. Values are written as they are (blending off), so
// a pass can carry data such as distances or premultiplied colours.
shader_type canvas_item;
render_mode unshaded, blend_disabled;

// 0 distance along `dir` to the nearest pixel inside the shape (spread > 0)
//   or outside it (spread < 0), divided by `range_px`
// 1 combine the row distances into a grown or shrunk shape (in alpha)
// 2 Gaussian blur along `dir` of the shape's alpha
// 3 Gaussian blur along `dir` of one minus the shape's alpha (inner shadow)
// 4 Gaussian blur along `dir` of the premultiplied colour
// 5 composite a drop shadow
// 6 composite an inner shadow
// 7 composite a layer blur
// 8 composite a background blur
uniform int mode = 2;
uniform sampler2D src : filter_linear, repeat_disable;
// The layer itself, for composite passes.
uniform sampler2D mask : filter_linear, repeat_disable;
uniform vec2 dir = vec2(1.0, 0.0);
uniform float sigma = 0.0;
uniform float spread = 0.0;
uniform float range_px = 1.0;
uniform vec2 shadow_offset = vec2(0.0);
uniform vec4 shadow_color : source_color = vec4(0.0, 0.0, 0.0, 0.25);
uniform bool show_behind = false;

float value_at(vec2 uv) {
	vec4 c = texture(src, uv);
	if (mode == 3) {
		return 1.0 - c.a;
	}
	return c.a;
}

void fragment() {
	vec2 px = 1.0 / vec2(textureSize(src, 0));
	if (mode == 0) {
		float r = range_px;
		int n = int(ceil(r));
		float best = r;
		for (int i = -n; i <= n; i++) {
			float a = texture(src, UV + dir * px * float(i)).a;
			bool hit = spread >= 0.0 ? a >= 0.5 : a < 0.5;
			if (hit) {
				best = min(best, abs(float(i)));
			}
		}
		COLOR = vec4(0.0, 0.0, 0.0, best / r);
	} else if (mode == 1) {
		float r = range_px;
		int n = int(ceil(r));
		float best = r;
		for (int i = -n; i <= n; i++) {
			float dh = texture(src, UV + dir * px * float(i)).a * r;
			best = min(best, length(vec2(dh, float(i))));
		}
		float s = abs(spread);
		float cover = spread >= 0.0 ? clamp(s - best + 1.0, 0.0, 1.0) : clamp(best - s, 0.0, 1.0);
		COLOR = vec4(0.0, 0.0, 0.0, cover);
	} else if (mode >= 2 && mode <= 4) {
		if (sigma < 0.05) {
			COLOR = mode == 4 ? texture(src, UV) : vec4(0.0, 0.0, 0.0, value_at(UV));
		} else {
			int n = int(ceil(sigma * 3.0));
			vec4 sum = vec4(0.0);
			float total = 0.0;
			for (int i = -n; i <= n; i++) {
				float w = exp(-float(i * i) / (2.0 * sigma * sigma));
				vec2 uv = UV + dir * px * float(i);
				if (mode == 4) {
					sum += texture(src, uv) * w;
				} else {
					sum.a += value_at(uv) * w;
				}
				total += w;
			}
			COLOR = sum / total;
		}
	} else {
		vec4 own = texture(mask, UV);
		if (mode == 5) {
			float a = texture(src, UV - shadow_offset).a * shadow_color.a;
			if (!show_behind) {
				a *= 1.0 - own.a;
			}
			COLOR = vec4(shadow_color.rgb, a);
		} else if (mode == 6) {
			float a = texture(src, UV - shadow_offset).a * shadow_color.a * own.a;
			COLOR = vec4(shadow_color.rgb, a);
		} else if (mode == 7) {
			vec4 p = texture(src, UV);
			COLOR = p.a > 0.0001 ? vec4(p.rgb / p.a, p.a) : vec4(0.0);
		} else {
			vec4 p = texture(src, UV);
			float cover = clamp(own.a * 50.0, 0.0, 1.0);
			COLOR = p.a > 0.0001 ? vec4(p.rgb / p.a, cover) : vec4(0.0);
		}
	}
}
