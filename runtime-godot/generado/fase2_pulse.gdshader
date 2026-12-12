shader_type spatial;
uniform vec4 tint : source_color = vec4(0.2, 0.7, 1.0, 1.0);
uniform float glow_power = 1.5;
void fragment() {
    ALBEDO = tint.rgb;
    EMISSION = tint.rgb * glow_power;
}
