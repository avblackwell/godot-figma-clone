// Applies an alpha or luminance mask exactly: the layers above a mask,
// drawn into `content`, keep as much of themselves as the mask layer, drawn
// into `mask_tex` at the same place, lets through. Both textures come from
// transparent viewports, so their colours are premultiplied by alpha.
shader_type canvas_item;
render_mode unshaded, blend_disabled;

uniform sampler2D content : filter_linear, repeat_disable;
uniform sampler2D mask_tex : filter_linear, repeat_disable;
uniform bool luminance = false;

void fragment() {
	vec4 c = texture(content, UV);
	vec4 m = texture(mask_tex, UV);
	// Premultiplied, so the luminance of the colour already carries alpha.
	float k = luminance ? dot(m.rgb, vec3(0.2126, 0.7152, 0.0722)) : m.a;
	COLOR = c.a > 0.0001 ? vec4(c.rgb / c.a, c.a * clamp(k, 0.0, 1.0)) : vec4(0.0);
}
