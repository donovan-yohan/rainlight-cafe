extends SceneTree
## Tests actual seated water with one clock, an independent air control, and a depth-tested water mask.
const Room = preload("res://main.tscn")
const LOOKS := ["day", "golden-hour", "light-rain", "blizzard", "night"]

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var out := OS.get_environment("RIVER_LIGHT_CONTROL_OUT")
	if out.is_empty() or DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(out) != OK:
		quit(2)
		return
	var room = Room.instantiate()
	root.add_child(room)
	if not room.startup_error.is_empty() or room.gorge.water == null or room.forest.composite == null:
		quit(3)
		return
	room.capture_active = true
	room.set_process(false)
	room.wind_clock = 2.59
	var water: ShaderMaterial = room.gorge.water
	var ok := true
	for look: String in LOOKS:
		room._set_look(look)
		room.apply_visual_state()
		ok = (await capture(out,look + "-on")) and ok
		water.set_shader_parameter("river_light_enabled", false)
		ok = (await capture(out,look + "-off")) and ok
		water.set_shader_parameter("river_light_enabled", true)
		if look == "day" or look == "light-rain":
			room.forest.composite.hide()
			ok = (await capture(out,look + "-air-off-on")) and ok
			water.set_shader_parameter("river_light_enabled", false)
			ok = (await capture(out,look + "-air-off-off")) and ok
			if look == "day":
				var river := room.find_child("RiverSurface",true,false) as MeshInstance3D
				var apron: MeshInstance3D = room.gorge.apron
				if river == null or apron == null or river.material_override != water or apron.material_override != water:
					quit(4)
					return
				var mask := StandardMaterial3D.new()
				mask.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				mask.cull_mode = BaseMaterial3D.CULL_DISABLED
				mask.disable_fog = true
				river.material_override = mask
				apron.material_override = mask
				mask.albedo_color = Color.WHITE
				ok = (await capture(out,"mask-white")) and ok
				mask.albedo_color = Color.BLACK
				ok = (await capture(out,"mask-black")) and ok
				river.material_override = water
				apron.material_override = water
			water.set_shader_parameter("river_light_enabled", true)
			room.forest.composite.show()
		if look == "day" or look == "light-rain":
			room.gorge.set_clock(7.15)
			ok = (await capture(out,look + "-later")) and ok
			water.set_shader_parameter("river_light_enabled", false)
			ok = (await capture(out,look + "-later-off")) and ok
			water.set_shader_parameter("river_light_enabled", true)
			room.gorge.set_clock(2.59)
		if look == "golden-hour":
			# Unset parameters inherit their shader default; keep Nil on restore.
			var gain: Variant = water.get_shader_parameter("solar_glint")
			water.set_shader_parameter("solar_glint", 0.0)
			ok = (await capture(out,look + "-glint-off")) and ok
			water.set_shader_parameter("river_light_enabled", false)
			ok = (await capture(out,look + "-both-off")) and ok
			water.set_shader_parameter("river_light_enabled", true)
			water.set_shader_parameter("solar_glint", gain)
		ok = (await capture(out,look + "-restored")) and ok
	if ok:
		print("RIVER_LIGHT_NATIVE_CONTROLS_OK")
	quit(0 if ok else 5)

func capture(out: String, label: String) -> bool:
	for i in 8:
		await process_frame
		RenderingServer.force_draw(false)
	var frame := root.get_texture().get_image()
	return frame != null and frame.get_size() == Vector2i(515,1920) and frame.save_png(out.path_join(label + ".png")) == OK
