extends SceneTree
## Synthetic depth/height/cloud/obscurance pixel witness, not the final cafe scene.
const Forest=preload("res://forest_atmosphere.gd")
const PaintedSky=preload("res://painted_sky.gdshader")
var output: String
var scene: Node3D
var source: Node3D
var camera: Camera3D
var sun: DirectionalLight3D
var owner: Node3D
var checks: Array[Dictionary]=[]
var captures: Array[String]=[]
var metrics: Dictionary={}

func _initialize() -> void:
	var args:=OS.get_cmdline_user_args()
	for index in args.size()-1:
		if args[index]=="--output": output=args[index+1]
	call_deferred("run")

func check(label: String,ok: bool,detail: Variant=null) -> void:
	checks.append({"name":label,"passed":ok,"detail":detail})
	if not ok: printerr("FAIL: "+label)

func panel(label: String, position: Vector3, size: Vector2) -> MeshInstance3D:
	var mesh:=MeshInstance3D.new();mesh.name=label;mesh.mesh=QuadMesh.new();mesh.mesh.size=size
	var material:=StandardMaterial3D.new();material.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED;material.albedo_color=Color(0.12,0.25,0.10)
	mesh.mesh.material=material;source.add_child(mesh);mesh.position=position
	return mesh

func capture(label: String) -> Image:
	for frame in 3: await process_frame
	RenderingServer.force_draw(false)
	var image:=root.get_texture().get_image()
	var path:=output.path_join(label+".png")
	check("native capture "+label,image!=null and image.save_png(path)==OK)
	captures.append(path);return image

func delta(a: Image,b: Image,box: Rect2i) -> Dictionary:
	var total:=0.0;var changed:=0;var maximum:=0.0
	for y in range(box.position.y,box.end.y):
		for x in range(box.position.x,box.end.x):
			var p:=a.get_pixel(x,y);var q:=b.get_pixel(x,y)
			var d:=maxf(absf(p.r-q.r),maxf(absf(p.g-q.g),absf(p.b-q.b)))
			total+=d;maximum=maxf(maximum,d)
			if d>0.003: changed+=1
	return {"mean_max_channel_delta":total/float(box.get_area()),"changed_pixels":changed,"max":maximum,"pixels":box.get_area()}

func apply(clock: float,moving: bool=true,enabled: bool=true,cloud: float=0.12,rain: float=0.0,hour: float=12.0) -> void:
	owner.apply(sun,hour,cloud,rain,clock,moving,enabled)

