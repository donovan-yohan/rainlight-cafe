extends SceneTree
## Seat and side-eye witnesses for rock, masonry and evaluated water exposure.
const Room = preload("res://main.tscn")
const LOOKS := ["day", "golden-hour", "light-rain", "heavy-snow", "night"]
var aperture := Vector2i(515,1920)

func _initialize() -> void:
	call_deferred("run")

func raw_rgb(path: String) -> Image:
	var image := Image.new()
	if image.load_png_from_buffer(FileAccess.get_file_as_bytes(path)) != OK:
		return null
	image.convert(Image.FORMAT_RGB8)
	return image

func run() -> void:
	var out := OS.get_environment("TERRACE_SEAM_CONTROL_OUT")
	var old_path := OS.get_environment("TERRACE_SEAM_REFERENCE_SHORE")
	if out.is_empty() or old_path.is_empty() or DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(out) != OK:
		quit(2)
		return
	var room = Room.instantiate()
	root.add_child(room)
	var rock := room.find_child("Stoneforest_TerraceSeamRock", true, false) as MeshInstance3D
	var returns := room.find_child("Stoneforest_TerraceSeamReturns", true, false) as MeshInstance3D
	if not room.startup_error.is_empty() or rock == null or returns == null or room.gorge.terrace_seam_stone.size() != 3:
		printerr(room.startup_error)
		quit(3)
		return
	var water: ShaderMaterial = room.gorge.water
	var actual := water.get_shader_parameter("shore_horizon") as Texture2D
	var frozen := raw_rgb(old_path.path_join("shore_horizon.png"))
	var source := raw_rgb("res://assets/shore/shore_horizon.png")
	if actual == null or frozen == null or source == null:
		quit(4)
		return
	var imported := actual.get_image()
	var mips := imported.has_mipmaps()
	imported.clear_mipmaps()
	imported.convert(Image.FORMAT_RGB8)
	if frozen.get_size() != imported.get_size() or imported.get_data() != source.get_data() or frozen.get_data() == source.get_data():
		quit(5)
		return
	if mips:
		frozen.generate_mipmaps()
	var prior := ImageTexture.create_from_image(frozen)
	room.capture_active = true
	room.set_process(false)
	room.wind_clock = 2.59
	var ok := true
	for look: String in LOOKS:
		room._set_look(look)
		room.apply_visual_state()
		ok = (await capture(out, look+"-on")) and ok
		rock.hide()
		ok = (await capture(out, look+"-rock-off")) and ok
		rock.show()
		returns.hide()
		ok = (await capture(out, look+"-returns-off")) and ok
		returns.show()
		if look in ["day","golden-hour"]:
			water.set_shader_parameter("shore_horizon", prior)
			ok = (await capture(out, look+"-horizon-old")) and ok
			water.set_shader_parameter("shore_horizon", actual)
		if look in ["light-rain","heavy-snow"]:
			var parameter := "wetness" if look == "light-rain" else "snow_cover"
			var saved: Variant = room.gorge.terrace_seam_stone[0].get_shader_parameter(parameter)
			for material: ShaderMaterial in room.gorge.terrace_seam_stone:
				material.set_shader_parameter(parameter, 0.0)
			ok = (await capture(out, look+"-finish-off")) and ok
			for material: ShaderMaterial in room.gorge.terrace_seam_stone:
				material.set_shader_parameter(parameter, saved)
		ok = (await capture(out, look+"-restored")) and ok
	# Side eye only for inspecting the six underside joints. This eye was ray-checked in Blender.
	aperture = Vector2i(1240,800)
	root.content_scale_size = aperture
	root.size = Vector2i(930,600)
	var side := Camera3D.new()
	room.add_child(side)
	side.fov = 61.0
	side.far = 2000.0
	side.global_position = Vector3(13,22,-240)
	side.look_at(Vector3(31,23,-241))
	side.make_current()
	room._set_look("day")
	room.apply_visual_state()
	room.forest.composite.hide()
	ok = (await capture(out, "side-on")) and ok
	returns.hide()
	ok = (await capture(out, "side-returns-off")) and ok
	rock.hide()
	ok = (await capture(out, "side-both-off")) and ok
	rock.show()
	returns.show()
	ok = (await capture(out, "side-restored")) and ok
	if ok:
		print("TERRACE_SEAM_NATIVE_CONTROLS_OK ", LOOKS.size())
	quit(0 if ok else 6)

func capture(out: String, name: String) -> bool:
	for i in 8:
		await process_frame
		RenderingServer.force_draw(false)
	var image := root.get_texture().get_image()
	return image != null and image.get_size() == aperture and image.save_png(out.path_join(name+".png")) == OK
