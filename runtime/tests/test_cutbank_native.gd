extends SceneTree
## Independent stone, contact, horizon, and submerged-bed checks.
const Room = preload("res://main.tscn")
const PARAMS := {"contact": ["shore_contact", "shore_contact.png"],
	"horizon": ["shore_horizon", "shore_horizon.png"],
	"bed": ["riverbed_field", "riverbed-field.png"]}
var aperture := Vector2i(515,1920)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var out := OS.get_environment("CUTBANK_CONTROL_OUT")
	var old := OS.get_environment("CUTBANK_REFERENCE_SHORE")
	if out.is_empty() or old.is_empty() or DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(out) != OK:
		quit(2)
		return
	var room = Room.instantiate()
	root.add_child(room)
	var mesh := room.find_child("Stoneforest_Cutbank", true, false) as MeshInstance3D
	var water: ShaderMaterial = room.gorge.water
	if not room.startup_error.is_empty() or mesh == null or water == null or room.gorge.cutbank_stone.size() != 3:
		printerr(room.startup_error)
		quit(3)
		return
	room.capture_active = true
	room.set_process(false)
	room.wind_clock = 2.59
	var previous := {}
	var current := {}
	for label: String in PARAMS:
		var pair: Array = PARAMS[label]
		var texture := water.get_shader_parameter(pair[0]) as Texture2D
		if texture == null:
			quit(4)
			return
		var actual := texture.get_image()
		var authored := Image.new()
		var src := Image.new()
		if src.load_png_from_buffer(FileAccess.get_file_as_bytes(old.path_join(pair[1]))) != OK or authored.load_png_from_buffer(FileAccess.get_file_as_bytes("res://assets/shore/"+pair[1])) != OK:
			quit(5)
			return
		var mips := actual.has_mipmaps()
		actual.clear_mipmaps()
		actual.convert(Image.FORMAT_RGB8)
		authored.convert(Image.FORMAT_RGB8)
		src.convert(Image.FORMAT_RGB8)
		if actual.get_size() != src.get_size() or actual.get_data() != authored.get_data() or actual.get_data() == src.get_data():
			quit(6)
			return
		if mips:
			src.generate_mipmaps()
		current[label] = texture
		previous[label] = ImageTexture.create_from_image(src)
	var ok := true
	for look: String in ["day", "golden-hour", "light-rain", "heavy-snow", "night"]:
		room._set_look(look)
		room.apply_visual_state()
		ok = (await capture(out,look+"-on")) and ok
		mesh.hide()
		ok = (await capture(out,look+"-rock-off")) and ok
		mesh.show()
		if look in ["light-rain","heavy-snow"]:
			var key := "wetness" if look == "light-rain" else "snow_cover"
			var old_value: Variant = room.gorge.cutbank_stone[0].get_shader_parameter(key)
			for material: ShaderMaterial in room.gorge.cutbank_stone:
				material.set_shader_parameter(key,0.0)
			ok = (await capture(out,look+"-finish-off")) and ok
			for material: ShaderMaterial in room.gorge.cutbank_stone:
				material.set_shader_parameter(key,old_value)
		ok = (await capture(out,look+"-restored")) and ok
	# A supplementary side eye exposes the toe that the lamp and eave mask
	# in the ordinary portrait. It does not replace that portrait as evidence.
	aperture = Vector2i(1100,800)
	root.content_scale_size = aperture
	root.size = Vector2i(880,640)
	var side := Camera3D.new()
	room.add_child(side)
	side.fov = 54.0
	side.far = 2000.0
	side.global_position = Vector3(3.0,-11.0,-135.0)
	side.look_at(Vector3(21.1,-24.4,-147.1))
	side.make_current()
	room.forest.composite.hide()
	room.rain.hide()
	room.weather.hide()
	room._set_look("day")
	room.apply_visual_state()
	room.forest.composite.hide()
	ok = (await capture(out,"side-on")) and ok
	for label: String in PARAMS:
		water.set_shader_parameter(PARAMS[label][0],previous[label])
		ok = (await capture(out,"side-old-"+label)) and ok
		water.set_shader_parameter(PARAMS[label][0],current[label])
	mesh.hide()
	for label: String in PARAMS:
		water.set_shader_parameter(PARAMS[label][0],previous[label])
	ok = (await capture(out,"side-predecessor")) and ok
	mesh.show()
	for label: String in PARAMS:
		water.set_shader_parameter(PARAMS[label][0],current[label])
	ok = (await capture(out,"side-restored")) and ok
	if ok:
		print("CUTBANK_NATIVE_CONTROLS_OK ",PARAMS.size())
	quit(0 if ok else 7)

func capture(out: String, name: String) -> bool:
	for i in 8:
		await process_frame
		RenderingServer.force_draw(false)
	var f := root.get_texture().get_image()
	return f != null and f.get_size() == aperture and f.save_png(out.path_join(name+".png")) == OK
