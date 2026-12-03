shader_type canvas_item;

uniform vec4 outline_color : source_color;
uniform bool outline_enabled;
uniform float spin_angle = 0.0;
uniform vec4 uv_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform float spin_flip_x = 1.0;

// Texture must have 'Filter'-flag enabled!

void vertex() {
	if (spin_angle != 0.0) {
		vec2 frame_uv_center = uv_rect.xy + uv_rect.zw * 0.5;
		vec2 uv_offset = UV - frame_uv_center;
		float expand = 1.42;
		vec2 frame_px_size = uv_rect.zw / TEXTURE_PIXEL_SIZE;
		vec2 dir = uv_offset / max(uv_rect.zw, vec2(0.00001));
		dir.x *= spin_flip_x;
		VERTEX += dir * frame_px_size * (expand - 1.0);
		UV = frame_uv_center + uv_offset * expand;
	}
}

vec2 get_spun_uv(vec2 uv, vec2 px_size, vec4 rect, float angle) {
	vec2 frame_px_size = rect.zw / px_size;
	vec2 center = frame_px_size * 0.5;
	vec2 px = floor((uv - rect.xy) / px_size) + 0.5;
	vec2 rel = px - center;
	float c = cos(-angle);
	float s = sin(-angle);
	vec2 rot_px = vec2(rel.x * c - rel.y * s, rel.x * s + rel.y * c) + center;
	vec2 snapped_px = floor(rot_px) + 0.5;
	if (snapped_px.x < 0.0 || snapped_px.y < 0.0 || snapped_px.x >= frame_px_size.x || snapped_px.y >= frame_px_size.y) {
		return vec2(-1.0);
	}
	return rect.xy + snapped_px * px_size;
}

