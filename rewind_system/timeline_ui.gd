extends Control
## TimelineUI: vector-style timeline for the rewind system.
## All elements drawn procedurally via _draw() — crisp at any resolution, no texture assets needed.
## Visual style: minimalist lines with CRT phosphor retro-tech aesthetic.

@export_group("Colors")
@export var track_color: Color = Color(0.2, 1.0, 0.8, 0.4)
@export var track_glow_color: Color = Color(0.2, 1.0, 0.8, 0.1)
@export var tick_color: Color = Color(0.2, 1.0, 0.8, 0.2)
@export var major_tick_color: Color = Color(0.2, 1.0, 0.8, 0.45)
@export var endcap_color: Color = Color(0.2, 1.0, 0.8, 0.6)
@export var anchor_color: Color = Color(0.2, 1.0, 0.8, 0.9)
@export var anchor_inner_color: Color = Color(0.0, 0.15, 0.12, 1.0)
@export var prev_anchor_color: Color = Color(1.0, 1.0, 1.0, 0.95)
@export var initial_anchor_color: Color = Color(0.2, 1.0, 0.8, 1.0)
@export var initial_inner_color: Color = Color(0.0, 0.15, 0.12, 1.0)
@export var handle_color: Color = Color(1.0, 1.0, 1.0, 1.0)
@export var handle_glow_color: Color = Color(0.2, 1.0, 0.8, 0.3)

@export_group("Dimensions")
@export var track_width: float = 1.5
@export var glow_width: float = 6.0
@export var tick_height: float = 6.0
@export var major_tick_height: float = 9.0
@export var major_tick_every: int = 5
@export var tick_spacing: float = 24.0
@export var endcap_h: float = 8.0
@export var anchor_radius: float = 5.25
@export var anchor_inner_r: float = 1.5
@export var prev_radius: float = 8.25
@export var prev_line_width: float = 1.5
@export var prev_inner_r: float = 2.25
@export var star_outer_r: float = 10.5
@export var star_inner_r: float = 4.5
@export var star_core_r: float = 2.0
@export var handle_radius: float = 4.5
@export var handle_glow_r: float = 10.5
@export var handle_line_ext: float = 12.0
@export var pointer_h: float = 10.5
@export var pointer_hw: float = 6.0

# Cached layout data
var _anchor_data: Array = []
var _prev_frame: int = -1
var _handle_ratio: float = 0.0
var _has_data: bool = false


func _ready() -> void:
	resized.connect(queue_redraw)


func update_timeline() -> void:
	var left_frame: int = RewindManager.get_initial_anchor_frame()
	var right_frame: int
	var current_frame: int
	if RewindManager.is_rewinding():
		right_frame = RewindManager.get_rewind_start_frame()
		current_frame = RewindManager.get_current_frame_index()
	else:
		current_frame = RewindManager.get_current_frame_index()
		right_frame = current_frame
	var span: float = float(right_frame - left_frame)
	if span <= 0.0:
		span = 1.0

	var prev_anchor: Dictionary = RewindManager.get_previous_anchor()
	_prev_frame = int(prev_anchor.get("frame_idx", -1))

	_anchor_data.clear()
	for anchor in RewindManager.get_anchors():
		var f: int = int(anchor["frame_idx"])
		_anchor_data.append({
			"frame_idx": f,
			"is_initial": bool(anchor.get("is_initial", false)),
			"ratio": clamp((f - left_frame) / span, 0.0, 1.0)
		})

	_handle_ratio = clamp((current_frame - left_frame) / span, 0.0, 1.0)
	_has_data = true
	queue_redraw()


func _process(_delta: float) -> void:
	# Keep the pulsing reticle animation alive only while actually visible.
	if _has_data and modulate.a > 0.01:
		queue_redraw()


