extends Control
## Compass strip (top centre): heading ticks + cardinal letters and markers for
## quest givers (! available / ? ready), guardian altars, an active boss and
## the player's nearest structure. Shows +-SPAN radians around the heading.

const SPAN := PI * 0.5
var player: Node3D


func _ready() -> void:
	custom_minimum_size = Vector2(560, 38)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## Camera heading: 0 = north (-Z), PI/2 = east (+X).
func heading() -> float:
	if player == null or player.get("camera") == null:
		return 0.0
	var f: Vector3 = -player.camera.global_transform.basis.z
	return atan2(f.x, -f.z)


static func bearing(from: Vector3, to: Vector3) -> float:
	var d := to - from
	return atan2(d.x, -d.z)


## Screen x (0..width) of a world bearing, or -1 when outside the strip.
func x_for(b: float) -> float:
	var rel := wrapf(b - heading(), -PI, PI)
	if absf(rel) > SPAN:
		return -1.0
	return size.x * 0.5 + rel / SPAN * size.x * 0.5


## [{pos, color, text}] for everything worth pointing at.
## Towns where a quest under way wants you: to hand it in, or because what it
## asks for lives there.
static func quest_towns() -> Array:
	var out: Array = []
	for key: String in GameState.active_quests:
		var q := GameState.quest_def(GameState.active_quests[key]["id"]).duplicate()
		var ready := GameState.quest_ready(key)
		if ready:
			q["turn_in"] = GameState.quest_turn_in_guild(key)
		var i: int = preload("res://scripts/items/sources.gd").guild_for(q, ready)
		if i >= 0 and not out.has(GameData.town_centre(i)):
			out.append(GameData.town_centre(i))
	return out


func markers() -> Array:
	var out: Array = []
	if player == null:
		return out
	# Altars lie in the same direction as their towns: drawn first and small, so
	# that they never cover a quest mark.
	for a in get_tree().get_nodes_in_group("boss_altar"):
		out.append({"pos": a.global_position, "color": Color(0.9, 0.3, 0.25, 0.75), "text": "◆", "size": 11 if a.global_position.distance_to(player.global_position) > 400.0 else 15})
	for n in get_tree().get_nodes_in_group("guild_npc") + get_tree().get_nodes_in_group("envoy_post"):
		var mk: String = n.marker.text if n.get("marker") and n.marker.visible else ""
		if mk != "":
			out.append({"pos": n.global_position, "color": Color(1.0, 0.85, 0.2), "text": mk})
	for sq in get_tree().get_nodes_in_group("side_quests"):
		for sp: Vector3 in sq.points():
			out.append({"pos": sp, "color": sq.BLUE, "text": "?"})
	for at: Vector3 in quest_towns():
		if at.distance_to(player.global_position) > 160.0:      # nearer than that the people have marks of their own
			out.append({"pos": at, "color": Color(1.0, 0.85, 0.2), "text": "◎", "size": 20, "clear": true})
	for ls in get_tree().get_nodes_in_group("ley_spring"):
		if ls.charge >= 1.0 and ls.global_position.distance_to(player.global_position) < 400.0:
			out.append({"pos": ls.global_position, "color": GameData.element_color(ls.element), "text": "✦"})
	for rs in get_tree().get_nodes_in_group("ruin_site"):
		if not rs.read and rs.global_position.distance_to(player.global_position) < 300.0:
			out.append({"pos": rs.global_position, "color": Color(0.7, 0.85, 1.0), "text": "?"})
	for en in get_tree().get_nodes_in_group("explorer_note"):
		if not en.read and en.global_position.distance_to(player.global_position) < 200.0:
			out.append({"pos": en.global_position, "color": Color(1.0, 0.82, 0.5), "text": "?"})
	for bc in get_tree().get_nodes_in_group("bandit_camp"):      # M24: camps within sight
		if bc.global_position.distance_to(player.global_position) < 320.0 and GameState.bandit_camp_state(bc.site["id"]) != "looted":
			out.append({"pos": bc.global_position, "color": Color(0.95, 0.3, 0.2) if GameState.bandit_camp_state(bc.site["id"]) == "" else Color(1.0, 0.85, 0.3), "text": "⚔"})
	var boss = get_tree().get_first_node_in_group("hud").get("boss") if get_tree().get_first_node_in_group("hud") else null
	if boss and is_instance_valid(boss):
		out.append({"pos": boss.global_position, "color": Color(0.8, 0.4, 1.0), "text": "☠"})
	var home: Node3D = null
	for s in GameState.structures:
		if is_instance_valid(s) and (home == null or s.global_position.distance_to(player.global_position) < home.global_position.distance_to(player.global_position)):
			home = s
	if home:
		out.append({"pos": home.global_position, "color": Color(0.45, 0.95, 0.55), "text": "⌂"})
	return out


func _process(_dt: float) -> void:
	queue_redraw()


func _draw() -> void:
	var w := size.x
	var h := size.y
	draw_rect(Rect2(0, 0, w, h), Color(0.05, 0.06, 0.09, 0.6))
	draw_rect(Rect2(0, h - 2, w, 2), Color(0.95, 0.78, 0.4, 0.5))
	var font := get_theme_default_font()
	var names := {0: "N", 45: "NE", 90: "E", 135: "SE", 180: "S", 225: "SW", 270: "W", 315: "NW"}
	for deg in range(0, 360, 15):
		var x := x_for(deg_to_rad(deg))
		if x < 0.0:
			continue
		var major := deg % 45 == 0
		draw_line(Vector2(x, h - 2), Vector2(x, h - (12.0 if major else 6.0)), Color(1, 1, 1, 0.7 if major else 0.35), 1.0)
		if names.has(deg):
			var txt: String = names[deg]
			var fs := 16 if txt.length() == 1 else 12
			var tw := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			draw_string(font, Vector2(x - tw * 0.5, 17), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs,
				Color(1.0, 0.85, 0.45) if deg == 0 else Color(1, 1, 1, 0.85))
	for m in markers():
		var x := x_for(bearing(player.global_position, m["pos"]))
		if x < 0.0:
			continue
		var dist := player.global_position.distance_to(m["pos"])
		var txt: String = m["text"]
		var big := int(m.get("size", 15))
		var tw := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, big).x
		draw_string_outline(font, Vector2(x - tw * 0.5, 33), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, big, 4, Color(0, 0, 0, 0.9))
		draw_string(font, Vector2(x - tw * 0.5, 33), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, big, m["color"] * Color(1, 1, 1, 1.0 if m.get("clear", false) else clampf(1.2 - dist / 900.0, 0.45, 1.0)))
	draw_line(Vector2(w * 0.5, 0), Vector2(w * 0.5, 5), Color(1.0, 0.85, 0.45), 2.0)
