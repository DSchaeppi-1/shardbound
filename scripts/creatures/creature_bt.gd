extends RefCounted
## Creature behaviour trees from data/behaviours.json.
## Built-in runner (always available) and, when the LimboAI GDExtension
## (limbonaut/limboai, MIT) is installed, a builder that turns the same JSON
## into a LimboAI BehaviorTree run by a BTPlayer in MANUAL update mode.
## Leaf nodes call Creature.bt_<name>(arg) and succeed when it returns true.

const DATA := "res://data/behaviours.json"
static var _trees: Dictionary = {}
static var _leaf_script: GDScript = null


static func trees() -> Dictionary:
	if _trees.is_empty():
		var d = JSON.parse_string(FileAccess.get_file_as_string(DATA))
		_trees = d.get("trees", {}) if d is Dictionary else {}
	return _trees


static func tree_for(c: Node) -> String:
	if c.get("tamed"):
		return "tame"
	var t := "wild_" + str(c.get("def").get("temperament", "passive"))
	return t if trees().has(t) else "wild_passive"


static func limbo_available() -> bool:
	return ClassDB.class_exists("BTPlayer") and ClassDB.class_exists("BTAction")


# ------------------------------------------------------------------ built-in

static func run(node: Dictionary, c: Node) -> bool:
	if node.has("sel"):
		for ch: Dictionary in node["sel"]:
			if run(ch, c):
				return true
		return false
	if node.has("seq"):
		for ch: Dictionary in node["seq"]:
			if not run(ch, c):
				return false
		return true
	if node.has("ok"):
		run(node["ok"], c)
		return true
	if node.has("not"):
		return not run(node["not"], c)
	if node.has("ref"):
		return run(trees().get(node["ref"], {}), c)
	var leaf: String = node.get("cond", node.get("act", ""))
	return leaf != "" and bool(c.call("bt_" + leaf, node.get("arg")))


static func tick(c: Node) -> bool:
	return run(trees().get(tree_for(c), {}), c)


# ------------------------------------------------------------------ LimboAI

## A generic BTAction compiled at runtime (only when LimboAI exists, so this
## file never references LimboAI classes statically).
static func _leaf() -> GDScript:
	if _leaf_script == null:
		_leaf_script = GDScript.new()
		_leaf_script.source_code = """extends BTAction
@export var method := ""
@export var arg: Variant = null
func _generate_name() -> String:
	return method
func _tick(_delta: float) -> Status:
	return SUCCESS if bool(agent.call("bt_" + method, arg)) else FAILURE
"""
		_leaf_script.reload()
	return _leaf_script


static func build_task(node: Dictionary) -> Object:
	var t: Object
	if node.has("sel") or node.has("seq"):
		t = ClassDB.instantiate("BTSelector" if node.has("sel") else "BTSequence")
		for ch: Dictionary in node.get("sel", node.get("seq", [])):
			t.call("add_child", build_task(ch))
	elif node.has("ok") or node.has("not"):
		t = ClassDB.instantiate("BTAlwaysSucceed" if node.has("ok") else "BTInvert")
		t.call("add_child", build_task(node.get("ok", node.get("not"))))
	elif node.has("ref"):
		t = build_task(trees().get(node["ref"], {}))
	else:
		t = _leaf().new()
		t.set("method", node.get("cond", node.get("act", "")))
		t.set("arg", node.get("arg"))
	return t


static func make_player(tree_name: String) -> Node:
	var bt: Resource = ClassDB.instantiate("BehaviorTree")
	bt.call("set_root_task", build_task(trees().get(tree_name, {})))
	var p: Node = ClassDB.instantiate("BTPlayer")
	p.name = "BTPlayer"
	p.set("update_mode", ClassDB.class_get_integer_constant("BTPlayer", "MANUAL"))
	p.set("behavior_tree", bt)
	p.set_meta("tree", tree_name)
	return p
