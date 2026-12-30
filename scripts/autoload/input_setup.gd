class_name InputSetup
## Registers the input map in code so project.godot stays readable.

const KEYS := {
	"move_forward": [KEY_W, KEY_UP], "move_back": [KEY_S, KEY_DOWN],
	"move_left": [KEY_A, KEY_LEFT], "move_right": [KEY_D, KEY_RIGHT],
	"jump": [KEY_SPACE], "sprint": [KEY_SHIFT], "descend": [KEY_CTRL],
	"interact": [KEY_E], "ability_q": [KEY_Q], "ability_f": [KEY_F],
	"eat": [KEY_X], "tame_follow": [KEY_G], "tame_breed": [KEY_H], "tame_load": [KEY_V], "tame_unload": [KEY_U], "tame_attack": [KEY_SEMICOLON], "tame_stance": [KEY_APOSTROPHE], "tame_abilities": [KEY_BACKSLASH],
	"build_mode": [KEY_B], "build_next": [KEY_BRACKETRIGHT], "build_prev": [KEY_BRACKETLEFT],
	"build_rotate": [KEY_R], "build_tier": [KEY_T],
	"craft_menu": [KEY_C], "quest_log": [KEY_J], "help": [KEY_F1], "settings_menu": [KEY_F2], "coop_menu": [KEY_F3],
	"summon": [KEY_Z], "creature_ability": [KEY_N], "dodge": [KEY_ALT], "artifact_cycle": [KEY_Y], "save": [KEY_F5], "load": [KEY_F9], "toggle_mouse": [KEY_TAB], "pause": [KEY_ESCAPE], "world_map": [KEY_M], "inventory": [KEY_I], "spellbook": [KEY_L], "engrams": [KEY_O], "spell_wheel": [KEY_T], "spell_1": [KEY_7], "spell_2": [KEY_8], "spell_3": [KEY_9], "spell_4": [KEY_0], "quick_2": [KEY_COMMA], "quick_3": [KEY_PERIOD], "quick_4": [KEY_SLASH], "guild_spell": [KEY_R], "spell_cycle": [KEY_K],
	"slot_1": [KEY_1], "slot_2": [KEY_2], "slot_3": [KEY_3], "slot_4": [KEY_4], "slot_5": [KEY_5], "slot_6": [KEY_6],
}


## Gamepad layout (Xbox naming): sticks move / look, A jump, B dodge, X interact,
## Y summon, LB spell, RB ultimate, RT attack, LT sprint, D-pad eat / follow /
## artifact / build, Start pause, Back quest log.
const PAD_BUTTONS := {
	"jump": JOY_BUTTON_A, "dodge": JOY_BUTTON_B, "interact": JOY_BUTTON_X, "summon": JOY_BUTTON_Y,
	"ability_q": JOY_BUTTON_LEFT_SHOULDER, "ability_f": JOY_BUTTON_RIGHT_SHOULDER,
	"eat": JOY_BUTTON_DPAD_DOWN, "tame_follow": JOY_BUTTON_DPAD_LEFT, "artifact_cycle": JOY_BUTTON_DPAD_RIGHT,
	"build_mode": JOY_BUTTON_DPAD_UP, "pause": JOY_BUTTON_START, "quest_log": JOY_BUTTON_BACK,
	"lock_on": JOY_BUTTON_RIGHT_STICK, "creature_ability": JOY_BUTTON_LEFT_STICK,
}
const PAD_AXES := {
	"move_left": [JOY_AXIS_LEFT_X, -1.0], "move_right": [JOY_AXIS_LEFT_X, 1.0],
	"move_forward": [JOY_AXIS_LEFT_Y, -1.0], "move_back": [JOY_AXIS_LEFT_Y, 1.0],
	"look_left": [JOY_AXIS_RIGHT_X, -1.0], "look_right": [JOY_AXIS_RIGHT_X, 1.0],
	"look_up": [JOY_AXIS_RIGHT_Y, -1.0], "look_down": [JOY_AXIS_RIGHT_Y, 1.0],
	"attack": [JOY_AXIS_TRIGGER_RIGHT, 1.0], "sprint": [JOY_AXIS_TRIGGER_LEFT, 1.0],
}


static func register_pad() -> void:
	for action in PAD_BUTTONS:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		var jb := InputEventJoypadButton.new()
		jb.button_index = PAD_BUTTONS[action]
		InputMap.action_add_event(action, jb)
	for action in PAD_AXES:
		if not InputMap.has_action(action):
			InputMap.add_action(action, 0.2)
		var jm := InputEventJoypadMotion.new()
		jm.axis = PAD_AXES[action][0]
		jm.axis_value = PAD_AXES[action][1]
		InputMap.action_add_event(action, jm)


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
	if not InputMap.has_action("cast_ready"):
		InputMap.add_action("cast_ready")
		var mr := InputEventMouseButton.new()
		mr.button_index = MOUSE_BUTTON_RIGHT
		InputMap.action_add_event("cast_ready", mr)
	if not InputMap.has_action("lock_on"):
		InputMap.add_action("lock_on")
		var mm := InputEventMouseButton.new()
		mm.button_index = MOUSE_BUTTON_MIDDLE
		InputMap.action_add_event("lock_on", mm)
	register_pad()
