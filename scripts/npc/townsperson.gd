extends Node3D
## One named resident of a town (data/towns/*.json). town_life.gd says where
## they are at this minute; this node is the body, the name over the head and
## the conversation. Nobody can hurt them and they block nobody.

var info: Dictionary = {}
var town: Node = null
var body: Node3D = null
var lag := 0.0                  # game minutes behind the timetable (kept talking)
var out_now := false            # in the street (false = behind a door)
var speed := 0.0


func setup(p: Dictionary, t: Node) -> void:
	info = p
	town = t
	name = str(p["id"])
	add_to_group("interactable")
	add_to_group("townsperson")
	body = preload("res://scripts/player/skinned_body.gd").create((p["look"] as Dictionary).duplicate())
	add_child(body)
	body.build(Color.html(str(p["look"]["tunic"])))
	body.scale = Vector3.ONE * float(p["size"])
	if body.get("_bones") is Dictionary:      # no outfit or tool to carry: skip the anchors (perf)
		body._bones.clear()
		body.set_process(false)
	var l := Label3D.new()
	l.text = str(p["name"])
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.font_size = 30
	l.pixel_size = 0.004
	l.outline_size = 9
	l.position.y = 1.9 * float(p["size"]) + 0.35
	l.visibility_range_end = 11.0
	add_child(l)
	show_out(false)


## Behind a door: no drawing, no animation, no prompt.
func show_out(v: bool) -> void:
	out_now = v
	visible = v
	process_mode = Node.PROCESS_MODE_INHERIT if v else Node.PROCESS_MODE_DISABLED


func interact_label() -> String:
	return "Talk to %s" % info["name"] if out_now else ""


func interact(_player: Node) -> void:
	var hud := get_tree().get_first_node_in_group("hud")
	if hud:
		town.talking = self
		hud.open_person(self, town.next_line(self))
