extends Node3D
## A guild's envoy: gives and takes quests. Shows "!" when a quest is available
## and "?" when one is ready to turn in. E opens the quest dialog.
##
## Envoys live a planned day like everybody else (data/towns/*.json, "envoy"):
## town_life.gd moves this body through the streets, and interiors.gd seats a
## likeness (dress) in whatever room they are in. While they are behind a door
## this node waits at that door, so the compass and the map still find them.
## Their banner and board stay by the Plaza road (envoy_post.gd).

const Body := preload("res://scripts/player/skinned_body.gd")
const SideQuests := preload("res://scripts/npc/side_quests.gd")
const Person := preload("res://scripts/npc/townsperson.gd")

var guild: Dictionary = {}
var marker: Label3D
var body: Node3D = null
var post: Node3D = null
# As in townsperson.gd, for town_life.gd:
var info: Dictionary = {}
var town: Node = null
var temple: Dictionary = {}
var lag := 0.0
var speed := 0.0
var out_now := true
var sitting := false
var receiving := true            # standing at the post by the Plaza road


func setup(g: Dictionary) -> void:
	guild = g
	add_to_group("interactable")
	add_to_group("guild_npc")
	var name_l := Label3D.new()
	name_l.text = "%s\n<%s>" % [g["npc"], g["name"]]
	name_l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	name_l.font_size = 40
	name_l.pixel_size = 0.005
	name_l.outline_size = 10
	name_l.position.y = 2.7
	name_l.visibility_range_end = 45.0
	add_child(name_l)
	marker = Label3D.new()
	marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	marker.font_size = 140
	marker.pixel_size = 0.006
	marker.outline_size = 16
	marker.modulate = Color(1.0, 0.85, 0.1)
	marker.no_depth_test = true
	marker.position.y = 3.7
	add_child(marker)
	Events.quest_updated.connect(refresh)
	Events.inventory_changed.connect(refresh)
	refresh()


## The person of the character map steps into the role (town_life.gd _ready).
func embody(p: Dictionary, t: Node) -> void:
	info = p
	town = t
	body = dress(guild, p)
	add_child(body)
	_clothe(body, guild)
	add_to_group("has_side_mark")
	show_side_mark()


## Their own favour, beside the guild's quests.
func show_side_mark() -> void:
	SideQuests.mark(self, town.main.side_quests.marks.get(info["id"], ""), 4.45 if marker.text != "" else 3.6)


## A body with the envoy's own face; put it in the tree, then _clothe it.
static func dress(g: Dictionary, p: Dictionary) -> Node3D:
	var look: Dictionary = p["look"] if p.has("look") else Body.random_look(hash(str(g.get("id", ""))))
	look = look.duplicate()
	look["w"] = clampf(float(look.get("w", 1.0)), 0.92, 1.08)      # the guild outfit is cut for nobody in particular
	look["h"] = float(p.get("size", 1.0))
	var b: Node3D = Body.create(look)
	b.name = "Body"
	return b


static func _clothe(b: Node3D, g: Dictionary) -> void:
	var t: Array = g["tint"]
	b.build(Color(t[0], t[1], t[2]).darkened(0.1))
	b.dress(GameData._load("outfits.json").get(str(g.get("id", "")), {}))   # M19 guild outfit
	b.scale = Vector3.ONE * 1.08 * float(b.look.get("h", 1.0))


func show_out(v: bool) -> void:
	out_now = v
	visible = v
	process_mode = Node.PROCESS_MODE_INHERIT if v else Node.PROCESS_MODE_DISABLED


func sit(v: bool) -> void:
	if v != sitting and body != null and body.get("skel") != null:
		sitting = v
		Person.pose(body, "sit" if v else "", 1.08)


func ready_quests() -> Array:
	var out: Array = []
	for key in GameState.active_quests:
		if GameState.active_quests[key]["guild"] == guild["id"] and GameState.quest_ready(key):
			out.append(key)
	return out


func refresh() -> void:
	if ready_quests().size() > 0:
		marker.text = "?"
	elif GameState.available_quests(guild["id"]).size() > 0:
		marker.text = "!"
	else:
		marker.text = ""
	if post:
		post.show_away(not receiving)


func interact_label() -> String:
	return "Talk to %s" % guild.get("npc", "the envoy") if out_now else ""


func interact(_player: Node) -> void:
	var hud := get_tree().get_first_node_in_group("hud")
	if hud:
		if town:
			town.talking = self
		hud.open_npc(self)
