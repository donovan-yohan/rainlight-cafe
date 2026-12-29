extends SceneTree
## Native synthetic data-atlas proof. Never writes the parent-owned assets/forest.
const Forest = preload("res://forest_atmosphere.gd")
const Batch = preload("res://static_batch.gd")
const Look = preload("res://cel_look.gd")
var output := ""
var checks: Array[Dictionary] = []
var captures: Array[String] = []
var samples: Dictionary = {}
var axes := [Vector3.RIGHT,Vector3.UP,Vector3.BACK,Vector3.LEFT,Vector3.DOWN,Vector3.FORWARD]
var scene: Node3D
var source: Node3D
var camera: Camera3D
var member: MeshInstance3D
var sun: DirectionalLight3D
var manifest: Dictionary

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	for index in args.size()-1:
		if args[index] == "--output": output=args[index+1]
	call_deferred("run")

func check(label: String, ok: bool, detail: Variant = null) -> void:
	checks.append({"name":label,"passed":ok,"detail":detail})
	if not ok: printerr("FAIL: "+label)

func encode(n: Vector3) -> Vector2:
	var q := n/(absf(n.x)+absf(n.y)+absf(n.z))
	var f := Vector2(q.x,q.y)
	if q.z < 0.0:
		f = Vector2((1.0-absf(f.y))*(1.0 if f.x >= 0.0 else -1.0),(1.0-absf(f.x))*(1.0 if f.y >= 0.0 else -1.0))
	return f*0.5+Vector2.ONE*0.5

func write_manifest(value: Dictionary) -> void:
	var f := FileAccess.open(output.path_join("field-manifest.json"),FileAccess.WRITE)
	f.store_string(JSON.stringify(value)); f.close()

func refuse(label: String, value: Dictionary) -> void:
	write_manifest(value)
	var owner := Forest.new()
	scene.add_child(owner)
	owner.manifest_path=output.path_join("field-manifest.json")
	var error := owner.bind(source,camera)
	check(label,not error.is_empty(),error)
	owner.free()

func capture(label: String) -> Image:
	for frame in 3: await process_frame
	RenderingServer.force_draw(false)
	var image := root.get_texture().get_image()
	var path := output.path_join(label+".png")
	check("native image "+label,image != null and image.save_png(path)==OK)
	captures.append(path)
	return image

func rgb_error(a: Color,b: Color) -> float:
	return maxf(absf(a.r-b.r),maxf(absf(a.g-b.g),absf(a.b-b.b)))