func run() -> void:
	if output.is_empty() or DisplayServer.get_name()=="headless": printerr("FAIL: native display/--output required");quit(2);return
	DirAccess.make_dir_recursive_absolute(output)
	Engine.max_fps=30
	root.size=Vector2i(600,400);root.content_scale_size=Vector2i(600,400)
	scene=Node3D.new();root.add_child(scene);source=Node3D.new();scene.add_child(source)
	camera=Camera3D.new();scene.add_child(camera);camera.position=Vector3(0,40,0);camera.projection=Camera3D.PROJECTION_ORTHOGONAL;camera.size=240;camera.far=2000;camera.current=true
	var env:=WorldEnvironment.new();env.environment=Environment.new();env.environment.background_mode=Environment.BG_COLOR;env.environment.background_color=Color(0.12,0.34,0.52);scene.add_child(env)
	sun=DirectionalLight3D.new();scene.add_child(sun);sun.light_color=Color(1.0,0.91,0.70);sun.rotation_degrees=Vector3(-12,180,0)
	panel("NearControl",Vector3(-125,0,-10),Vector2(80,70))
	panel("MiddleLayer",Vector3(0,0,-150),Vector2(70,70))
	panel("FarLowLayer",Vector3(115,0,-500),Vector2(70,70))
	panel("FarHighLayer",Vector3(115,100,-500),Vector2(70,50))
	owner=Forest.new();scene.add_child(owner);owner.forest_required=false
	check("synthetic atmosphere owner binds",owner.bind(source,camera).is_empty())
	owner.air_material.set_shader_parameter("gorge_level",30.0)
	apply(0,true,false)
	var off: Image=await capture("atmosphere-off")
	apply(0)
	var on: Image=await capture("atmosphere-on")
	metrics.near=delta(off,on,Rect2i(45,225,90,70))
	metrics.middle=delta(off,on,Rect2i(255,225,90,70))
	metrics.far_low=delta(off,on,Rect2i(445,225,90,70))
	metrics.far_high=delta(off,on,Rect2i(445,70,90,50))
	check("foreground under 45m stays byte-exact",metrics.near.changed_pixels==0,metrics.near)
	check("middle atmosphere visibly separates",metrics.middle.mean_max_channel_delta>0.015,metrics.middle)
	check("far layer has greater separation",metrics.far_low.mean_max_channel_delta>metrics.middle.mean_max_channel_delta+0.025,metrics.far_low)
	check("same-depth lower gorge gets more mist",metrics.far_low.mean_max_channel_delta>metrics.far_high.mean_max_channel_delta+0.005,{"low":metrics.far_low,"high":metrics.far_high})
	apply(40)
	var moved: Image=await capture("nature-time-40")
	metrics.mist_motion=delta(on,moved,Rect2i(445,225,90,70))
	check("gorge mist drifts independently",metrics.mist_motion.changed_pixels>100,metrics.mist_motion)
	# Banks are authored in world angles. Use a perspective sky sightline rather
	# than the top-down depth fixture's orthographic background.
	camera.projection=Camera3D.PROJECTION_PERSPECTIVE
	camera.rotation_degrees.x=26.0
	owner.clouds_enabled=false;apply(0)
	var no_cloud: Image=await capture("clouds-off")
	owner.clouds_enabled=true;apply(0)
	var clouds: Image=await capture("clouds-authored")
	metrics.cloud=delta(clouds,no_cloud,Rect2i(20,10,560,185))
	check("authored cloud bank pixels",metrics.cloud.changed_pixels>500,metrics.cloud)
	apply(40)
	var cloud_moved: Image=await capture("clouds-clock-40")
	metrics.cloud_motion=delta(clouds,cloud_moved,Rect2i(20,10,560,185))
	check("whole cloud banks drift at deterministic clock",metrics.cloud_motion.changed_pixels>200,metrics.cloud_motion)
	apply(40,false)
	var freeze0: Image=await capture("no-wind-40")
	apply(90,false)
	var freeze1: Image=await capture("no-wind-90")
	metrics.frozen=delta(freeze0,freeze1,Rect2i(0,0,600,400))
	check("no-wind freezes secondary nature despite incoming clock",metrics.frozen.changed_pixels==0,metrics.frozen)
	camera.projection=Camera3D.PROJECTION_ORTHOGONAL
	camera.rotation_degrees=Vector3.ZERO
	# An ordinary high sun is viewed side-on (not along the sun). Add a high
	# distant backdrop so qualified air lies in front of actual scene depth.
	# Static source changes require retiring the old snapshot before rebinding.
	owner.composite.free();owner.free()
	panel("HighDistantShaftBackdrop",Vector3(0,120,-600),Vector2(180,180))
	sun.rotation_degrees=Vector3(-78,20,0)
	owner=Forest.new();scene.add_child(owner);owner.forest_required=false
	check("side-view noon source binds",owner.bind(source,camera).is_empty())
	owner.air_material.set_shader_parameter("gorge_level",30.0)
	apply(40,false)
	# Real clear corridors must contribute native pixels without force-opening.
	check("source contains real clear sun corridors",owner.report.obscurance.clear,owner.report.obscurance.duplicate(true))
	owner.air_material.set_shader_parameter("shaft_strength",0.0)
	var no_shafts: Image=await capture("real-clear-shafts-disabled-control")
	owner.air_material.set_shader_parameter("shaft_strength",0.22)
	var real_shafts: Image=await capture("real-clear-shafts")
	metrics.shaft=delta(no_shafts,real_shafts,Rect2i(0,0,600,400))
	check("actual clear corridors produce visible shaft pixels",metrics.shaft.changed_pixels>10,metrics.shaft)
	# Retire/rebind for changed static geometry. A real sunward wall closes all.
	owner.composite.free();owner.free()
	var blocker:=MeshInstance3D.new();blocker.name="SunwardOpaqueProxy";blocker.mesh=BoxMesh.new();blocker.mesh.size=Vector3(1200,20,1200);source.add_child(blocker);blocker.position=Vector3(0,400,-300)
	owner=Forest.new();scene.add_child(owner);owner.forest_required=false
	check("blocked source owner binds",owner.bind(source,camera).is_empty())
	owner.air_material.set_shader_parameter("gorge_level",30.0)
	apply(0)
	check("actual sunward opaque geometry closes every corridor",not owner.report.obscurance.clear,owner.report.obscurance.duplicate(true))
	var blocked: Image=await capture("obscurance-blocked")
	owner.air_material.set_shader_parameter("shaft_strength",0.0)
	var blocked_control: Image=await capture("blocked-shafts-disabled-control")
	metrics.blocked_shaft=delta(blocked,blocked_control,Rect2i(0,0,600,400))
	check("blocked corridors contribute zero shaft pixels",metrics.blocked_shaft.changed_pixels==0,metrics.blocked_shaft)
	owner.air_material.set_shader_parameter("shaft_strength",0.22)
	# Exact weather/night/off restoration is exercised through production apply.
	apply(0,true,true,1.0,0.85,14.0)
	var wet: Image=await capture("rain")
	owner.air_material.set_shader_parameter("shaft_strength",0.0)
	var wet_control: Image=await capture("rain-shafts-disabled")
	check("overcast rain admits no shaft contribution",delta(wet,wet_control,Rect2i(0,0,600,400)).changed_pixels==0)
	owner.air_material.set_shader_parameter("shaft_strength",0.22)
	apply(0,true,true,0.12,0.0,0.0)
	var night: Image=await capture("night")
	owner.air_material.set_shader_parameter("shaft_strength",0.0)
	var night_control: Image=await capture("night-shafts-disabled")
	check("night admits no shaft contribution",delta(night,night_control,Rect2i(0,0,600,400)).changed_pixels==0)
	owner.air_material.set_shader_parameter("shaft_strength",0.22)
	apply(0,true,false)
	var disabled: Image=await capture("no-fog")
	check("no-fog disables the whole new composite",not owner.composite.visible)
	await check_far_horizon()
	var passed:=true
	for item in checks: passed=passed and item.passed
	var report: Dictionary={"passed":passed,"scope":"synthetic native Compatibility depth, exact foreground, cloud/mist motion, cached-triangle clear/blocked sun corridors and side-view noon shafts; not final cafe art/performance","checks":checks,"metrics":metrics,"captures":captures,"forest":owner.report,"display":DisplayServer.get_name(),"renderer":RenderingServer.get_current_rendering_method(),"device":RenderingServer.get_video_adapter_name()}
	var file:=FileAccess.open(output.path_join("result.json"),FileAccess.WRITE);file.store_string(JSON.stringify(report,"\t"));file.close()
	print("ATMOSPHERE_NATIVE "+str(passed)+" "+output)
	scene.free();quit(0 if passed else 1)

