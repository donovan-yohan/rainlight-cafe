extends SceneTree
## Isolate new rock, root groups, surface weather and the refreshed horizon.
const Room = preload("res://main.tscn")
const LOOKS := ["day", "golden-hour", "light-rain", "heavy-snow", "night"]
var size := Vector2i(515,1920)
var out: String
var count := 0

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	out = OS.get_environment("TERRACE_SPUR_CONTROL_OUT")
	if out.is_empty() or DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(out) != OK:
		quit(2)
		return
	var room = Room.instantiate()
	root.add_child(room)
	var rock := room.find_child("Stoneforest_TerraceSpur", true, false) as MeshInstance3D
	var grove := room.find_child("Stoneforest_TerraceSpurGroves", true, false) as MeshInstance3D
	var shore := OS.get_environment("TERRACE_SPUR_REFERENCE_SHORE")
	var prior := Image.load_from_file(shore.path_join("shore_horizon.png"))
	var water := room.gorge.water as ShaderMaterial
	if not room.startup_error.is_empty() or rock == null or grove == null or room.gorge.terrace_spur_stone.size() != 3 or prior == null or prior.is_empty() or water == null:
		printerr(room.startup_error)
		quit(3)
		return
	var horizon := water.get_shader_parameter("shore_horizon") as Texture2D
	if horizon == null or prior.get_size() != Vector2i(horizon.get_size()):
		printerr("Incorrect predecessor horizon")
		quit(3)
		return
	var baseline := ImageTexture.create_from_image(prior)
	room.capture_active = true
	room.set_process(false)
	room.wind_clock = 2.59
	var ok := true
	for look: String in LOOKS:
		room._set_look(look)
		room.apply_visual_state()
		ok = (await capture(look+"-on")) and ok
		grove.hide()
		ok = (await capture(look+"-grove-off")) and ok
		rock.hide()
		ok = (await capture(look+"-all-off")) and ok
		rock.show()
		grove.show()
		if look in ["light-rain", "heavy-snow", "night"]:
			var parameter := "wetness" if look == "light-rain" else ("snow_cover" if look == "heavy-snow" else "terrace_night_fill")
			var original: Variant = room.gorge.terrace_spur_stone[0].get_shader_parameter(parameter)
			ok = ok and original is float and original > 0.0
			for material: ShaderMaterial in room.gorge.terrace_spur_stone:
				material.set_shader_parameter(parameter,0.0)
			ok = (await capture(look+"-finish-off")) and ok
			for material: ShaderMaterial in room.gorge.terrace_spur_stone:
				material.set_shader_parameter(parameter,original)
		if look in ["day", "golden-hour"]:
			water.set_shader_parameter("shore_horizon", baseline)
			ok = (await capture(look+"-prior-horizon")) and ok
			water.set_shader_parameter("shore_horizon", horizon)
		ok = (await capture(look+"-restored")) and ok
	# Supplemental side eye for physical overlap and the clay/snow edges.
	size = Vector2i(1280,800)
	root.content_scale_size = size
	root.size = Vector2i(960,600)
	var side := Camera3D.new()
	room.add_child(side)
	side.fov = 54.0
	side.far = 2000.0
	side.global_position = Vector3(13.5,30.5,-182.0)
	side.look_at(Vector3(32.5,23.0,-205.0))
	side.make_current()
	room._set_look("day")
	room.apply_visual_state()
	room.forest.composite.hide()
	ok = (await capture("side-on")) and ok
	rock.hide()
	grove.hide()
	ok = (await capture("side-off")) and ok
	rock.show()
	grove.show()
	ok = (await capture("side-restored")) and ok
	if ok and count == 28:
		print("TERRACE_SPUR_NATIVE_CONTROLS_OK 28")
	quit(0 if ok and count == 28 else 4)

func capture(name: String) -> bool:
	for i in 10:
		await process_frame
		RenderingServer.force_draw(false)
	var shot := root.get_texture().get_image()
	var ok := shot != null and shot.get_size() == size and shot.save_png(out.path_join(name+".png")) == OK
	if ok:
		count += 1
	return ok
