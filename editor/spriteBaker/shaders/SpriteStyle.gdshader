shader_type canvas_item;
render_mode unshaded, blend_disabled;

uniform sampler2D source : filter_nearest, repeat_disable;
uniform int radius;
uniform vec4 ink : source_color;
uniform float threshold;

vec4 sample_source(ivec2 p, ivec2 extent) {
	if (any(lessThan(p, ivec2(0))) || any(greaterThanEqual(p, extent))) {
		return vec4(0.0);
	}
	vec4 value = texelFetch(source, p, 0);
	if (value.a <= 0.0 || value.a < threshold) {
		return vec4(0.0);
	}
	if (threshold >= 0.0) {
		value.a = 1.0;
	}
	return value;
}

float silhouette(ivec2 p, ivec2 extent) {
	float coverage = 0.0;
	for (int y = -radius; y <= radius; y++) {
		for (int x = -radius; x <= radius; x++) {
			if (x*x + y*y <= radius * (radius+1)) {
				coverage = max(coverage, sample_source(p + ivec2(x, y), extent).a);
			}
		}
	}
	return coverage;
}

void fragment() {
	ivec2 extent = textureSize(source, 0);
	ivec2 p = ivec2(floor(UV * vec2(extent)));
	vec4 base = sample_source(p, extent);
	if (radius > 0 && base.a < 1.0) {
		float behind = silhouette(p, extent) * ink.a * (1.0 - base.a);
		float alpha = base.a + behind;
		base.rgb = (base.rgb * base.a + ink.rgb * behind) / max(alpha, 0.00001);
		base.a = alpha;
	}
	COLOR = base;
}
