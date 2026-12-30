extends RefCounted
## M19 guild spells (data/spells.json). A Riftwalker learns a guild's spells by
## earning its reputation; R casts the equipped one, K cycles through those
## known. Each spell is one of a handful of generic kinds built from the
## existing FX (projectiles, rings, casting glyphs, scorch decals, pillars).

static var _cfg: Dictionary = {}


static func all() -> Dictionary:
	if _cfg.is_empty():
		var d = JSON.parse_string(FileAccess.get_file_as_string("res://data/spells.json"))
		_cfg = d.get("spells", {}) if d is Dictionary else {}
	return _cfg


## Spells the walker knows right now (reputation thresholds), in data order.
static func known() -> Array:
	var out: Array = []
	var sp := all()
	for id in sp:
		var s: Dictionary = sp[id]
		if int(GameState.reputation.get(str(s["guild"]), 0)) >= int(s.get("rep", 10)):
			out.append(id)
	return out


static func _col(s: Dictionary) -> Color:
	return Color.html(str(s.get("color", "#ffffff")))


static func _foes(tree: SceneTree, at: Vector3, r: float) -> Array:
	var out: Array = []
	for n in tree.get_nodes_in_group("creature"):
		var c := n as Creature
		if c and not c.tamed and c.state != Creature.State.DEAD and c.global_position.distance_to(at) <= r:
			out.append(c)
	return out


