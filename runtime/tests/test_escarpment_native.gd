extends SceneTree
## Independent relief, local snow/wetness and inherited-atlas controls.
const Room = preload("res://main.tscn")
const LOOKS := ["day", "heavy-snow", "light-rain", "golden-hour", "night"]

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var out := OS.get_environment("ESCARPMENT_CONTROL_OUT")
	if out.is_empty() or DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(out) != OK:
		quit(2)
		return
	var room = Room.instantiate()
	root.add_child(room)
	if not room.startup_error.is_empty() or room.gorge.escarpment_stone.size() != 3:
		quit(3)
		return
	room.capture_active = true
	room.set_process(false)
	room.wind_clock = 2.59
	var shapes: Array[MeshInstance3D] = []
	for node in room.find_children("*", "MeshInstance3D", true, false):
		if node.name == "Stoneforest_RearEscarpment" or str(node.name).begins_with("Stoneforest_Escarpment"):
			shapes.append(node)
	if shapes.size() < 12:
		quit(4)
		return
	var ok := true
	for look: String in LOOKS:
		room._set_look(look)
		room.apply_visual_state()
		ok = (await capture(out, look + "-on")) and ok
		if look in ["light-rain", "heavy-snow"]:
			var key := "wetness" if look == "light-rain" else "snow_cover"
			var values: Array[float] = []
			for material: ShaderMaterial in room.gorge.escarpment_stone:
				var value := float(material.get_shader_parameter(key))
				if value <= 0.0:
					quit(5)
					return
				values.append(value)
				material.set_shader_parameter(key,0.0)
			ok = (await capture(out,look + "-off")) and ok
			for i in values.size():
				room.gorge.escarpment_stone[i].set_shader_parameter(key,values[i])
		else:
			for node in shapes:
				node.hide()
			ok = (await capture(out,look + "-off")) and ok
			for node in shapes:
				node.show()
		ok = (await capture(out, look + "-restored")) and ok
	if ok:
		print("ESCARPMENT_NATIVE_CONTROLS_OK ", shapes.size())
	quit(0 if ok else 6)

func capture(out: String, name: String) -> bool:
	for i in 9:
		await process_frame
		RenderingServer.force_draw(false)
	var frame := root.get_texture().get_image()
	return frame != null and frame.get_size() == Vector2i(515,1920) and frame.save_png(out.path_join(name + ".png")) == OK
