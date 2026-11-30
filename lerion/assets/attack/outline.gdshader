shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never;
// Etapa 4.7.4 · luminous contour of a building the player can choose: a rim glow laid over the model as
// its material overlay (so it follows the model exactly, with no extra geometry), pulsing softly;
// `strength` is raised for the selected building.
uniform vec4 tint : source_color = vec4(1.0, 0.86, 0.28, 1.0);
uniform float pulse = 1.0;
uniform float strength = 1.0;

void fragment() {
	float rim = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 1.7);
	float glow = (0.2 + rim * 2.1) * (0.55 + 0.45 * pulse) * strength;
	ALBEDO = tint.rgb * glow;
	ALPHA = 1.0;
}
