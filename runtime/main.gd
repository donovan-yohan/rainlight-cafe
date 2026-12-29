extends Node3D
## Runtime ownership stays outside the imported hierarchy. Physical animations are local only.
const State = preload("res://demo_state.gd")
const Controls = preload("res://world_controls.gd")
const Rain = preload("res://bounded_rain.gd")
const StaticBatch = preload("res://static_batch.gd")
const CelLook = preload("res://cel_look.gd")
const Shaft = preload("res://bounded_shaft.gd")
const ForestAtmosphere = preload("res://forest_atmosphere.gd")
const PaintedSky = preload("res://painted_sky.gdshader")
const GorgeFinish = preload("res://gorge_finish.gd")
const NightTerraces = preload("res://night_terraces.gd")
const WeatherFX = preload("res://weather_fx.gd")
const LOOKS := {
	"day": [12.0, "CLEAR"], "clear-blue": [12.0, "BLUE"],
	"partly-cloudy": [12.0, "PARTLY_CLOUDY"], "heavy-cloud": [12.0, "HEAVY_CLOUD"],
	"overcast": [12.0, "OVERCAST"], "heavy-wind": [12.0, "WIND"],
	"light-rain": [14.0, "LIGHT_RAIN"], "rain": [14.0, "RAIN"],
	"thunderstorm": [14.0, "THUNDERSTORM"], "light-snow": [12.0, "LIGHT_SNOW"],
	"heavy-snow": [12.0, "HEAVY_SNOW"], "blizzard": [12.0, "BLIZZARD"],
	"autumn": [15.5, "AUTUMN"], "dawn": [6.35, "CLEAR"],
	"golden-hour": [17.0, "CLEAR"], "blue-hour": [18.7, "CLEAR"], "night": [0.0, "CLEAR"],
}
const GLB_PATH: String = "res://assets/rainlight-cafe.glb"
const REQUIRED: Array[String] = ["ViewMain", "CafeArchitecture", "PlayerDeck", "RecordDisc", "ButtonPrevious", "ButtonPlayPause", "ButtonNext", "VolumeRail", "VolumeHandle", "LampAnchor", "CliffLandscape", "RiverSurface"]
const TRACK_COLORS: Array[Color] = [Color(0.22, 0.15, 0.10), Color(0.11, 0.19, 0.20), Color(0.21, 0.13, 0.16)]
@export var load_scene_on_ready: bool = true
var state := State.new()
var controls: Node3D
var imported_scene: Node3D
var semantic_nodes: Dictionary = {}
var camera: Camera3D
var sun: DirectionalLight3D
var architecture_fill: DirectionalLight3D
var balcony_bounce: DirectionalLight3D
var eave_bounce: DirectionalLight3D
var lamp: OmniLight3D
var world_environment: WorldEnvironment
var sky_material: ShaderMaterial
var rain: MultiMeshInstance3D
var weather: Node3D
var day_cycle := false
var day_cycle_tick := 0.0
var manual_hour := false
var weather_materials: Array[ShaderMaterial] = []
var help_visible: bool = false
var help_label: Label
var error_label: Label
var startup_error: String = ""
var record: Node3D
var record_rest: Transform3D
var record_axis: Vector3 = Vector3.UP
var record_phase: float = 0.0
var record_material: Material
var cel := CelLook.new()
var forest := ForestAtmosphere.new()
var gorge := GorgeFinish.new()
var night_terraces := NightTerraces.new()
var shaft: MeshInstance3D
var wind_enabled := true
var fog_enabled := true
var wind_clock := 0.0
var capture_active := false
var imported_camera_signature: Dictionary = {}
var last_track: int = -1
var cli: Dictionary = {}
var applied_visual: Dictionary = {}
var foliage_batch_report: Dictionary = {}

