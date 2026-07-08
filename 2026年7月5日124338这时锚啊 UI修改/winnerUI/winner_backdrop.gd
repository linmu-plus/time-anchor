extends Control
# class_name WinnerBackdrop  # 已注释：与正式脚本 class_name 冲突

## WinnerBackdrop: 获胜界面的程序化循环动画背景。
##
## 视觉叙事：一束光脉冲沿时间轴从「初始锚点」（左端星标）旅行到「终点」（右端大星），
## 途经的每个手动锚点都会被依次点亮——象征玩家一次次选择铺成的旅程。
## 到达终点时，终点星剧烈脉动一次，随后短暂停顿，循环重启。
##
## 美学：延续游戏的 mint-cyan 复古科技风（与 timeline_ui.gd / line_world_backdrop.gd 一致），
## 所有元素程序化绘制，无贴图依赖，任意分辨率下保持锐利。

# --- 配色（与 timeline_ui.gd / line_world_theme.gd 统一）---
const COLOR_BG_TOP := Color(0.0, 0.02, 0.06, 1.0)
const COLOR_BG_MID := Color(0.0, 0.03, 0.07, 1.0)
const COLOR_BG_BOTTOM := Color(0.05, 0.15, 0.38, 1.0)
const COLOR_BG_BOTTOM_LEFT := Color(0.03, 0.12, 0.3, 1.0)
const COLOR_GLOW := Color(0.11, 0.28, 0.78, 0.18)

const COLOR_TRACK := Color(0.2, 1.0, 0.8, 0.4)
const COLOR_TRACK_GLOW := Color(0.2, 1.0, 0.8, 0.1)
const COLOR_TICK := Color(0.2, 1.0, 0.8, 0.2)
const COLOR_MAJOR_TICK := Color(0.2, 1.0, 0.8, 0.45)
const COLOR_ENDCAP := Color(0.2, 1.0, 0.8, 0.6)

const COLOR_ANCHOR := Color(0.2, 1.0, 0.8, 0.9)
const COLOR_ANCHOR_INNER := Color(0.0, 0.15, 0.12, 1.0)
const COLOR_ANCHOR_RING := Color(1.0, 1.0, 1.0, 0.95)
const COLOR_INITIAL := Color(0.2, 1.0, 0.8, 1.0)
const COLOR_FINISH := Color(0.4, 1.0, 0.92, 1.0)
const COLOR_PULSE_CORE := Color(1.0, 1.0, 1.0, 1.0)
const COLOR_PULSE_GLOW := Color(0.5, 1.0, 0.95, 0.6)
const COLOR_PULSE_TRAIL := Color(0.5, 1.0, 0.95, 0.5)
const COLOR_PARTICLE := Color(0.3, 0.85, 1.0, 0.9)
const COLOR_GRID := Color(0.36, 0.57, 0.92, 0.05)
const COLOR_CORNER_LINE := Color(0.36, 0.57, 0.92, 0.18)

# --- 动画时序 ---
const PULSE_DURATION := 3.8
const PAUSE_DURATION := 1.6
const TRACK_Y_RATIO := 0.44
const TRACK_WIDTH_RATIO := 0.62
const TRACK_MAX_WIDTH := 860.0
const TICK_SPACING := 26.0
const MAJOR_TICK_EVERY := 5

# --- 锚点分布（沿时间轴的比例位置 0..1）---
# 首个 = 初始锚点（左端星标），末个 = 终点（右端大星），中间 = 手动锚点
const ANCHOR_RATIOS := [0.0, 0.16, 0.32, 0.50, 0.66, 0.82, 1.0]

# --- 粒子系统 ---
const PARTICLE_COUNT := 48

var _time: float = 0.0
var _pulse_progress: float = 0.0
var _cycle_phase: int = 0  # 0 = 行进中, 1 = 抵达终点暂停
var _particles: Array[Dictionary] = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(queue_redraw)
	_init_particles()


func _init_particles() -> void:
	_particles.clear()
	for i in range(PARTICLE_COUNT):
		_particles.append(_make_particle(true))


