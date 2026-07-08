extends Control
# class_name LineWorldBackdrop  # 已注释：与正式脚本 class_name 冲突

@export_enum("start", "level", "pause") var screen_mode: String = "start":
	set(value):
		screen_mode = value
		queue_redraw()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(queue_redraw)


func _draw() -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		return
	_draw_gradient()
	match screen_mode:
		"pause":
			_draw_pause_room()
		"level":
			_draw_menu_frame(true)
		_:
			_draw_menu_frame(false)
	_draw_common_decor()


func _draw_gradient() -> void:
	var bg_alpha := 0.1 if screen_mode == "start" else 0.98
	var vertices := PackedVector2Array([
		Vector2.ZERO,
		Vector2(size.x, 0.0),
		size,
		Vector2(0.0, size.y)
	])
	var colors := PackedColorArray([
		Color(0.0, 0.02, 0.06, bg_alpha),
		Color(0.0, 0.03, 0.07, bg_alpha),
		Color(0.05, 0.15, 0.38, bg_alpha),
		Color(0.03, 0.12, 0.3, bg_alpha)
	])
	draw_polygon(vertices, colors)
	var glow_alpha_mult := 0.1 if screen_mode == "start" else 1.0
	var glow_vertices := PackedVector2Array([
		Vector2(size.x * 0.15, size.y * 0.68),
		Vector2(size.x * 0.85, size.y * 0.6),
		Vector2(size.x * 0.9, size.y),
		Vector2(size.x * 0.05, size.y)
	])
	var glow_colors := PackedColorArray([
		Color(0.11, 0.28, 0.78, 0.0 * glow_alpha_mult),
		Color(0.12, 0.33, 0.92, 0.08 * glow_alpha_mult),
		Color(0.15, 0.43, 1.0, 0.26 * glow_alpha_mult),
		Color(0.08, 0.23, 0.84, 0.18 * glow_alpha_mult)
	])
	draw_polygon(glow_vertices, glow_colors)


func _draw_common_decor() -> void:
	var line_color := Color(0.36, 0.57, 0.92, 0.18)
	var strong_line := Color(0.46, 0.68, 1.0, 0.26)
	var left_base := Rect2(Vector2(0.0, size.y - 92.0), Vector2(118.0, 92.0))
	draw_rect(left_base, Color.TRANSPARENT, false, 2.0)
	draw_rect(Rect2(Vector2(0.0, size.y - 150.0), Vector2(48.0, 58.0)), Color.TRANSPARENT, false, 2.0)
	draw_rect(Rect2(Vector2(0.0, 78.0), Vector2(46.0, 86.0)), Color.TRANSPARENT, false, 1.5)
	draw_line(Vector2(44.0, 78.0), Vector2(76.0, 56.0), line_color, 1.2, true)
	draw_rect(Rect2(Vector2(0.0, 118.0), Vector2(46.0, 44.0)), Color.TRANSPARENT, false, 1.5)
	draw_rect(Rect2(Vector2(154.0, 0.0), Vector2(30.0, 96.0)), Color.TRANSPARENT, false, 1.5)

	_draw_ring(Vector2(size.x - 62.0, 58.0), 38.0, strong_line)
	_draw_ring(Vector2(size.x - 62.0, 58.0), 22.0, strong_line)
	draw_line(Vector2(size.x - 62.0, 36.0), Vector2(size.x - 62.0, 76.0), strong_line, 2.0, true)
	_draw_triangle_icon(Vector2(size.x - 38.0, 208.0), 28.0, line_color)
	_draw_location_icon(Vector2(size.x - 42.0, size.y - 120.0), 20.0, line_color)
	_draw_glow_point(Vector2(98.0, size.y * 0.62), 6.0)
	_draw_glow_point(Vector2(size.x - 162.0, size.y * 0.46), 5.0)
	_draw_glow_point(Vector2(size.x * 0.85, size.y * 0.28), 3.0)

	if screen_mode != "pause":
		_draw_anchor(Vector2(54.0, size.y * 0.62), 42.0, Color(0.55, 0.79, 1.0, 0.9))
		_draw_anchor(Vector2(size.x - 116.0, size.y * 0.48), 34.0, Color(0.55, 0.79, 1.0, 0.9))
		_draw_anchor(Vector2(size.x - 248.0, 180.0), 16.0, Color(0.45, 0.64, 0.88, 0.42))


