extends MeshInstance3D
## Optional approximation, never an invented sun visibility/occlusion solution.
## Requires an author-approved empty light corridor, with runtime sun direction
## within 8 degrees of its authored outward -Y direction. Missing gate stays off.
const Look = preload("res://cel_look.gd")
const SHAFT = preload("res://light_shaft.gdshader")
const LENGTH := 14.0
var anchor: Node3D
var shader_material := ShaderMaterial.new()
var enabled := false
var report: Dictionary = {"enabled": false, "active": false, "reason": "optional disabled", "approximation": "bounded depth-faded mesh, not volumetric scattering or sun ray occlusion"}

func _ready() -> void:
	name = "RuntimeOptionalLightShaft"
	var quad := QuadMesh.new()
	quad.size = Vector2(2.4, LENGTH)
	mesh = quad
	shader_material.shader = SHAFT
	material_override = shader_material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visible = false

func bind(source: Node) -> void:
	for candidate in source.find_children("LD_SunShaftAnchor", "Node3D", true, false):
		if bool(Look.metadata(candidate, "ld_shaft_clearance", false)):
			anchor = candidate
			break

func apply(sun: DirectionalLight3D, camera: Camera3D, hour: float, cloud: float, rain: float) -> void:
	report.enabled = enabled
	visible = false
	if not enabled:
		report.reason = "optional disabled"
	elif not is_instance_valid(anchor):
		report.reason = "no authored LD_SunShaftAnchor with ld_shaft_clearance=true"
	elif hour < 7.0 or hour > 18.0 or cloud > 0.45 or rain > 0.1:
		report.reason = "sun/weather gate"
	else:
		var direction := -sun.global_basis.z.normalized()
		var approved := -anchor.global_basis.y.normalized()
		if direction.dot(approved) < cos(deg_to_rad(8.0)):
			report.reason = "sun outside authored clear corridor"
		else:
			var center := anchor.global_position + direction * LENGTH * 0.5
			var toward_camera := (camera.global_position - center).normalized()
			var side := direction.cross(toward_camera).normalized()
			if side.length_squared() > 0.5:
				var up := -direction
				global_transform = Transform3D(Basis(side, up, side.cross(up)), center)
				shader_material.set_shader_parameter("shaft_color", Vector3(sun.light_color.r, sun.light_color.g, sun.light_color.b))
				shader_material.set_shader_parameter("strength", minf(0.035, sun.light_energy * (1.0 - cloud) * 0.06))
				visible = true
				report.reason = "qualified corridor; depth fade on opaque scene intersections"
	report.active = visible