func _make_particle(initial: bool) -> Dictionary:
	return {
		"x_ratio": randf(),
		"y_offset": randf() if initial else 0.0,
		"speed": randf_range(0.05, 0.14),
		"size": randf_range(1.4, 3.2),
		"alpha": randf_range(0.35, 0.9),
		"twinkle_phase": randf() * TAU,
	}


func _reset_particle(p: Dictionary) -> void:
	p.x_ratio = randf()
	p.y_offset = 0.0
	p.speed = randf_range(0.05, 0.14)
	p.size = randf_range(1.4, 3.2)
	p.alpha = randf_range(0.35, 0.9)
	p.twinkle_phase = randf() * TAU


func _process(delta: float) -> void:
	_time += delta
	var cycle := PULSE_DURATION + PAUSE_DURATION
	var t := fmod(_time, cycle)
	if t < PULSE_DURATION:
		_cycle_phase = 0
		var raw := t / PULSE_DURATION
		# ease-in-out：慢起 → 快中 → 慢收，呼应倒带系统的非线性速度曲线
		_pulse_progress = ease(raw, -0.6)
	else:
		_cycle_phase = 1
		_pulse_progress = 1.0
	for p in _particles:
		p.y_offset += p.speed * delta
		if p.y_offset > 1.0:
			_reset_particle(p)
	queue_redraw()


func _draw() -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		return
	_draw_gradient()
	_draw_grid()
	_draw_corner_decor()
	_draw_timeline()
	_draw_particles()


func _draw_gradient() -> void:
	var vertices := PackedVector2Array([
		Vector2.ZERO,
		Vector2(size.x, 0.0),
		size,
		Vector2(0.0, size.y)
	])
	var colors := PackedColorArray([
		COLOR_BG_TOP,
		COLOR_BG_MID,
		COLOR_BG_BOTTOM,
		COLOR_BG_BOTTOM_LEFT
	])
	draw_polygon(vertices, colors)
	# 底部辉光带
	var glow_vertices := PackedVector2Array([
		Vector2(size.x * 0.1, size.y * 0.68),
		Vector2(size.x * 0.9, size.y * 0.6),
		Vector2(size.x, size.y),
		Vector2(0.0, size.y)
	])
	var glow_colors := PackedColorArray([
		Color(0.11, 0.28, 0.78, 0.0),
		Color(0.12, 0.33, 0.92, 0.08),
		Color(0.15, 0.43, 1.0, 0.26),
		Color(0.08, 0.23, 0.84, 0.18)
	])
	draw_polygon(glow_vertices, glow_colors)


func _draw_grid() -> void:
	var step := 80.0
	var x := step
	while x < size.x:
		draw_line(Vector2(x, 0.0), Vector2(x, size.y), COLOR_GRID, 1.0, true)
		x += step
	var y := step
	while y < size.y:
		draw_line(Vector2(0.0, y), Vector2(size.x, y), COLOR_GRID, 1.0, true)
		y += step


func _draw_corner_decor() -> void:
	# 四角装饰线框，呼应 line_world_backdrop 的取景框美学
	var L := 48.0
	var m := 32.0
	var col := COLOR_CORNER_LINE
	# 左上
	draw_line(Vector2(m, m), Vector2(m + L, m), col, 2.0, true)
	draw_line(Vector2(m, m), Vector2(m, m + L), col, 2.0, true)
	# 右上
	draw_line(Vector2(size.x - m, m), Vector2(size.x - m - L, m), col, 2.0, true)
	draw_line(Vector2(size.x - m, m), Vector2(size.x - m, m + L), col, 2.0, true)
	# 左下
	draw_line(Vector2(m, size.y - m), Vector2(m + L, size.y - m), col, 2.0, true)
	draw_line(Vector2(m, size.y - m), Vector2(m, size.y - m - L), col, 2.0, true)
	# 右下
	draw_line(Vector2(size.x - m, size.y - m), Vector2(size.x - m - L, size.y - m), col, 2.0, true)
	draw_line(Vector2(size.x - m, size.y - m), Vector2(size.x - m, size.y - m - L), col, 2.0, true)
	# 四角小圆点
	var dot_r := 3.0
	var bright := Color(0.4, 0.68, 1.0, 0.5)
	draw_circle(Vector2(m, m), dot_r, bright)
	draw_circle(Vector2(size.x - m, m), dot_r, bright)
	draw_circle(Vector2(m, size.y - m), dot_r, bright)
	draw_circle(Vector2(size.x - m, size.y - m), dot_r, bright)


