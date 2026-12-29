extends SceneTree
## Isolate the late water tint in the real seated scene, not a water fixture.
const SIZE := Vector2i(1030, 3840)
const FEATURE := "rain_pigment_enabled"
const WET := ["light-rain", "rain", "thunderstorm"]
var out: String
var count := 0

func _initialize() -> void:
	call_deferred("run")

func shot(tag: String) -> bool:
	for i in 8:
		await process_frame
	RenderingServer.force_draw(false)
	var img := root.get_texture().get_image()
	if img == null or img.get_size() != SIZE or img.save_png(out.path_join(tag + ".png")) != OK:
		printerr("Invalid rain pigment capture: ", tag)
		return false
	count += 1
	return true

func run() -> void:
	out = OS.get_environment("RAIN_PIGMENT_OUT")
	if out.is_empty() or DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(out) != OK:
		quit(2)
		return
	root.content_scale_size = SIZE
	var room = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(room)
	var water: ShaderMaterial = room.gorge.water
	var river := room.find_child("RiverSurface", true, false) as MeshInstance3D
	var apron: MeshInstance3D = room.gorge.apron
	var air: MeshInstance3D = room.forest.composite
	if not room.startup_error.is_empty() or water == null or river == null or apron == null or air == null:
		printerr(room.startup_error)
		quit(3)
		return
	room.capture_active = true
	room.set_process(false)
	room.wind_clock = 2.59
	room._set_look("golden-hour")
	room.apply_visual_state()
	for i in 12:
		await process_frame
	RenderingServer.force_draw(false)
	var ok := true
	for look: String in ["day", "overcast", "light-snow", "heavy-snow", "blizzard", "night"] + WET:
		room._set_look(look)
		room.apply_visual_state()
		var wet: float = water.get_shader_parameter("rain_amount")
		if (wet > 0.0) != WET.has(look):
			printerr("Unexpected water rain amount: ", look, " ", wet)
			quit(4)
			return
		print("RAIN_PIGMENT_LOOK ", look, " ", wet)
		water.set_shader_parameter(FEATURE, true)
		ok = (await shot(look + "-on")) and ok
		water.set_shader_parameter(FEATURE, false)
		ok = (await shot(look + "-off")) and ok
		water.set_shader_parameter(FEATURE, true)
		if WET.has(look):
			var glint: Variant = water.get_shader_parameter("solar_glint")
			water.set_shader_parameter("solar_glint", 0.0)
			air.hide()
			ok = (await shot(look + "-isolated-on")) and ok
			water.set_shader_parameter(FEATURE, false)
			ok = (await shot(look + "-isolated-off")) and ok
			if look == "thunderstorm":
				var clock: float = water.get_shader_parameter("river_clock")
				room.gorge.set_clock(clock + 3.10)
				ok = (await shot("clock-off")) and ok
				water.set_shader_parameter(FEATURE, true)
				ok = (await shot("clock-on")) and ok
				room.gorge.set_clock(clock)
				ok = (await shot("clock-restored")) and ok
			water.set_shader_parameter(FEATURE, true)
			water.set_shader_parameter("solar_glint", glint)
			air.show()
			ok = (await shot(look + "-restored")) and ok
	room._set_look("day")
	room.apply_visual_state()
	air.hide()
	var debug := Shader.new()
	debug.code = """shader_type spatial;
render_mode cull_disabled, unshaded, fog_disabled, depth_draw_opaque;
uniform bool witness = false;
uniform vec4 bounds;
uniform sampler2D shore_data : repeat_disable, filter_linear;
varying vec3 world;
void vertex() { world = (MODEL_MATRIX*vec4(VERTEX,1.0)).xyz; }
void fragment() {
	float station = -world.z;
	vec3 field = texture(shore_data, (vec2(world.x,station)-bounds.xy)/bounds.zw).rgb;
	float bank_gap = (field.g*2.0-1.0)*4.0;
	bool interior = station > 105.0 && station < 352.0 && bank_gap > .85;
	ALBEDO = witness ? vec3(1.0,float(interior),field.r) : vec3(0.0);
}"""
	var mat := ShaderMaterial.new()
	mat.shader = debug
	mat.set_shader_parameter("bounds", water.get_shader_parameter("shore_bounds"))
	mat.set_shader_parameter("shore_data", water.get_shader_parameter("shore_contact"))
	var old_river := river.material_override
	var old_apron := apron.material_override
	river.material_override = mat
	apron.material_override = mat
	ok = (await shot("water-black")) and ok
	mat.set_shader_parameter("witness", true)
	ok = (await shot("water-witness")) and ok
	river.material_override = old_river
	apron.material_override = old_apron
	if ok and count == 32:
		print("RAIN_PIGMENT_NATIVE_OK ", count)
	quit(0 if ok and count == 32 else 5)
