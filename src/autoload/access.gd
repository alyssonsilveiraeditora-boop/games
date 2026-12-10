extends CanvasLayer
## Accessibility options that work on every screen.
##
## Colour-blind mode: a full-screen filter drawn above everything else
## (menus, game and HUD) that corrects colours for protanopia, deuteranopia
## or tritanopia. Its maths and tests live in [ColorVision]. It follows the
## "access/colorblind" setting ("off", "protan", "deutan", "tritan").

const SHADER := preload("res://src/shaders/canvas_fx_colorblind.gdshader")

var _rect: ColorRect


func _ready() -> void:
	layer = 127
	_rect = ColorRect.new()
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	mat.set_shader_parameter("rg_to_blue", ColorVision.RG_TO_BLUE)
	mat.set_shader_parameter("bg_to_green", ColorVision.BG_TO_GREEN)
	mat.set_shader_parameter("bg_to_blue", ColorVision.BG_TO_BLUE)
	_rect.material = mat
	add_child(_rect)
	Settings.changed.connect(func(_section: String) -> void: apply())
	apply()


## Current colour-blind mode index (0 off, 1 protan, 2 deutan, 3 tritan).
func colorblind_mode() -> int:
	return ColorVision.mode_index(str(Settings.get_value("access", "colorblind", "off")))


## Shows or hides the filter to match the settings.
func apply() -> void:
	var m := colorblind_mode()
	_rect.visible = m > 0
	(_rect.material as ShaderMaterial).set_shader_parameter("mode", m)
