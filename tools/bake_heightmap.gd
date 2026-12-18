extends SceneTree
## Bakes the analytic world height field (GameData.height) to an EXR that
## Terrain3D can import. Deterministic for a given seed, so the EXR is not
## committed - regenerate it:
##   godot --headless --path . --script tools/bake_heightmap.gd [-- --spacing 2 --seed 1337]
## Output: res://assets/terrain/heightmap.exr (+ heightmap_preview.png)

var gd: Node
var spacing := 2.0
var size := 0
var radius := 1400.0
var img: Image
var rows: Dictionary = {}
var mutex := Mutex.new()


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if "--spacing" in args:
		spacing = float(args[args.find("--spacing") + 1])
	gd = load("res://scripts/autoload/game_data.gd").new()
	gd._ready()
	if "--seed" in args:
		gd.set_seed(int(args[args.find("--seed") + 1]))
	radius = float(gd.WORLD_RADIUS)
	size = int(ceil(radius * 2.0 / spacing))
	var t0 := Time.get_ticks_msec()
	var task := WorkerThreadPool.add_group_task(_row, size, -1, true)
	WorkerThreadPool.wait_for_group_task_completion(task)
	var all := PackedFloat32Array()
	for y in size:
		all.append_array(rows[y])
	img = Image.create_from_data(size, size, false, Image.FORMAT_RF, all.to_byte_array())
	DirAccess.make_dir_recursive_absolute("res://assets/terrain")
	var err := img.save_exr("res://assets/terrain/heightmap.exr", true)
	var preview := img.duplicate()
	var lo := 1e9
	var hi := -1e9
	for y in range(0, size, 8):
		for x in range(0, size, 8):
			var v := img.get_pixel(x, y).r
			lo = minf(lo, v)
			hi = maxf(hi, v)
	preview.convert(Image.FORMAT_RGB8)
	for y in size:
		for x in size:
			var v := (img.get_pixel(x, y).r - lo) / maxf(hi - lo, 0.001)
			preview.set_pixel(x, y, Color(v, v, v))
	preview.resize(1024, 1024)
	preview.save_png("res://assets/terrain/heightmap_preview.png")
	print("heightmap %dx%d @ %.1fm  range %.1f..%.1f m  err=%d  %d ms" % [size, size, spacing, lo, hi, err, Time.get_ticks_msec() - t0])
	gd.free()
	quit(0 if err == OK else 1)


func _row(y: int) -> void:
	var z := -radius + y * spacing
	var row := PackedFloat32Array()
	row.resize(size)
	for x in size:
		row[x] = gd.height(-radius + x * spacing, z)
	mutex.lock()
	rows[y] = row
	mutex.unlock()
