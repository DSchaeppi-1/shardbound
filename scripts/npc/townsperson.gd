extends Node3D
## One named resident of a town (data/towns/*.json). town_life.gd says where
## they are at this minute; this node is the body, the name over the head and
## the conversation. Nobody can hurt them and they block nobody.

const SideQuests := preload("res://scripts/npc/side_quests.gd")

var info: Dictionary = {}
var town: Node = null
var body: Node3D = null
var lag := 0.0                  # game minutes behind the timetable (kept talking)
var out_now := false            # in the street (false = behind a door)
var speed := 0.0
var sitting := false
var envoy: Node3D = null         # guild_npc.gd, if this is the guild's envoy at home or at work
var temple: Dictionary = {}      # the plot of their guild's temple, for the height of its floor


func setup(p: Dictionary, t: Node) -> void:
	info = p
	town = t
	name = str(p["id"])
	add_to_group("interactable")
	add_to_group("townsperson")
	if p.has("envoy"):                        # indoors only: in the street guild_npc.gd is their body
		envoy = t.envoy_of(p)
	if envoy:
		body = envoy.dress(envoy.guild, p)
		add_child(body)
		envoy._clothe(body, envoy.guild)
	else:
		body = preload("res://scripts/player/skinned_body.gd").create((p["look"] as Dictionary).duplicate())
		add_child(body)
		body.build(Color.html(str(p["look"]["tunic"])))
		body.scale = Vector3.ONE * float(p["size"])
		for grown: Node3D in [body.get("hair_node"), body.get("beard_node")]:      # painted scalp is enough from far off
			if grown:
				(grown.get_child(0) as GeometryInstance3D).visibility_range_end = 50.0
	if envoy == null and body.get("_bones") is Dictionary:      # no outfit or tool to carry: skip the anchors (perf)
		body._bones.clear()
		body.set_process(false)
	var l := Label3D.new()
	l.text = str(envoy.guild["npc"]) if envoy else str(p["name"])
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.font_size = 30
	l.pixel_size = 0.004
	l.outline_size = 9
	l.position.y = 1.9 * float(p["size"]) + 0.35
	l.visibility_range_end = 11.0
	add_child(l)
	add_to_group("has_side_mark")
	show_side_mark()
	show_out(false)


func show_side_mark() -> void:
	SideQuests.mark(self, town.main.side_quests.marks.get(info["id"], ""), 2.15 * float(info["size"]) + 0.45)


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
	pose(body, "sit" if v else "", float(info["size"]))


## Indoors: sits on a chair, lies in bed, or stands about.
func settle(how: String) -> void:
	pose(body, how, float(info["size"]))


## Holds a body in "sit" or "sleep"; anything else lets it stand up again.
static func pose(b: Node3D, how: String, size: float) -> void:
	b.rotation = Vector3.ZERO
	b.position = Vector3.ZERO
	if b.get("skel") and not b.anim.is_playing():
		b.skel.reset_bone_poses()
		b.anim.play()
	b.animate(0.0, 0.0, true)
	if how == "sleep":
		b.rotation.x = -PI * 0.5              # flat on the back, head on the pillow
		b.position = Vector3(0, 0.12, 0.82 * size)
		if b.get("anim"):
			b.anim.pause()
	elif how == "sit" and b.get("skel"):
		b.anim.advance(0.0)
		b.anim.pause()
		for s: String in ["Left", "Right"]:
			for j: Array in [["UpLeg", -1.45], ["Leg", 1.45], ["Arm", 0.0]]:
				var i: int = b.skel.find_bone(s + str(j[0]))
				b.skel.set_bone_pose_rotation(i, b.skel.get_bone_pose_rotation(i) * Quaternion(Vector3.RIGHT, float(j[1])))
		b.position.y = -0.38 * size


func interact_label() -> String:
	if not out_now:
		return ""
	return "Talk to %s%s" % [envoy.guild["npc"] if envoy else info["name"], "  (shop)" if not preload("res://scripts/npc/trade.gd").shop_of(str(info["id"])).is_empty() else ""]


func interact(_player: Node) -> void:
	var hud := get_tree().get_first_node_in_group("hud")
	if hud:
		town.talking = self
		if envoy:
			hud.open_npc(envoy)
			return
		var heard := GameState.tell(str(info.get("id", name)))
		hud.open_person(self, {"text": heard, "left": 0} if heard != "" else town.next_line(self))
