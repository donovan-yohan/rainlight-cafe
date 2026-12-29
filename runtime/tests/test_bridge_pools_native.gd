extends SceneTree
## Observe the far chart independently of opaque rock, conventional reflections and weather.
const Room = preload("res://main.tscn")
const FIELD := "res://assets/shore/bridge-pool-bed.png"
const LOOKS := ["day", "golden-hour", "light-rain", "blizzard", "night"]

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var out := OS.get_environment("BRIDGE_POOL_CONTROL_OUT")
	if out.is_empty() or DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(out) != OK:
		quit(2)
		return
	var room = Room.instantiate()
	root.add_child(room)
	if not room.startup_error.is_empty() or not room.gorge.report.get("bridge_pool_field_bound",false) or room.gorge.pool_stone.size() != 3:
		quit(3)
		return
	room.capture_active = true
	room.set_process(false)
	room.wind_clock = 2.59
	var water: ShaderMaterial = room.gorge.water
	var shelf := room.find_child("Stoneforest_BridgePoolShelves",true,false) as MeshInstance3D
	var field := water.get_shader_parameter("pool_field") as Texture2D
	var atlas := field.get_image()
	if not atlas.has_mipmaps() or atlas.get_size() != Vector2i(272,384):
		quit(4)
		return
	atlas.clear_mipmaps()
	atlas.convert(Image.FORMAT_RGB8)
	var raw := Image.new()
	if raw.load_png_from_buffer(FileAccess.get_file_as_bytes(FIELD)) != OK:
		quit(5)
		return
	raw.convert(Image.FORMAT_RGB8)
	if raw.get_data() != atlas.get_data() or shelf == null:
		quit(6)
		return
	var ok := true
	for look: String in LOOKS:
		room._set_look(look)
		room.apply_visual_state()
		ok = (await capture(out,look + "-on")) and ok
		water.set_shader_parameter("pool_enabled", false)
		ok = (await capture(out,look + "-bed-off")) and ok
		if look == "day":
			shelf.hide()
			ok = (await capture(out,look + "-both-off")) and ok
			shelf.show()
			room.gorge.set_clock(7.15)
			ok = (await capture(out,look + "-later-bed-off")) and ok
			water.set_shader_parameter("pool_enabled", true)
			ok = (await capture(out,look + "-later")) and ok
			room.gorge.set_clock(2.59)
		water.set_shader_parameter("pool_enabled", true)
		if look == "blizzard" or look == "light-rain":
			var uniform_name := "snow_cover" if look == "blizzard" else "wetness"
			var values: Array[float] = []
			for mat: ShaderMaterial in room.gorge.pool_stone:
				var value := float(mat.get_shader_parameter(uniform_name))
				if value <= 0.0:
					quit(7)
					return
				values.append(value)
				mat.set_shader_parameter(uniform_name,0.0)
			ok = (await capture(out,look + "-rock-finish-off")) and ok
			for i in values.size():
				room.gorge.pool_stone[i].set_shader_parameter(uniform_name,values[i])
		ok = (await capture(out,look + "-restored")) and ok
	if ok:
		print("BRIDGE_POOL_NATIVE_CONTROLS_OK ",atlas.get_size())
	quit(0 if ok else 8)

func capture(out: String, name: String) -> bool:
	for i in 8:
		await process_frame
		RenderingServer.force_draw(false)
	var frame := root.get_texture().get_image()
	return frame != null and frame.get_size() == Vector2i(515,1920) and frame.save_png(out.path_join(name + ".png")) == OK
