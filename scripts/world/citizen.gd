extends Node3D
## One citizen: a Riftwalker rig in a plain robe that walks a street and can be hurt.

var body: Node3D
var dir := Vector3.FORWARD
var speed := 1.4
var hp := 40.0
var fleeing := false
var manager: Node = null


func setup(robe: Color, max_hp: float, mgr: Node) -> void:
	add_to_group("citizen")
	hp = max_hp
	manager = mgr
	body = preload("res://scripts/player/skinned_body.gd").create(preload("res://scripts/player/skinned_body.gd").random_look(get_instance_id()))
	add_child(body)
	body.build(robe)
	body.scale = Vector3.ONE * float(body.look.get("h", 1.0))


func take_damage(amount: float, _torpor: float, _attacker: Node) -> void:
	hp -= amount
	FX.damage_number(global_position + Vector3.UP * 2.0, amount, "hurt")
	if hp <= 0.0:
		if manager:
			manager.citizen_fell(self)
		queue_free()
