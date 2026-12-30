extends RefCounted
## How dangerous the land is. Creature levels rise with distance from the Plaza
## (Creature.roll_level uses top_level), and the recommended level for a spot is
## read off the same curve, so the two cannot drift apart.

const RED := Color(1.0, 0.3, 0.25)
const YELLOW := Color(1.0, 0.86, 0.25)
const GREEN := Color(0.42, 0.95, 0.45)


## The highest level a wild creature spawns at here (before the roads' discount).
static func top_level(x: float, z: float) -> float:
	return 4.0 + 42.0 * pow(Vector2(x, z).length() / GameData.WORLD_RADIUS, 1.25)


## Recommended player level at (x, z): x = lowest, y = highest.
static func recommended(x: float, z: float) -> Vector2i:
	var top := top_level(x, z)
	return Vector2i(maxi(1, int(top * 0.35)), maxi(2, int(top * 0.75)))


## 2 = too dangerous (red), 1 = a fair fight (yellow), 0 = easy (green).
static func danger(level: int, band: Vector2i) -> int:
	return 2 if level < band.x else (1 if level <= band.y else 0)


static func color(rank: int) -> Color:
	return [GREEN, YELLOW, RED][rank]


static func words(rank: int) -> String:
	return ["Easy going", "A fair fight", "Too dangerous"][rank]
