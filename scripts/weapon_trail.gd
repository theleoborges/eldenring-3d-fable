class_name WeaponTrail
extends MeshInstance3D
## Additive ribbon that follows a weapon during swings. Characters push
## base/tip samples while attacking; old samples fade out over LIFE seconds.

const LIFE := 0.16

var color := Color(0.75, 0.8, 0.9)
var _im := ImmediateMesh.new()
var _samples: Array = []  # { b: Vector3, tip: Vector3, age: float }


func _init(color_: Color) -> void:
	color = color_
	mesh = _im
	top_level = true  # samples are in world space
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.vertex_color_use_as_albedo = true
	m.disable_receive_shadows = true
	material_override = m


func sample(base: Vector3, tip: Vector3) -> void:
	_samples.append({ b = base, tip = tip, age = 0.0 })


func update(dt: float) -> void:
	for s in _samples:
		s.age += dt
	_samples = _samples.filter(func(s): return s.age < LIFE)
	global_transform = Transform3D.IDENTITY
	_im.clear_surfaces()
	if _samples.size() < 2:
		return
	_im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for s in _samples:
		var a: float = (1.0 - s.age / LIFE) * 0.32
		_im.surface_set_color(Color(color.r, color.g, color.b, a * 0.15))
		_im.surface_add_vertex(s.b)
		_im.surface_set_color(Color(color.r, color.g, color.b, a))
		_im.surface_add_vertex(s.tip)
	_im.surface_end()
