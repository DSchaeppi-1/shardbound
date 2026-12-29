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
var sitting := false
var temple: Dictionary = {}      # the plot of their guild's temple, for the height of its floor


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


## Down onto a bench, or up from it.
func sit(v: bool) -> void:
	if v == sitting or body.skel == null:
		return
	sitting = v
	if v:
		settle("sit")
	else:
		body.position = Vector3.ZERO
		body.skel.reset_bone_poses()
		body.anim.play()


## Indoors: sits on a chair, lies in bed, or stands about.
func settle(how: String) -> void:
	body.animate(0.0, 0.0, true)
	if how == "sleep":
		body.rotation.x = -PI * 0.5              # flat on the back, head on the pillow
		body.position = Vector3(0, 0.12, 0.82 * float(info["size"]))
		body.anim.pause()
	elif how == "sit" and body.skel:
		body.anim.advance(0.0)
		body.anim.pause()
		for s: String in ["Left", "Right"]:
			for b: Array in [["UpLeg", -1.45], ["Leg", 1.45], ["Arm", 0.0]]:
				var i: int = body.skel.find_bone(s + str(b[0]))
				body.skel.set_bone_pose_rotation(i, body.skel.get_bone_pose_rotation(i) * Quaternion(Vector3.RIGHT, float(b[1])))
		body.position.y = -0.38 * float(info["size"])


func interact_label() -> String:
	return "Talk to %s" % info["name"] if out_now else ""


func interact(_player: Node) -> void:
	var hud := get_tree().get_first_node_in_group("hud")
	if hud:
		town.talking = self
		hud.open_person(self, town.next_line(self))
