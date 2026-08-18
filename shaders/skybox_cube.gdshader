shader_type sky;

uniform sampler2D front_tex : source_color;
uniform sampler2D back_tex : source_color;
uniform sampler2D left_tex : source_color;
uniform sampler2D right_tex : source_color;
uniform sampler2D top_tex : source_color;
uniform sampler2D bottom_tex : source_color;

void sky() {
	vec3 dir = EYEDIR;
	vec3 absdir = abs(dir);
	vec2 uv;
	vec3 color;

	if (absdir.x >= absdir.y && absdir.x >= absdir.z) {
		if (dir.x > 0.0) {
			uv = vec2(-dir.z, -dir.y) / absdir.x;
			color = texture(right_tex, uv * 0.5 + 0.5).rgb;
		} else {
			uv = vec2(dir.z, -dir.y) / absdir.x;
			color = texture(left_tex, uv * 0.5 + 0.5).rgb;
		}
	} else if (absdir.y >= absdir.x && absdir.y >= absdir.z) {
		if (dir.y > 0.0) {
			uv = vec2(dir.x, dir.z) / absdir.y;
			color = texture(top_tex, uv * 0.5 + 0.5).rgb;
		} else {
			uv = vec2(dir.x, -dir.z) / absdir.y;
			color = texture(bottom_tex, uv * 0.5 + 0.5).rgb;
		}
	} else {
		if (dir.z > 0.0) {
			uv = vec2(dir.x, -dir.y) / absdir.z;
			color = texture(front_tex, uv * 0.5 + 0.5).rgb;
		} else {
			uv = vec2(-dir.x, -dir.y) / absdir.z;
			color = texture(back_tex, uv * 0.5 + 0.5).rgb;
		}
	}

	COLOR = color;
}
