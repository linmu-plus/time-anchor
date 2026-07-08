extends Node3D
## 启动背景 3D 场景：平台 + 时钟 + 锚 + 电影感圆周摄像机
## 摄像机以斜上方 45° 视角绕中心匀速圆周运动，始终注视中心
## 锚和时钟节点已在 .tscn 中以子节点形式声明，本脚本负责灯光、平台、摄像机
## 含日月白昼快速循环打光：太阳与月亮交替，天空与雾色随时间渐变

const PLATFORM_SCENE := preload("res://scenes/levels/platforms/platform_01.tscn")

@export var rotation_speed: float = 0.18
@export var camera_height: float = 6.0
@export var camera_radius: float = 6.0
@export var anchor_tilt_deg: Vector3 = Vector3(-18.0, 25.0, 12.0)
## 一个完整日-夜循环的秒数（数值越小越快）
@export var day_night_period: float = 24.0

@onready var anchor: Node3D = $Anchor
@onready var clock: Node3D = $Clock

var _camera_pivot: Node3D
var _camera: Camera3D
var _camera_arm: Node3D
var _angle: float = 0.0

var _sun: DirectionalLight3D
var _moon: DirectionalLight3D
var _world_env: WorldEnvironment
var _env: Environment
var _time_of_day: float = 0.25  # 0=午夜, 0.25=日出, 0.5=正午, 0.75=日落

# 天空 / 雾色关键帧（按 time_of_day 0~1 排列）
var _sky_keys := [
	{ "t": 0.00, "sky": Color(0.02, 0.03, 0.08), "fog": Color(0.02, 0.04, 0.10), "amb": Color(0.05, 0.08, 0.18) },  # 午夜
	{ "t": 0.18, "sky": Color(0.06, 0.08, 0.18), "fog": Color(0.08, 0.10, 0.22), "amb": Color(0.10, 0.14, 0.28) },  # 黎明前
	{ "t": 0.25, "sky": Color(0.85, 0.45, 0.25), "fog": Color(0.55, 0.30, 0.22), "amb": Color(0.40, 0.28, 0.30) },  # 日出橙
	{ "t": 0.35, "sky": Color(0.40, 0.62, 0.95), "fog": Color(0.45, 0.60, 0.85), "amb": Color(0.30, 0.42, 0.60) },  # 上午蓝
	{ "t": 0.50, "sky": Color(0.30, 0.55, 0.95), "fog": Color(0.40, 0.55, 0.85), "amb": Color(0.35, 0.45, 0.65) },  # 正午
	{ "t": 0.65, "sky": Color(0.42, 0.55, 0.92), "fog": Color(0.50, 0.55, 0.80), "amb": Color(0.32, 0.40, 0.58) },  # 下午
	{ "t": 0.75, "sky": Color(0.95, 0.50, 0.28), "fog": Color(0.65, 0.32, 0.25), "amb": Color(0.45, 0.30, 0.32) },  # 日落红
	{ "t": 0.82, "sky": Color(0.20, 0.18, 0.35), "fog": Color(0.15, 0.15, 0.28), "amb": Color(0.18, 0.20, 0.35) },  # 黄昏紫
	{ "t": 1.00, "sky": Color(0.02, 0.03, 0.08), "fog": Color(0.02, 0.04, 0.10), "amb": Color(0.05, 0.08, 0.18) },  # 午夜（与 0 对齐）
]


func _ready() -> void:
	_add_lights()

	var platform := PLATFORM_SCENE.instantiate()
	add_child(platform)

	anchor.rotation_degrees = anchor_tilt_deg

	_setup_camera()


func _add_lights() -> void:
	# 太阳：沿 +X 方向斜照，运行时绕 Z 轴旋转模拟日轨
	_sun = DirectionalLight3D.new()
	_sun.light_energy = 1.4
	_sun.light_color = Color(1.0, 0.97, 0.88)
	_sun.shadow_enabled = true
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	_sun.rotation = Vector3(deg_to_rad(-50.0), deg_to_rad(30.0), 0.0)
	add_child(_sun)

	# 月亮：与太阳相对，亮度低、冷色调
	_moon = DirectionalLight3D.new()
	_moon.light_energy = 0.35
	_moon.light_color = Color(0.55, 0.68, 1.0)
	_moon.shadow_enabled = false
	_moon.rotation = Vector3(deg_to_rad(130.0), deg_to_rad(30.0), 0.0)
	add_child(_moon)

	# 填充光：固定蓝调，避免暗部全黑
	var fill := OmniLight3D.new()
	fill.light_energy = 0.45
	fill.light_color = Color(0.42, 0.55, 0.85)
	fill.position = Vector3(-4.0, 3.0, -3.0)
	fill.omni_range = 14.0
	add_child(fill)

	# 世界环境
	_env = Environment.new()
	_env.background_mode = Environment.BG_COLOR
	_env.background_color = Color(0.02, 0.04, 0.09)
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_color = Color(0.08, 0.14, 0.26)
	_env.ambient_light_energy = 0.8
	_env.fog_enabled = true
	_env.fog_light_color = Color(0.05, 0.12, 0.28)
	_env.fog_light_energy = 0.4
	_env.fog_density = 0.05
	_env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	_world_env = WorldEnvironment.new()
	_world_env.environment = _env
	add_child(_world_env)


