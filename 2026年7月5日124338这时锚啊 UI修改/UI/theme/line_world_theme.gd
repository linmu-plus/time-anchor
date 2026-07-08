extends RefCounted
# class_name LineWorldTheme  # 已注释：与正式脚本 class_name 冲突

const COLOR_TEXT := Color(0.93, 0.96, 1.0, 1.0)
const COLOR_TEXT_DIM := Color(0.72, 0.82, 1.0, 0.8)
const COLOR_PANEL := Color(0.08, 0.14, 0.28, 0.76)
const COLOR_PANEL_SOFT := Color(0.07, 0.14, 0.26, 0.62)
const COLOR_BORDER := Color(0.33, 0.57, 1.0, 0.82)
const COLOR_BORDER_STRONG := Color(0.42, 0.71, 1.0, 1.0)
const COLOR_FILL_HOVER := Color(0.13, 0.26, 0.5, 0.86)
const COLOR_FILL_PRESSED := Color(0.08, 0.19, 0.38, 0.96)
const COLOR_DISABLED := Color(0.22, 0.28, 0.38, 0.56)
const COLOR_ACCENT := Color(0.24, 0.59, 1.0, 1.0)
const COLOR_GLOW := Color(0.27, 0.69, 1.0, 0.38)


static func create_theme() -> Theme:
	var theme := Theme.new()
	theme.set_color("font_color", "Label", COLOR_TEXT)
	theme.set_color("font_outline_color", "Label", Color(0.02, 0.04, 0.1, 0.95))
	theme.set_constant("outline_size", "Label", 2)
	theme.set_color("font_color", "Button", COLOR_TEXT)
	theme.set_color("font_pressed_color", "Button", COLOR_TEXT)
	theme.set_color("font_hover_color", "Button", Color.WHITE)
	theme.set_color("font_disabled_color", "Button", Color(0.7, 0.78, 0.92, 0.55))
	theme.set_color("font_focus_color", "Button", COLOR_TEXT)
	theme.set_stylebox("normal", "Button", _button_style(COLOR_PANEL, COLOR_BORDER, 32, 2))
	theme.set_stylebox("hover", "Button", _button_style(COLOR_FILL_HOVER, COLOR_BORDER_STRONG, 32, 2))
	theme.set_stylebox("pressed", "Button", _button_style(COLOR_FILL_PRESSED, COLOR_BORDER_STRONG, 32, 2))
	theme.set_stylebox("disabled", "Button", _button_style(COLOR_DISABLED, Color(0.45, 0.53, 0.66, 0.4), 32, 2))
	theme.set_stylebox("focus", "Button", _focus_style())
	theme.set_constant("outline_size", "Button", 1)
	theme.set_color("font_outline_color", "Button", Color(0.0, 0.02, 0.08, 0.92))
	theme.set_stylebox("panel", "PanelContainer", _panel_style())
	theme.set_stylebox("panel", "Panel", _panel_style())
	return theme


static func make_level_style(locked: bool) -> StyleBoxFlat:
	if locked:
		return _button_style(Color(0.09, 0.12, 0.2, 0.72), Color(0.36, 0.46, 0.62, 0.5), 22, 2)
	return _button_style(Color(0.1, 0.18, 0.34, 0.78), COLOR_BORDER, 22, 2)


static func make_level_hover_style() -> StyleBoxFlat:
	return _button_style(Color(0.15, 0.28, 0.52, 0.9), COLOR_BORDER_STRONG, 22, 2)


static func make_level_pressed_style() -> StyleBoxFlat:
	return _button_style(Color(0.1, 0.22, 0.44, 0.95), COLOR_BORDER_STRONG, 22, 2)


static func _button_style(fill: Color, border: Color, radius: int, border_width: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.border_width_left = border_width
	style.border_width_top = border_width
	style.border_width_right = border_width
	style.border_width_bottom = border_width
	style.corner_radius_top_left = radius
	style.corner_radius_top_right = radius
	style.corner_radius_bottom_right = radius
	style.corner_radius_bottom_left = radius
	style.shadow_color = COLOR_GLOW
	style.shadow_size = 18
	style.content_margin_left = 24
	style.content_margin_right = 24
	style.content_margin_top = 16
	style.content_margin_bottom = 16
	style.anti_aliasing = true
	style.anti_aliasing_size = 1.5
	return style


static func _panel_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = COLOR_PANEL_SOFT
	style.border_color = Color(0.58, 0.75, 1.0, 0.4)
	style.border_width_left = 2
	style.border_width_top = 2
	style.border_width_right = 2
	style.border_width_bottom = 2
	style.corner_radius_top_left = 28
	style.corner_radius_top_right = 28
	style.corner_radius_bottom_right = 28
	style.corner_radius_bottom_left = 28
	style.shadow_color = Color(0.06, 0.26, 0.56, 0.46)
	style.shadow_size = 36
	style.content_margin_left = 36
	style.content_margin_right = 36
	style.content_margin_top = 30
	style.content_margin_bottom = 30
	style.anti_aliasing = true
	style.anti_aliasing_size = 1.5
	return style


static func _focus_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.draw_center = false
	style.border_color = Color(0.78, 0.9, 1.0, 0.4)
	style.border_width_left = 1
	style.border_width_top = 1
	style.border_width_right = 1
	style.border_width_bottom = 1
	style.corner_radius_top_left = 32
	style.corner_radius_top_right = 32
	style.corner_radius_bottom_right = 32
	style.corner_radius_bottom_left = 32
	return style
