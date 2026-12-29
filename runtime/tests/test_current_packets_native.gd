extends SceneTree
## Freeze the ordinary seated renderer; isolate diffuse fill, solar glints and water clock.
const Room = preload("res://main.tscn")
const LOOKS := ["day", "golden-hour", "light-rain", "blizzard", "night"]
const FILL := "packet_fill_enabled"
const SPARK := "packet_spark_enabled"
const SUN := "solar_glint"
var written := 0

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var out := OS.get_environment("CURRENT_PACKETS_CONTROL_OUT")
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
		var fill: Variant = water.get_shader_parameter(FILL)
		var spark: Variant = water.get_shader_parameter(SPARK)
		ok = (await capture(out,look+"-on")) and ok
		water.set_shader_parameter(FILL,false)
		ok = (await capture(out,look+"-legacy-fill")) and ok
		water.set_shader_parameter(SPARK,false)
		ok = (await capture(out,look+"-legacy")) and ok
		water.set_shader_parameter(FILL,fill)
		water.set_shader_parameter(SPARK,spark)
		if look == "day":
			room.forest.composite.hide()
			ok = (await capture(out,"air-off-on")) and ok
			water.set_shader_parameter(FILL,false)
			water.set_shader_parameter(SPARK,false)
			ok = (await capture(out,"air-off-legacy")) and ok
			ok = (await reach_mask(room,water,out)) and ok
			water.set_shader_parameter(FILL,fill)
			water.set_shader_parameter(SPARK,spark)
			room.forest.composite.show()
		if look == "golden-hour":
			var solar: Variant = water.get_shader_parameter(SUN)
			water.set_shader_parameter(SUN,0.0)
			ok = (await capture(out,"golden-sun-off")) and ok
			water.set_shader_parameter(SPARK,false)
			ok = (await capture(out,"golden-sun-off-legacy-spark")) and ok
			water.set_shader_parameter(SUN,solar)
			ok = (await capture(out,"golden-legacy-spark")) and ok
			water.set_shader_parameter(SPARK,spark)
			room.gorge.set_clock(4.17)
			ok = (await capture(out,"golden-later")) and ok
			water.set_shader_parameter(SPARK,false)
			ok = (await capture(out,"golden-later-legacy-spark")) and ok
			room.gorge.set_clock(2.59)
			water.set_shader_parameter(SPARK,spark)
		ok = (await capture(out,look+"-restored")) and ok
	if ok:
		print("CURRENT_PACKETS_NATIVE_CONTROLS_OK ",written)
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
#include "res://current_packets.gdshaderinc"
uniform bool white_inside = true;
varying float station;
void vertex() { station = -(MODEL_MATRIX * vec4(VERTEX,1.0)).z; }
void fragment() { ALBEDO = vec3(float(white_inside && middle_packet_weight(station) > 0.0)); }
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
