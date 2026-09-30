// Oklab, shared by the sprite and post shaders.
// Same arithmetic as tools/color.py -- if one of them changes, both change,
// or the runtime stops agreeing with the bake and nobody can tell which is
// right by looking.

vec3 pf_srgb_to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

vec3 pf_linear_to_srgb(vec3 c) {
	return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), c));
}

vec3 pf_srgb_to_oklab(vec3 c) {
	vec3 lin = pf_srgb_to_linear(c);
	float l = dot(lin, vec3(0.4122214708, 0.5363325363, 0.0514459929));
	float m = dot(lin, vec3(0.2119034982, 0.6806995451, 0.1073969566));
	float s = dot(lin, vec3(0.0883024619, 0.2817188376, 0.6299787005));
	vec3 r = pow(max(vec3(l, m, s), vec3(0.0)), vec3(1.0 / 3.0));
	return vec3(
		dot(r, vec3(0.2104542553, 0.7936177850, -0.0040720468)),
		dot(r, vec3(1.9779984951, -2.4285922050, 0.4505937099)),
		dot(r, vec3(0.0259040371, 0.7827717662, -0.8086757660)));
}

vec3 pf_oklab_to_srgb(vec3 lab) {
	float l_ = lab.x + 0.3963377774 * lab.y + 0.2158037573 * lab.z;
	float m_ = lab.x - 0.1055613458 * lab.y - 0.0638541728 * lab.z;
	float s_ = lab.x - 0.0894841775 * lab.y - 1.2914855480 * lab.z;
	vec3 c = vec3(l_ * l_ * l_, m_ * m_ * m_, s_ * s_ * s_);
	return clamp(pf_linear_to_srgb(vec3(
		dot(c, vec3(4.0767416621, -3.3077115913, 0.2309699292)),
		dot(c, vec3(-1.2684380046, 2.6097574011, -0.3413193965)),
		dot(c, vec3(-0.0041960863, -0.7034186147, 1.7076147010)))), 0.0, 1.0);
}
