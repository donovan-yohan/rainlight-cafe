extends SceneTree
## Ordinary seated controls for the far-rock fraction of the reflection atlas.
const Room = preload("res://main.tscn")
const PATH := "res://assets/shore/channel-reflection.png"
const FEATURE := "reflected_reach_enabled"
const LOOKS := ["day", "golden-hour", "light-rain", "blizzard", "night"]
var out: String
var written := 0

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	out = OS.get_environment("REFLECTED_REACH_CONTROL_OUT")
	if out.is_empty() or DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(out) != OK:
		quit(2)
		return
	var room = Room.instantiate()
	root.add_child(room)
	var water := room.gorge.water as ShaderMaterial
	if not room.startup_error.is_empty() or water == null or room.forest.composite == null:
		printerr(room.startup_error)
		quit(3)
		return
	var atlas := water.get_shader_parameter("channel_reflection") as Texture2D
	var eye: Vector3 = water.get_shader_parameter("channel_eye")
	var packed := Image.new()
	if atlas == null or eye.distance_to(room.camera.global_position) > .001 or packed.load_png_from_buffer(FileAccess.get_file_as_bytes(PATH)) != OK:
		quit(4)
		return
	var imported := atlas.get_image()
	if imported == null or imported.get_format() != Image.FORMAT_RGBA8 or not imported.has_mipmaps():
		quit(5)
		return
	imported.clear_mipmaps()
	if packed.get_format() != Image.FORMAT_RGBA8 or packed.get_size() != Vector2i(320,768) or imported.get_data() != packed.get_data():
		printerr("Imported packed field altered the source channel bytes")
		quit(6)
		return
	# Preserve total coverage and tone. Change only the attributed fraction.
	var empty_class := packed.duplicate() as Image
	for y in empty_class.get_height():
		for x in empty_class.get_width():
			var pixel := empty_class.get_pixel(x,y)
			empty_class.set_pixel(x,y,Color(pixel.r,pixel.g,pixel.b,0.0))
	if empty_class.generate_mipmaps() != OK:
		quit(7)
		return
	var empty_texture := ImageTexture.create_from_image(empty_class)
	room.capture_active = true
	room.set_process(false)
	room.wind_clock = 2.59
	var ok := true
	for look: String in LOOKS:
		room._set_look(look)
		room.apply_visual_state()
		water.set_shader_parameter(FEATURE,true)
		ok = (await capture(look+"-on")) and ok
		water.set_shader_parameter(FEATURE,false)
		ok = (await capture(look+"-off")) and ok
		water.set_shader_parameter(FEATURE,true)
		ok = (await capture(look+"-restored")) and ok
		if look == "day":
			water.set_shader_parameter("channel_reflection",empty_texture)
			ok = (await capture("day-empty-class")) and ok
			water.set_shader_parameter("channel_reflection",atlas)
			room.forest.composite.hide()
			ok = (await capture("air-off-on")) and ok
			water.set_shader_parameter(FEATURE,false)
			ok = (await capture("air-off-off")) and ok
			water.set_shader_parameter("channel_enabled",false)
			ok = (await capture("atlas-off-feature-off")) and ok
			water.set_shader_parameter(FEATURE,true)
			ok = (await capture("atlas-off-feature-on")) and ok
			water.set_shader_parameter("channel_enabled",true)
			ok = (await reach_mask(room,water)) and ok
			room.forest.composite.show()
		if look == "golden-hour":
			var solar: Variant = water.get_shader_parameter("solar_glint")
			water.set_shader_parameter("solar_glint",0.0)
			ok = (await capture("no-sun-on")) and ok
			water.set_shader_parameter(FEATURE,false)
			ok = (await capture("no-sun-off")) and ok
			water.set_shader_parameter(FEATURE,true)
			water.set_shader_parameter("solar_glint",solar)
	room._set_look("day")
	room.apply_visual_state()
	room.camera.global_position = eye + Vector3(.6,0,0)
	ok = (await capture("outside-eye-on")) and ok
	water.set_shader_parameter(FEATURE,false)
	ok = (await capture("outside-eye-off")) and ok
	room.camera.global_position = eye
	water.set_shader_parameter(FEATURE,true)
	ok = (await capture("day-final-restore")) and ok
	if ok and written == 27:
		print("REFLECTED_REACH_NATIVE_CONTROLS_OK 27")
	quit(0 if ok and written == 27 else 8)

func reach_mask(room: Node, water: ShaderMaterial) -> bool:
	var river := room.find_child("RiverSurface",true,false) as MeshInstance3D
	var apron: MeshInstance3D = room.gorge.apron
	if river == null or apron == null or river.material_override != water or apron.material_override != water:
		return false
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode cull_disabled, unshaded, fog_disabled, depth_draw_opaque;
#include "res://reflected_reach.gdshaderinc"
uniform bool white_inside = true;
varying float station;
void vertex() { station = -(MODEL_MATRIX * vec4(VERTEX,1.0)).z; }
void fragment() { ALBEDO = vec3(float(white_inside && reflected_reach_weight(station) > 0.0)); }
"""
	var matte := ShaderMaterial.new()
	matte.shader = shader
	river.material_override = matte
	apron.material_override = matte
	var ok := await capture("reach-white")
	matte.set_shader_parameter("white_inside",false)
	ok = (await capture("reach-black")) and ok
	river.material_override = water
	apron.material_override = water
	return ok

func capture(label: String) -> bool:
	for i in 9:
		await process_frame
		RenderingServer.force_draw(false)
	var frame := root.get_texture().get_image()
	if frame == null or frame.get_size() != Vector2i(515,1920) or frame.save_png(out.path_join(label+".png")) != OK:
		return false
	written += 1
	return true
