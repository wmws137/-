extends RefCounted
## A fixed interior is sampled through successively revealed faces. All assets use the same seed.
const CUTS := 4

static func material_seed(details: Dictionary, id: int) -> int:
	return int(details.get("seed", hash(id) & 0x7fffffff))

static func features(seed_value: int, uv: Vector2) -> Vector3:
	var curl := sin(uv.x * 2.6 + float(seed_value % 71) * 0.11) * 0.12
	var band := absf(uv.y - uv.x * 0.29 - curl + float(seed_value % 23 - 11) * 0.035)
	var crack := absf(uv.x + 0.36 * uv.y + 0.057 * sin(uv.y * 7.0) - float(seed_value % 43 - 20) * 0.043)
	var haze_center := Vector2(float(seed_value % 29 - 14) / 17.0, float(seed_value % 37 - 18) / 19.0)
	return Vector3(1.0-smoothstep(0.12,0.24,band), 1.0-smoothstep(0.006,0.045,crack), 1.0-smoothstep(0.05,0.46,uv.distance_to(haze_center)))

static func score(seed_value: int, stage: int, base: int) -> int:
	var sample := [Vector2(-0.41,-0.37),Vector2(0.22,-0.36),Vector2(0.45,0.28),Vector2(0.02,0.15)]
	var evidence := 0.0
	for y in 7:
		for x in 7:
			var f := features(seed_value, sample[stage-1] + Vector2(x-3,y-3)*0.085)
			evidence += 1.3*f.x - 2.0*f.y - 1.6*f.z
	var factor := 1.0 + stage*0.12 + evidence / 49.0
	return maxi(1, roundi(base*factor))

# Shade a stepped octagonal cut using a continuous field of inclusions beneath the facets.
static func portrait(details: Dictionary, id: int, raking_light: bool = false) -> Texture2D:
	var image := Image.create_empty(96, 96, false, Image.FORMAT_RGBA8)
	var seed_value := material_seed(details, id)
	var stage := clampi(int(details.get("stage", 0)), 0, CUTS)
	var hue := 0.392 + float(seed_value % 30) * 0.0024
	var gleam := Color.from_hsv(hue - 0.008, 0.18, 0.99)
	var clear := Color.from_hsv(hue, 0.69, 0.81)
	var deep := Color.from_hsv(hue + 0.033, 0.85, 0.27)
	for y in image.get_height():
		for x in image.get_width():
			var p := (Vector2(x + 0.5, y + 0.5) - Vector2(48, 48)) / Vector2(39, 41)
			var n := p.abs()
			var radius := maxf(n.x, maxf(n.y, (n.x + n.y) * 0.705))
			var section := (0 if p.x < 0 else 1) + (2 if p.y >= 0 else 0)
			var exposed := section < stage
			var boundary := 1.0 if exposed else 1.045 + 0.048 * sin(p.angle()*5.0 + seed_value%17) + 0.028 * sin(p.angle()*9.0)
			if radius > boundary:
				continue
			var f := features(seed_value, p)
			var tone: Color
			if exposed:
				var angle := p.angle() + PI / 8.0
				var side := floori(angle / (PI / 4.0))
				var side_t := fposmod(angle, PI / 4.0) / (PI / 4.0)
				var tier := clampf((radius - 0.49) / 0.39, 0.0, 1.0)
				var inner_triangle := absf(side_t - 0.5) * 2.0 < 1.0 - tier
				var face_light := 0.54 + 0.31 * cos(side * PI / 4.0 + 1.9)
				var lum := 0.64 + 0.13 * (p.x - p.y)
				if radius > 0.49:
					lum = face_light + (0.15 if inner_triangle else -0.12)
				if radius > 0.88:
					lum = 0.51 + 0.43 * cos(side * PI / 4.0 + 2.1)
				lum = clampf(lum + f.x * 0.18, 0.02, 1.12)
				tone = deep.lerp(clear, minf(lum, 1.0)).lerp(gleam, clampf((lum-0.74)*1.7,0.0,0.7))
				tone = tone.lerp(Color("9aafa2"), f.z * 0.62).lerp(deep.darkened(0.25), f.y * 0.81)
				if raking_light:
					# Side illumination accentuates existing surface breaks on uncovered faces.
					var adjacent := features(seed_value, p + Vector2(0.032, 0.0))
					tone = tone.lerp(Color("adc7bc"), 0.16 + 0.22*f.z)
					tone = tone.lerp(Color("e5faef"), clampf(f.y-adjacent.y, 0.0, 1.0)*0.95)
					tone = tone.lerp(Color("132e32"), clampf(adjacent.y-f.y, 0.0, 1.0)*0.85)
				if stage == CUTS and (absf(radius-0.49)<0.013 or absf(radius-0.88)<0.013 or radius>0.97):
					tone = tone.lerp(gleam, 0.35 + 0.36 * face_light)
			else:
				var grain := sin(floor(x/4.0)*4.71 + floor(y/5.0)*1.39 + seed_value%17)
				var strata := sin(6.0*p.y + 2.5*p.x + floor(p.x*3.0)*0.9)
				tone = Color("45463f").lerp(Color("aaa389"),clampf(0.49-0.21*p.y-0.15*p.x+0.13*strata+0.08*grain,0.0,1.0))
				if stage == 0 and absf(p.y + 0.24 + p.x * 0.3) < 0.045 and absf(p.x)<0.54:
					tone = clear.lerp(gleam,0.12)
			if radius > boundary - 0.023:
				tone = tone.darkened(0.24)
			image.set_pixel(x, y, tone)
	return ImageTexture.create_from_image(image)