func _draw_timeline() -> void:
	var track_w: float = minf(size.x * TRACK_WIDTH_RATIO, TRACK_MAX_WIDTH)
	var track_x: float = (size.x - track_w) * 0.5
	var cy: float = size.y * TRACK_Y_RATIO
	var left := track_x
	var right := track_x + track_w

	# 轨道：辉光 + 主线
	draw_line(Vector2(left, cy), Vector2(right, cy), COLOR_TRACK_GLOW, 6.0, true)
	draw_line(Vector2(left, cy), Vector2(right, cy), COLOR_TRACK, 1.5, true)

	# 端帽（T 形）
	draw_line(Vector2(left, cy - 8.0), Vector2(left, cy + 8.0), COLOR_ENDCAP, 1.5, true)
	draw_line(Vector2(right, cy - 8.0), Vector2(right, cy + 8.0), COLOR_ENDCAP, 1.5, true)

	# 刻度
	var tick_idx := 1
	var tx := left + TICK_SPACING
	while tx < right:
		if tick_idx % MAJOR_TICK_EVERY == 0:
			draw_line(Vector2(tx, cy - 9.0), Vector2(tx, cy + 9.0), COLOR_MAJOR_TICK, 1.2, true)
		else:
			draw_line(Vector2(tx, cy - 6.0), Vector2(tx, cy + 6.0), COLOR_TICK, 1.0, true)
		tx += TICK_SPACING
		tick_idx += 1

	# 手动锚点（普通圆点 + 内核），脉冲经过时变亮
	for i in range(ANCHOR_RATIOS.size()):
		if i == 0 or i == ANCHOR_RATIOS.size() - 1:
			continue
		var ratio: float = ANCHOR_RATIOS[i]
		var p := Vector2(left + ratio * track_w, cy)
		var brightness := _anchor_brightness(ratio)
		var col := Color(COLOR_ANCHOR.r, COLOR_ANCHOR.g, COLOR_ANCHOR.b, COLOR_ANCHOR.a * clampf(brightness, 0.0, 1.5))
		# 光晕（脉冲经过时）
		if brightness > 1.05:
			var halo_a := clampf((brightness - 1.0) * 0.5, 0.0, 0.55)
			draw_circle(p, 13.0, Color(COLOR_ANCHOR.r, COLOR_ANCHOR.g, COLOR_ANCHOR.b, halo_a))
		draw_circle(p, 5.25, col)
		draw_circle(p, 1.5, COLOR_ANCHOR_INNER)

	# 初始锚点（左端星标）
	_draw_star(Vector2(left, cy), 10.5, 4.5, COLOR_INITIAL, 1.0)

	# 终点（右端大星，脉动）
	var finish_scale := 1.0
	if _cycle_phase == 1:
		var pause_t := (fmod(_time, PULSE_DURATION + PAUSE_DURATION) - PULSE_DURATION) / PAUSE_DURATION
		finish_scale = 1.0 + 0.35 * (1.0 - ease(pause_t, 2.0))
	elif _pulse_progress > 0.96:
		finish_scale = 1.0 + 0.45 * (1.0 - (_pulse_progress - 0.96) / 0.04)
	# 终点光晕
	var halo_alpha := 0.32 * finish_scale
	draw_circle(Vector2(right, cy), 30.0 * finish_scale, Color(COLOR_FINISH.r, COLOR_FINISH.g, COLOR_FINISH.b, halo_alpha))
	draw_circle(Vector2(right, cy), 16.0 * finish_scale, Color(COLOR_FINISH.r, COLOR_FINISH.g, COLOR_FINISH.b, halo_alpha * 0.6))
	_draw_star(Vector2(right, cy), 14.0 * finish_scale, 6.0 * finish_scale, COLOR_FINISH, finish_scale)

	# 行进的光脉冲
	if _cycle_phase == 0:
		var pulse_x := left + _pulse_progress * track_w
		# 垂直贯穿线
		draw_line(Vector2(pulse_x, cy - 16.0), Vector2(pulse_x, cy + 16.0), Color(0.5, 1.0, 0.95, 0.35), 8.0, true)
		draw_line(Vector2(pulse_x, cy - 16.0), Vector2(pulse_x, cy + 16.0), COLOR_PULSE_GLOW, 2.0, true)
		# 脉冲头：外辉光 + 中圈 + 核心白点
		draw_circle(Vector2(pulse_x, cy), 16.0, Color(0.5, 1.0, 0.95, 0.15))
		draw_circle(Vector2(pulse_x, cy), 7.0, Color(0.7, 1.0, 0.98, 0.55))
		draw_circle(Vector2(pulse_x, cy), 2.8, COLOR_PULSE_CORE)
		# 拖尾（向左渐隐）
		var trail_len := 90.0
		var segs := 10
		for s in range(segs):
			var t1 := float(s) / segs
			var t2 := float(s + 1) / segs
			var x1 := pulse_x - trail_len * (1.0 - t1)
			var x2 := pulse_x - trail_len * (1.0 - t2)
			if x1 < left:
				x1 = left
			if x2 < left:
				continue
			var a := 0.55 * t1
			draw_line(Vector2(x1, cy), Vector2(x2, cy), COLOR_PULSE_TRAIL, 3.0 * t1 + 0.4, true)


