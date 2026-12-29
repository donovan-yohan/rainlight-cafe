extends Node3D
## Local weather only. Fixed-seed GPU-evaluated volumes; no per-frame instance allocation.
const PARTICLES = preload("res://weather_particles.gdshader")
const MAX_SNOW := 240
const MAX_LEAVES := 36
var snow: MultiMeshInstance3D
var leaves: MultiMeshInstance3D
var fallen: Node3D
var storm := 0.0

func _ready() -> void:
	snow = _layer("SnowOutside", MAX_SNOW, false)
	leaves = _layer("AutumnDriftOutside", MAX_LEAVES, true)

func _layer(label: String, capacity: int, leaf: bool) -> MultiMeshInstance3D:
	var effect := MultiMeshInstance3D.new()
	effect.name = label
	effect.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = quad
	batch.instance_count = capacity
	batch.visible_instance_count = 0
	var rng := RandomNumberGenerator.new()
	rng.seed = 41667 if leaf else 99872
	for i in capacity:
		# In Compatibility, instance custom data has finite normalized precision.
		batch.set_instance_transform(i, Transform3D.IDENTITY)
		batch.set_instance_custom_data(i, Color(rng.randf(), rng.randf(), rng.randf(), rng.randf()))
	effect.multimesh = batch
	var material := ShaderMaterial.new()
	material.shader = PARTICLES
	material.render_priority = 110 # Paint exterior particles after the opaque-depth atmosphere.
	material.set_shader_parameter("autumn_leaf", leaf)
	effect.material_override = material
	effect.custom_aabb = AABB(Vector3(-16, -7, -37), Vector3(32, 17, 38))
	effect.visible = false
	add_child(effect)
	return effect

func apply(visual, daylight: float) -> void:
	storm = visual.storm
	_set_layer(snow, visual.snow, visual.wind, daylight)
	_set_layer(leaves, visual.autumn, visual.wind, daylight)
	if fallen != null:
		fallen.visible = visual.autumn > 0.0

func _set_layer(effect: MultiMeshInstance3D, amount: float, wind: float, daylight: float) -> void:
	effect.multimesh.visible_instance_count = roundi(effect.multimesh.instance_count * amount)
	effect.visible = effect.multimesh.visible_instance_count > 0
	effect.material_override.set_shader_parameter("gust", wind)
	effect.material_override.set_shader_parameter("daylight", daylight)

func update_clock(clock: float, motion: bool) -> float:
	for effect in [snow, leaves]:
		if effect.visible:
			effect.material_override.set_shader_parameter("phase", clock)
	# Sparse distant sheet lightning, not a screen flash. Deliberately slow and low contrast.
	if storm == 0.0 or not motion:
		return 0.0
	var cycle := fposmod(clock, 17.8)
	var first := smoothstep(2.3, 2.58, cycle) * (1.0 - smoothstep(2.59, 3.18, cycle))
	var second := smoothstep(3.23, 3.45, cycle) * (1.0 - smoothstep(3.46, 3.95, cycle))
	return storm * maxf(first, second * 0.45)

func snapshot() -> Dictionary:
	return {"snow_instances": snow.multimesh.visible_instance_count,
		"airborne_leaves": leaves.multimesh.visible_instance_count,
		"fallen_leaves": fallen != null and fallen.visible}
