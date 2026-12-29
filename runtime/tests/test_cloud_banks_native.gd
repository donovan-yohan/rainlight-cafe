extends SceneTree
## Isolate cloud compositing, motion and imported field bytes in the seated scene.
const Room = preload("res://main.tscn")
const FIELD := "res://assets/sculpted-cloud-banks.png"
const SIZE := Vector2i(515,1920)
const LOOKS := ["clear-blue", "day", "partly-cloudy", "heavy-cloud", "overcast", "golden-hour", "night"]

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var out := OS.get_environment("CLOUD_BANKS_CONTROL_OUT")
	if out.is_empty() or DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(out) != OK:
		quit(2)
		return
	var room = Room.instantiate()
	root.add_child(room)
	if not room.startup_error.is_empty() or room.forest.composite == null:
		quit(3)
		return
	room.capture_active = true
	room.set_process(false)
	room.wind_clock = 2.59
	var air: ShaderMaterial = room.forest.air_material
	var baked: Texture2D = air.get_shader_parameter("cloud_banks")
	var actual := baked.get_image() if baked != null else null
	var original := Image.new()
	if actual == null or baked.resource_path != FIELD or original.load_png_from_buffer(FileAccess.get_file_as_bytes(FIELD)) != OK:
		quit(4)
		return
	actual.convert(Image.FORMAT_RGB8)
	original.convert(Image.FORMAT_RGB8)
	if actual.get_size() != Vector2i(1920,320) or actual.get_size() != original.get_size() or actual.get_data() != original.get_data():
		quit(5)
		return
	# Weather changes the foliage envelope. Read depth at each matched pose,
	# not from one daylight mask reused across different wind strengths.
	var diagnostic := ShaderMaterial.new()
	diagnostic.render_priority = air.render_priority
	diagnostic.shader = Shader.new()
	diagnostic.shader.code = """shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled, depth_draw_never, depth_test_disabled;
uniform sampler2D opaque_depth : hint_depth_texture, filter_nearest, repeat_disable;
void vertex() { POSITION = vec4(VERTEX.xy,1.0,1.0); }
void fragment() { ALBEDO = vec3(float(texture(opaque_depth,SCREEN_UV).r <= 0.0)); }
"""
	var ok := true
	for look: String in LOOKS:
		room._set_look(look)
		room.apply_visual_state()
		ok = await capture(out,look+"-on") and ok
		air.set_shader_parameter("clouds_enabled",false)
		ok = await capture(out,look+"-off") and ok
		air.set_shader_parameter("clouds_enabled",true)
		if look == "day" or look == "heavy-cloud":
			air.set_shader_parameter("nature_clock",18.0)
			ok = await capture(out,look+"-later") and ok
			air.set_shader_parameter("clouds_enabled",false)
			ok = await capture(out,look+"-later-off") and ok
			air.set_shader_parameter("nature_clock",2.59)
			air.set_shader_parameter("clouds_enabled",true)
		ok = await capture(out,look+"-restored") and ok
		room.forest.composite.material_override = diagnostic
		ok = await capture(out,look+"-opaque-depth-sky") and ok
		room.forest.composite.material_override = air
	if ok:
		print("CLOUD_BANKS_NATIVE_CONTROLS_OK ",actual.get_size())
	quit(0 if ok else 6)

func capture(out: String, label: String) -> bool:
	for i in 8:
		await process_frame
		RenderingServer.force_draw(false)
	var frame := root.get_texture().get_image()
	return frame != null and frame.get_size() == SIZE and frame.save_png(out.path_join(label+".png")) == OK
