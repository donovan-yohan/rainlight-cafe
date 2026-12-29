extends SceneTree
## Isolate the stair support, planting and weather finish at a frozen pose.
const Room = preload("res://main.tscn")
const LOOKS := ["day", "golden-hour", "light-rain", "heavy-snow", "night"]
var aperture := Vector2i(515,1920)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var out := OS.get_environment("STAIR_SHELF_CONTROL_OUT")
	if out.is_empty() or DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(out) != OK:
		quit(2)
		return
	var room = Room.instantiate()
	root.add_child(room)
	var rock := room.find_child("Stoneforest_StairShelfRock",true,false) as MeshInstance3D
	var beds := room.find_child("Stoneforest_StairShelfBeds",true,false) as MeshInstance3D
	var grove := room.find_child("Stoneforest_StairShelfGroves",true,false) as MeshInstance3D
	if not room.startup_error.is_empty() or rock == null or beds == null or grove == null or room.gorge.stair_shelf_stone.size() != 3:
		printerr(room.startup_error)
		quit(3)
		return
	room.capture_active = true
	room.set_process(false)
	room.wind_clock = 2.59
	var ok := true
	for look: String in LOOKS:
		room._set_look(look)
		room.apply_visual_state()
		ok = (await capture(out,look+"-on")) and ok
		rock.hide()
		ok = (await capture(out,look+"-rock-off")) and ok
		rock.show()
		grove.hide()
		ok = (await capture(out,look+"-grove-off")) and ok
		grove.show()
		if look in ["light-rain","heavy-snow"]:
			var parameter := "wetness" if look == "light-rain" else "snow_cover"
			var saved: Variant = room.gorge.stair_shelf_stone[0].get_shader_parameter(parameter)
			for material: ShaderMaterial in room.gorge.stair_shelf_stone:
				material.set_shader_parameter(parameter,0.0)
			ok = (await capture(out,look+"-finish-off")) and ok
			for material: ShaderMaterial in room.gorge.stair_shelf_stone:
				material.set_shader_parameter(parameter,saved)
		ok = (await capture(out,look+"-restored")) and ok
	# Diagnostic only: the ordinary comparison uses the untouched seated eye.
	aperture = Vector2i(1280,800)
	root.content_scale_size = aperture
	root.size = Vector2i(960,600)
	var side := Camera3D.new()
	room.add_child(side)
	side.fov = 54.0
	side.far = 2000.0
	side.global_position = Vector3(16.0,15.0,-204.0)
	side.look_at(Vector3(28.0,14.3,-209.5))
	side.make_current()
	room._set_look("day")
	room.apply_visual_state()
	room.forest.composite.hide()
	ok = (await capture(out,"side-on")) and ok
	beds.hide()
	ok = (await capture(out,"side-bearings-off")) and ok
	rock.hide()
	grove.hide()
	ok = (await capture(out,"side-all-off")) and ok
	beds.show()
	rock.show()
	grove.show()
	ok = (await capture(out,"side-restored")) and ok
	if ok:
		print("STAIR_SHELF_NATIVE_CONTROLS_OK 26")
	quit(0 if ok else 4)

func capture(out: String, name: String) -> bool:
	for i in 10:
		await process_frame
		RenderingServer.force_draw(false)
	var image := root.get_texture().get_image()
	return image != null and image.get_size() == aperture and image.save_png(out.path_join(name+".png")) == OK
