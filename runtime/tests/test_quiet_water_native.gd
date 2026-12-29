extends SceneTree
## Isolate diffuse crests, direct glints and water time at the ordinary seat.
const Room = preload("res://main.tscn")
const LOOKS := ["day", "golden-hour", "light-rain", "blizzard", "night"]
const FILL := "quiet_water_diffuse"
const GLINT := "quiet_water_solar"
const SOLAR := "solar_glint"
var out: String
var written := 0

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	out = OS.get_environment("QUIET_WATER_CONTROL_OUT")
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
	room.capture_active = true
	room.set_process(false)
	room.wind_clock = 2.59
	var ok := true
	for look: String in LOOKS:
		room._set_look(look)
		room.apply_visual_state()
		water.set_shader_parameter(FILL,true)
		water.set_shader_parameter(GLINT,true)
		ok = (await capture(look+"-on")) and ok
		water.set_shader_parameter(GLINT,false)
		ok = (await capture(look+"-old-glint")) and ok
		water.set_shader_parameter(FILL,false)
		ok = (await capture(look+"-old")) and ok
		water.set_shader_parameter(FILL,true)
		water.set_shader_parameter(GLINT,true)
		if look == "day":
			room.forest.composite.hide()
			ok = (await capture("air-off-on")) and ok
			water.set_shader_parameter(FILL,false)
			ok = (await capture("air-off-old-fill")) and ok
			water.set_shader_parameter(FILL,true)
			ok = (await reach_mask(room,water)) and ok
			room.forest.composite.show()
		if look == "golden-hour":
			var solar: Variant = water.get_shader_parameter(SOLAR)
			water.set_shader_parameter(SOLAR,0.0)
			ok = (await capture("sun-off")) and ok
			water.set_shader_parameter(GLINT,false)
			ok = (await capture("sun-off-old-glint")) and ok
			water.set_shader_parameter(SOLAR,solar)
			water.set_shader_parameter(GLINT,true)
			room.gorge.set_clock(4.17)
			ok = (await capture("later-on")) and ok
			water.set_shader_parameter(GLINT,false)
			ok = (await capture("later-old-glint")) and ok
			water.set_shader_parameter(GLINT,true)
			water.set_shader_parameter(SOLAR,0.0)
			ok = (await capture("later-sun-off")) and ok
			room.gorge.set_clock(2.59)
			water.set_shader_parameter(SOLAR,solar)
		ok = (await capture(look+"-restored")) and ok
	if ok and written == 29:
		print("QUIET_WATER_NATIVE_CONTROLS_OK 29")
	quit(0 if ok and written == 29 else 4)

func reach_mask(room: Node, water: ShaderMaterial) -> bool:
	var river := room.find_child("RiverSurface",true,false) as MeshInstance3D
	var apron: MeshInstance3D = room.gorge.apron
	if river == null or apron == null or river.material_override != water or apron.material_override != water:
		return false
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode cull_disabled, unshaded, fog_disabled, depth_draw_opaque;
#include "res://current_packets.gdshaderinc"
#include "res://quiet_water.gdshaderinc"
uniform sampler2D contact : repeat_disable, filter_linear;
uniform vec4 bounds;
uniform bool inside = true;
varying vec3 world;
void vertex() { world = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz; }
void fragment() {
    vec2 p = vec2(world.x,-world.z);
    float distance_to_bank = (texture(contact,(p-bounds.xy)/bounds.zw).g*2.0-1.0)*4.0;
    ALBEDO = vec3(float(inside && quiet_water_weight(p.y)>0.0 && distance_to_bank>1.24));
}
"""
	var matte := ShaderMaterial.new()
	matte.shader = shader
	matte.set_shader_parameter("contact",water.get_shader_parameter("shore_contact"))
	matte.set_shader_parameter("bounds",water.get_shader_parameter("shore_bounds"))
	river.material_override = matte
	apron.material_override = matte
	var ok := await capture("reach-white")
	matte.set_shader_parameter("inside",false)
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
