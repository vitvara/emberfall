class_name AppearanceTex
extends RefCounted
## Textures made from a body's own for a hero's look (Appearance), each made once and kept:
##   eye(): the eye texture with its iris recoloured (light, dark ring and pupil kept)
##   grey(): a colour atlas greyed (the elves' hair: then dyed like the hair packs' grey texture)
##   skin_ref(): the skin's own typical colour (the layering shader recolours skin from it to a tone)

static var _cache := {}

## The iris in the eye textures (the base characters' and the race kit's share one layout).
const IRIS_C := Vector2(0.497, 0.488)
const IRIS_R := 0.108


static func _image(tex: Texture2D) -> Image:
	var img := tex.get_image()
	if img == null:
		return null
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	return img


static func eye(src: Texture2D, tint: Color) -> Texture2D:
	var key := "eye|%s|%s" % [src.resource_path if src.resource_path != "" else str(src.get_instance_id()), tint.to_html()]
	if _cache.has(key):
		return _cache[key]
	var img := _image(src)
	if img == null:
		return src
	var w := img.get_width()
	var h := img.get_height()
	# the iris's own mean light (its middle ring, past the pupil), to keep its light and dark around the tint
	var ref := 0.0
	var cnt := 0
	for y in h:
		for x in w:
			var d := (Vector2((x + 0.5) / w, (y + 0.5) / h) - IRIS_C).length() / IRIS_R
			if d > 0.45 and d < 0.85:
				var c := img.get_pixel(x, y)
				ref += c.get_luminance()
				cnt += 1
	ref = maxf(ref / maxi(cnt, 1), 0.05)
	for y in h:
		for x in w:
			var d := (Vector2((x + 0.5) / w, (y + 0.5) / h) - IRIS_C).length() / IRIS_R
			if d >= 1.08:
				continue
			var c := img.get_pixel(x, y)
			var l := c.get_luminance()
			if l > 0.82:
				continue        # (the catch light stays white)
			var k := 1.0 - smoothstep(0.92, 1.08, d)
			var n := Color(tint.r * l / ref, tint.g * l / ref, tint.b * l / ref).clamp()
			n = n.lerp(n * 0.55, smoothstep(0.7, 1.0, d))   # (a darker ring at the iris's edge)
			img.set_pixel(x, y, c.lerp(Color(n.r, n.g, n.b, c.a), k))
	img.generate_mipmaps()
	var t := ImageTexture.create_from_image(img)
	_cache[key] = t
	return t


static func grey(src: Texture2D) -> Texture2D:
	var key := "grey|" + (src.resource_path if src.resource_path != "" else str(src.get_instance_id()))
	if _cache.has(key):
		return _cache[key]
	var img := _image(src)
	if img == null:
		return src
	if img.get_width() > 1024:
		img.resize(1024, 1024, Image.INTERPOLATE_BILINEAR)
	img.adjust_bcs(1.25, 1.0, 0.0)      # (grey, a little lighter: the dye multiplies it)
	img.generate_mipmaps()
	var t := ImageTexture.create_from_image(img)
	_cache[key] = t
	return t


## The skin's typical colour (warm, light texels: not underwear, lips or shadow), as a Vector3 for the shader.
static func skin_ref(src) -> Vector3:
	if not (src is Texture2D):
		return Vector3(0.66, 0.45, 0.31)
	var key := "ref|" + ((src as Texture2D).resource_path if (src as Texture2D).resource_path != "" else str(src.get_instance_id()))
	if _cache.has(key):
		return _cache[key]
	var img := _image(src)
	var acc := Vector3.ZERO
	var n := 0
	if img != null:
		img.resize(96, 96, Image.INTERPOLATE_BILINEAR)
		for y in 96:
			for x in 96:
				var c := img.get_pixel(x, y)
				if c.get_luminance() > 0.42 and c.r - c.b > 0.15 and c.r >= c.g and c.g >= c.b:
					acc += Vector3(c.r, c.g, c.b)
					n += 1
	var out := acc / n if n > 0 else Vector3(0.66, 0.45, 0.31)
	_cache[key] = out
	return out
