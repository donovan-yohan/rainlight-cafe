extends SceneTree
## Freeze the ordinary seat, isolate bedding, and mark the actual depth-tested reach.
const ROOM = preload("res://main.tscn")
const LOOKS := ["day", "golden-hour", "light-rain", "heavy-snow", "night"]
const SIZE := Vector2i(1030, 3840)
var out: String
var count := 0

func _initialize() -> void:
	call_deferred("run")

func shot(tag: String) -> bool:
	for i in 8:
		await process_frame
		RenderingServer.force_draw(false)
	var pic := root.get_texture().get_image()
	if pic == null or pic.get_size() != SIZE or pic.save_png(out.path_join(tag + ".png")) != OK:
		printerr("Invalid limestone proof frame: ", tag)
		return false
	count += 1
	return true

func assign(all: Array[ShaderMaterial], key: String, value: Variant) -> Dictionary:
	var previous := {}
	for m: ShaderMaterial in all:
		previous[m] = m.get_shader_parameter(key)
		m.set_shader_parameter(key, value)
	return previous

func restore(previous: Dictionary, key: String) -> void:
	for m: ShaderMaterial in previous:
		m.set_shader_parameter(key, previous[m])

func run() -> void:
	out = OS.get_environment("LIMESTONE_BEDS_OUT")
	if out.is_empty() or DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(out) != OK:
		quit(2)
		return
	root.content_scale_size = SIZE
	var room = ROOM.instantiate()
	root.add_child(room)
	room.set_process(false)
	room.capture_active = true
	room.wind_clock = 2.59
	var gorge = room.gorge
	var targets: Array[ShaderMaterial] = gorge.limestone_bed_materials
	if not room.startup_error.is_empty() or targets.size() != 16 or not targets.has(gorge.cliff_stone):
		printerr("Limestone binding failed: ", room.startup_error, targets.size())
		quit(3)
		return
	var seen := {}
	for m: ShaderMaterial in gorge.stone_materials():
		if m.shader != gorge.RIGHT_STONE:
			continue
		var strength: Variant = m.get_shader_parameter("limestone_bed_strength")
		var active := strength != null and float(strength) > 0.0
		if active != targets.has(m) or m.get_shader_parameter("rock_atlas") == null:
			quit(4)
			return
		if active:
			seen[m] = true
	if seen.size() != 16:
		quit(5)
		return
	var ok := true
	for look: String in LOOKS:
		room._set_look(look)
		room.apply_visual_state()
		ok = (await shot(look + "-on")) and ok
		var stash := assign(targets, "limestone_bed_strength", 0.0)
		ok = (await shot(look + "-off")) and ok
		restore(stash, "limestone_bed_strength")
		if look == "light-rain" or look == "heavy-snow":
			var k := "wetness" if look == "light-rain" else "snow_cover"
			var local := assign(targets, k, 0.0)
			ok = (await shot(look + "-weather-off")) and ok
			restore(local, k)
		ok = (await shot(look + "-restore")) and ok
		assign(targets, "limestone_bed_witness", 1.0)
		ok = (await shot(look + "-white")) and ok
		assign(targets, "limestone_bed_witness", 0.0)
		ok = (await shot(look + "-black")) and ok
		assign(targets, "limestone_bed_witness", -1.0)
	room._set_look("day")
	room.apply_visual_state()
	room.forest.composite.hide()
	ok = (await shot("air-off-on")) and ok
	var original := assign(targets, "limestone_bed_strength", 0.0)
	ok = (await shot("air-off-off")) and ok
	restore(original, "limestone_bed_strength")
	assign(targets, "limestone_bed_witness", 1.0)
	ok = (await shot("air-off-white")) and ok
	assign(targets, "limestone_bed_witness", 0.0)
	ok = (await shot("air-off-black")) and ok
	assign(targets, "limestone_bed_witness", -1.0)
	if ok and count == 31:
		print("LIMESTONE_BEDS_CONTROLS_OK 31")
	quit(0 if ok and count == 31 else 6)