func _draw() -> void:
	if not _has_data:
		return
	var w: float = size.x
	var cy: float = size.y * 0.5

	# --- Track: glow + main line ---
	draw_line(Vector2(0, cy), Vector2(w, cy), track_glow_color, glow_width, true)
	draw_line(Vector2(0, cy), Vector2(w, cy), track_color, track_width, true)

	# --- End caps: short perpendicular lines at both ends (T-shape) ---
	draw_line(Vector2(0, cy - endcap_h), Vector2(0, cy + endcap_h), endcap_color, track_width, true)
	draw_line(Vector2(w, cy - endcap_h), Vector2(w, cy + endcap_h), endcap_color, track_width, true)

	# --- Tick marks: minor ticks + brighter major ticks every N ---
	if tick_spacing > 0.0:
		var idx := 1
		var x := tick_spacing
		while x < w:
			if major_tick_every > 0 and idx % major_tick_every == 0:
				draw_line(Vector2(x, cy - major_tick_height), Vector2(x, cy + major_tick_height), major_tick_color, 1.2, true)
			else:
				draw_line(Vector2(x, cy - tick_height), Vector2(x, cy + tick_height), tick_color, 1.0, true)
			x += tick_spacing
			idx += 1

	# --- Anchors (draw order: regular → previous → initial) ---
	for ad in _anchor_data:
		if not ad.is_initial and ad.frame_idx != _prev_frame:
			var p := Vector2(ad.ratio * w, cy)
			draw_circle(p, anchor_radius, anchor_color)
			draw_circle(p, anchor_inner_r, anchor_inner_color)

	# Previous anchor: hollow ring + crosshair reticle + pulsing brightness.
	var pulse := 0.7 + 0.3 * sin(Time.get_ticks_msec() * 0.003)
	for ad in _anchor_data:
		if not ad.is_initial and ad.frame_idx == _prev_frame:
			var p := Vector2(ad.ratio * w, cy)
			var c := Color(prev_anchor_color.r, prev_anchor_color.g, prev_anchor_color.b, prev_anchor_color.a * pulse)
			draw_arc(p, prev_radius, 0.0, TAU, 48, c, prev_line_width, true)
			# Inner crosshair reticle for retro-tech feel.
			draw_line(Vector2(p.x - prev_inner_r, p.y), Vector2(p.x + prev_inner_r, p.y), c, 1.0, true)
			draw_line(Vector2(p.x, p.y - prev_inner_r), Vector2(p.x, p.y + prev_inner_r), c, 1.0, true)

	for ad in _anchor_data:
		if ad.is_initial:
			_draw_star(Vector2(ad.ratio * w, cy))

	# --- Handle (current time) ---
	var hx: float = _handle_ratio * w
	# Vertical line extending through the track for precise reading.
	draw_line(Vector2(hx, cy - handle_line_ext), Vector2(hx, cy + handle_line_ext), handle_glow_color, glow_width, true)
	draw_line(Vector2(hx, cy - handle_line_ext), Vector2(hx, cy + handle_line_ext), handle_color, 1.2, true)
	# Inverted triangle pointer above track.
	var tri_bot := cy - prev_radius - 3.0
	var tri_top := tri_bot - pointer_h
	var pts := PackedVector2Array([
		Vector2(hx, tri_bot),
		Vector2(hx - pointer_hw, tri_top),
		Vector2(hx + pointer_hw, tri_top),
	])
	draw_colored_polygon(pts, handle_color)
	# Glow + dot on track.
	draw_circle(Vector2(hx, cy), handle_glow_r, handle_glow_color)
	draw_circle(Vector2(hx, cy), handle_radius, handle_color)


func _draw_star(center: Vector2) -> void:
	var pts := PackedVector2Array()
	for i in range(10):
		var angle := deg_to_rad(-90.0 + i * 36.0)
		var r := star_outer_r if i % 2 == 0 else star_inner_r
		pts.append(center + Vector2(cos(angle), sin(angle)) * r)
	draw_colored_polygon(pts, initial_anchor_color)
	# Dark inner core so the star reads as an outlined badge rather than a flat blob.
	draw_circle(center, star_core_r, initial_inner_color)
