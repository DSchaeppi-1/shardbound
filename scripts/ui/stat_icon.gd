extends Control
## Small vector icon for a HUD stat, drawn in code (no image assets):
## heart / mana crystal / food leaf / stamina bolt / xp star / weight.

var kind := "health"
var color := Color.WHITE


func _init(k: String = "health", c: Color = Color.WHITE) -> void:
	kind = k
	color = c
	custom_minimum_size = Vector2(20, 20)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var s := minf(size.x, size.y)
	var c := size * 0.5
	var col := color.lightened(0.15)
	var rim := Color(0, 0, 0, 0.85)
	var pts := PackedVector2Array()
	match kind:
		"health":
			for i in 32:
				var t := float(i) / 32.0 * TAU
				# Heart curve, scaled into the box.
				var x := 16.0 * pow(sin(t), 3.0)
				var y := -(13.0 * cos(t) - 5.0 * cos(2.0 * t) - 2.0 * cos(3.0 * t) - cos(4.0 * t))
				pts.append(c + Vector2(x, y + 1.5) * s / 36.0)
		"mana":
			pts = PackedVector2Array([c + Vector2(0, -0.46) * s, c + Vector2(0.3, -0.05) * s, c + Vector2(0, 0.46) * s, c + Vector2(-0.3, -0.05) * s])
		"food":
			for i in 24:
				var t := float(i) / 24.0 * TAU
				var r := 0.26 + 0.14 * cos(t * 2.0)
				pts.append(c + Vector2(cos(t) * r * 0.8, sin(t) * r * 1.35).rotated(0.7) * s)
		"stamina":
			pts = PackedVector2Array([c + Vector2(0.08, -0.46) * s, c + Vector2(-0.24, 0.06) * s, c + Vector2(-0.02, 0.06) * s, c + Vector2(-0.1, 0.46) * s, c + Vector2(0.24, -0.08) * s, c + Vector2(0.02, -0.08) * s])
		"xp":
			for i in 10:
				var a := -PI / 2.0 + float(i) * TAU / 10.0
				pts.append(c + Vector2(cos(a), sin(a)) * s * (0.46 if i % 2 == 0 else 0.2))
		_:
			pts = PackedVector2Array([c + Vector2(-0.18, -0.2) * s, c + Vector2(0.18, -0.2) * s, c + Vector2(0.36, 0.4) * s, c + Vector2(-0.36, 0.4) * s])
	var closed := pts.duplicate()
	closed.append(pts[0])
	draw_polyline(closed, rim, 3.0, true)
	draw_colored_polygon(pts, col)
	# Specular glint, top-left.
	draw_circle(c + Vector2(-0.12, -0.14) * s, s * 0.06, Color(1, 1, 1, 0.55))
	if kind == "weight":
		draw_arc(c + Vector2(0, -0.28) * s, s * 0.1, PI, TAU, 8, col, 2.0, true)
