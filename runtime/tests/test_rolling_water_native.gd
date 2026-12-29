extends SceneTree
## Ordinary seat, fixed weather pose, and an independently stepped water clock.
const ROOM = preload("res://main.tscn")
const SIZE := Vector2i(1030,3840)
const FEATURE := "rolling_water_diffuse"
const LOOKS := ["day","overcast","golden-hour","light-rain","heavy-snow","night"]
var out: String
var count := 0

func _initialize() -> void:
	call_deferred("run")

func shot(tag: String) -> bool:
	for i in 8:
		await process_frame
	RenderingServer.force_draw(false)
	var pic := root.get_texture().get_image()
	if pic == null or pic.get_size() != SIZE or pic.save_png(out.path_join(tag+".png")) != OK:
		printerr("Invalid Rolling Water proof frame: ",tag)
		return false
	count += 1
	return true

func run() -> void:
	out = OS.get_environment("ROLLING_WATER_OUT")
	if out.is_empty() or DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(out) != OK:
		quit(2)
		return
	root.content_scale_size = SIZE
	var room = ROOM.instantiate()
	root.add_child(room)
	var water: ShaderMaterial = room.gorge.water
	var river := room.find_child("RiverSurface",true,false) as MeshInstance3D
	var apron: MeshInstance3D = room.gorge.apron
	if not room.startup_error.is_empty() or water == null or river == null or apron == null:
		printerr(room.startup_error)
		quit(3)
		return
	room.capture_active = true
	room.set_process(false)
	room.wind_clock = 2.59
	room._set_look("golden-hour")
	room.apply_visual_state()
	for i in 10:
		await process_frame
	RenderingServer.force_draw(false)
	var ok := true
	for look: String in LOOKS:
		room._set_look(look)
		room.apply_visual_state()
		water.set_shader_parameter(FEATURE,true)
		ok = (await shot(look+"-on")) and ok
		water.set_shader_parameter(FEATURE,false)
		ok = (await shot(look+"-off")) and ok
		water.set_shader_parameter(FEATURE,true)
		ok = (await shot(look+"-restore")) and ok
		if look == "golden-hour":
			water.set_shader_parameter("solar_glint",0.0)
			ok = (await shot("golden-no-solar")) and ok
	room._set_look("overcast")
	room.apply_visual_state()
	room.forest.composite.hide()
	water.set_shader_parameter("solar_glint",0.0)
	var clock: float = water.get_shader_parameter("river_clock")
	for pose in 2:
		water.set_shader_parameter("river_clock",clock+float(pose)*1.37)
		water.set_shader_parameter(FEATURE,true)
		ok = (await shot("air-%d-on" % pose)) and ok
		water.set_shader_parameter(FEATURE,false)
		ok = (await shot("air-%d-off" % pose)) and ok
	water.set_shader_parameter(FEATURE,true)
	water.set_shader_parameter("river_clock",clock)
	ok = (await shot("air-restored")) and ok
	var witness := Shader.new()
	witness.code = """
shader_type spatial;
render_mode cull_disabled, unshaded, fog_disabled, depth_draw_opaque;
#include "res://current_packets.gdshaderinc"
#include "res://rolling_water.gdshaderinc"
varying vec3 world_pos;
uniform sampler2D shore_contact : repeat_disable, filter_linear;
uniform vec4 shore_bounds;
uniform bool white = true;
void vertex() { world_pos = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz; }
void fragment() {
    vec2 p = vec2(world_pos.x,-world_pos.z);
    float bank = (texture(shore_contact,(p-shore_bounds.xy)/shore_bounds.zw).g*2.0-1.0)*4.0;
    ALBEDO = vec3(float(white && rolling_water_weight(p.y,bank)>0.0));
}
"""
	var matte := ShaderMaterial.new()
	matte.shader = witness
	for field: String in ["shore_contact","shore_bounds"]:
		matte.set_shader_parameter(field,water.get_shader_parameter(field))
	river.material_override = matte
	apron.material_override = matte
	ok = (await shot("reach-white")) and ok
	matte.set_shader_parameter("white",false)
	ok = (await shot("reach-black")) and ok
	river.material_override = water
	apron.material_override = water
	if ok and count == 26:
		print("ROLLING_WATER_NATIVE_CONTROLS_OK 26")
	quit(0 if ok and count == 26 else 7)
