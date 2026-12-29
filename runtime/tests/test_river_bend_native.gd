extends SceneTree
## Same-pose seated A/B and negative controls for reflection and body color.
const Room = preload("res://main.tscn")
const LOOKS := ["day", "golden-hour", "light-rain", "blizzard", "night"]
const REFLECTION := "bend_reflection_enabled"
const BODY := "bend_body_enabled"
const ATLAS := "channel_enabled"
const SUN := "solar_glint"
var written := 0

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var out := OS.get_environment("RIVER_BEND_CONTROL_OUT")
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
		var reflection: Variant = water.get_shader_parameter(REFLECTION)
		var body: Variant = water.get_shader_parameter(BODY)
		var atlas: Variant = water.get_shader_parameter(ATLAS)
		ok = (await capture(out,look+"-on")) and ok
		water.set_shader_parameter(REFLECTION,false)
		ok = (await capture(out,look+"-legacy-reflection")) and ok
		water.set_shader_parameter(BODY,false)
		ok = (await capture(out,look+"-legacy")) and ok
		if look == "day":
			room.forest.composite.hide()
			ok = (await capture(out,"air-off-legacy")) and ok
			water.set_shader_parameter(ATLAS,false)
			ok = (await capture(out,"air-off-no-atlas")) and ok
			water.set_shader_parameter(REFLECTION,reflection)
			ok = (await capture(out,"air-off-no-atlas-reflection-on")) and ok
			water.set_shader_parameter(ATLAS,atlas)
			ok = (await capture(out,"air-off-reflection-only")) and ok
			water.set_shader_parameter(BODY,body)
			ok = (await capture(out,"air-off-on")) and ok
			ok = (await reach_mask(room,water,out)) and ok
			room.forest.composite.show()
		if look == "golden-hour":
			var sun: Variant = water.get_shader_parameter(SUN)
			water.set_shader_parameter(SUN,0.0)
			ok = (await capture(out,"golden-no-sun-legacy")) and ok
			water.set_shader_parameter(REFLECTION,reflection)
			water.set_shader_parameter(BODY,body)
			ok = (await capture(out,"golden-no-sun-on")) and ok
			water.set_shader_parameter(SUN,sun)
		water.set_shader_parameter(REFLECTION,reflection)
		water.set_shader_parameter(BODY,body)
		ok = (await capture(out,look+"-restored")) and ok
	if ok:
		print("RIVER_BEND_NATIVE_CONTROLS_OK ",written)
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
#include "res://river_bend.gdshaderinc"
uniform bool white_inside = true;
varying float station;
void vertex() { station = -(MODEL_MATRIX * vec4(VERTEX,1.0)).z; }
void fragment() { ALBEDO = vec3(float(white_inside && river_bend_weight(station) > 0.0)); }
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
	if frame == null or frame.get_size() != Vector2i(515,1920) or frame.save_png(out.path_join(label + ".png")) != OK:
		return false
	written += 1
	return true