# BUG (playtest 2026-12-30, docs/PLAYTEST_BUGS.md #3): the "rally" branch reads the same freed
# combat_target and errors.
## Cast `id` from player `p`; returns false if it could not be cast (no mana,
## cooldown). Damage goes through the player's normal hit path.
static func cast(p: Node, id: String) -> bool:
	var s: Dictionary = all().get(id, {})
	if s.is_empty():
		return false
	var cd: Dictionary = p.spell_cd
	if float(cd.get(id, 0.0)) > 0.0:
		return false
	if not GameState.spend_mana(float(s.get("mana", 20)) * GameState.walker_bonus("spell_cost")):
		p._no_mana()
		return false
	cd[id] = float(s.get("cooldown", 5.0))
	p.spells_cast += 1
	if p.body:
		p.body.cast()
	var tree: SceneTree = p.get_tree()
	var col := _col(s)
	var me: Vector3 = p.global_position
	var fwd: Vector3 = p._forward()
	var flat := Vector3(fwd.x, 0.0, fwd.z).normalized()
	var hit: Dictionary = p._ray(60.0)
	var aim: Vector3 = hit.get("position", p.camera.global_position + fwd * 30.0)
	var scale := 1.0 + GameState.level * 0.04
	var dmg := float(s.get("damage", 0.0)) * scale
	var r := float(s.get("radius", 3.0))
	FX.cast_circle(me + Vector3.UP * 1.15 + fwd, fwd, col, 0.9)
	Events.say(str(s["name"]))
	match str(s["kind"]):
		"bolt":
			var mult := 1.0
			if s.has("stack"):
				# Compound Interest: each hit within 6 s adds to the next.
				var now := Time.get_ticks_msec()
				p.spell_stack = (p.spell_stack + 1) if now - p.spell_stack_ms < 6000 else 0
				p.spell_stack_ms = now
				mult += float(s["stack"]) * p.spell_stack
			FX.projectile("light_bolt", me + Vector3.UP * 1.4 + fwd * 0.8, aim)
			FX.spell_ring(aim, col, r)
			for c in _foes(tree, aim, r):
				p._hit_creature(c, dmg * mult, 0.0)
				if s.has("stagger"):
					c.stagger = maxf(c.stagger, float(s["stagger"]))
			FX.scorch(aim, col, r * 0.5)
		"column", "barrage":
			var hits := int(s.get("hits", 1))
			for k in hits:
				var at := aim
				if str(s["kind"]) == "barrage":
					at = aim + Vector3(randf_range(-r, r), 0.0, randf_range(-r, r))
				var power := dmg * (1.0 + float(s.get("grow", 0.0)) * k)
				var area := r if str(s["kind"]) == "column" else 2.0
				tree.create_timer(0.35 + k * 0.4).timeout.connect(func() -> void:
					if area > 2.5:
						FX.spell_beam(at, col)
					else:
						FX.projectile("light_bolt", at + Vector3(0, 14, 0), at, 90.0)
					FX.spell_ring(at, col, area)
					FX.scorch(at, col, area * 0.6)
					for c in _foes(tree, at, area):
						if is_instance_valid(p):
							p._hit_creature(c, power, 0.0))
		"line":
			for c in _foes(tree, me, float(s.get("length", 14.0)) + r):
				var rel: Vector3 = c.global_position - me
				var along := rel.dot(flat)
				if along > 0.0 and along < float(s.get("length", 14.0)) and (rel - flat * along).length() < r:
					p._hit_creature(c, dmg, 0.0)
					c.stagger = maxf(c.stagger, 0.5)
			for k in 5:
				var lp: Vector3 = me + flat * (2.0 + k * 2.8)
				FX.puff(lp, GameData.ground_color(me.x, me.z), 2.0)
				FX.scorch(lp, col, 1.2)
		"cone":
			for c in _foes(tree, me, float(s.get("length", 10.0))):
				var dir: Vector3 = (c.global_position - me).normalized()
				if flat.dot(Vector3(dir.x, 0.0, dir.z).normalized()) > cos(float(s.get("angle", 0.6))):
					p._hit_creature(c, dmg, 0.0)
			FX.sparks(me + Vector3.UP * 1.2 + flat, flat, 2.0)
			for k in 3:
				FX.spell_ring(me + flat * (2.5 + k * 3.0), col, 1.5 + k)
		"nova":
			FX.spell_ring(me, col, r)
			FX.spell_ring(me, col.lightened(0.3), r * 0.6, 0.35)
			for c in _foes(tree, me, r):
				if dmg > 0.0 or s.has("torpor"):
					p._hit_creature(c, dmg, float(s.get("torpor", 0.0)) * scale)
				if s.has("stagger"):
					c.stagger = maxf(c.stagger, float(s["stagger"]))
				if s.has("knock"):
					var away: Vector3 = c.global_position - me
					away.y = 0.0
					c.knock = away.normalized() * float(s["knock"])
					c.stagger = maxf(c.stagger, 0.6)
		"slow":
			FX.spell_ring(me, col, r, 1.2)
			for c in _foes(tree, me, r):
				c.stagger = maxf(c.stagger, float(s.get("time", 2.0)))
				FX.puff(c.global_position, col, 1.5)
		"forget":
			FX.spell_ring(me, col, r, 0.8)
			for c in _foes(tree, me, r):
				FX.spell_aura(c, col, 1.0, 0.8 * float(c.def.get("size", 1.0)))
				c.target = null
				c.state = Creature.State.WANDER
				c._think = float(s.get("time", 4.0))
		"pull":
			FX.spell_ring(aim, col, r * 2.0, 0.6)
			FX.spell_ring(aim, col, r, 0.9)
			for c in _foes(tree, aim, r * 2.0):
				var to: Vector3 = aim - c.global_position
				to.y = 0.0
				c.knock = to.normalized() * minf(to.length() * 3.0, 16.0)
				c.stagger = maxf(c.stagger, 0.7)
				if dmg > 0.0:
					p._hit_creature(c, dmg, 0.0)
		"split":
			var near: Array = _foes(tree, me, float(s.get("range", 30.0)))
			near.sort_custom(func(a, b): return a.global_position.distance_to(aim) < b.global_position.distance_to(aim))
			for i in mini(int(s.get("targets", 2)), near.size()):
				var c: Creature = near[i]
				FX.projectile("light_bolt", me + Vector3.UP * 1.4, c.global_position + Vector3.UP)
				p._hit_creature(c, dmg, 0.0)
		"heal":
			GameState.health = minf(GameState.max_health, GameState.health + float(s.get("heal", 30.0)))
			for t in GameState.tames:
				if is_instance_valid(t) and t.global_position.distance_to(me) < r:
					t.hp = minf(t.max_hp, t.hp + float(s.get("heal", 30.0)) * 2.0)
			FX.spell_ring(me, col, r, 0.9)
			FX.spell_aura(p, col, 1.4)
			if s.has("ward"):
				p.ward_t = float(s["ward"])
				p.ward_reduce = 0.3
		"ward":
			p.ward_t = float(s.get("time", 5.0))
			p.ward_reduce = float(s.get("reduce", 0.5))
			FX.spell_aura(p, col, float(s.get("time", 5.0)), 1.2)
		"rally":
			p.rally_t = float(s.get("time", 10.0))
			p.rally_boost = float(s.get("boost", 1.3))
			var foe: Node3D = p.lock_target if p.lock_target and is_instance_valid(p.lock_target) else p.combat_target
			if foe and is_instance_valid(foe):
				for t in GameState.tames:
					if is_instance_valid(t):
						t.target = foe
						t.state = Creature.State.FOLLOW
			Sound.play("tame", me)
			for t in GameState.tames:
				if is_instance_valid(t):
					FX.spell_aura(t, col, 1.2, float(t.def.get("size", 1.0)))
		"buff":
			p.buff_t = float(s.get("time", 10.0))
			p.buff_mult = float(s.get("boost", 1.3))
			FX.spell_aura(p, col, 1.5, 1.0)
		"sacrifice":
			var cost := GameState.max_health * float(s.get("health_cost", 0.25))
			GameState.health = maxf(1.0, GameState.health - cost)
			FX.projectile("light_bolt", me + Vector3.UP * 1.4, aim)
			for c in _foes(tree, aim, r):
				p._hit_creature(c, dmg, 0.0)
			FX.spell_beam(aim, col, 16.0, 0.4)
			FX.spell_aura(p, Color(0.9, 0.2, 0.15), 0.8)
			FX.add_shake(0.3)
	return true
