extends MultiMeshInstance3D
## One finite two-depth batch. Coordinates are fixed relative to the authored eye.
const MAX_STREAKS: int = 168
const NEAR_DISTANCE := 6.6
const FAR_DISTANCE := 26.0
# Godot -Z is exterior in the seated scene. The nearest spawn, including
# longitudinal drift and full streak, is behind this exterior boundary.
const MIN_EXTERIOR_DISTANCE := 6.2
var phase: float = 0.0
var rain_material: ShaderMaterial

func _ready() -> void:
    cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    rain_material = ShaderMaterial.new()
    rain_material.shader = preload("res://rain_streak.gdshader")
    rain_material.render_priority = 110
    material_override = rain_material
    var streak := QuadMesh.new()
    streak.size = Vector2.ONE
    multimesh = MultiMesh.new()
    multimesh.transform_format = MultiMesh.TRANSFORM_3D
    multimesh.use_custom_data = true
    multimesh.mesh = streak
    multimesh.instance_count = MAX_STREAKS
    var rng := RandomNumberGenerator.new()
    rng.seed = 147203
    for i in MAX_STREAKS:
        # Interleave tiers so any density prefix includes both. The side
        # spread grows with distance; there is no screen-space spawn mask.
        var distant := i % 3 != 0
        var distance := rng.randf_range(13.0, FAR_DISTANCE) if distant else rng.randf_range(NEAR_DISTANCE, 12.8)
        var x := distance * rng.randf_range(-0.24, 0.20)
        multimesh.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(x, 0.0, -distance)))
        multimesh.set_instance_custom_data(i, Color(rng.randf(), rng.randf(), rng.randf(), 1.0 if distant else 0.0))
    # Encloses deformed world quads for the full gust/intensity contract.
    custom_aabb = AABB(Vector3(-8.7, -11.2, -26.5), Vector3(16.8, 24.0, 26.5 - MIN_EXTERIOR_DISTANCE))
    set_amount(0.0)

func set_amount(amount: float) -> void:
    var density := clampf(amount, 0.0, 1.0)
    multimesh.visible_instance_count = roundi(density * MAX_STREAKS)
    rain_material.set_shader_parameter("intensity", density)
    visible = multimesh.visible_instance_count > 0

func advance(delta: float) -> void:
    if visible:
        set_phase(phase + delta)

func set_phase(value: float) -> void:
    phase = fposmod(value, 120.0)
    rain_material.set_shader_parameter("phase", phase)
