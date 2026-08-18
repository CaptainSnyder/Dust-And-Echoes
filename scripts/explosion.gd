extends Node3D
class_name Explosion

@export var duration: float = 0.6
@export var max_radius: float = 8.0

var _elapsed: float = 0.0
var _mesh_instance: MeshInstance3D
var _material: StandardMaterial3D

func _ready() -> void:
	_mesh_instance = MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.3
	sphere.height = 0.6
	_mesh_instance.mesh = sphere

	_material = StandardMaterial3D.new()
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.albedo_color = Color(1.0, 0.7, 0.2, 1.0)
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.emission_enabled = true
	_material.emission = Color(1.0, 0.6, 0.1)
	_material.emission_energy_multiplier = 6.0
	_mesh_instance.material_override = _material

	add_child(_mesh_instance)

func _process(delta: float) -> void:
	_elapsed += delta
	var t: float = clamp(_elapsed / duration, 0.0, 1.0)

	var radius: float = lerp(0.3, max_radius, t)
	_mesh_instance.scale = Vector3.ONE * radius

	_material.albedo_color.a = 1.0 - t
	_material.emission_energy_multiplier = lerp(6.0, 0.0, t)

	if t >= 1.0:
		queue_free()
