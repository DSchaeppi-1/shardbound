extends RefCounted
## One guild's look indoors: colours, wall material, the shape of its rooms.
## Used by interiors.gd (homes and shops) and civic.gd (temples and halls).
##   cut    how far the corners are cut off (0 = square room, big = round tent)
##   top    "flat", "dome" or "tent" ceiling

const S := {
	"azure_concord": {"wall": "#dfe4ee", "wall_kind": "plaster", "trim": "#3e5f9e", "floor": "#9fb0c9", "floor_kind": "slab", "wood": "#6b4a34", "cloth": "#3e5f9e", "linen": "#f4f6fb", "accent": "#d9b04c", "glow": "#9cc4ff", "hearth": "#c9d2e2", "metal": "#d9b04c", "cut": 0.0, "top": "flat"},
	"thornwild_pact": {"wall": "#8a6a48", "wall_kind": "bark", "trim": "#e4d5ae", "floor": "#a8603f", "floor_kind": "plaster", "wood": "#5a3b26", "cloth": "#8c3b24", "linen": "#d8c49a", "accent": "#4e6b35", "glow": "#d9f06a", "hearth": "#9c7258", "metal": "#e4d5ae", "cut": 0.3, "top": "dome"},
	"skyforge": {"wall": "#b0714a", "wall_kind": "plate", "trim": "#2f5d73", "floor": "#7a5a42", "floor_kind": "wood", "wood": "#6a4830", "cloth": "#2f5d73", "linen": "#d9cdb4", "accent": "#d98a45", "glow": "#ffb25a", "hearth": "#8f7566", "metal": "#c47c48", "cut": 0.0, "top": "flat"},
	"rotbloom_circle": {"wall": "#6d6a54", "wall_kind": "bark", "trim": "#b9a98c", "floor": "#5b5444", "floor_kind": "slab", "wood": "#4f3f2e", "cloth": "#6f5488", "linen": "#d9cdb4", "accent": "#b9a98c", "glow": "#b07be0", "hearth": "#77705f", "metal": "#8d8468", "cut": 0.3, "top": "dome"},
	"gilded_accord": {"wall": "#efe2bf", "wall_kind": "plaster", "trim": "#23222a", "floor": "#d8b87a", "floor_kind": "slab", "wood": "#2b2427", "cloth": "#8f1f2c", "linen": "#fbf3dc", "accent": "#ffcf62", "glow": "#ffd36b", "hearth": "#e2d2a8", "metal": "#ffc95a", "cut": 0.18, "top": "flat"},
	"cinderhorde": {"wall": "#8b807a", "wall_kind": "cloth", "trim": "#a33a22", "floor": "#4a403d", "floor_kind": "slab", "wood": "#4a3428", "cloth": "#a33a22", "linen": "#c9bcae", "accent": "#e08a3c", "glow": "#ff7a2e", "hearth": "#5a504c", "metal": "#6b625e", "cut": 0.3, "top": "tent"},
	"stormroot": {"wall": "#efe7d2", "wall_kind": "cloth", "trim": "#c8a87a", "floor": "#d3b88c", "floor_kind": "wood", "wood": "#b8946a", "cloth": "#9a3f35", "linen": "#f6efdf", "accent": "#c8763a", "glow": "#cfebff", "hearth": "#c9bda5", "metal": "#c8763a", "cut": 0.2, "top": "tent"},
	"veilmind": {"wall": "#4a4f78", "wall_kind": "plaster", "trim": "#8a93b5", "floor": "#3a3e58", "floor_kind": "slab", "wood": "#33303f", "cloth": "#3a3d74", "linen": "#c4cae0", "accent": "#9a7bff", "glow": "#9a7bff", "hearth": "#5c6180", "metal": "#a4adc6", "cut": 0.0, "top": "flat"},
	"verdant_wardens": {"wall": "#ede8d5", "wall_kind": "cloth", "trim": "#b99a6c", "floor": "#a9b178", "floor_kind": "straw", "wood": "#a88256", "cloth": "#7f9b62", "linen": "#f7f3e4", "accent": "#d9b04c", "glow": "#e8ffb8", "hearth": "#b3a78f", "metal": "#dfe3e6", "cut": 0.3, "top": "tent"},
	"quickgene_lab": {"wall": "#e6f2ec", "wall_kind": "plaster", "trim": "#2e7f78", "floor": "#8fb3a4", "floor_kind": "slab", "wood": "#cdb79c", "cloth": "#e08a78", "linen": "#fbfbf6", "accent": "#5fa89c", "glow": "#ff9fd0", "hearth": "#dfe9e2", "metal": "#5fa89c", "cut": 0.28, "top": "dome"},
}

static var _done: Dictionary = {}


static func of(guild: String) -> Dictionary:
	if not _done.has(guild):
		var d: Dictionary = (S[guild] as Dictionary).duplicate()
		for k: String in d:
			if d[k] is String and (d[k] as String).begins_with("#"):
				d[k] = Color.html(d[k])
		_done[guild] = d
	return _done[guild]