func _anchor_brightness(ratio: float) -> float:
	# 脉冲经过时锚点变亮（最高 ~1.6），未经过时保持 1.0
	if _cycle_phase == 1:
		return 1.25
	var dist := absf(_pulse_progress - ratio)
	if dist > 0.15:
		return 1.0
	var closeness := 1.0 - (dist / 0.15)
	return 1.0 + 0.6 * closeness


func _draw_star(center: Vector2, outer_r: float, inner_r: float, color: Color, alpha_mult: float) -> void:
	var pts := PackedVector2Array()
	for i in range(10):
		var angle := deg_to_rad(-90.0 + i * 36.0)
		var r := outer_r if i % 2 == 0 else inner_r
		pts.append(center + Vector2(cos(angle), sin(angle)) * r)
	var col := Color(color.r, color.g, color.b, color.a * alpha_mult)
	draw_colored_polygon(pts, col)
	draw_circle(center, 2.0, COLOR_ANCHOR_INNER)


func _draw_particles() -> void:
	var track_w: float = minf(size.x * TRACK_WIDTH_RATIO, TRACK_MAX_WIDTH)
	var track_x: float = (size.x - track_w) * 0.5
	var cy: float = size.y * TRACK_Y_RATIO
	var rise_height: float = size.y * 0.42
	for p in _particles:
		var x_ratio: float = p.x_ratio
		var y_offset: float = p.y_offset
		var alpha: float = p.alpha
		var twinkle_phase: float = p.twinkle_phase
		var px: float = track_x + x_ratio * track_w
		var py: float = cy - y_offset * rise_height
		var twinkle: float = 0.7 + 0.3 * sin(_time * 3.0 + twinkle_phase)
		var a: float = alpha * twinkle * (1.0 - y_offset * 0.6)
		if a <= 0.0:
			continue
		# 外辉光
		draw_circle(Vector2(px, py), p.size * 2.6, Color(COLOR_PARTICLE.r, COLOR_PARTICLE.g, COLOR_PARTICLE.b, a * 0.14))
		# 核心
		draw_circle(Vector2(px, py), p.size, Color(COLOR_PARTICLE.r, COLOR_PARTICLE.g, COLOR_PARTICLE.b, a))
