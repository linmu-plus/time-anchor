extends Node3D

## 关卡基类脚本：监听门通过信号，玩家穿过门后自动进入下一关。

## 玩家穿过门时调用，由外部 UI 系统处理通关延迟与场景切换
signal level_completed


func _ready() -> void:
	_connect_doors()


func _connect_doors() -> void:
	# _ready 按子节点先于父节点的顺序调用，door 的 _ready 已先执行并加入 "door" 分组
	for door in get_tree().get_nodes_in_group("door"):
		if not door.player_entered.is_connected(_on_player_entered_door):
			door.player_entered.connect(_on_player_entered_door)


## 玩家穿过门时调用
func _on_player_entered_door() -> void:
	print("[Level] 玩家通过门 → 通关")
	level_completed.emit()
