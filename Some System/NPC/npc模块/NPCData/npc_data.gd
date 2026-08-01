# npc_data.gd
class_name NPCData extends Resource

@export var npc_name : String = "NPC"
@export var move_speed : float = 2.5
@export var rotation_speed : float = 10.0
# 改为 NodePath，不再直接引用节点
@export var patrol_path_node : NodePath
@export var patrol_wait_time : float = 2.0
@export var chase_speed : float = 4.5
@export var detection_range : float = 8.0
@export var dialogue_lines : Array[String] = []
@export var is_talkable : bool = true