func _ready() -> void:
	Engine.max_fps = clampi(int(ProjectSettings.get_setting("application/run/max_fps", 30)), 1, 240)
	cli = _parse_cli(OS.get_cmdline_user_args())
	if cli.has("art-hires"):
		get_window().content_scale_size = Vector2i(1030, 3840)
	wind_enabled = not cli.has("no-wind")
	day_cycle = cli.has("day-cycle")
	manual_hour = cli.has("hour")
	fog_enabled = not cli.has("no-fog") and not cli.has("no-atmosphere")
	if cli.has("look"):
		_set_look(str(cli.look))
	if manual_hour:
		state.set_hour(float(cli.hour))
	if cli.has("wind-time"):
		wind_clock = float(cli["wind-time"])
	if cli.has("max-fps"):
		Engine.max_fps = clampi(int(cli["max-fps"]), 1, 240)
	_make_environment()
	_make_labels()
	apply_visual_state()
	if not load_scene_on_ready:
		return
	if cli.has("invalid"):
		_fail("Unknown or incomplete runtime option: " + str(cli.invalid))
		return
	if not FileAccess.file_exists(GLB_PATH):
		_fail("Missing assets/rainlight-cafe.glb. Export the real composed Blender scene, then run Godot --editor --import. No substitute scene is generated. Close and relaunch after import.")
		return
	if not ResourceLoader.exists(GLB_PATH):
		_fail("The GLB exists but is not imported. Run Godot --headless --editor --path runtime --import, then relaunch.")
		return
	var packed := ResourceLoader.load(GLB_PATH) as PackedScene
	if packed == null:
		_fail("GLB import did not produce a PackedScene. Inspect the Godot import log; reimport the real GLB.")
		return
	imported_scene = packed.instantiate() as Node3D
	if imported_scene == null:
		_fail("Imported GLB root is not Node3D.")
		return
	add_child(imported_scene)
	var contract_error := validate_scene(imported_scene)
	if not contract_error.is_empty():
		_fail(contract_error)
		return
	for key in REQUIRED:
		semantic_nodes[key] = _find_exact(imported_scene, key)[0]
	camera = semantic_nodes.ViewMain as Camera3D
	camera.current = true
	imported_camera_signature = _camera_signature()
	# Keep the imported ViewMain projection, offsets, transform, near/far and FOV unchanged.
	# All exported lights are disabled; runtime lighting has one owner outside the GLB.
	for source in imported_scene.find_children("*", "Light3D", true, false):
		source.visible = false
	lamp.global_position = (semantic_nodes.LampAnchor as Node3D).global_position
	# A static world anchor, not a camera child. Spawn depth and the tight
	# support envelope in bounded_rain.gd keep the whole batch outside the eave.
	rain.global_position = camera.global_position
	weather.global_position = Vector3(camera.global_position.x, camera.global_position.y, 0.0)
	weather.fallen = imported_scene.find_child("Stoneforest_AutumnLeafLitter", true, false)
	controls = Controls.new()
	controls.name = "WorldControls"
	add_child(controls)
	var picking_error: String = controls.configure(camera, semantic_nodes, state)
	if not picking_error.is_empty():
		_fail(picking_error)
		return
	bind_record(semantic_nodes.RecordDisc)
	forest.forest_required = not cli.has("no-forest")
	forest.clouds_enabled = not cli.has("no-clouds")
	var forest_error := forest.bind(imported_scene, camera)
	if not forest_error.is_empty():
		_fail(forest_error)
		return
	cel.prepare_wind(imported_scene)
	if not cli.has("no-batching"):
		var batch_root := Node3D.new()
		batch_root.name = "StaticFoliageBatches"
		add_child(batch_root)
		foliage_batch_report = StaticBatch.batch(imported_scene, batch_root)
		if foliage_batch_report.has("error"):
			_fail(str(foliage_batch_report.error))
			return
	else:
		foliage_batch_report = {"disabled_for_comparison": true}
	cel.finish_materials(self)
	var stone_enabled := not cli.has("legacy-stone")
	var gorge_error := gorge.bind(imported_scene, stone_enabled, not cli.has("legacy-river"))
	if not gorge_error.is_empty():
		_fail(gorge_error)
		return
	var night_error := night_terraces.bind(imported_scene, cel, gorge)
	if not night_error.is_empty():
		_fail(night_error)
		return
	if stone_enabled:
		for material in forest.materials:
			material.set_shader_parameter("blend_gorge_ground", true)
	# A bounded art-directed sky fill keeps inhabited facades readable without
	# restoring the old near-unit self-emission on every surface in the valley.
	for material in cel.materials:
		if material.resource_name.contains("Exterior_") or material.resource_name.contains("SliceLeft_") or material.resource_name.contains("Stoneforest_") or int(material.get_shader_parameter("material_role")) in [6, 7]:
			weather_materials.append(material)
	for member in imported_scene.find_children("*", "MeshInstance3D", true, false):
		var label := str(member.name)
		if label == "NeighborHouse_Left" or label.begins_with("LowerCliffHouse_") or label.begins_with("OppositeCliffHouse_") or label.begins_with("Stoneforest_RightVillage") or label in ["Stoneforest_LandingPaving", "Stoneforest_LandingRetaining", "Stoneforest_LandingJoinery"]:
			member.layers |= 2
		if label == "NeighborHouse_Left" or label.begins_with("LowerCliffHouse_") or label == "CliffLedge_SteppedWalkway" or (label.begins_with("SliceLeft_") and not (label.contains("Crowns") or label.contains("Scrub") or label.contains("ExposedRock"))):
			member.layers |= 4
		if label.begins_with("Eave") or label == "CafeEaveRoofPlane":
			member.layers |= 8
	shaft.bind(imported_scene)
	# Explicit StandardMaterial3D -> cel adapter. Track feedback writes the
	# new shader uniform, not an obsolete duplicated StandardMaterial3D.
	if record is MeshInstance3D:
		record_material = record.get_active_material(0)
	last_track = -1
	advance_record(0.0)
	apply_visual_state()
	if cli.has("self-test") or cli.has("capture-dir") or cli.has("wind-frames"):
		call_deferred("_run_cli")

