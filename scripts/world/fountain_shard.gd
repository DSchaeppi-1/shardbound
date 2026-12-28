extends Node3D
## Interaction point on the fountain rim: channel the Tenth shard to attempt
## the Rebinding (scripts/magic/rebinding.gd).


func _ready() -> void:
	add_to_group("interactable")
	var l := Label3D.new()
	l.text = "The Tenth Shard\n(E) attempt the Rebinding"
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.font_size = 36
	l.pixel_size = 0.005
	l.outline_size = 8
	l.modulate = Color(0.75, 0.88, 1.0)
	l.position.y = 1.6
	add_child(l)


func interact_label() -> String:
	return "Channel the Tenth Shard"


func interact(_player: Node) -> void:
	preload("res://scripts/magic/rebinding.gd").attempt(get_tree(), get_parent().global_position)
