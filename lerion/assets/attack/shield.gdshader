shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;
// Etapa 4.7.4 · the blue magic shield: a glowing shell (bright at the rim, faint bands) with a ripple
// that leaves the point where the hammer hit. `ripple` runs 0..1 after the hit; `cracks` 0..1 while it
// breaks up; `fade` is the overall opacity.
uniform vec4 tint : source_color = vec4(0.35, 0.72, 1.0, 1.0);
uniform vec3 hit_point = vec3(0.0);
uniform float ripple = 1.0;
uniform float fade = 1.0;
uniform float flash = 0.0;
varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float rim = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 2.2);
	float bands = 0.5 + 0.5 * sin(world_pos.y * 9.0 + TIME * 1.6);
	float d = distance(world_pos, hit_point);
	float wave = exp(-pow((d - ripple * 3.4) * 2.6, 2.0)) * (1.0 - ripple);
	float glow = 0.12 + rim * 0.9 + bands * 0.06 + wave * 1.4 + flash * 0.9;
	ALBEDO = tint.rgb * glow;
	ALPHA = clamp(glow, 0.0, 1.0) * fade;
}
