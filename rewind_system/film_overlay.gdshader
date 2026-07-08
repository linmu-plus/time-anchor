shader_type canvas_item;
render_mode unshaded, blend_mix;

uniform sampler2D screen_texture : hint_screen_texture, filter_linear_mipmap;
uniform float scanline_intensity : hint_range(0.0, 0.3) = 0.05;
uniform float snow_intensity : hint_range(0.0, 0.3) = 0.08;
uniform float scanline_count : hint_range(100.0, 1000.0) = 420.0;

float rand(vec2 co){
	return fract(sin(dot(co, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec4 color = texture(screen_texture, uv);

	// Subtle scanlines
	float scanline = sin(uv.y * scanline_count) * 0.5 + 0.5;
	color.rgb *= 1.0 - scanline_intensity * scanline;

	// Snow / static noise
	float snow = rand(uv + fract(TIME * 30.0));
	color.rgb += (snow - 0.5) * snow_intensity;

	COLOR = color;
}
