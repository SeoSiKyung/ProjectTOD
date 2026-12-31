shader_type spatial;
render_mode cull_disabled, specular_disabled;

uniform sampler2D albedo_map : source_color, hint_default_white;
uniform vec4 tint : source_color = vec4(1.0);
uniform vec2 uv_scale = vec2(1.0);
uniform vec2 uv_offset;
uniform bool vertex_color;
uniform bool two_sided;
uniform float alpha_cutoff;
uniform float steps;
uniform float bias;
uniform float shadow_floor;
uniform float highlight;

void fragment() {
	vec4 base = texture(albedo_map, UV * uv_scale + uv_offset) * tint;
	if (vertex_color) {
		base *= COLOR;
	}
	if ((!two_sided && !FRONT_FACING) || base.a < alpha_cutoff) {
		discard;
	}
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	ALBEDO = base.rgb;
}

void light() {
	float incidence = dot(NORMAL, LIGHT);
	float ramp = clamp(incidence + bias, 0.0, 1.0);
	float level = floor(ramp * (steps - 1.0) + 0.5) / (steps - 1.0);
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * mix(shadow_floor, 1.0, level) / PI;
	if (highlight > 0.0 && incidence > 0.0) {
		float shine = smoothstep(0.94, 0.99, dot(NORMAL, normalize(LIGHT + VIEW)));
		SPECULAR_LIGHT += LIGHT_COLOR * ATTENUATION * shine * highlight / PI;
	}
}