static func _parse_cli(arguments: PackedStringArray) -> Dictionary:
	var options: Dictionary = {}
	var index := 0
	while index < arguments.size():
		var argument := arguments[index]
		if argument in ["--self-test", "--no-batching", "--no-wind", "--no-fog", "--shafts", "--no-forest", "--no-clouds", "--no-atmosphere", "--legacy-stone", "--legacy-river", "--art-hires", "--day-cycle", "--no-litter", "--no-precip"]:
			options[argument.trim_prefix("--")] = true
		elif argument in ["--report", "--capture-dir", "--max-fps", "--look", "--wind-time", "--wind-frames", "--frame-count", "--capture-fps", "--hour"] and index + 1 < arguments.size() and not arguments[index + 1].begins_with("--"):
			index += 1
			options[argument.trim_prefix("--")] = arguments[index]
		else:
			options.invalid = argument
		index += 1
	if options.has("look") and not LOOKS.has(str(options.look)):
		options.invalid = "--look must be one of " + ", ".join(LOOKS.keys())
	for key in ["wind-time", "frame-count", "capture-fps", "max-fps", "hour"]:
		if options.has(key) and not str(options[key]).is_valid_float():
			options.invalid = "--" + key + " requires a finite number"
		elif options.has(key) and not is_finite(float(options[key])):
			options.invalid = "--" + key + " requires a finite number"
	return options

static func _find_exact(root_node: Node, key: String) -> Array[Node]:
	var found: Array[Node] = []
	if str(root_node.name) == key:
		found.append(root_node)
	for child in root_node.get_children():
		found.append_array(_find_exact(child, key))
	return found

func validate_scene(scene: Node) -> String:
	for key in REQUIRED:
		var matches := _find_exact(scene, key)
		if matches.size() != 1:
			return "Scene contract requires exactly one %s; found %d. Fix the Blender semantic name and reexport." % [key, matches.size()]
		if key == "ViewMain" and not matches[0] is Camera3D:
			return "ViewMain must import as Camera3D. Export the authored camera."
		if not matches[0] is Node3D:
			return key + " must import as Node3D."
	return ""

func _make_environment() -> void:
	forest.name = "ForestAtmosphereOwner"
	add_child(forest)
	world_environment = WorldEnvironment.new()
	world_environment.name = "RuntimeEnvironment"
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky_material = ShaderMaterial.new()
	sky_material.shader = PaintedSky
	sky.sky_material = sky_material
	forest.sky_material = sky_material
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	environment.fog_enabled = false # One composite owns aerial perspective.
	world_environment.environment = environment
	add_child(world_environment)
	sun = DirectionalLight3D.new()
	sun.name = "RuntimeSun"
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 40.0
	sun.light_angular_distance = 0.0
	sun.shadow_blur = 0.0
	sun.shadow_bias = 0.025
	sun.shadow_normal_bias = 0.6
	add_child(sun)
	architecture_fill = DirectionalLight3D.new()
	architecture_fill.name = "RuntimeArchitectureSkyFill"
	architecture_fill.shadow_enabled = false
	architecture_fill.light_cull_mask = 2
	architecture_fill.rotation_degrees = Vector3(-25.0, 60.0, 0.0)
	add_child(architecture_fill)
	balcony_bounce = DirectionalLight3D.new()
	balcony_bounce.name = "BalconyStudyReflectedLight"
	balcony_bounce.light_cull_mask = 4
	balcony_bounce.shadow_enabled = false
	balcony_bounce.rotation_degrees = Vector3(13.0, 104.0, 0.0)
	add_child(balcony_bounce)
	eave_bounce = DirectionalLight3D.new()
	eave_bounce.light_cull_mask = 8
	eave_bounce.light_color = Color(1.0, .72, .47)
	eave_bounce.rotation_degrees = Vector3(52.0, 170.0, 0.0)
	add_child(eave_bounce)
	lamp = OmniLight3D.new()
	lamp.name = "RuntimePracticalLamp"
	lamp.light_color = Color(1.0, 0.60, 0.28)
	lamp.omni_range = 2.4
	lamp.omni_attenuation = 1.8
	lamp.shadow_enabled = false
	add_child(lamp)
	rain = Rain.new()
	rain.name = "RuntimeBoundedRain"
	add_child(rain)
	weather = WeatherFX.new()
	weather.name = "LocalSeasonalWeather"
	add_child(weather)
	shaft = Shaft.new()
	shaft.enabled = cli.has("shafts")
	add_child(shaft)

