shader_type canvas_item;

// Retro CRT effect for Terminal: apply as material on a Terminal node or a
// TextureRect showing its viewport texture.

uniform float curvature : hint_range(0.0, 10.0) = 4.0;
uniform float scanline_intensity : hint_range(0.0, 1.0) = 0.25;
uniform float scanline_count : hint_range(50.0, 1080.0) = 240.0;
uniform float vignette_intensity : hint_range(0.0, 2.0) = 0.4;
uniform float aberration : hint_range(0.0, 5.0) = 1.0;

vec2 curve(vec2 uv) {
	uv = uv * 2.0 - 1.0;
	vec2 offset = abs(uv.yx) / curvature;
	uv = uv + uv * offset * offset;
	return uv * 0.5 + 0.5;
}

void fragment() {
	vec2 uv = curve(UV);
	vec2 px = aberration * TEXTURE_PIXEL_SIZE;
	float r = texture(TEXTURE, uv + vec2(px.x, 0.0)).r;
	vec2 ga = texture(TEXTURE, uv).ga;
	float b = texture(TEXTURE, uv - vec2(px.x, 0.0)).b;
	vec3 color = vec3(r, ga.x, b);

	float scanline = 1.0 - scanline_intensity * (0.5 + 0.5 * sin(uv.y * scanline_count * 6.2832));
	color *= scanline;

	vec2 v = uv * (1.0 - uv);
	color *= pow(v.x * v.y * 15.0, vignette_intensity);

	float mask = step(0.0, uv.x) * step(uv.x, 1.0) * step(0.0, uv.y) * step(uv.y, 1.0);
	COLOR = vec4(color * mask, ga.y);
}
