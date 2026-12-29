extends SceneTree
## Scope: ordinary imported scene. Isolate one material or one clock, not a proxy mock.
const Gorge = preload("res://gorge_finish.gd")
const RIVER_WINDOW := Rect2i(0, 1195, 515, 345)
const PLAYER := Rect2i(20, 1620, 470, 250)
var checks: Array[Dictionary] = []
var directory: String

func _initialize() -> void:
	call_deferred("run")

func check(label: String, passed: bool, detail: Variant = null) -> void:
	checks.append({"name": label, "passed": passed, "detail": detail})
	if not passed:
		printerr("FAIL: " + label)

func capture(label: String) -> Image:
	for i in 3:
		await process_frame
	RenderingServer.force_draw(false)
	var image := root.get_texture().get_image()
	check(label + " native frame", image != null and image.get_size() == Vector2i(515,1920) and image.save_png(directory.path_join(label+".png")) == OK)
	return image

func run() -> void:
	var args := OS.get_cmdline_user_args()
	if DisplayServer.get_name() == "headless" or args.size() != 2 or args[0] != "--report":
		quit(2)
		return
	directory = args[1].get_base_dir()
	if DirAccess.make_dir_recursive_absolute(directory) != OK:
		quit(2)
		return
	root.size = Vector2i(258,960)
	var app = load("res://main.tscn").instantiate()
	root.add_child(app)
	check("ordinary gorge scene startup",app.startup_error.is_empty(),app.startup_error)
	if not app.startup_error.is_empty():
		app.free();quit(1);return
	app.capture_active = true
	app.wind_enabled = false
	app.wind_clock = 1.25
	app.controls.apply_feedback(1.0)
	app._set_look("day")
	app.apply_visual_state()
	var river: MeshInstance3D = app.semantic_nodes.RiverSurface
	var water: ShaderMaterial = river.material_override
	check("actual river owns the water shader", water != null and water.shader == Gorge.RIVER)
	var apron: MeshInstance3D = app.gorge.apron
	check("baked apron and original channel share one opaque shader", apron != null and apron.visible and apron.material_override == water and apron.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	check("fractured stone uses its imported atlas on one surface", app.gorge.cliff_stone != null and app.gorge.cliff_stone.get_shader_parameter("rock_atlas") != null and app.gorge.cliff.material_override == null)
	check("only five authored rock meshes are opted in", app.gorge.report.terrain == Gorge.STONE_MESHES)
	var native_fields := {"gorge/river-reaches":Gorge.RIVER_REACHES,"gorge/stone-markings":Gorge.STONE_MARKS,"shore/shore_contact":Gorge.SHORE_CONTACT,"shore/shore_horizon":Gorge.SHORE_HORIZON,"shore/shore_facets":Gorge.SHORE_FACETS}
	for key: String in native_fields:
		var raw := Image.new()
		var bytes := FileAccess.get_file_as_bytes("res://assets/"+key+".png")
		var admitted: bool = raw.load_png_from_buffer(bytes) == OK
		var imported: Image = native_fields[key].get_image()
		var mips := imported.has_mipmaps()
		imported.clear_mipmaps(); imported.convert(Image.FORMAT_RGB8)
		if admitted:
			raw.convert(Image.FORMAT_RGB8)
		check(key + " base RGB bytes survive importer", admitted and raw.get_data() == imported.get_data())
		check(key + " mip policy", mips == (key != "shore/shore_contact" and key != "shore/shore_horizon"))
	# Populate the native sky/cubemap and viewport history before treating
	# frames as repeatable controls. Do not compare first-use readback to warm.
	for i in 13:
		await process_frame
		RenderingServer.force_draw(false)
	await capture("warm-control")
	var start := await capture("full-day")
	app.gorge.set_clock(4.25)
	await capture("river-time-4-25")
	app.gorge.set_clock(1.25)
	await capture("river-restored")
	apron.hide()
	await capture("without-apron")
	apron.show()
	app._set_look("golden-hour")
	app.apply_visual_state()
	for i in 13:
		await process_frame
		RenderingServer.force_draw(false)
	check("water uses the actual scene sun vector and tint", Vector3(water.get_shader_parameter("toward_sun")).is_equal_approx(app.sun.global_basis.z.normalized()) and Color(water.get_shader_parameter("solar_tint")).is_equal_approx(app.sun.light_color))
	await capture("golden-glint")
	water.set_shader_parameter("solar_glint",0.0)
	await capture("golden-no-glint")
	water.set_shader_parameter("solar_glint",1.0)
	var live_dir: Vector3 = water.get_shader_parameter("toward_sun")
	water.set_shader_parameter("toward_sun",live_dir.rotated(Vector3.UP,PI/3.0))
	await capture("golden-sun-away")
	water.set_shader_parameter("toward_sun",live_dir)
	await capture("golden-restored")
	app._set_look("day")
	app.apply_visual_state()
	river.material_override = null
	await capture("legacy-river")
	river.material_override = water
	var stone_saved: Array[Dictionary] = []
	for name: String in Gorge.STONE_MESHES:
		var stone: MeshInstance3D = app.imported_scene.find_child(name,true,false)
		stone_saved.append({"mesh":stone,"material":stone.material_override})
		stone.material_override = null
	for material: ShaderMaterial in app.forest.materials:
		material.set_shader_parameter("blend_gorge_ground",false)
	await capture("legacy-stone")
	for saved in stone_saved:
		saved.mesh.material_override = saved.material
	for material: ShaderMaterial in app.forest.materials:
		material.set_shader_parameter("blend_gorge_ground",true)
	var right := app.imported_scene.find_child("MapleLeaf_Right_SplayedCrown",true,false) as MeshInstance3D
	var left := app.imported_scene.find_child("MapleLeaf_Left_SplayedCrown",true,false) as MeshInstance3D
	check("both real foliage meshes are visible and wind-admitted", right != null and left != null and right.visible and left.visible and right in app.cel.wind_members and left in app.cel.wind_members)
	var left_finish := left.get_active_material(0) as ShaderMaterial if left != null else null
	check("new maple pigment uses the dedicated leaf finish", left_finish != null and left_finish.get_shader_parameter("authored_finish") == 2 and left_finish.get_shader_parameter("has_albedo_map"))
	var pot := app.imported_scene.find_child("TeapotHollowBody",true,false) as MeshInstance3D
	var glaze := pot.get_active_material(0) as ShaderMaterial if pot != null else null
	check("new porcelain consumes imported glaze and roughness", glaze != null and glaze.get_shader_parameter("authored_finish") == 1 and glaze.get_shader_parameter("has_albedo_map") and glaze.get_shader_parameter("has_roughness_map"))
	var gallery := app.imported_scene.find_child("SliceLeft_Street_KeyedRetaining",true,false) as MeshInstance3D
	check("new founded retaining geometry rendered in slice", gallery != null and gallery.visible and gallery.layers & 4 == 4)
	check("removed left canopy envelope cannot still cast a silhouette", app.imported_scene.find_child("ForestGrove_L_00",true,false)==null and app.imported_scene.find_child("ForestGrove_L_00_LeafEdge",true,false)==null)
	for name: String in ["ForestGrove_R_00","ForestGrove_R_00_LeafEdge","ForestGrove_R_01","ForestGrove_R_01_LeafEdge"]:
		check("retired canopy absent: "+name,app.imported_scene.find_child(name,true,false)==null)
	var right_wood: Node3D = app.imported_scene.find_child("MapleRight_AttachedWood",true,false)
	right.hide();right_wood.hide()
	await capture("without-right-fringe")
	right.show();right_wood.show()
	check("camera stayed at imported ViewMain", app._camera_signature() == app.imported_camera_signature)
	check("valid baseline frame for offline exact comparisons", not start.is_empty())
	var passed := true
	for item in checks:
		passed = passed and item.passed
	var report := FileAccess.open(args[1],FileAccess.WRITE)
	report.store_string(JSON.stringify({"passed":passed,"checks":checks,"river_roi":RIVER_WINDOW,"player_roi":PLAYER},"\t"))
	report.close()
	app.free();quit(0 if passed else 1)