func apply_visual_state() -> void:
	var visual = state.visual
	var elevation := sin((visual.hour - 6.0) / 24.0 * TAU)
	var daylight := smoothstep(-0.12, 0.35, elevation)
	var cloud: float = visual.cloud
	var old_direction := Vector3(-maxf(elevation * 78.0, 18.0), (visual.hour / 24.0) * 240.0 - 100.0, 0.0)
	# Art-directed late-day light through the actual scene opening. The visible
	# sun, sharp shadows and qualified shaft probes all use this same light.
	var pass_weight := smoothstep(13.4,16.9,visual.hour)*(1.0-smoothstep(18.4,19.3,visual.hour))
	var pass_direction := Vector3(-14.2 + (visual.hour-17.0)*7.0,177.25-(visual.hour-17.0)*2.0,0.0)
	sun.rotation_degrees = old_direction.lerp(pass_direction,pass_weight)
	# Modest artistic night fill, not an astronomical moon-position simulation.
	sun.light_energy = maxf(0.0, elevation) * (0.59 - cloud * 0.50) + (1.0 - daylight) * 0.075
	var daylight_color := Color(1.0, 0.61, 0.35).lerp(Color(1.0, 0.94, 0.80), clampf(elevation * 2.0, 0.0, 1.0))
	sun.light_color = Color(0.34, 0.48, 0.82).lerp(daylight_color, daylight)
	architecture_fill.light_color = Color(0.34, 0.46, 0.80).lerp(Color(0.68, 0.80, 1.0), daylight)
	architecture_fill.light_energy = lerpf(0.32, 0.55 + cloud * 0.08, daylight)
	balcony_bounce.light_color = Color(.48,.54,.74).lerp(Color(.78,.87,.92),daylight)
	balcony_bounce.light_energy = lerpf(.09,.43,daylight)
	eave_bounce.light_energy = lerpf(.16,.54,daylight)
	var environment := world_environment.environment
	environment.ambient_light_energy = 0.0 # Cel shadow floor has one explicit owner.
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	lamp.light_energy = lerpf(1.15, 0.32, daylight)
	rain.set_amount(visual.rain)
	rain.rain_material.set_shader_parameter("gust", visual.wind)
	rain.rain_material.set_shader_parameter("daylight", daylight)
	weather.apply(visual, daylight)
	if cli.has("no-litter") and weather.fallen != null:
		weather.fallen.visible = false
	if cli.has("no-precip"):
		rain.visible = false
		weather.snow.visible = false
		weather.leaves.visible = false
	cel.apply_palette(visual.hour, cloud, visual.wind if wind_enabled else 0.0, wind_clock)
	for material in weather_materials:
		material.set_shader_parameter("snow_cover", visual.snow_cover)
		material.set_shader_parameter("surface_wetness", visual.wetness)
		material.set_shader_parameter("autumn_weight", visual.autumn)
	if camera != null:
		shaft.apply(sun, camera, visual.hour, cloud, visual.rain)
	forest.apply(sun, visual.hour, cloud, visual.rain, wind_clock, wind_enabled, fog_enabled)
	forest.set_weather(visual)
	gorge.palette(sky_material, daylight, visual.rain, visual.wetness, sun.light_color)
	night_terraces.apply(elevation, cloud, visual.rain)
	gorge.set_weather(visual)
	gorge.set_clock(wind_clock)
	_update_weather_clock()
	# Wetness is a local foundation parameter. Do not replace imported materials globally.
	applied_visual = state.snapshot().visual
	_update_help()

func bind_record(disc: Node3D) -> void:
	record = disc
	record_rest = record.transform
	var bounds: Dictionary = Controls.mesh_bounds(record)
	if bounds.valid:
		record_axis = Controls.thin_axis(bounds.box)
	if record is MeshInstance3D:
		var mesh := record as MeshInstance3D
		var source := mesh.get_active_material(0)
		if source is StandardMaterial3D:
			record_material = source.duplicate() as StandardMaterial3D
			mesh.material_override = record_material

func advance_record(delta: float) -> void:
	if record == null:
		return
	if state.media.playing:
		record_phase = fposmod(record_phase + delta * TAU * (33.333 / 60.0), TAU)
	var next := record_rest
	next.basis = record_rest.basis * Basis(record_axis, record_phase)
	if not record.transform.is_equal_approx(next):
		record.transform = next
	if last_track != state.media.track:
		if record_material is StandardMaterial3D:
			record_material.albedo_color = TRACK_COLORS[state.media.track]
		elif record_material is ShaderMaterial:
			record_material.set_shader_parameter("base_color", TRACK_COLORS[state.media.track])
		last_track = state.media.track

func _process(delta: float) -> void:
	if day_cycle and not capture_active:
		day_cycle_tick += delta
		if day_cycle_tick >= 0.25:
			state.set_hour(state.visual.hour + day_cycle_tick * 0.10)
			day_cycle_tick = 0.0
	if state.visual.hour != applied_visual.get("hour") or state.visual.preset != applied_visual.get("preset") or state.visual.cloud != applied_visual.get("cloud") or state.visual.rain != applied_visual.get("rain") or state.visual.wetness != applied_visual.get("wetness"):
		apply_visual_state()
	if startup_error.is_empty():
		if not capture_active and wind_enabled:
			wind_clock += delta
			cel.set_clock(wind_clock)
			gorge.set_clock(wind_clock)
		if camera != null:
			# Live frames publish only changed inputs; explicit look/capture calls rebind.
			forest.apply(sun, state.visual.hour, state.visual.cloud, state.visual.rain, wind_clock, wind_enabled, fog_enabled, false)
		advance_record(delta)
		if controls != null:
			controls.apply_feedback(delta)
		if not capture_active and wind_enabled:
			_update_weather_clock()
	if help_visible:
		_update_help()

