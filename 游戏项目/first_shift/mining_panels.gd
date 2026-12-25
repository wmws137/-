extends RefCounted
## Shared pause and collection controls. Leave room for the world at the screen edges.
const GOLD := Color("f6ca80")
const TEXT := Color("fff2d8")
const DARK := Color("132b28")
const MUTED := Color("afc4b9")

static func surface(fill: Color, edge: Color, padding: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = edge
	style.set_border_width_all(1)
	style.border_width_top = 2
	style.set_corner_radius_all(7)
	style.shadow_color = Color("04131180")
	style.shadow_size = 7
	style.shadow_offset = Vector2i(0,4)
	style.set_content_margin_all(padding)
	return style

static func prepare(layer: CanvasLayer, panel: PanelContainer, font: Font) -> void:
	var shade := ColorRect.new()
	shade.color = Color("061411b8")
	layer.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.hide()
	layer.add_child(panel)
	panel.visibility_changed.connect(func(): shade.visible = panel.visible)
	panel.theme = Theme.new()
	panel.theme.default_font = font
	panel.theme.default_font_size = 16
	panel.theme.set_color("font_color", "Label", TEXT)
	panel.add_theme_stylebox_override("panel",surface(DARK,Color("b69a64"),18))
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT, Control.PRESET_MODE_MINSIZE)
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	panel.offset_right = -24
	panel.offset_left = -24

static func style_button(btn: Button, primary := false) -> void:
	var fill := Color("e9b966") if primary else Color("24433c")
	var ink := DARK if primary else TEXT
	for key in ["font_color","font_hover_color","font_pressed_color","font_hover_pressed_color","font_focus_color"]:
		btn.add_theme_color_override(key,ink)
	btn.add_theme_color_override("font_disabled_color",MUTED)
	btn.add_theme_stylebox_override("normal",surface(fill,Color("ffe0a7") if primary else Color("547269"),7))
	btn.add_theme_stylebox_override("hover",surface(fill.lightened(0.12),GOLD,7))
	btn.add_theme_stylebox_override("pressed",surface(fill.darkened(0.14),GOLD,7))
	btn.add_theme_stylebox_override("disabled",surface(Color("1b3530"),Color("3b5750"),7))
	btn.add_theme_stylebox_override("focus",surface(Color.TRANSPARENT,Color("fff0bf"),7))
