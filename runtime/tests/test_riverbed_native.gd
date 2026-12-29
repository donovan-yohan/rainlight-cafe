extends SceneTree
## A real composed render: only the geometry-derived bed input is toggled.
const Room = preload("res://main.tscn")
const BED = "res://assets/shore/riverbed-field.png"

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var output := OS.get_environment("RIVERBED_CONTROL_OUT")
	if output.is_empty() or DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(output) != OK:
		quit(2)
		return
	var room = Room.instantiate()
	root.add_child(room)
	if not room.startup_error.is_empty() or room.gorge.water == null:
		quit(3)
		return
	room.capture_active = true
	room.set_process(false)
	room.wind_clock = 2.59
	var loaded: Texture2D = room.gorge.water.get_shader_parameter("riverbed_field")
	var actual := loaded.get_image()
	var source := Image.load_from_file(BED)
	if actual == null or source == null or not actual.has_mipmaps():
		printerr("Missing source data or runtime mip chain for the bed field")
		quit(4)
		return
	actual.clear_mipmaps()
	actual.convert(Image.FORMAT_RGB8)
	source.convert(Image.FORMAT_RGB8)
	if actual.get_data() != source.get_data():
		printerr("Linear bed-field texels changed in import")
		quit(5)
		return
	print("RIVERBED_FIELD_NATIVE_BYTES_OK ", actual.get_size())
	var ok := true
	for look in ["day", "golden-hour", "light-rain", "blizzard", "night"]:
		room._set_look(look)
		room.apply_visual_state()
		room.gorge.water.set_shader_parameter("bed_enabled", true)
		ok = await capture(output, look + "-on") and ok
		room.gorge.water.set_shader_parameter("bed_enabled", false)
		ok = await capture(output, look + "-off") and ok
		room.gorge.water.set_shader_parameter("bed_enabled", true)
		ok = await capture(output, look + "-restored") and ok
	if ok:
		print("RIVERBED_NATIVE_CONTROL_OK")
	quit(0 if ok else 1)

func capture(out: String, label: String) -> bool:
	for settle in 6:
		await process_frame
		RenderingServer.force_draw(false)
	var image := root.get_texture().get_image()
	return image != null and not image.is_empty() and image.save_png(out.path_join(label + ".png")) == OK