void fragment() {
	// Built-ins such as TEXTURE are only visible inside fragment(), so the
	// smoothing loop and textureGrad calls stay inline in fragment().
	if (spin_angle != 0.0) {
		vec2 px_size = TEXTURE_PIXEL_SIZE;
		vec2 base_uv = get_spun_uv(UV, px_size, uv_rect, spin_angle);
		vec4 sprite_color = base_uv.x < 0.0 ? vec4(0.0) : textureGrad(TEXTURE, base_uv, vec2(0.0), vec2(0.0));

		if (outline_enabled == true) {
			float alpha = -4.0 * sprite_color.a;
			vec2 u1 = get_spun_uv(UV + vec2(px_size.x, 0.0), px_size, uv_rect, spin_angle);
			vec2 u2 = get_spun_uv(UV + vec2(-px_size.x, 0.0), px_size, uv_rect, spin_angle);
			vec2 u3 = get_spun_uv(UV + vec2(0.0, px_size.y), px_size, uv_rect, spin_angle);
			vec2 u4 = get_spun_uv(UV + vec2(0.0, -px_size.y), px_size, uv_rect, spin_angle);
			alpha += u1.x < 0.0 ? 0.0 : textureGrad(TEXTURE, u1, vec2(0.0), vec2(0.0)).a;
			alpha += u2.x < 0.0 ? 0.0 : textureGrad(TEXTURE, u2, vec2(0.0), vec2(0.0)).a;
			alpha += u3.x < 0.0 ? 0.0 : textureGrad(TEXTURE, u3, vec2(0.0), vec2(0.0)).a;
			alpha += u4.x < 0.0 ? 0.0 : textureGrad(TEXTURE, u4, vec2(0.0), vec2(0.0)).a;

			vec4 final_color = mix(sprite_color, outline_color, clamp(alpha, 0.0, 1.0));
			sprite_color = vec4(final_color.rgb, clamp((abs(alpha) * outline_color.a) + sprite_color.a, 0.0, 1.0));
		}

		COLOR = sprite_color;
	} else {
	vec4 sprite_color;
	{
		vec2 uv = UV;
		vec2 pixel_size = TEXTURE_PIXEL_SIZE;
		vec2 ddx = dFdx(uv);
		vec2 ddy = dFdy(uv);
		vec2 lxy = sqrt(ddx * ddx + ddy * ddy);
		vec2 uv_pixels = uv / pixel_size;
		vec2 uv_pixels_floor = round(uv_pixels) - vec2(0.5f);
		vec2 uv_dxy_pixels = uv_pixels - uv_pixels_floor;
		uv_dxy_pixels = clamp((uv_dxy_pixels - vec2(0.5f)) * pixel_size / lxy + vec2(0.5f), 0.0f, 1.0f);
		uv = uv_pixels_floor * pixel_size;
		sprite_color = textureGrad(TEXTURE, uv + uv_dxy_pixels * pixel_size, ddx, ddy);
	}

	if (outline_enabled == true){
		float size_x = 1.0/float(textureSize(TEXTURE, 0).x);
		float size_y = 1.0/float(textureSize(TEXTURE, 0).y);
		float alpha = -4.0 * sprite_color.a;

		{
			vec2 uv = UV + vec2(size_x, 0);
			vec2 pixel_size = TEXTURE_PIXEL_SIZE;
			vec2 ddx = dFdx(uv);
			vec2 ddy = dFdy(uv);
			vec2 lxy = sqrt(ddx * ddx + ddy * ddy);
			vec2 uv_pixels = uv / pixel_size;
			vec2 uv_pixels_floor = round(uv_pixels) - vec2(0.5f);
			vec2 uv_dxy_pixels = uv_pixels - uv_pixels_floor;
			uv_dxy_pixels = clamp((uv_dxy_pixels - vec2(0.5f)) * pixel_size / lxy + vec2(0.5f), 0.0f, 1.0f);
			uv = uv_pixels_floor * pixel_size;
			alpha += textureGrad(TEXTURE, uv + uv_dxy_pixels * pixel_size, ddx, ddy).a;
		}

		{
			vec2 uv = UV + vec2(-size_x, 0);
			vec2 pixel_size = TEXTURE_PIXEL_SIZE;
			vec2 ddx = dFdx(uv);
			vec2 ddy = dFdy(uv);
			vec2 lxy = sqrt(ddx * ddx + ddy * ddy);
			vec2 uv_pixels = uv / pixel_size;
			vec2 uv_pixels_floor = round(uv_pixels) - vec2(0.5f);
			vec2 uv_dxy_pixels = uv_pixels - uv_pixels_floor;
			uv_dxy_pixels = clamp((uv_dxy_pixels - vec2(0.5f)) * pixel_size / lxy + vec2(0.5f), 0.0f, 1.0f);
			uv = uv_pixels_floor * pixel_size;
			alpha += textureGrad(TEXTURE, uv + uv_dxy_pixels * pixel_size, ddx, ddy).a;
		}

		{
			vec2 uv = UV + vec2(0, size_y);
			vec2 pixel_size = TEXTURE_PIXEL_SIZE;
			vec2 ddx = dFdx(uv);
			vec2 ddy = dFdy(uv);
			vec2 lxy = sqrt(ddx * ddx + ddy * ddy);
			vec2 uv_pixels = uv / pixel_size;
			vec2 uv_pixels_floor = round(uv_pixels) - vec2(0.5f);
			vec2 uv_dxy_pixels = uv_pixels - uv_pixels_floor;
			uv_dxy_pixels = clamp((uv_dxy_pixels - vec2(0.5f)) * pixel_size / lxy + vec2(0.5f), 0.0f, 1.0f);
			uv = uv_pixels_floor * pixel_size;
			alpha += textureGrad(TEXTURE, uv + uv_dxy_pixels * pixel_size, ddx, ddy).a;
		}

		{
			vec2 uv = UV + vec2(0, -size_y);
			vec2 pixel_size = TEXTURE_PIXEL_SIZE;
			vec2 ddx = dFdx(uv);
			vec2 ddy = dFdy(uv);
			vec2 lxy = sqrt(ddx * ddx + ddy * ddy);
			vec2 uv_pixels = uv / pixel_size;
			vec2 uv_pixels_floor = round(uv_pixels) - vec2(0.5f);
			vec2 uv_dxy_pixels = uv_pixels - uv_pixels_floor;
			uv_dxy_pixels = clamp((uv_dxy_pixels - vec2(0.5f)) * pixel_size / lxy + vec2(0.5f), 0.0f, 1.0f);
			uv = uv_pixels_floor * pixel_size;
			alpha += textureGrad(TEXTURE, uv + uv_dxy_pixels * pixel_size, ddx, ddy).a;
		}

		vec4 final_color = mix(sprite_color, outline_color , clamp(alpha, 0.0, 1.0));
		sprite_color = vec4(final_color.rgb, clamp((abs(alpha)*outline_color.a) + sprite_color.a , 0.0, 1.0));
	}
	COLOR = sprite_color;
	}
}
