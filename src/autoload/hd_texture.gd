class_name HDTexture
extends Texture2D
## A texture shown at 1/[member scale] of its texel size: HD art (2 texels per
## logical pixel, see assets/sprites/hd.json) that draws exactly where the 1x
## art did, so every rect, anchor and size in the game stays in logical pixels.
##
## Nothing is copied: the wrapped texture keeps its import format (VRAM
## compressed, mipmaps) and its GPU memory. The wrapper reports the logical
## size, and the rendering server is told the same size for the wrapped
## texture, so source rects given in logical pixels map to the right texels
## however the texture is drawn (Sprite2D regions, draw_texture_rect_region,
## triangle arrays through [method get_rid]). Shaders still see the real
## texture: textureSize() returns the texel size.
##
## Load HD sprites through [method Data.tex] only: the wrapped resource is
## the one [method @GDScript.load] caches, and its own get_size() keeps
## reporting texels.

## The texture with the texels.
var base: Texture2D
## Texels per logical pixel.
var scale: int = 1
var _size := Vector2i.ZERO


## Wraps [param b], which must be [param sc] times larger than its logical size.
func _init(b: Texture2D = null, sc: int = 1) -> void:
	base = b
	scale = maxi(1, sc)
	if b == null:
		return
	_size = Vector2i(b.get_width() / scale, b.get_height() / scale)
	if _size.x > 0 and _size.y > 0:
		RenderingServer.texture_set_size_override(b.get_rid(), _size.x, _size.y)


func _get_width() -> int:
	return _size.x


func _get_height() -> int:
	return _size.y


func _has_alpha() -> bool:
	return base == null or base.has_alpha()


func _is_pixel_opaque(x: int, y: int) -> bool:
	return base == null or base.is_pixel_opaque(x * scale, y * scale)


func _get_rid() -> RID:
	return base.get_rid() if base else RID()