func _draw_menu_frame(is_level: bool) -> void:
	var grid_width: float = minf(size.x * 0.58, 720.0 if is_level else 640.0)
	var grid_height: float = 430.0 if is_level else 360.0
	var grid_origin: Vector2 = Vector2((size.x - grid_width) * 0.5, size.y * (0.18 if is_level else 0.12))
	var line_color := Color(0.4, 0.62, 1.0, 0.16)
	for row in range(5):
		var y: float = grid_origin.y + row * grid_height / 4.0
		draw_line(Vector2(grid_origin.x, y), Vector2(grid_origin.x + grid_width, y), line_color, 1.0, true)
	for col in range(6):
		var x: float = grid_origin.x + col * grid_width / 5.0
		draw_line(Vector2(x, grid_origin.y), Vector2(x, grid_origin.y + grid_height), line_color, 1.0, true)
	var box_count := 6 if is_level else 7
	for index in range(box_count):
		var offset := Vector2(
			grid_origin.x + 48.0 + float(index % 4) * 92.0 + float(index) * 3.0,
			grid_origin.y + 24.0 + float(index % 3) * 38.0 + floori(index / 2.0) * 4.0
		)
		draw_rect(Rect2(offset, Vector2(12.0, 12.0)), Color.TRANSPARENT, false, 1.4)


func _draw_pause_room() -> void:
	var line_color := Color(0.28, 0.66, 1.0, 0.28)
	var bright := Color(0.34, 0.77, 1.0, 0.46)
	draw_line(Vector2(0.0, 92.0), Vector2(194.0, 92.0), line_color, 1.5, true)
	draw_line(Vector2(0.0, 92.0), Vector2(0.0, size.y * 0.62), line_color, 1.5, true)
	draw_line(Vector2(44.0, size.y - 152.0), Vector2(376.0, size.y - 152.0), line_color, 2.0, true)
	draw_line(Vector2(44.0, size.y - 74.0), Vector2(132.0, size.y - 74.0), line_color, 2.0, true)
	draw_line(Vector2(44.0, size.y - 152.0), Vector2(44.0, size.y - 74.0), line_color, 2.0, true)
	draw_line(Vector2(132.0, size.y - 152.0), Vector2(132.0, size.y - 74.0), line_color, 2.0, true)
	draw_rect(Rect2(Vector2(82.0, size.y - 242.0), Vector2(104.0, 62.0)), Color.TRANSPARENT, false, 1.5)
	draw_line(Vector2(92.0, size.y - 222.0), Vector2(174.0, size.y - 222.0), line_color, 1.0, true)

	var right_wall_x := size.x - 332.0
	draw_line(Vector2(right_wall_x, 0.0), Vector2(right_wall_x, size.y), line_color, 1.5, true)
	draw_line(Vector2(size.x - 332.0, 52.0), Vector2(size.x, 52.0), line_color, 1.5, true)
	draw_line(Vector2(size.x - 332.0, 352.0), Vector2(size.x, 352.0), line_color, 1.5, true)
	draw_rect(Rect2(Vector2(size.x - 286.0, size.y - 282.0), Vector2(232.0, 174.0)), Color.TRANSPARENT, false, 2.0)
	draw_rect(Rect2(Vector2(size.x - 110.0, 122.0), Vector2(86.0, 86.0)), Color.TRANSPARENT, false, 2.0)
	_draw_ring(Vector2(size.x - 66.0, 165.0), 40.0, line_color)
	draw_line(Vector2(size.x - 66.0, 142.0), Vector2(size.x - 66.0, 188.0), line_color, 2.0, true)
	for point in [
		Vector2(64.0, size.y - 152.0),
		Vector2(198.0, size.y - 152.0),
		Vector2(346.0, size.y - 152.0),
		Vector2(132.0, size.y - 242.0),
		Vector2(size.x - 184.0, size.y - 224.0),
		Vector2(size.x - 236.0, size.y - 146.0),
		Vector2(size.x - 168.0, size.y - 96.0)
	]:
		draw_circle(point, 2.5, bright)
		draw_circle(point, 7.0, Color(bright.r, bright.g, bright.b, 0.12))