func _update_weather_clock() -> void:
	if rain.visible:
		rain.set_phase(wind_clock)
	var lightning: float = weather.update_clock(wind_clock, wind_enabled)
	if forest.air_material != null:
		forest.air_material.set_shader_parameter("lightning", lightning)

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and controls != null:
		controls.cancel_drag()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode in [KEY_H, KEY_F1]:
			help_visible = not help_visible
			help_label.visible = help_visible
			_update_help()
			get_viewport().set_input_as_handled()
			return
		# Optional debug mappings are inactive until help is deliberately opened.
		if help_visible:
			match event.keycode:
				KEY_W: wind_enabled = not wind_enabled
				KEY_F: fog_enabled = not fog_enabled
				KEY_L: shaft.enabled = not shaft.enabled
				KEY_4: _set_look("golden-hour")
				KEY_5: _set_look("night")
				KEY_1: state.set_preset("CLEAR")
				KEY_2: state.set_preset("OVERCAST")
				KEY_3: state.set_preset("RAIN")
				KEY_6: state.set_preset("AUTUMN")
				KEY_7: state.set_preset("LIGHT_SNOW")
				KEY_8: state.set_preset("HEAVY_SNOW")
				KEY_9: state.set_preset("BLIZZARD")
				KEY_0: state.set_preset("THUNDERSTORM")
				KEY_C: day_cycle = not day_cycle
				KEY_P:
					var presets := State.WEATHER.keys()
					state.set_preset(presets[(presets.find(state.visual.preset)+1) % presets.size()])
				KEY_BRACKETLEFT: state.set_hour(state.visual.hour - 1.0)
				KEY_BRACKETRIGHT: state.set_hour(state.visual.hour + 1.0)
				KEY_SPACE: state.command("play_pause")
				KEY_LEFT: state.command("previous")
				KEY_RIGHT: state.command("next")
				KEY_MINUS: state.set_volume(state.media.volume - 0.05)
				KEY_EQUAL: state.set_volume(state.media.volume + 0.05)
				KEY_R:
					state.set_hour(15.5)
					state.set_preset("CLEAR")
			apply_visual_state()
	if controls == null or not startup_error.is_empty():
		return
	var accepted := false
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		accepted = controls.pointer_event("press" if event.pressed else "release", event.position)
	elif event is InputEventMouseMotion:
		accepted = controls.pointer_event("move", event.position)
	if accepted:
		get_viewport().set_input_as_handled()

func _make_labels() -> void:
	var canvas := CanvasLayer.new()
	canvas.name = "DebugAndStartupOnly"
	add_child(canvas)
	help_label = Label.new()
	help_label.name = "LocalDemoHelp"
	help_label.position = Vector2(12, 16)
	help_label.size = Vector2(491, 220)
	help_label.add_theme_font_size_override("font_size", 17)
	help_label.add_theme_color_override("font_shadow_color", Color.BLACK)
	help_label.add_theme_constant_override("shadow_offset_x", 1)
	help_label.add_theme_constant_override("shadow_offset_y", 1)
	help_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	help_label.visible = false
	canvas.add_child(help_label)
	error_label = Label.new()
	error_label.position = Vector2(20, 60)
	error_label.size = Vector2(475, 1000)
	error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	error_label.add_theme_font_size_override("font_size", 22)
	error_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	error_label.visible = false
	canvas.add_child(error_label)

func _update_help() -> void:
	if help_label == null or not help_visible:
		return
	help_label.text = "LOCAL DEMO · no audio / live weather / system media\n%05.2fh · %s · track %d · %s · volume %d%%\nH / F1 hide help\n1 clear  2 overcast  3 rain  [ / ] hour\nSpace play/pause  ← / → track  − / = volume\nR restore afternoon clear" % [state.visual.hour, state.visual.preset, state.media.track + 1, "playing (visual only)" if state.media.playing else "paused", roundi(state.media.volume * 100.0)]
	help_label.text += "\n4 golden-hour  5 night  W wind  F depth fog  L shaft\nwind %s · fog %s" % [wind_enabled, fog_enabled]
	help_label.text += "\n6 autumn  7 light snow  8 heavy snow\n9 blizzard  0 thunder  P next weather  C day cycle"

func _fail(message: String) -> void:
	startup_error = message
	printerr("Rainlight Cafe: " + message)
	error_label.text = "Rainlight Cafe · local demo\n\n" + message
	error_label.visible = true
	if cli.has("self-test") or cli.has("capture-dir") or cli.has("wind-frames") or cli.has("invalid"):
		var report := _base_report()
		report.passed = false
		report.error = message
		_write_report(report)
		get_tree().quit(2)

