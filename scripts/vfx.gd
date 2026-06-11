class_name Vfx
extends Node3D
## Pooled one-shot effects: guard sparks, blood puffs, dust kicks and the
## golden-ash dissolve burst, plus reusable blood decals on the floor.

const POOL := 6
const DECALS := 8
const DECAL_LIFE := 22.0

var _pools := {}     # kind -> Array[GPUParticles3D]
var _idx := {}       # kind -> int
var _decals: Array = []
var _decal_idx := 0


func _ready() -> void:
	for kind in ["sparks", "blood", "dust", "ash"]:
		var arr: Array = []
		for i in POOL:
			var p := _make(kind)
			add_child(p)
			arr.append(p)
		_pools[kind] = arr
		_idx[kind] = 0

	var tex := U.radial_tex(Color(0.22, 0.015, 0.01, 0.85), Color(0.12, 0.01, 0.005, 0.0))
	for i in DECALS:
		var d := Decal.new()
		d.texture_albedo = tex
		d.size = Vector3(1.4, 2.0, 1.4)
		d.cull_mask = 0xFFFFF
		d.visible = false
		add_child(d)
		_decals.append({ node = d, age = 1e9 })


func _process(dt: float) -> void:
	for d in _decals:
		if not d.node.visible:
			continue
		d.age += dt
		if d.age > DECAL_LIFE:
			d.node.visible = false
		elif d.age > DECAL_LIFE - 4.0:
			d.node.modulate.a = (DECAL_LIFE - d.age) / 4.0


func spawn(kind: String, pos: Vector3) -> void:
	var arr: Array = _pools[kind]
	var p: GPUParticles3D = arr[_idx[kind] % arr.size()]
	_idx[kind] += 1
	p.global_position = pos
	p.restart()


func blood_decal(pos: Vector3) -> void:
	var d: Dictionary = _decals[_decal_idx % _decals.size()]
	_decal_idx += 1
	d.node.global_position = Vector3(pos.x, pos.y + 0.5, pos.z)
	d.node.rotation.y = randf() * TAU
	var s := 0.9 + randf() * 0.7
	d.node.size = Vector3(1.4 * s, 2.0, 1.4 * s)
	d.node.modulate = Color(1, 1, 1, 1)
	d.node.visible = true
	d.age = 0.0


static func _particle_quad(size: float, additive := true) -> QuadMesh:
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	var m := U.glow_mat(U.radial_tex(Color(1, 1, 1, 1), Color(1, 1, 1, 0)), additive)
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	q.material = m
	return q


static func _ramp(colors: Array, offsets: Array) -> GradientTexture1D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array(offsets)
	g.colors = PackedColorArray(colors)
	var t := GradientTexture1D.new()
	t.gradient = g
	return t


static func _make(kind: String) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 1.0
	p.emitting = false
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	match kind:
		"sparks":
			p.amount = 22
			p.lifetime = 0.32
			pm.emission_sphere_radius = 0.06
			pm.direction = Vector3.UP
			pm.spread = 180.0
			pm.initial_velocity_min = 2.2
			pm.initial_velocity_max = 4.5
			pm.gravity = Vector3(0, -9, 0)
			pm.scale_min = 0.4
			pm.scale_max = 0.9
			pm.color_ramp = _ramp(
				[Color(1.0, 0.95, 0.7, 1.0), Color(1.0, 0.7, 0.25, 0.9), Color(0.6, 0.2, 0.05, 0.0)],
				[0.0, 0.5, 1.0])
			p.draw_pass_1 = _particle_quad(0.06)
		"blood":
			p.amount = 16
			p.lifetime = 0.45
			pm.emission_sphere_radius = 0.12
			pm.direction = Vector3.UP
			pm.spread = 150.0
			pm.initial_velocity_min = 0.8
			pm.initial_velocity_max = 2.2
			pm.gravity = Vector3(0, -5, 0)
			pm.scale_min = 0.6
			pm.scale_max = 1.4
			pm.color_ramp = _ramp(
				[Color(0.45, 0.04, 0.02, 0.9), Color(0.3, 0.02, 0.01, 0.7), Color(0.15, 0.01, 0.005, 0.0)],
				[0.0, 0.45, 1.0])
			p.draw_pass_1 = _particle_quad(0.09, false)
		"dust":
			p.amount = 14
			p.lifetime = 0.6
			pm.emission_sphere_radius = 0.3
			pm.direction = Vector3.UP
			pm.spread = 85.0
			pm.initial_velocity_min = 0.6
			pm.initial_velocity_max = 1.6
			pm.gravity = Vector3(0, -0.6, 0)
			pm.scale_min = 1.0
			pm.scale_max = 2.2
			pm.color_ramp = _ramp(
				[Color(0.45, 0.4, 0.32, 0.5), Color(0.4, 0.36, 0.3, 0.0)],
				[0.0, 1.0])
			p.draw_pass_1 = _particle_quad(0.16, false)
		"ash":
			p.amount = 38
			p.lifetime = 1.7
			pm.emission_sphere_radius = 0.45
			pm.direction = Vector3.UP
			pm.spread = 35.0
			pm.initial_velocity_min = 0.5
			pm.initial_velocity_max = 1.4
			pm.gravity = Vector3(0, 0.25, 0)
			pm.scale_min = 0.5
			pm.scale_max = 1.1
			pm.color_ramp = _ramp(
				[Color(1.0, 0.9, 0.55, 1.0), Color(1.0, 0.78, 0.35, 0.8), Color(0.8, 0.5, 0.15, 0.0)],
				[0.0, 0.55, 1.0])
			p.draw_pass_1 = _particle_quad(0.07)
	p.process_material = pm
	return p
