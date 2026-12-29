extends SceneTree
## Ordinary-seat attribution and exact on/off controls for the far bed chart.
const ROOM = preload("res://main.tscn")
const SIZE := Vector2i(1030, 3840)
const FEATURE := "shelf_water_enabled"
var out: String
var count := 0

func _initialize() -> void:
	call_deferred("run")

func shot(tag: String) -> bool:
	for i in 8:
		await process_frame
	RenderingServer.force_draw(false)
	var pic := root.get_texture().get_image()
	if pic == null or pic.get_size() != SIZE or pic.save_png(out.path_join(tag + ".png")) != OK:
		printerr("Invalid shelf water capture: ", tag)
		return false
	count += 1
	return true

func run() -> void:
	out = OS.get_environment("SHELF_WATER_OUT")
	if out.is_empty() or DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(out) != OK:
		quit(2)
		return
	root.content_scale_size = SIZE
	var room = ROOM.instantiate()
	root.add_child(room)
	var water: ShaderMaterial = room.gorge.water
	var composite: MeshInstance3D = room.forest.composite
	var river := room.find_child("RiverSurface", true, false) as MeshInstance3D
	var apron: MeshInstance3D = room.gorge.apron
	if not room.startup_error.is_empty() or water == null or composite == null or river == null or apron == null or not room.gorge.report.get("bridge_pool_field_bound", false):
		printerr(room.startup_error)
		quit(3)
		return
	var attribution := OS.get_environment("SHELF_WATER_ATTRIBUTION") == "1"
	room.capture_active = true
	room.set_process(false)
	room.wind_clock = 2.59
	room._set_look("golden-hour")
	room.apply_visual_state()
	for i in 12:
		await process_frame
	RenderingServer.force_draw(false)
	var ok := true
	for look in ["day", "overcast", "rain", "thunderstorm", "blizzard", "night", "golden-hour"]:
		room._set_look(look)
		room.apply_visual_state()
		if not attribution:
			water.set_shader_parameter(FEATURE, true)
		ok = (await shot(look + "-on")) and ok
		if attribution:
			water.set_shader_parameter("pool_enabled", false)
			ok = (await shot(look + "-bed-off")) and ok
			water.set_shader_parameter("pool_enabled", true)
		else:
			water.set_shader_parameter(FEATURE, false)
			ok = (await shot(look + "-off")) and ok
			water.set_shader_parameter(FEATURE, true)
		if look in ["overcast", "thunderstorm", "golden-hour"]:
			composite.hide()
			var solar: Variant = water.get_shader_parameter("solar_glint")
			water.set_shader_parameter("solar_glint", 0.0)
			ok = (await shot(look + "-isolated-on")) and ok
			if attribution:
				for uniform_name in ["backreach_water_enabled", "channel_enabled", "pool_enabled"]:
					water.set_shader_parameter(uniform_name, false)
					ok = (await shot(look + "-no-" + uniform_name)) and ok
					water.set_shader_parameter(uniform_name, true)
			else:
				water.set_shader_parameter(FEATURE, false)
				ok = (await shot(look + "-isolated-off")) and ok
				if look == "overcast":
					var clock: float = water.get_shader_parameter("river_clock")
					room.gorge.set_clock(clock + 4.56)
					ok = (await shot("water-clock-off")) and ok
					water.set_shader_parameter(FEATURE, true)
					ok = (await shot("water-clock-on")) and ok
					room.gorge.set_clock(clock)
				water.set_shader_parameter("pool_enabled", false)
				water.set_shader_parameter(FEATURE, false)
				ok = (await shot(look + "-no-chart-off")) and ok
				water.set_shader_parameter(FEATURE, true)
				ok = (await shot(look + "-no-chart-on")) and ok
				water.set_shader_parameter("pool_enabled", true)
			water.set_shader_parameter("solar_glint", solar)
			composite.show()
		ok = (await shot(look + "-restore")) and ok

	# White and black passes use the real water geometry and opaque depth. The
	# green channel also identifies the world-space bounds of the existing chart.
	room._set_look("day")
	room.apply_visual_state()
	composite.hide()
	room.rain.hide()
	var debug := Shader.new()
	debug.code = """shader_type spatial;
render_mode cull_disabled, unshaded, fog_disabled, depth_draw_opaque;
uniform int mode = 0;
uniform vec4 bounds;
uniform sampler2D field : repeat_disable, filter_linear_mipmap;
varying vec3 world;
void vertex() { world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 uv = (vec2(world.x, -world.z)-bounds.xy)/bounds.zw;
	bool inside_chart = all(greaterThan(uv, vec2(0.0))) && all(lessThan(uv, vec2(1.0)));
	ALBEDO = vec3(0.0);
	if (mode == 1) {
		ALBEDO = vec3(1.0, float(inside_chart), clamp((-world.z-300.0)/300.0,0.0,1.0));
	} else if (mode == 2 && inside_chart) {
		vec3 bed = texture(field, uv).rgb;
		ALBEDO = vec3(1.0, bed.r/max(.004,bed.b), bed.b);
	}
}"""
	var material := ShaderMaterial.new()
	material.shader = debug
	material.set_shader_parameter("bounds", water.get_shader_parameter("pool_bounds"))
	material.set_shader_parameter("field", water.get_shader_parameter("pool_field"))
	var previous_river := river.material_override
	var previous_apron := apron.material_override
	river.material_override = material
	apron.material_override = material
	material.set_shader_parameter("mode", 0)
	ok = (await shot("depth-black")) and ok
	material.set_shader_parameter("mode", 1)
	ok = (await shot("depth-reach")) and ok
	material.set_shader_parameter("mode", 2)
	ok = (await shot("depth-geometry")) and ok
	river.material_override = previous_river
	apron.material_override = previous_apron
	var expected := 36 if attribution else 38
	if ok and count == expected:
		print("SHELF_WATER_NATIVE_OK ", count)
	quit(0 if ok and count == expected else 4)
