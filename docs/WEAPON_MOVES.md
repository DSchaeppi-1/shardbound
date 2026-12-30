# How weapons are held and swung

Everything is in `data/weapon_moves.json`. No code needs to change for a new weapon model or a new swing.

## Look at it, tune it

```bash
godot --path . res://tools/weapon_studio.tscn
```

Pick a weapon, a body, a gait and a movement. Drag the time with *Playing* off, turn the figure with the mouse, zoom with
the wheel. Change the JSON in any editor and press **F5**: the figure moves by the new numbers at once.

## The parts

| In the file | Says |
|---|---|
| `kinds` | sword, dagger, staff ...: which family it moves like, how long it is, where the fist and the other hand hold it |
| `families` | how it is held standing, walking, running, in the air and riding, and which swings follow each other |
| `swings` | each blow as a few key poses in time |
| `items` | numbers for one single item, where its model differs from its kind |

Standing, a weapon is upright and leans forward. The faster you go, the further it lies down in the direction you move
(`walk`, `run`); in between it is blended. It bobs with the steps and trails a little behind a turn.

## Adding a finished model

1. Save it as `assets/models/equipment/<item id>.glb`. Any size, centered, **longest side along +Z with the blade or head at
   the +Z end, cutting edge towards +X**. Bows and crossbows: +Z the way they shoot, +Y up. Claws: +Z the way the blades
   point, +Y away from the back of the hand.
2. Open the studio and choose the item (it says *(model)*). It is scaled to the `length` of its kind and held at `hold`
   (0 = butt, 1 = tip).
3. If it lies wrong, give the item its own line, for example:

```json
"items": {
	"iron_sword": {"length": 1.05, "hold": 0.14, "turn": [0, 90, 0]}
}
```

`turn` is in degrees around X, Y, Z. For an exact grip, put an empty node named `Grip` (and `OffGrip` for the second hand) in
the model; it wins over `hold` and `off`.

Until a model is there, the one built in code is used. All swings work with both.

## Adding or changing a swing

A key says where the fist is (`hand`, from its shoulder, in arm lengths), where the weapon points (`point`) and where the edge
faces (`edge`), all as `[right, up, forward]`. It may also turn the body (`twist`, `lean`), set the feet apart (`step`), put
the other hand on the weapon (`haft: 1`) or somewhere (`other`). It only needs to say what changes from the key before. The
start and the way back to the hold are filled in. `time` is an easy pace in seconds; a faster weapon squeezes it. `hit` is when
it lands: that is when damage falls, wood splits and an arrow leaves the string, so `time` x `hit` is how long a weapon takes
to answer the button. Lower `hit` (and the `t` of the key before it) for a snappier blow.

Put the swing's name into a family's `swings`. A new kind of weapon needs a line in `kinds`, and a family if it moves unlike
the others.

## When a blow counts

`player.gd` `attack()` starts the swing; `_land_blow()` runs when it lands and looks then at who is in reach. A roll, a spell,
changing weapons or falling breaks it off (`drop_blow()`). Bandits start their swing so that it lands exactly at the end of
their wind-up (`bandit.gd` `_time_swing`). From the saddle nothing changed: a mount's moves have their own wind-up.

## In the code

`scripts/player/weapon_moves.gd` reads the file and gives the pose of the moment. `skinned_body.gd` (`_pose_arms`) and
`riftwalker_body.gd` (`_pose_rig`) put their arms into it after the walking clip. Elbow, forearm, wrist and the second hand
are solved, so every character model holds every weapon. `body.tip_at()` is the tip of the weapon in the world.
