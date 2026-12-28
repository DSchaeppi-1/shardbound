extends RefCounted
## Summoning: spend mana to call a spirit of the land's own element - a
## glowing, temporary ally of that element's native species (data/mana.json
## "summons"). It follows and fights like a tame, is never saved, and fades
## when its time runs out. One spirit at a time.

static func active_spirit(tree: SceneTree) -> Creature:
	for n in tree.get_nodes_in_group("spirit"):
		if is_instance_valid(n) and n.state != Creature.State.DEAD:
			return n
	return null


static func summon(player: Node3D) -> Creature:
	var cfg := GameData.mana_cfg
	var tree := player.get_tree()
	var old := active_spirit(tree)
	if old:
		Events.say("Your %s already walks beside you" % old.display_name())
		return null
	var el := GameData.element_at(player.global_position.x, player.global_position.z)
	var species := str(cfg.get("summons", {}).get(el, "vault_hound"))
	if not GameData.species.has(species):
		return null
	if not GameState.spend_mana(GameData.mana_cost("summon")):
		if player.has_method("_no_mana"):
			player._no_mana()
		return null
	var c := Creature.new()
	c.setup(species, GameState.level + int(cfg.get("summon_level_bonus", 2)))
	var fwd: Vector3 = -player.camera.global_transform.basis.z if player.get("camera") else Vector3.FORWARD
	fwd.y = 0.0
	var at: Vector3 = player.global_position + fwd.normalized() * 3.5
	at.y = GameData.height(at.x, at.z) + 0.4
	var spawner: Node = tree.current_scene.get("spawner") if tree.current_scene else null
	(spawner if spawner else tree.current_scene).add_child(c)
	c.global_position = at
	c.make_spirit(el, float(cfg.get("summon_life", 60.0)))
	_circle(tree, at, GameData.element_color(el))
	FX.play("nature_nova" if el == "verdance" else ("meteor" if el == "ember" else ("shadow_nova" if el == "gloom" else "mind_nova")), at, 1.2)
	Sound.play("cast", at)
	Events.say("A %s answers your call" % c.display_name())
	GameState.notify("summon", el)
	return c


## Glowing summoning circle on the ground that flares and fades.
static func _circle(tree: SceneTree, at: Vector3, col: Color) -> void:
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 1.8
	tm.outer_radius = 2.0
	tm.rings = 48
	ring.mesh = tm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = col
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = 4.0
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring.material_override = m
	tree.current_scene.add_child(ring)
	ring.global_position = at + Vector3.UP * 0.05
	ring.scale = Vector3(0.2, 0.2, 0.2)
	var tw := ring.create_tween()
	tw.tween_property(ring, "scale", Vector3.ONE * 1.3, 0.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(m, "albedo_color:a", 0.0, 1.2)
	tw.tween_callback(ring.queue_free)
