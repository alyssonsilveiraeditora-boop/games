class_name ColorVision
extends RefCounted
## Colour-blind mode maths: simulation of the three common colour vision
## deficiencies and a correction that moves the colour difference a viewer
## cannot see onto an axis they can.
##
## The same numbers drive the full-screen filter
## (res://src/shaders/daltonize.gdshader); this script exists so the
## correction can be unit-tested and used for single UI colours.
## Simulation: RGB -> LMS cone space, the missing cone rebuilt from the other
## two (Viénot, Brettel and Mollon 1999), back to RGB. Correction: for
## protan/deutan the red-green difference is moved into blue (greens turn
## teal, reds stay warm); for tritan the blue-green difference is moved into
## green. Greys never change. The classic "daltonize" error-shift was tried
## first and made red and green harder to tell apart for these colours.

## Setting values for "access/colorblind", in shader mode order.
const MODES := ["off", "protan", "deutan", "tritan"]
## Correction strengths (keep in step with daltonize.gdshader).
const RG_TO_BLUE := 1.0
const BG_TO_GREEN := 0.5
const BG_TO_BLUE := 0.3


## Index of setting value [param mode] in [constant MODES] (0 = off).
static func mode_index(mode: String) -> int:
	return maxi(MODES.find(mode), 0)


static func _to_lms(c: Color) -> Vector3:
	return Vector3(
		17.8824 * c.r + 43.5161 * c.g + 4.11935 * c.b,
		3.45565 * c.r + 27.1554 * c.g + 3.86714 * c.b,
		0.0299566 * c.r + 0.184309 * c.g + 1.46709 * c.b)


static func _to_rgb(lms: Vector3, alpha: float) -> Color:
	return Color(
		0.0809444479 * lms.x - 0.130504409 * lms.y + 0.116721066 * lms.z,
		-0.0102485335 * lms.x + 0.0540193266 * lms.y - 0.113614708 * lms.z,
		-0.000365296938 * lms.x - 0.00412161469 * lms.y + 0.693511405 * lms.z,
		alpha)


## How colour [param c] looks with deficiency [param mode]
## (1 protan, 2 deutan, 3 tritan; 0 returns it unchanged).
static func simulate(c: Color, mode: int) -> Color:
	var lms := _to_lms(c)
	match mode:
		1:
			lms.x = 2.02344 * lms.y - 2.52581 * lms.z
		2:
			lms.y = 0.494207 * lms.x + 1.24827 * lms.z
		3:
			lms.z = -0.395913 * lms.x + 0.801109 * lms.y
		_:
			return c
	return _to_rgb(lms, c.a)


## Colour [param c] corrected for deficiency [param mode] (0 = unchanged).
static func correct(c: Color, mode: int) -> Color:
	match mode:
		1, 2:
			return Color(c.r, c.g, clampf(c.b - RG_TO_BLUE * (c.r - c.g), 0.0, 1.0), c.a)
		3:
			var d := c.b - c.g
			return Color(c.r, clampf(c.g - BG_TO_GREEN * d, 0.0, 1.0), clampf(c.b + BG_TO_BLUE * d, 0.0, 1.0), c.a)
	return c
