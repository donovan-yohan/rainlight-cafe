extends SceneTree
## Ordinary seated renderer: separate reflection, direct glints, atmosphere, and the water clock.
const Room = preload("res://main.tscn")
const LOOKS := ["day", "golden-hour", "light-rain", "blizzard", "night"]
const REFLECT := "bridge_reflection_finish"
const GLINT := "bridge_glint_finish"
const GOLD := "solar_glint"
const LOW_AIR := "bridge_low_air_enabled"

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var out := OS.get_environment("BRIDGE_WATER_CONTROL_OUT")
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
	var air: ShaderMaterial = room.forest.composite.material_override
	var ok := true
	for look: String in LOOKS:
		room._set_look(look)
		room.apply_visual_state()
		ok = (await capture(out,look+"-on")) and ok
		var low_air: Variant = air.get_shader_parameter(LOW_AIR)
		air.set_shader_parameter(LOW_AIR,false)
		ok = (await capture(out,look+"-legacy-low-air")) and ok
		var reflection: Variant = water.get_shader_parameter(REFLECT)
		var glint: Variant = water.get_shader_parameter(GLINT)
		water.set_shader_parameter(REFLECT,false)
		ok = (await capture(out,look+"-legacy-reflection")) and ok
		water.set_shader_parameter(GLINT,false)
		ok = (await capture(out,look+"-legacy")) and ok
		air.set_shader_parameter(LOW_AIR,low_air)
		water.set_shader_parameter(REFLECT,reflection)
		if look == "golden-hour":
			ok = (await capture(out,look+"-legacy-glint")) and ok
			var gain: Variant = water.get_shader_parameter(GOLD)
			water.set_shader_parameter(GOLD,0.0)
			ok = (await capture(out,look+"-sun-off-legacy-glint")) and ok
			water.set_shader_parameter(GLINT,glint)
			ok = (await capture(out,look+"-sun-off")) and ok
			water.set_shader_parameter(GOLD,gain)
			room.gorge.set_clock(4.17)
			ok = (await capture(out,look+"-later")) and ok
			water.set_shader_parameter(GLINT,false)
			ok = (await capture(out,look+"-later-legacy-glint")) and ok
			room.gorge.set_clock(2.59)
		water.set_shader_parameter(GLINT,glint)
		if look == "day":
			room.forest.composite.hide()
			ok = (await capture(out,"air-off-on")) and ok
			water.set_shader_parameter(REFLECT,false)
			ok = (await capture(out,"air-off-legacy-reflection")) and ok
			var atlas: Variant = water.get_shader_parameter("channel_enabled")
			water.set_shader_parameter("channel_enabled",false)
			ok = (await capture(out,"air-off-no-atlas")) and ok
			water.set_shader_parameter("channel_enabled",atlas)
			water.set_shader_parameter(REFLECT,reflection)
			ok = (await reach_mask(room,water,out)) and ok
			room.forest.composite.show()
		ok = (await capture(out,look+"-restored")) and ok
	if ok:
		print("BRIDGE_WATER_NATIVE_CONTROLS_OK 35")
	quit(0 if ok else 4)

func reach_mask(room: Node, water: ShaderMaterial, out: String) -> bool:
	var river := room.find_child("RiverSurface",true,false) as MeshInstance3D
	var apron: MeshInstance3D = room.gorge.apron
	if river == null or apron == null or river.material_override != water or apron.material_override != water:
		return false
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode cull_disabled, unshaded, fog_disabled, depth_draw_opaque;
#include "res://bridge_water.gdshaderinc"
uniform bool white_inside = true;
varying float station;
void vertex() { station = -(MODEL_MATRIX * vec4(VERTEX,1.0)).z; }
void fragment() { ALBEDO = vec3(float(white_inside && bridge_water_weight(station) > 0.0)); }
"""
	var matte := ShaderMaterial.new()
	matte.shader = shader
	river.material_override = matte
	apron.material_override = matte
	var ok := await capture(out,"reach-white")
	matte.set_shader_parameter("white_inside",false)
	ok = (await capture(out,"reach-black")) and ok
	river.material_override = water
	apron.material_override = water
	return ok

func capture(out: String, label: String) -> bool:
	for i in 8:
		await process_frame
		RenderingServer.force_draw(false)
	var frame := root.get_texture().get_image()
	return frame != null and frame.get_size() == Vector2i(515,1920) and frame.save_png(out.path_join(label+".png")) == OK
