class_name InputSetup
## Registers the input map in code so project.godot stays readable.

const KEYS := {
	"move_forward": [KEY_W, KEY_UP], "move_back": [KEY_S, KEY_DOWN],
	"move_left": [KEY_A, KEY_LEFT], "move_right": [KEY_D, KEY_RIGHT],
	"jump": [KEY_SPACE], "sprint": [KEY_SHIFT], "descend": [KEY_CTRL],
	"interact": [KEY_E], "ability_q": [KEY_Q], "ability_f": [KEY_F],
	"eat": [KEY_X], "tame_follow": [KEY_G], "tame_breed": [KEY_H], "tame_load": [KEY_V], "tame_unload": [KEY_U],
	"build_mode": [KEY_B], "build_next": [KEY_BRACKETRIGHT], "build_prev": [KEY_BRACKETLEFT],
	"build_rotate": [KEY_R], "build_tier": [KEY_T],
	"craft_menu": [KEY_C], "quest_log": [KEY_J], "help": [KEY_F1], "settings_menu": [KEY_F2], "coop_menu": [KEY_F3],
	"summon": [KEY_Z], "dodge": [KEY_ALT], "artifact_cycle": [KEY_Y], "save": [KEY_F5], "load": [KEY_F9], "toggle_mouse": [KEY_TAB], "pause": [KEY_ESCAPE],
	"slot_1": [KEY_1], "slot_2": [KEY_2], "slot_3": [KEY_3], "slot_4": [KEY_4], "slot_5": [KEY_5], "slot_6": [KEY_6],
}


## Idempotent: a second call (main.gd after the Settings autoload) changes nothing,
## so rebound keys survive. force = re-add the defaults (used by reset).
static func register(force: bool = false) -> void:
	if not force and InputMap.has_action("move_forward") and not InputMap.action_get_events("move_forward").is_empty():
		return
	for action in KEYS:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		for k in KEYS[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = k
			InputMap.action_add_event(action, ev)
	if not InputMap.has_action("attack"):
		InputMap.add_action("attack")
		var mb := InputEventMouseButton.new()
		mb.button_index = MOUSE_BUTTON_LEFT
		InputMap.action_add_event("attack", mb)
