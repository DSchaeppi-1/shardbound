extends RefCounted
## Shared HUD theme (code-built): dark slate panels with a thin gold rim,
## rounded buttons with hover/press states, styled inputs, sliders, bars.

const BG := Color(0.07, 0.08, 0.11, 0.93)
const BG_LIGHT := Color(0.14, 0.15, 0.2, 0.95)
const ACCENT := Color(0.95, 0.78, 0.4)
const TEXT := Color(0.93, 0.92, 0.88)
const MUTED := Color(0.62, 0.62, 0.6)


static func box(bg: Color, border: Color = Color(0, 0, 0, 0), bw: int = 0, radius: int = 6, margin: int = 8) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(margin)
	s.anti_aliasing = true
	return s


static func build() -> Theme:
	var t := Theme.new()
	t.default_font_size = 15
	var panel := box(BG, Color(ACCENT, 0.55), 1, 10, 16)
	panel.shadow_color = Color(0, 0, 0, 0.45)
	panel.shadow_size = 10
	t.set_stylebox("panel", "PanelContainer", panel)
	t.set_stylebox("panel", "Panel", panel)
	# Buttons.
	t.set_stylebox("normal", "Button", box(BG_LIGHT, Color(ACCENT, 0.35), 1, 6, 8))
	t.set_stylebox("hover", "Button", box(BG_LIGHT.lightened(0.12), ACCENT, 1, 6, 8))
	t.set_stylebox("pressed", "Button", box(Color(ACCENT, 0.35), ACCENT, 1, 6, 8))
	t.set_stylebox("disabled", "Button", box(Color(0.1, 0.1, 0.12, 0.7), Color(1, 1, 1, 0.08), 1, 6, 8))
	t.set_stylebox("focus", "Button", box(Color(0, 0, 0, 0), Color(ACCENT, 0.8), 1, 6, 8))
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", ACCENT)
	t.set_color("font_pressed_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", Color(MUTED, 0.6))
	# Inputs.
	t.set_stylebox("normal", "LineEdit", box(Color(0, 0, 0, 0.45), Color(ACCENT, 0.3), 1, 5, 6))
	t.set_stylebox("focus", "LineEdit", box(Color(0, 0, 0, 0.55), ACCENT, 1, 5, 6))
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_stylebox("slider", "HSlider", box(Color(0, 0, 0, 0.5), Color(0, 0, 0, 0), 0, 3, 3))
	t.set_stylebox("grabber_area", "HSlider", box(Color(ACCENT, 0.7), Color(0, 0, 0, 0), 0, 3, 3))
	t.set_stylebox("grabber_area_highlight", "HSlider", box(ACCENT, Color(0, 0, 0, 0), 0, 3, 3))
	# CheckBoxes inherit Button boxes otherwise - keep them light.
	var clear := StyleBoxEmpty.new()
	clear.set_content_margin_all(4)
	t.set_stylebox("normal", "CheckBox", clear)
	t.set_stylebox("pressed", "CheckBox", clear)
	t.set_stylebox("hover", "CheckBox", box(Color(1, 1, 1, 0.05), Color(0, 0, 0, 0), 0, 5, 4))
	t.set_stylebox("hover_pressed", "CheckBox", box(Color(1, 1, 1, 0.05), Color(0, 0, 0, 0), 0, 5, 4))
	t.set_stylebox("focus", "CheckBox", StyleBoxEmpty.new())
	t.set_color("font_color", "CheckBox", TEXT)
	t.set_color("font_pressed_color", "CheckBox", TEXT)
	t.set_color("font_hover_color", "CheckBox", ACCENT)
	# Scrollbars.
	t.set_stylebox("scroll", "VScrollBar", box(Color(0, 0, 0, 0.25), Color(0, 0, 0, 0), 0, 4, 2))
	t.set_stylebox("grabber", "VScrollBar", box(Color(ACCENT, 0.45), Color(0, 0, 0, 0), 0, 4, 2))
	t.set_stylebox("grabber_highlight", "VScrollBar", box(Color(ACCENT, 0.75), Color(0, 0, 0, 0), 0, 4, 2))
	# Labels.
	t.set_color("font_color", "Label", TEXT)
	t.set_color("font_outline_color", "Label", Color(0, 0, 0, 0.9))
	t.set_constant("outline_size", "Label", 5)
	# Tooltips.
	t.set_stylebox("panel", "TooltipPanel", box(BG, ACCENT, 1, 5, 6))
	return t


## Rounded bar with a dark rim; the fill gets a lighter top edge.
static func bar_styles(color: Color) -> Array:
	var fill := box(color, color.lightened(0.35), 0, 4, 0)
	fill.border_width_top = 2
	var bg := box(Color(0, 0, 0, 0.6), Color(0, 0, 0, 0.85), 1, 4, 0)
	return [fill, bg]


## Empty a page before it is filled again. Never free() here: the page is often
## redrawn by a click on one of its own buttons, and freeing a button in the
## middle of its own click crashes a release build (an editor build only prints
## an error). Taken out of the tree at once, gone at the end of the frame.
static func clear(box: Node) -> void:
	for c in box.get_children():
		discard(c)


static func discard(n: Node) -> void:
	if n.get_parent():
		n.get_parent().remove_child(n)
	n.queue_free()
