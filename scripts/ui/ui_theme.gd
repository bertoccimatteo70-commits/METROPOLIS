class_name UiTheme
extends RefCounted
## Shared UI palette and theme. One source of truth for the interface look.

const BACKGROUND := Color("0b0f16")
const PANEL := Color("111927")
const PANEL_RAISED := Color("172235")
const TEXT := Color("e9eff8")
const MUTED := Color("93a3b8")
const ACCENT := Color("45d6ad")
const ACCENT_INK := Color("04130e")
const AMBER := Color("f0b45f")


static func build() -> Theme:
	var theme := Theme.new()
	theme.default_font_size = 18

	theme.set_color("font_color", "Label", TEXT)

	# Standard button.
	theme.set_stylebox("normal", "Button", _box(PANEL_RAISED, 10, Color(1, 1, 1, 0.08), 1))
	theme.set_stylebox("hover", "Button", _box(PANEL_RAISED.lightened(0.06), 10, Color(1, 1, 1, 0.16), 1))
	theme.set_stylebox("pressed", "Button", _box(PANEL_RAISED.darkened(0.12), 10, Color(1, 1, 1, 0.22), 1))
	theme.set_stylebox("disabled", "Button", _box(PANEL_RAISED.darkened(0.2), 10, Color(1, 1, 1, 0.04), 1))
	theme.set_stylebox("focus", "Button", _focus_box(10))
	theme.set_color("font_color", "Button", TEXT)
	theme.set_color("font_hover_color", "Button", Color.WHITE)
	theme.set_color("font_pressed_color", "Button", Color.WHITE)
	theme.set_color("font_disabled_color", "Button", MUTED)
	theme.set_font_size("font_size", "Button", 18)

	# Primary action.
	theme.set_type_variation("PrimaryButton", "Button")
	theme.set_stylebox("normal", "PrimaryButton", _box(ACCENT, 10))
	theme.set_stylebox("hover", "PrimaryButton", _box(ACCENT.lightened(0.12), 10))
	theme.set_stylebox("pressed", "PrimaryButton", _box(ACCENT.darkened(0.14), 10))
	theme.set_stylebox("focus", "PrimaryButton", _focus_box(10))
	theme.set_color("font_color", "PrimaryButton", ACCENT_INK)
	theme.set_color("font_hover_color", "PrimaryButton", ACCENT_INK)
	theme.set_color("font_pressed_color", "PrimaryButton", ACCENT_INK)
	theme.set_font_size("font_size", "PrimaryButton", 20)

	# Quiet action.
	theme.set_type_variation("GhostButton", "Button")
	theme.set_stylebox("normal", "GhostButton", _box(Color(0, 0, 0, 0), 10, Color(1, 1, 1, 0.12), 1))
	theme.set_stylebox("hover", "GhostButton", _box(Color(1, 1, 1, 0.05), 10, Color(1, 1, 1, 0.2), 1))
	theme.set_stylebox("pressed", "GhostButton", _box(Color(1, 1, 1, 0.08), 10, Color(1, 1, 1, 0.26), 1))
	theme.set_stylebox("focus", "GhostButton", _focus_box(10))
	theme.set_color("font_color", "GhostButton", MUTED)
	theme.set_color("font_hover_color", "GhostButton", TEXT)

	# Panels and containers.
	theme.set_stylebox("panel", "PanelContainer", _box(PANEL, 16, Color(1, 1, 1, 0.07), 1))

	# Slider.
	theme.set_stylebox("slider", "HSlider", _box(Color(1, 1, 1, 0.1), 4))
	theme.set_stylebox("grabber_area", "HSlider", _box(ACCENT, 4))
	theme.set_stylebox("grabber_area_highlight", "HSlider", _box(ACCENT.lightened(0.1), 4))

	theme.set_color("font_color", "CheckButton", TEXT)
	theme.set_color("font_pressed_color", "CheckButton", TEXT)
	theme.set_color("font_hover_color", "CheckButton", TEXT)
	theme.set_font_size("font_size", "CheckButton", 18)

	# SpinBox input (map size) uses the same panel language as the buttons.
	theme.set_stylebox("normal", "LineEdit", _box(PANEL_RAISED, 8, Color(1, 1, 1, 0.08), 1))
	theme.set_stylebox("focus", "LineEdit", _focus_box(8))
	theme.set_stylebox("read_only", "LineEdit", _box(PANEL, 8, Color(1, 1, 1, 0.04), 1))
	theme.set_color("font_color", "LineEdit", TEXT)
	theme.set_color("font_placeholder_color", "LineEdit", MUTED)
	theme.set_font_size("font_size", "LineEdit", 16)
	return theme


static func _box(bg: Color, radius: int, border: Color = Color(0, 0, 0, 0), border_width: int = 0) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.set_corner_radius_all(radius)
	box.set_border_width_all(border_width)
	box.border_color = border
	box.content_margin_left = 20
	box.content_margin_right = 20
	box.content_margin_top = 12
	box.content_margin_bottom = 12
	return box


static func _focus_box(radius: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0, 0, 0, 0)
	box.set_corner_radius_all(radius)
	box.set_border_width_all(2)
	box.border_color = ACCENT
	box.draw_center = false
	box.expand_margin_left = 3
	box.expand_margin_right = 3
	box.expand_margin_top = 3
	box.expand_margin_bottom = 3
	return box
