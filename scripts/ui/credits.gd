extends RefCounted
## Who made what, for the credits page: read from assets/CREDITS.md, so the page
## and the file can't disagree. When exporting, include *.md beside the *.json of
## data/. The icons' license (CC BY 3.0) asks for their names to be shown: if the
## file is missing that line is shown all the same.

const FILE := "res://assets/CREDITS.md"
const MUST := ["Icons", "game-icons.net — https://game-icons.net, by Lorc, Delapouite, Caro Asercion, DarkZaitzev, Faithtoken, Irongamer, John Redman, Lucas, Rihlsul, Sbed, Skoll, Willdabeast; recoloured", "CC BY 3.0 (https://creativecommons.org/licenses/by/3.0/)"]


## [[what, by whom, license], ...], one a line of the table, same sources joined.
static func entries() -> Array:
	var out: Array = []
	var seen := {}
	for line: String in FileAccess.get_file_as_string(FILE).split("\n"):
		if not line.begins_with("|") or line.begins_with("|---") or line.begins_with("| Files"):
			continue
		var c := line.trim_prefix("|").trim_suffix("|").split("|")
		if c.size() < 2:
			continue
		var by := c[1].strip_edges().replace("`", "")
		var license := c[2].strip_edges() if c.size() > 2 else "CC0"
		var who := by.get_slice(" — ", 0).get_slice(" - ", 0)
		if by.begins_with("Original") or by.begins_with("Recoloured"):
			continue
		if license == "CC0":
			if seen.has(who):
				seen[who][0] += 1
				continue
			seen[who] = [1, out.size()]
		out.append([kind_of(c[0]), by, license])
	for who: String in seen:
		var e: Array = out[seen[who][1]]
		if int(seen[who][0]) > 1:
			e[0] = "%s and %d more files" % [e[0], int(seen[who][0]) - 1]
			e[1] = str(e[1]).get_slice(" — ", 0) + " — " + str(e[1]).get_slice("https://", 1).get_slice("/", 0)
	if not out.any(func(e: Array) -> bool: return str(e[2]).begins_with("CC BY")):
		out.push_front(MUST)
	return out


static func kind_of(files: String) -> String:
	for k: Array in [["/ui/", "Icons"], ["/characters/", "Characters and their movements"], ["/plants/", "Plants"], ["/rocks/", "Rocks"], ["/wood/", "Dead wood"], ["/terrain/", "Ground textures"], ["/building/", "Building textures"], ["/props/", "Surface textures"], ["/textures/", "Textures"]]:
		if files.contains(k[0]):
			return k[1]
	return files.strip_edges().replace("`", "").get_file()
