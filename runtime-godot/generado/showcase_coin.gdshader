shader_type spatial;
uniform float pulse = 2.0;
void fragment() { ALBEDO = vec3(1.0, 0.8, 0.1); EMISSION = ALBEDO * pulse; }