func _base_report() -> Dictionary:
	var size := get_viewport().get_visible_rect().size
	return {"engine": Engine.get_version_info().string, "source": "local_demo",
		"glb": ProjectSettings.globalize_path(GLB_PATH), "display_server": DisplayServer.get_name(),
		"rendering_method": RenderingServer.get_current_rendering_method(),
		"viewport": [size.x, size.y], "window": [get_window().size.x, get_window().size.y],
		"fps_cap": Engine.max_fps, "device": RenderingServer.get_video_adapter_name(),
		"os": OS.get_name(), "processor": OS.get_processor_name(),
		"target_device_qualified": false, "state": state.snapshot(),
		"foliage_batching": foliage_batch_report, "cel": cel.report, "forest_atmosphere": forest.report,
		"gorge_surfaces": gorge.report,
		"night_terraces": {"bindings": night_terraces.bindings, "architecture_materials": night_terraces.houses.size(),
			"rock_materials": night_terraces.rock.size(), "added_texture_fetches": 0, "added_lights": 0, "added_passes": 0},
		"effects": {"wind": wind_enabled, "depth_fog": fog_enabled, "shafts": shaft.report if shaft != null else {}},
		"camera": _camera_signature(), "imported_camera": imported_camera_signature}

func _report_path() -> String:
	return str(cli.get("report", ProjectSettings.globalize_path("res://").path_join("reports/cel-selftest.json")))

func _write_report(report: Dictionary) -> bool:
	var path := _report_path()
	var error := DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	if error != OK:
		printerr("Cannot create report directory: " + error_string(error))
		return false
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		printerr("Cannot write runtime report: " + path)
		return false
	file.store_string(JSON.stringify(report, "\t") + "\n")
	file.close()
	print("RUNTIME_REPORT " + path)
	return true

func _run_cli() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	var report := _base_report()
	report.passed = true
	if cli.has("self-test"):
		report.picking = controls.exercise_projected_controls()
		report.renderer = _exercise_runtime_states()
		report.cel_checks = _exercise_cel()
		report.weather_checks = _exercise_weather()
		report.passed = report.picking.passed and report.renderer.passed and report.cel_checks.passed and report.weather_checks.passed
		report.camera_name = str(camera.name)
	if cli.has("capture-dir"):
		if DisplayServer.get_name() == "headless" or RenderingServer.get_current_rendering_method() == "dummy":
			report.passed = false
			report.capture_error = "Viewport capture requires an actual display/rendering backend. Do not use --headless. No images fabricated."
		else:
			report.captures = await _capture_states(str(cli["capture-dir"]))
			report.passed = report.passed and report.captures.passed
	if cli.has("wind-frames"):
		if DisplayServer.get_name() == "headless" or RenderingServer.get_current_rendering_method() == "dummy":
			report.wind_capture = {"passed": false, "error": "Actual display renderer required. No synthesized frames."}
		else:
			report.wind_capture = await _capture_wind(str(cli["wind-frames"]))
		report.passed = report.passed and report.wind_capture.passed
	var wrote := _write_report(report)
	get_tree().quit(0 if report.passed and wrote else 1)

func _exercise_runtime_states() -> Dictionary:
	var before := state.snapshot()
	var old_phase := record_phase
	var checks: Array[Dictionary] = []
	state.set_hour(12.0)
	state.set_preset("CLEAR")
	apply_visual_state()
	var day_energy := sun.light_energy
	var day_sky: Color = sky_material.get_shader_parameter("zenith_tint")
	var day_rotation := sun.rotation
	state.set_hour(0.0)
	apply_visual_state()
	checks.append({"name": "actual night sun and sky change", "passed": sun.light_energy < day_energy and sky_material.get_shader_parameter("zenith_tint") != day_sky and sun.rotation != day_rotation})
	state.set_preset("RAIN")
	apply_visual_state()
	checks.append({"name": "actual bounded rain enabled", "passed": rain.visible and rain.multimesh.visible_instance_count > 0 and rain.multimesh.instance_count == Rain.MAX_STREAKS and rain.multimesh.mesh is QuadMesh})
	state.set_preset("OVERCAST")
	apply_visual_state()
	checks.append({"name": "overcast disables rain", "passed": not rain.visible and state.visual.cloud > 0.5})
	state.set_preset("CLEAR")
	apply_visual_state()
	checks.append({"name": "clear resets rain and wetness", "passed": not rain.visible and is_zero_approx(state.visual.wetness)})
	if state.media.playing:
		state.command("play_pause")
	var stopped := record.transform
	advance_record(0.125)
	checks.append({"name": "paused physical disc stays still", "passed": record.transform.is_equal_approx(stopped)})
	var click: Dictionary = controls._projected_click("ButtonPlayPause")
	advance_record(0.125)
	checks.append({"name": "projected play spins disc about top normal", "passed": click.accepted and state.media.playing and not record.transform.is_equal_approx(stopped) and (record.basis * record_axis).is_equal_approx(stopped.basis * record_axis)})
	click = controls._projected_click("ButtonPlayPause")
	var paused := record.transform
	advance_record(0.125)
	checks.append({"name": "projected pause stops physical disc", "passed": click.accepted and not state.media.playing and record.transform.is_equal_approx(paused)})
	state.set_hour(before.visual.hour)
	state.set_preset(before.visual.preset)
	if state.media.playing != before.media.playing:
		state.command("play_pause")
	record_phase = old_phase
	advance_record(0.0)
	apply_visual_state()
	var passed := true
	for item in checks:
		passed = passed and item.passed
	return {"passed": passed, "checks": checks, "restored": state.snapshot(), "lamp_energy": lamp.light_energy}