func _draw_anchor(center: Vector2, scale_size: float, color: Color) -> void:
	var s := scale_size
	var stroke: float = max(s * 0.06, 1.2)
	var shank_top_rel: float = -s * 0.95
	var shank_bot_rel: float = s * 0.8
	var shank_top := center + Vector2(0.0, shank_top_rel)
	var shank_bot := center + Vector2(0.0, shank_bot_rel)
	# 左臂曲线 + 倒钩（先画，在底层）
	var left_arm_end := center + Vector2(-s * 0.6, s * 0.3)
	var left_fluke := center + Vector2(-s * 0.75, s * 0.15)
	var left_curve := PackedVector2Array()
	for i in range(13):
		var t: float = float(i) / 12.0
		var pt := _bezier_point(
			Vector2(0.0, shank_bot_rel),
			Vector2(0.0, s * 0.3),
			Vector2(-s * 0.35, s * 0.5),
			left_arm_end - center, t)
		left_curve.append(center + pt)
	draw_polyline(left_curve, color, stroke * 1.4, true)
	var lfv := PackedVector2Array([left_arm_end, left_fluke, center + Vector2(-s * 0.63, s * 0.42)])
	draw_polygon(lfv, PackedColorArray([color]))
	# 右臂曲线 + 倒钩
	var right_arm_end := center + Vector2(s * 0.6, s * 0.3)
	var right_fluke := center + Vector2(s * 0.75, s * 0.15)
	var right_curve := PackedVector2Array()
	for i in range(13):
		var t: float = float(i) / 12.0
		var pt := _bezier_point(
			Vector2(0.0, shank_bot_rel),
			Vector2(0.0, s * 0.3),
			Vector2(s * 0.35, s * 0.5),
			right_arm_end - center, t)
		right_curve.append(center + pt)
	draw_polyline(right_curve, color, stroke * 1.4, true)
	var rfv := PackedVector2Array([right_arm_end, right_fluke, center + Vector2(s * 0.63, s * 0.42)])
	draw_polygon(rfv, PackedColorArray([color]))
	# 竖杆（shank）— 在臂之后绘制，确保中心竖线可见
	draw_line(shank_top, shank_bot, color, stroke * 1.4, true)
	# 顶环（空心圆）+ 中心实心点
	var ring_center := center + Vector2(0.0, -s * 0.85)
	draw_arc(ring_center, s * 0.18, 0.0, TAU, 28, color, stroke * 1.2, true)
	draw_circle(ring_center, s * 0.05, color)
	# 横杆（stock）+ 端帽
	var stock_y: float = -s * 0.45
	var stock_half: float = s * 0.38
	draw_line(center + Vector2(-stock_half, stock_y), center + Vector2(stock_half, stock_y), color, stroke * 1.4, true)
	draw_circle(center + Vector2(-stock_half, stock_y), s * 0.05, color)
	draw_circle(center + Vector2(stock_half, stock_y), s * 0.05, color)
	# 中心环 + 小点
	var mid_ring := center + Vector2(0.0, s * 0.12)
	draw_arc(mid_ring, s * 0.07, 0.0, TAU, 20, color, stroke * 0.6, true)
	draw_circle(mid_ring, s * 0.025, color)


func _bezier_point(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, t: float) -> Vector2:
	var u := 1.0 - t
	return u * u * u * p0 + 3.0 * u * u * t * p1 + 3.0 * u * t * t * p2 + t * t * t * p3


func _draw_ring(center: Vector2, radius: float, color: Color) -> void:
	draw_arc(center, radius, 0.0, TAU, 40, color, 1.6, true)


func _draw_triangle_icon(center: Vector2, radius: float, color: Color) -> void:
	var points := PackedVector2Array([
		center + Vector2(0.0, -radius * 0.5),
		center + Vector2(-radius * 0.5, radius * 0.5),
		center + Vector2(radius * 0.5, radius * 0.5),
		center + Vector2(0.0, -radius * 0.5)
	])
	draw_polyline(points, color, 1.4, true)


func _draw_location_icon(center: Vector2, radius: float, color: Color) -> void:
	draw_arc(center, radius * 0.45, 0.0, TAU, 22, color, 1.4, true)
	draw_line(center + Vector2(0.0, radius * 0.2), center + Vector2(0.0, radius * 0.95), color, 1.4, true)
	draw_line(center + Vector2(0.0, radius * 0.95), center + Vector2(-radius * 0.32, radius * 1.36), color, 1.4, true)
	draw_line(center + Vector2(0.0, radius * 0.95), center + Vector2(radius * 0.32, radius * 1.36), color, 1.4, true)


func _draw_glow_point(center: Vector2, radius: float) -> void:
	draw_circle(center, radius * 2.8, Color(0.28, 0.66, 1.0, 0.08))
	draw_circle(center, radius, Color(0.35, 0.78, 1.0, 0.92))
