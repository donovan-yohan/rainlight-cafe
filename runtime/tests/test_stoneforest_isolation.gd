extends SceneTree
## Bound the actually rendered effects by changing only one consuming uniform.
const ROOM = preload("res://main.tscn")

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var output := OS.get_environment("STONEFOREST_CONTROL_OUT")
	if output.is_empty() or DisplayServer.get_name() == "headless":
		quit(2)
		return
	if DirAccess.make_dir_recursive_absolute(output) != OK:
		quit(2)
		return
	var room = ROOM.instantiate()
	root.add_child(room)
	if not room.startup_error.is_empty() or room.gorge.water == null:
		quit(3)
		return
	room.capture_active = true
	room.set_process(false)
	room.wind_clock = 2.59
	room._set_look("golden-hour")
	room.apply_visual_state()
	var ok: bool = await frame(output, "water-baseline")
	room.gorge.set_clock(7.15)
	ok = await frame(output, "water-changed") and ok
	room.gorge.set_clock(2.59)
	ok = await frame(output, "water-restored") and ok
	room.gorge.water.set_shader_parameter("solar_glint", 0.0)
	ok = await frame(output, "water-no-glint") and ok
	room.gorge.water.set_shader_parameter("solar_glint", 1.0)
	room._set_look("thunderstorm")
	room.apply_visual_state()
	ok = await frame(output, "lightning-on") and ok
	room.forest.air_material.set_shader_parameter("lightning", 0.0)
	ok = await frame(output, "lightning-off") and ok
	room.forest.air_material.set_shader_parameter("lightning", 1.0)
	ok = await frame(output, "lightning-restored") and ok
	print("STONEFOREST_ISOLATION ", ok, " ", output)
	quit(0 if ok else 1)

func frame(dir: String, label: String) -> bool:
	for settle in 5:
		await process_frame
		RenderingServer.force_draw(false)
	var image := root.get_texture().get_image()
	return image != null and not image.is_empty() and image.save_png(dir.path_join(label + ".png")) == OK