func _exercise_weather() -> Dictionary:
	var saved: Dictionary = state.snapshot().visual
	var old_clock := wind_clock
	var was_moving := wind_enabled
	var cases: Array[Dictionary] = []
	wind_enabled = true
	wind_clock = 2.59
	for preset: String in State.WEATHER:
		state.set_preset(preset)
		apply_visual_state()
		var v = state.visual
		var fx: Dictionary = weather.snapshot()
		var check: bool = (
			rain.multimesh.visible_instance_count == roundi(v.rain * Rain.MAX_STREAKS)
			and fx.snow_instances == roundi(v.snow * WeatherFX.MAX_SNOW)
			and fx.airborne_leaves == roundi(v.autumn * WeatherFX.MAX_LEAVES)
			and fx.fallen_leaves == (preset == "AUTUMN")
			and is_equal_approx(float(forest.air_material.get_shader_parameter("falling_snow")), v.snow)
			and is_equal_approx(float(forest.air_material.get_shader_parameter("lightning")), v.storm)
			and (gorge.water == null or is_equal_approx(float(gorge.water.get_shader_parameter("wind_level")), v.wind))
			and (gorge.cliff_stone == null or is_equal_approx(float(gorge.cliff_stone.get_shader_parameter("snow_cover")), v.snow_cover))
		)
		cases.append({"name": preset, "passed": check, "fx": fx})
	state.set_hour(23.99)
	var saved_cycle := day_cycle
	var saved_tick := day_cycle_tick
	day_cycle = true
	day_cycle_tick = 0.0
	_process(0.25)
	cases.append({"name": "automatic clock wraps at midnight", "passed": state.visual.hour < 0.025 and applied_visual.hour == state.visual.hour})
	day_cycle = saved_cycle
	day_cycle_tick = saved_tick
	state.set_hour(saved.hour)
	state.set_preset(saved.preset)
	wind_enabled = was_moving
	wind_clock = old_clock
	apply_visual_state()
	return {"passed": cases.all(func(item: Dictionary) -> bool: return item.passed), "cases": cases}

func _capture_states(directory: String) -> Dictionary:

	var error := DirAccess.make_dir_recursive_absolute(directory)
	if error != OK:
		return {"passed": false, "error": error_string(error)}
	var saved: Dictionary = state.snapshot().visual
	var entries: Array[Dictionary] = []
	var passed := true
	capture_active = true
	for sample: String in LOOKS:
		controls.apply_feedback(1.0) # Retire self-test key depressions before fixed stills.
		if cli.has("look") and sample != str(cli.look):
			continue
		wind_clock = float(cli.get("wind-time", 1.25))
		_set_look(sample)
		if manual_hour:
			state.set_hour(float(cli.hour))
		apply_visual_state()
		# Let state and actual render resources publish before touching viewport texture.
		for index in 3:
			await get_tree().process_frame
		# CLI-only readback must also finish when the preview is occluded.
		# Force a real offscreen viewport draw; this is not a power benchmark.
		RenderingServer.force_draw(false)
		var texture := get_viewport().get_texture()
		var image: Image = texture.get_image() if texture != null else null
		var path := directory.path_join("runtime-" + sample + ".png")
		var saved_ok := image != null and not image.is_empty()
		if saved_ok:
			saved_ok = image.save_png(path) == OK
		var entry := {"name": sample, "state": state.snapshot(), "path": path,
			"wind_time": wind_clock, "depth_fog": fog_enabled, "camera": _camera_signature(),
			"passed": saved_ok, "sun_energy": sun.light_energy,
			"rain_instances": rain.multimesh.visible_instance_count, "weather_fx": weather.snapshot(),
			"image_size": [image.get_width(), image.get_height()] if image != null else [],
			"shaft": shaft.report.duplicate(true), "forest_atmosphere": forest.report.duplicate(true)}
		# Wall-clock frame intervals include the deliberate cap/vsync. Not GPU-only timings.
		var intervals: Array[float] = []
		var draw_calls: Array[int] = []

		var previous := Time.get_ticks_usec()
		for index in 30:
			await get_tree().process_frame
			var now := Time.get_ticks_usec()
			intervals.append(float(now - previous) / 1000.0)
			draw_calls.append(int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))

			previous = now
		intervals.sort()
		draw_calls.sort()

		entry.frame_observation = {"samples": intervals.size(), "median_ms": intervals[intervals.size() / 2], "min_ms": intervals.front(), "max_ms": intervals.back(), "includes_fps_cap_and_vsync": true, "target_device_pass": false}
		entry.render_observation = {"samples": draw_calls.size(), "draw_calls_median": draw_calls[draw_calls.size() / 2], "scope": "engine draw-counter observations during CLI capture with forced viewport readback; not a CPU/GPU timing or power benchmark"}
		entries.append(entry)
		passed = passed and saved_ok
	state.set_hour(saved.hour)
	state.set_preset(saved.preset)
	apply_visual_state()
	capture_active = false
	return {"passed": passed, "entries": entries, "restored": state.snapshot()}