func check_far_horizon() -> void:
	# A real 1.65 km surface is close to reverse-Z clear depth without being
	# sky. Adjacent cloud-free sky supplies the rendered target colour.
	scene.free()
	scene=Node3D.new();root.add_child(scene);source=Node3D.new();scene.add_child(source)
	camera=Camera3D.new();scene.add_child(camera);camera.position.y=40.0
	camera.near=0.05;camera.far=2000.0;camera.current=true
	var environment:=WorldEnvironment.new()
	environment.environment=Environment.new();environment.environment.background_mode=Environment.BG_SKY
	environment.environment.sky=Sky.new()
	var sky:=ShaderMaterial.new();sky.shader=PaintedSky
	environment.environment.sky.sky_material=sky;scene.add_child(environment)
	sun=DirectionalLight3D.new();scene.add_child(sun);sun.rotation_degrees=Vector3(-70.0,0.0,0.0)
	panel("FiniteFarRidge",Vector3(0.0,40.0,-1650.0),Vector2(240.0,210.0))
	owner=Forest.new();scene.add_child(owner);owner.forest_required=false
	owner.sky_material=sky;owner.clouds_enabled=false
	check("far horizon fixture binds",owner.bind(source,camera).is_empty())
	apply(0,true,false)
	var bare: Image=await capture("far-ridge-no-haze")
	apply(0)
	var haze: Image=await capture("far-ridge-matches-sky")
	var ridge:=Vector2i(300,200);var sky_pixel:=Vector2i(352,200)
	var bare_gap:=Vector3(bare.get_pixelv(ridge).r,bare.get_pixelv(ridge).g,bare.get_pixelv(ridge).b).distance_to(Vector3(bare.get_pixelv(sky_pixel).r,bare.get_pixelv(sky_pixel).g,bare.get_pixelv(sky_pixel).b))
	var haze_gap:=Vector3(haze.get_pixelv(ridge).r,haze.get_pixelv(ridge).g,haze.get_pixelv(ridge).b).distance_to(Vector3(haze.get_pixelv(sky_pixel).r,haze.get_pixelv(sky_pixel).g,haze.get_pixelv(sky_pixel).b))
	check("finite far geometry approaches the actual sky palette",bare_gap>0.4 and haze_gap<bare_gap*0.25,{"bare_gap":bare_gap,"haze_gap":haze_gap})
	check("horizon comparison leaves actual open sky intact",bare.get_pixelv(sky_pixel)==haze.get_pixelv(sky_pixel))
