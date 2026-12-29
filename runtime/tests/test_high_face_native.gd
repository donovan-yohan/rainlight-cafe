extends SceneTree
## Independently remove the upper rock, foliage, weather finish and water rebake.
const Room = preload("res://main.tscn")
const LOOKS := ["day", "golden-hour", "light-rain", "heavy-snow", "autumn", "night"]
const FIELDS := {"channel_reflection":"channel-reflection.png", "shore_horizon":"shore_horizon.png"}

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var out := OS.get_environment("HIGH_FACE_CONTROL_OUT")
	var older := OS.get_environment("HIGH_FACE_REFERENCE_SHORE")
	if out.is_empty() or older.is_empty() or DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(out) != OK:
		quit(2)
		return
	var room = Room.instantiate()
	root.add_child(room)
	var face := room.find_child("Stoneforest_HighFace", true, false) as MeshInstance3D
	var grove := room.find_child("Stoneforest_HighFaceGroves", true, false) as MeshInstance3D
	if not room.startup_error.is_empty() or face == null or grove == null or room.gorge.high_face_stone.size() != 3:
		printerr(room.startup_error)
		quit(3)
		return
	var water: ShaderMaterial = room.gorge.water
	var original := {}
	var current := {}
	for parameter: String in FIELDS:
		var actual := water.get_shader_parameter(parameter) as Texture2D
		var source := Image.new()
		if actual == null or source.load_png_from_buffer(FileAccess.get_file_as_bytes(older.path_join(FIELDS[parameter]))) != OK:
			quit(4)
			return
		var imported := actual.get_image()
		if imported.get_size() != source.get_size():
			quit(5)
			return
		if imported.has_mipmaps():
			source.generate_mipmaps()
		original[parameter] = ImageTexture.create_from_image(source)
		current[parameter] = actual
	room.capture_active = true
	room.set_process(false)
	room.wind_clock = 2.59
	var ok := true
	for look: String in LOOKS:
		room._set_look(look)
		room.apply_visual_state()
		ok = (await capture(out,look+"-on")) and ok
		grove.hide()
		ok = (await capture(out,look+"-grove-off")) and ok
		face.hide()
		ok = (await capture(out,look+"-both-off")) and ok
		face.show()
		grove.show()
		if look in ["day","golden-hour"]:
			for parameter: String in FIELDS:
				water.set_shader_parameter(parameter,original[parameter])
				ok = (await capture(out,look+"-old-"+parameter)) and ok
				water.set_shader_parameter(parameter,current[parameter])
		if look in ["light-rain","heavy-snow"]:
			var prop := "wetness" if look == "light-rain" else "snow_cover"
			var saved: Variant = room.gorge.high_face_stone[0].get_shader_parameter(prop)
			for material: ShaderMaterial in room.gorge.high_face_stone:
				material.set_shader_parameter(prop,0.0)
			ok = (await capture(out,look+"-finish-off")) and ok
			for material: ShaderMaterial in room.gorge.high_face_stone:
				material.set_shader_parameter(prop,saved)
		ok = (await capture(out,look+"-restored")) and ok
	if ok:
		print("HIGH_FACE_NATIVE_CONTROLS_OK ",LOOKS.size())
	quit(0 if ok else 6)

func capture(out: String, name: String) -> bool:
	for i in 8:
		await process_frame
		RenderingServer.force_draw(false)
	var image := root.get_texture().get_image()
	return image != null and image.get_size() == Vector2i(515,1920) and image.save_png(out.path_join(name+".png")) == OK