func _setup_camera() -> void:
	_camera_pivot = Node3D.new()
	_camera_pivot.position = Vector3(0.0, 1.1, 0.0)
	add_child(_camera_pivot)

	_camera_arm = Node3D.new()
	_camera_arm.position = Vector3(camera_radius, 0.0, 0.0)
	_camera_pivot.add_child(_camera_arm)

	_camera = Camera3D.new()
	_camera.fov = 50.0
	_camera.near = 0.05
	_camera.far = 100.0
	_camera.position = Vector3(0.0, camera_height, 0.0)
	_camera_arm.add_child(_camera)
	_look_at_center()


func _look_at_center() -> void:
	var target := _camera_pivot.global_position
	_camera.look_at(target, Vector3.UP)


func _process(delta: float) -> void:
	# 摄像机圆周
	_angle += delta * rotation_speed
	_camera_pivot.rotation.y = _angle
	_look_at_center()

	# 日夜循环时间推进
	_time_of_day = fmod(_time_of_day + delta / day_night_period, 1.0)
	_update_day_night()


func _update_day_night() -> void:
	# 太阳在 XY 平面圆弧上运动：time=0.25 日出（东 +X），0.5 正午（天顶 +Y），0.75 日落（西 -X），0 午夜（地下 -Y）
	var sun_orbit_angle := (_time_of_day - 0.25) * TAU
	var sun_dir := Vector3(cos(sun_orbit_angle), sin(sun_orbit_angle), 0.0)
	# DirectionalLight3D 沿 -Z 发光；让 -Z 指向 -sun_dir（即从太阳射向场景中心）
	_sun.global_transform.basis = Basis.looking_at(-sun_dir, Vector3.UP)
	# 月亮在相反位置
	_moon.global_transform.basis = Basis.looking_at(sun_dir, Vector3.UP)

	# 太阳高度因子（sun_dir.y > 0 = 地平线以上）
	var sun_height := sun_dir.y
	var day_factor: float = clamp(sun_height, 0.0, 1.0)
	# 地平线附近（|sun_height| 接近 0）时为日出日落
	var dusk_factor: float = clamp(1.0 - abs(sun_height) * 1.6, 0.0, 1.0)

	# 颜色：白天偏白，日出日落偏橙红
	var day_color := Color(1.0, 0.97, 0.88)
	var dusk_color := Color(1.0, 0.55, 0.30)
	_sun.light_color = day_color.lerp(dusk_color, dusk_factor)
	_sun.light_energy = lerp(0.0, 1.6, day_factor)

	# 月亮：夜晚亮，白天为 0
	var night_factor: float = clamp(-sun_height, 0.0, 1.0)
	_moon.light_energy = lerp(0.0, 0.5, night_factor)

	# 天空 / 雾 / 环境光：按关键帧插值
	var keys := _sky_keys
	var i := 0
	while i < keys.size() - 1 and keys[i + 1]["t"] < _time_of_day:
		i += 1
	var k0: Dictionary = keys[i]
	var k1: Dictionary = keys[min(i + 1, keys.size() - 1)]
	var span: float = k1["t"] - k0["t"]
	var tt: float = 0.0 if span <= 0.0 else clamp((_time_of_day - k0["t"]) / span, 0.0, 1.0)
	var sky := (k0["sky"] as Color).lerp(k1["sky"], tt)
	var fog := (k0["fog"] as Color).lerp(k1["fog"], tt)
	var amb := (k0["amb"] as Color).lerp(k1["amb"], tt)

	_env.background_color = sky
	_env.fog_light_color = fog
	_env.ambient_light_color = amb
	_env.ambient_light_energy = lerp(0.35, 1.0, day_factor) + 0.2 * night_factor
	# 重新赋值触发 WorldEnvironment 更新
	_world_env.environment = _env
