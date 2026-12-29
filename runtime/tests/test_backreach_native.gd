extends SceneTree
## Causal witnesses from the imported seated room, not a synthetic gorge.
const Room = preload("res://main.tscn")
const LOOKS := ["day", "golden-hour", "light-rain", "blizzard", "night"]
const ROCK := "Stoneforest_BackreachTalus"

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var out := OS.get_environment("BACKREACH_CONTROL_OUT")
	var prior := OS.get_environment("BACKREACH_REFERENCE_ASSETS")
	if out.is_empty() or prior.is_empty() or DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(out) != OK:
		quit(2)
		return
	var room = Room.instantiate()
	root.add_child(room)
	if not room.startup_error.is_empty() or not room.gorge.report.get("backreach_contact_bound",false):
		quit(3)
		return
	room.capture_active = true
	room.set_process(false)
	room.wind_clock = 2.59
	var water: ShaderMaterial = room.gorge.water
	var air: ShaderMaterial = room.forest.air_material
	var rock := room.find_child(ROCK,true,false) as MeshInstance3D
	if rock == null or rock.mesh.get_surface_count() != 3:
		quit(4)
		return
	var names := {"shore_contact":"shore_contact.png", "shore_horizon":"shore_horizon.png", "channel_reflection":"channel-reflection.png"}
	var inherited: Dictionary = {}
	var current: Dictionary = {}
	for key: String in names:
		var source := Image.load_from_file(prior.path_join(names[key]))
		if source == null or source.is_empty():
			quit(5)
			return
		if key == "channel_reflection":
			source.generate_mipmaps()
		inherited[key] = ImageTexture.create_from_image(source)
		current[key] = water.get_shader_parameter(key)
	var ok := true
	for look: String in LOOKS:
		room._set_look(look)
		room.apply_visual_state()
		ok = (await capture(out, look + "-on")) and ok
		air.set_shader_parameter("backreach_air_enabled", false)
		ok = (await capture(out, look + "-air-off")) and ok
		air.set_shader_parameter("backreach_air_enabled", true)
		water.set_shader_parameter("backreach_water_enabled", false)
		ok = (await capture(out, look + "-water-finish-off")) and ok
		water.set_shader_parameter("backreach_water_enabled", true)
		if look == "day" or look == "golden-hour":
			for key: String in inherited:
				water.set_shader_parameter(key,inherited[key])
			ok = (await capture(out,look + "-old-fields")) and ok
			for key: String in current:
				water.set_shader_parameter(key,current[key])
		if look == "day":
			rock.hide()
			ok = (await capture(out,look + "-rock-off")) and ok
			rock.show()
		ok = (await capture(out, look + "-restored")) and ok
	if ok:
		print("BACKREACH_NATIVE_CONTROLS_OK")
	quit(0 if ok else 6)

func capture(out: String, label: String) -> bool:
	for i in 8:
		await process_frame
		RenderingServer.force_draw(false)
	var image := root.get_texture().get_image()
	return image != null and image.get_size() == Vector2i(515,1920) and image.save_png(out.path_join(label + ".png")) == OK