func _set_look(look: String) -> void:
	if LOOKS.has(look):
		state.set_hour(LOOKS[look][0])
		state.set_preset(LOOKS[look][1])

func _camera_signature() -> Dictionary:
	if camera == null:
		return {}
	return {"transform": str(camera.global_transform), "projection": camera.projection,
		"fov": camera.fov, "size": camera.size, "near": camera.near, "far": camera.far,
		"h_offset": camera.h_offset, "v_offset": camera.v_offset, "keep_aspect": camera.keep_aspect}

func _exercise_cel() -> Dictionary:
	var checks: Array[Dictionary] = []
	checks.append({"name": "imported ViewMain unchanged", "passed": _camera_signature() == imported_camera_signature})
	checks.append({"name": "actual cel material family installed", "passed": cel.materials.size() > 0 and record_material is ShaderMaterial})
	var track: int = state.media.track
	state.command("next")
	advance_record(0.0)
	checks.append({"name": "record track tint uses cel shader adapter", "passed": record_material is ShaderMaterial and record_material.get_shader_parameter("base_color").is_equal_approx(TRACK_COLORS[state.media.track])})
	state.media.track = track
	advance_record(0.0)
	var original_fog := fog_enabled
	fog_enabled = false
	apply_visual_state()
	checks.append({"name": "depth fog switch off", "passed": not world_environment.environment.fog_enabled and not forest.composite.visible})
	fog_enabled = true
	apply_visual_state()
	checks.append({"name": "depth fog switch on", "passed": not world_environment.environment.fog_enabled and forest.composite.visible})
	fog_enabled = original_fog
	var original_wind := wind_enabled
	wind_enabled = false
	apply_visual_state()
	var static_ok := true
	for material in cel.materials:
		static_ok = static_ok and is_zero_approx(float(material.get_shader_parameter("wind_strength")))
	checks.append({"name": "wind switch stops shader displacement", "passed": static_ok})
	wind_enabled = original_wind
	apply_visual_state()
	var bounds_ok := true
	for member in cel.wind_members:
		bounds_ok = bounds_ok and member.visible and member.custom_aabb.encloses(member.get_aabb())
	checks.append({"name": "finite masked hero stays unbatched with expanded bounds", "passed": bounds_ok, "instances": cel.wind_members.size()})
	var passed := true
	for item in checks:
		passed = passed and item.passed
	return {"passed": passed, "checks": checks, "mask_contract": "R bend / G persistent phase / B flutter / A 1. Missing, white, unanchored masks static."}

func _capture_wind(directory: String) -> Dictionary:
	if DirAccess.make_dir_recursive_absolute(directory) != OK:
		return {"passed": false, "error": "Cannot create frame directory"}
	# These are real successive renderer draws with a deterministic shader clock.
	# Playback time is explicit, unrelated to PNG readback wall time. No image warp.
	var count := clampi(int(cli.get("frame-count", 120)), 2, 300)
	var fps := clampi(int(cli.get("capture-fps", 30)), 1, 60)
	var start := float(cli.get("wind-time", 0.0))
	var entries: Array[Dictionary] = []
	var passed := true
	capture_active = true
	controls.apply_feedback(1.0)
	if cli.has("look"):
		_set_look(str(cli.look))
	if manual_hour:
		state.set_hour(float(cli.hour))
	if wind_enabled:
		wind_clock = start
	var cycle_start: float = state.visual.hour
	apply_visual_state()
	# Do not encode the first draws while new preset shader/sky resources
	# are still settling. Warm at the requested starting time, not in real time.
	for settle in 12:
		await get_tree().process_frame
		RenderingServer.force_draw(false)
	for index in count:
		if wind_enabled:
			wind_clock = start + float(index) / float(fps)
		if day_cycle:
			state.set_hour(cycle_start + 24.0 * float(index) / float(count-1))
			apply_visual_state()
		cel.set_clock(wind_clock)
		gorge.set_clock(wind_clock)
		forest.apply(sun, state.visual.hour, state.visual.cloud, state.visual.rain, wind_clock, wind_enabled, fog_enabled)
		_update_weather_clock()
		# Let shader uniforms publish; force the existing native viewport draw.
		await get_tree().process_frame
		RenderingServer.force_draw(false)
		var image := get_viewport().get_texture().get_image()
		var path := directory.path_join("wind-%05d.png" % index)
		var ok := image != null and not image.is_empty()
		if ok:
			ok = image.save_png(path) == OK
		entries.append({"frame": index, "simulation_time": wind_clock, "hour": state.visual.hour, "path": path, "passed": ok})
		passed = passed and ok
	capture_active = false
	return {"passed": passed, "frames": entries, "fps": fps, "count": count,
		"rendered_motion_expected": wind_enabled and not cel.wind_members.is_empty(),
		"wind_instances": cel.wind_members.size(), "camera": _camera_signature(),
		"scope": "actual Compatibility viewport frames at explicit simulation times; forced readback is not a power benchmark"}
