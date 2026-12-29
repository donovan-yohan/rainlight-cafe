extends SceneTree
## Freeze the mounted seat and compare independent night-fill contributions.
const Room = preload("res://main.tscn")
const CASES := {"night": ["CLEAR", 0.0], "blue-hour": ["CLEAR", 18.7], "rain-night": ["LIGHT_RAIN", 0.0],
	"snow-night": ["HEAVY_SNOW", 0.0], "day": ["CLEAR", 12.0], "golden-hour": ["CLEAR", 17.0]}
const SIZE := Vector2i(515, 1920)
var out: String
var files := 0

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	out = OS.get_environment("NIGHT_TERRACES_CONTROL_OUT")
	if out.is_empty() or DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(out) != OK:
		quit(2)
		return
	var room = Room.instantiate()
	root.add_child(room)
	room.capture_active = true
	room.set_process(false)
	room.wind_clock = 2.59
	var finish = room.night_terraces
	if not room.startup_error.is_empty() or finish.bindings.size() != 21 or finish.houses.is_empty() or finish.rock.is_empty():
		printerr("Night Terraces binding incomplete: ", room.startup_error, finish.bindings)
		quit(3)
		return
	var amounts := {}
	var ok := true
	for name: String in CASES:
		room.state.set_preset(CASES[name][0])
		room.state.set_hour(CASES[name][1])
		finish.rock_enabled = true
		finish.architecture_enabled = true
		room.apply_visual_state()
		amounts[name] = finish.houses[0].get_shader_parameter("terrace_night_fill")
		ok = (await frame(name + "-on")) and ok
		if name not in ["day", "golden-hour"]:
			finish.rock_enabled = false
			room.apply_visual_state()
			ok = (await frame(name + "-rock-off")) and ok
			finish.rock_enabled = true
			finish.architecture_enabled = false
			room.apply_visual_state()
			ok = (await frame(name + "-architecture-off")) and ok
		finish.rock_enabled = false
		finish.architecture_enabled = false
		room.apply_visual_state()
		ok = (await frame(name + "-both-off")) and ok
		finish.rock_enabled = true
		finish.architecture_enabled = true
		room.apply_visual_state()
		ok = (await frame(name + "-restore")) and ok
	ok = ok and amounts.day == 0.0 and amounts["golden-hour"] == 0.0
	ok = ok and amounts.night > amounts["blue-hour"] and amounts["blue-hour"] > 0.6
	ok = ok and amounts.night > amounts["snow-night"] and amounts["snow-night"] > amounts["rain-night"] and amounts["rain-night"] > 0.0
	# The river/apron have no vertex displacement or alpha. The following
	# depth-tested difference measures their actual coverage at this eye.
	room.forest.composite.hide()
	room.rain.hide()
	room.weather.snow.hide()
	room.weather.leaves.hide()
	var river := room.semantic_nodes.RiverSurface as MeshInstance3D
	var apron := room.gorge.apron as MeshInstance3D
	var marker := StandardMaterial3D.new()
	marker.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	marker.cull_mode = BaseMaterial3D.CULL_DISABLED
	river.material_override = marker
	apron.material_override = marker
	marker.albedo_color = Color.BLACK
	ok = (await frame("water-black")) and ok
	marker.albedo_color = Color.WHITE
	ok = (await frame("water-white")) and ok
	if ok and files == 28:
		print("NIGHT_TERRACES_NATIVE_CONTROLS_OK 28 ", JSON.stringify(amounts))
	quit(0 if ok and files == 28 else 4)

func frame(name: String) -> bool:
	for i in 10:
		await process_frame
		RenderingServer.force_draw(false)
	var image := root.get_texture().get_image()
	if image == null or image.get_size() != SIZE or image.save_png(out.path_join(name + ".png")) != OK:
		printerr("Failed to capture ", name)
		return false
	files += 1
	return true
