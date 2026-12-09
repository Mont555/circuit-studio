// Specular glint that sweeps across a glossy candy button (drawn additively on a
// ColorRect covering the button). Masked to the button's rounded corners.
shader_type canvas_item;
render_mode blend_add;

uniform vec2 rect_size = vec2(40.0, 30.0);
uniform float radius = 6.0;
uniform float progress = -1.0;  // 0..1 while sweeping; outside that range nothing shows
uniform float strength = 0.6;

void fragment() {
	vec2 p = UV * rect_size;
	vec2 q = abs(p - rect_size * 0.5) - rect_size * 0.5 + radius;
	float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
	float inside = clamp(-0.5 - d, 0.0, 1.0);
	float x = p.x + p.y * 0.7;
	float span = rect_size.x + rect_size.y * 0.7;
	float c = mix(-14.0, span + 14.0, progress);
	float band = exp(-pow((x - c) / 5.0, 2.0)) + 0.6 * exp(-pow((x - c - 10.0) / 1.6, 2.0));
	float visible = step(0.0, progress) * step(progress, 1.0);
	COLOR = vec4(vec3(1.0), band * inside * strength * visible);
}