func run() -> void:
	if output.is_empty() or DisplayServer.get_name()=="headless":
		printerr("FAIL: native display and explicit --output required"); quit(2); return
	DirAccess.make_dir_recursive_absolute(output)
	Engine.max_fps=30
	root.size=Vector2i(600,400);root.content_scale_size=Vector2i(600,400)
	scene=Node3D.new();root.add_child(scene)
	source=Node3D.new();scene.add_child(source)
	camera=Camera3D.new();scene.add_child(camera)
	camera.position=Vector3(0,0,5);camera.projection=Camera3D.PROJECTION_ORTHOGONAL;camera.size=6;camera.current=true
	var env := WorldEnvironment.new();env.environment=Environment.new();env.environment.background_mode=Environment.BG_COLOR;env.environment.background_color=Color(0.03,0.04,0.06);scene.add_child(env)
	var field := Image.create(96,64,false,Image.FORMAT_RGBA8)
	var albedo := Image.create(96,64,false,Image.FORMAT_RGBA8)
	for y in 64:
		for x in 96:
			var index := mini(x/16,5)
			var rg := encode(axes[index])
			field.set_pixel(x,y,Color(rg.x,rg.y,0.25 if y<32 else 0.75,0.0 if y<32 else 0.8))
			albedo.set_pixel(x,y,Color(0.2+index*0.12,0.75-index*0.08,0.15+index*0.06,1.0))
	field.save_png(output.path_join("field-linear-rgba.png"))
	albedo.save_png(output.path_join("preview.png"))
	var decoded := Image.load_from_file(output.path_join("field-linear-rgba.png"))
	check("raw PNG preserves RG/B at zero height alpha",rgb_error(decoded.get_pixel(8,8),field.get_pixel(8,8))<0.005 and decoded.get_pixel(8,8).a==0.0)
	member=MeshInstance3D.new();member.name="ForestFixture";member.mesh=QuadMesh.new();member.mesh.size=Vector2(9,6)
	var preview := StandardMaterial3D.new();preview.resource_name="ForestPatch__v1";preview.albedo_texture=ImageTexture.create_from_image(albedo);preview.albedo_color=Color.WHITE
	member.mesh.material=preview
	member.set_meta("extras",{"forest_version":1,"forest_patch_id":"native-field","forest_kind":"canopy","forest_motion_radius_m":0.0,"ld_foliage":false})
	source.add_child(member)
	sun=DirectionalLight3D.new();scene.add_child(sun);sun.light_energy=1.0
	manifest={"version":1,"normal_frame":"godot_world_y_up","field_texture":output.path_join("field-linear-rgba.png"),"patches":[{"node":"ForestFixture","patch_id":"native-field","kind":"canopy","motion_radius_m":0.0}],"retired_nodes":[]}
	var bad := manifest.duplicate(true);bad.normal_frame="blender_z_up";refuse("wrong coordinate frame refused",bad)
	bad=manifest.duplicate(true);bad.patches.append(bad.patches[0].duplicate());refuse("duplicate patch IDs refused",bad)
	bad=manifest.duplicate(true);bad.patches[0].patch_id="unknown";refuse("unknown imported ID refused",bad)
	bad=manifest.duplicate(true);bad.field_texture=output.path_join("absent.png");refuse("missing field refused",bad)
	var retired:=MeshInstance3D.new();retired.name="RetiredMesh";retired.mesh=BoxMesh.new();source.add_child(retired)
	bad=manifest.duplicate(true);bad.retired_nodes=["RetiredMesh"];refuse("surviving retired mesh refused",bad)
	retired.free()
	var extra:=MeshInstance3D.new();extra.name="UnlistedPatch";extra.mesh=member.mesh;extra.set_meta("extras",{"forest_version":1,"forest_patch_id":"unlisted"});source.add_child(extra)
	refuse("actual unlisted source patch refused",manifest);extra.free()
	var broken:=FileAccess.open(output.path_join("field-manifest.json"),FileAccess.WRITE);broken.store_string("{broken");broken.close()
	var invalid_owner:=Forest.new();scene.add_child(invalid_owner);invalid_owner.manifest_path=output.path_join("field-manifest.json")
	check("malformed actual JSON refused",not invalid_owner.bind(source,camera).is_empty());invalid_owner.free()
	preview.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA;refuse("BLEND preview refused",manifest);preview.transparency=BaseMaterial3D.TRANSPARENCY_DISABLED
	member.material_override=preview;refuse("node-wide preview override refused",manifest);member.material_override=null
	var saved_uv := preview.albedo_texture;preview.albedo_texture=null;refuse("missing preview atlas refused",manifest);preview.albedo_texture=saved_uv
	# Round-trip the actual standard material, primary UVs, normals and extras.
	var document:=GLTFDocument.new();var export_state:=GLTFState.new()
	check("field fixture appended for portable GLB",document.append_from_scene(source,export_state)==OK)
	check("field fixture portable GLB saved",document.write_to_filesystem(export_state,output.path_join("field-fixture.glb"))==OK)
	var import_state:=GLTFState.new()
	check("field fixture GLB actually reimported",document.append_from_file(output.path_join("field-fixture.glb"),import_state)==OK)
	var imported:=document.generate_scene(import_state)
	check("field fixture imported scene exists",imported!=null)
	if imported==null: scene.free();quit(1);return
	source.free();source=imported;scene.add_child(source)
	member=source.find_child("ForestFixture",true,false) as MeshInstance3D
	check("imported patch extras preserve ID and frame contract",Look.metadata(member,"forest_patch_id")=="native-field")
	preview=member.get_active_material(0) as StandardMaterial3D
	write_manifest(manifest)
	var owner := Forest.new();scene.add_child(owner);owner.manifest_path=output.path_join("field-manifest.json")
	var error := owner.bind(source,camera)
	check("actual manifest and data atlas bound",error.is_empty(),error)
	if not error.is_empty(): scene.free();quit(1);return
	owner.apply(sun,12,0.12,0,0,false,false)
	var material: ShaderMaterial=member.get_surface_override_material(0)
	var destination:=Node3D.new();scene.add_child(destination)
	var batch:=Batch.batch(source,destination)
	check("dedicated shader never enters conservative batching",batch.batched_instance_count==0)
	var look:=Look.new();look.prepare_wind(source);look.finish_materials(source)
	check("generic conversion retains dedicated shader identity",member.get_surface_override_material(0)==material)
	material.set_shader_parameter("diagnostic",1)
	var normal_image: Image=await capture("normal-axes")
	var rows: Array = []
	for y in [100,300]:
		var row: Array=[]
		for index in 6:
			var pixel:=normal_image.get_pixel(50+index*100,y)
			var n: Vector3=axes[index]
			var expected:=Color(n.x*0.5+0.5,n.y*0.5+0.5,n.z*0.5+0.5)
			check("native world normal axis %d row %d"%[index,y],rgb_error(pixel,expected)<0.035,{"pixel":[pixel.r,pixel.g,pixel.b],"expected":[expected.r,expected.g,expected.b]})
			row.append([pixel.r,pixel.g,pixel.b])
		rows.append(row)
	samples.normal_rows=rows
	material.set_shader_parameter("diagnostic",3)
	var channels: Image=await capture("density-height")
	for y in [100,300]:
		var pixel:=channels.get_pixel(50,y)
		check("sampled density/height no alpha repair row %d"%y,absf(pixel.r-(0.25 if y==100 else 0.75))<0.02 and absf(pixel.g-(0.0 if y==100 else 0.8))<0.02,[pixel.r,pixel.g,pixel.b])
	material.set_shader_parameter("diagnostic",2)
	material.set_shader_parameter("uv_scale",Vector2(0.5,1));material.set_shader_parameter("uv_offset",Vector2(0.5,0))
	var color_image: Image=await capture("color-uv-transform")
	for index in 3:
		var pixel:=color_image.get_pixel(100+index*200,100)
		var expected:=albedo.get_pixel(56+index*16,16)
		check("actual preview atlas sampling UV transform %d"%index,rgb_error(pixel,expected)<0.035,[pixel.r,pixel.g,pixel.b])
	material.set_shader_parameter("diagnostic",1)
	var transformed: Image=await capture("normal-uv-transform")
	for index in 3:
		var n: Vector3=axes[index+3]
		check("same field primary UV transform %d"%index,rgb_error(transformed.get_pixel(100+index*200,100),Color(n.x*0.5+0.5,n.y*0.5+0.5,n.z*0.5+0.5))<0.035)
	material.set_shader_parameter("uv_scale",Vector2.ZERO);material.set_shader_parameter("uv_offset",Vector2(1.75,0.25));material.set_shader_parameter("repeat_uv",true)
	var repeated: Image=await capture("normal-repeat")
	check("actual field repeat samples wrapped primary UV",rgb_error(repeated.get_pixel(300,100),Color(0.5,0.0,0.5))<0.035)
	material.set_shader_parameter("repeat_uv",false)
	var clamped: Image=await capture("normal-clamp")
	check("actual field clamp samples edge primary UV",rgb_error(clamped.get_pixel(300,100),Color(0.5,0.5,0.0))<0.035)
	material.set_shader_parameter("repeat_uv",true)
	material.set_shader_parameter("uv_scale",Vector2.ONE);material.set_shader_parameter("uv_offset",Vector2.ZERO);material.set_shader_parameter("diagnostic",0);material.set_shader_parameter("sky_strength",0.0)
	# +Y key must light +Y normal, not Blender +Z or a second-converted normal.
	sun.rotation_degrees=Vector3(-90,0,0)
	var lit: Image=await capture("world-up-lighting")
	check("actual world-up key lights +Y more than -Y",lit.get_pixel(150,300).get_luminance()>lit.get_pixel(450,300).get_luminance()+0.08)
	# Native bounded moving grove through the same production bind, not manual geometry animation.
	owner.composite.free();owner.free()
	member.set_surface_override_material(0,null)
	var arrays:=member.mesh.surface_get_arrays(0)
	arrays[Mesh.ARRAY_COLOR]=PackedColorArray([Color(0,0.3,0,1),Color(0,0.3,0,1),Color(1,0.3,1,1),Color(1,0.3,1,1)])
	# QuadMesh ordering is engine-owned; force two anchored and two moving vertices.
	var moving_mesh:=ArrayMesh.new();moving_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays);moving_mesh.surface_set_material(0,preview);member.mesh=moving_mesh
	member.transform=Transform3D(Basis.from_euler(Vector3(0.04,0.08,0.06))*Basis.from_scale(Vector3(0.8,0.7,1.2)),Vector3.ZERO)
	member.set_meta("extras",{"forest_version":1,"forest_patch_id":"native-field","forest_kind":"grove","forest_motion_radius_m":0.2,"ld_foliage":false})
	manifest.patches[0].kind="grove";manifest.patches[0].motion_radius_m=0.2;write_manifest(manifest)
	owner=Forest.new();scene.add_child(owner);owner.manifest_path=output.path_join("field-manifest.json")
	check("moving grove binds with finite declared radius",owner.bind(source,camera).is_empty())
	owner.apply(sun,12,0.12,0,0,true,false)
	var moving0: Image=await capture("grove-time-0")
	owner.apply(sun,12,0.12,0,10,true,false)
	var moving1: Image=await capture("grove-time-10")
	var changed:=0
	for y in 400:
		for x in 600:
			if rgb_error(moving0.get_pixel(x,y),moving1.get_pixel(x,y))>0.01: changed+=1
	check("actual grove shader has finite visible secondary motion",changed>100,changed)
	var enclosing:=true
	var inv:=member.global_basis.inverse()
	var vertices: PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
	for vertex in vertices:
		for offset in [Vector3.LEFT,Vector3.RIGHT,Vector3.UP,Vector3.DOWN,Vector3.FORWARD,Vector3.BACK]:
			enclosing=enclosing and member.custom_aabb.grow(0.00001).has_point(vertex+inv*offset*0.2)
	check("rotated nonuniform local bounds contain admitted world radius",enclosing)
	owner.apply(sun,12,0.12,0,10,false,false)
	var freeze0: Image=await capture("grove-no-wind-10")
	owner.apply(sun,12,0.12,0,90,false,false)
	var freeze1: Image=await capture("grove-no-wind-90")
	check("no-wind grove output is byte-identical",freeze0.get_data()==freeze1.get_data())
	var passed:=true
	for item in checks: passed=passed and item.passed
	var report: Dictionary={"passed":passed,"scope":"synthetic real Compatibility data-atlas pixels, not final authored GLB acceptance","checks":checks,"samples":samples,"captures":captures,"forest":owner.report,"display":DisplayServer.get_name(),"renderer":RenderingServer.get_current_rendering_method(),"device":RenderingServer.get_video_adapter_name()}
	var file:=FileAccess.open(output.path_join("result.json"),FileAccess.WRITE);file.store_string(JSON.stringify(report,"\t"));file.close()
	print("FIELD_NATIVE "+str(passed)+" "+output)
	scene.free();quit(0 if passed else 1)
