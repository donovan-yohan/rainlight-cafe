extends SceneTree
## Isolate the mounted shoulder, its alpha-tested groves and local weather pigment.
const Room = preload("res://main.tscn")
const LOOKS := ["day", "heavy-snow", "light-rain", "golden-hour", "night"]

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var out := OS.get_environment("GULLY_CONTROL_OUT")
	if out.is_empty() or DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(out) != OK:
		quit(2)
		return
	var room = Room.instantiate()
	root.add_child(room)
	if not room.startup_error.is_empty() or room.gorge.gully_stone.size() != 3:
		quit(3)
		return
	room.capture_active = true
	room.set_process(false)
	room.wind_clock = 2.59
	var shoulder := room.find_child("Stoneforest_GullyShoulder", true, false) as MeshInstance3D
	var groves: Array[MeshInstance3D] = []
	for i in 3:
		var grove := room.find_child("Stoneforest_GullyGrove_%02d" % i, true, false) as MeshInstance3D
		if grove == null or grove.mesh == null or grove.mesh.get_surface_count() != 3:
			quit(4)
			return
		var atlas_count := 0
		for slot in grove.mesh.get_surface_count():
			var mat := grove.get_active_material(slot) as ShaderMaterial
			if mat != null and mat.get_shader_parameter("alpha_cutout") == true and mat.get_shader_parameter("albedo_map") is Texture2D:
				atlas_count += 1
		if atlas_count != 1:
			printerr("Gully lost its cel-cutout payload: ", grove.name)
			quit(5)
			return
		groves.append(grove)
	if shoulder == null:
		quit(6)
		return
	var ok := true
	for look: String in LOOKS:
		room._set_look(look)
		room.apply_visual_state()
		ok = (await capture(out, look + "-on")) and ok
		if look in ["light-rain", "heavy-snow"]:
			var key := "wetness" if look == "light-rain" else "snow_cover"
			var values: Array[float] = []
			for material: ShaderMaterial in room.gorge.gully_stone:
				var value := float(material.get_shader_parameter(key))
				if value <= 0.0:
					quit(7)
					return
				values.append(value)
				material.set_shader_parameter(key, 0.0)
			ok = (await capture(out, look + "-off")) and ok
			for i in values.size():
				room.gorge.gully_stone[i].set_shader_parameter(key, values[i])
		else:
			for grove in groves:
				grove.hide()
			if look == "day":
				ok = (await capture(out, "day-groves-off")) and ok
			shoulder.hide()
			ok = (await capture(out, look + "-off")) and ok
			shoulder.show()
			for grove in groves:
				grove.show()
		ok = (await capture(out, look + "-restored")) and ok
	if ok:
		print("WOODED_GULLY_NATIVE_CONTROLS_OK ", groves.size())
	quit(0 if ok else 8)

func capture(out: String, name: String) -> bool:
	for i in 9:
		await process_frame
		RenderingServer.force_draw(false)
	var frame := root.get_texture().get_image()
	return frame != null and frame.get_size() == Vector2i(515,1920) and frame.save_png(out.path_join(name + ".png")) == OK
