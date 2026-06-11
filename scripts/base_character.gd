class_name BaseCharacter
extends Node3D
## Shared state for player + enemies. The node's own position/rotation is the
## character transform; the rig meshes hang underneath.

var rig: Rig
var trail: WeaponTrail
var yaw := 0.0
var vis_yaw := 0.0
var radius := 0.42
var hp := 100.0
var max_hp := 100.0
var flash_t := 0.0
var walk_phase := 0.0
var alive := true


func init_char(rig_opts: Dictionary, x: float, z: float, yaw0: float) -> void:
	rig = Rig.make(rig_opts, self)
	trail = WeaponTrail.new(Color(0.75, 0.8, 0.9))
	add_child(trail)
	position = Vector3(x, 0, z)
	yaw = yaw0
	vis_yaw = yaw0
	sync_mesh()


func flash() -> void:
	flash_t = 0.13
	for m in rig.flashables:
		m.emission = U.hexc(0x7a1408)


func update_flash(dt: float) -> void:
	if flash_t > 0:
		flash_t -= dt
		if flash_t <= 0:
			for m in rig.flashables:
				m.emission = Color.BLACK


func sync_mesh() -> void:
	rotation.y = vis_yaw


## death dissolve: fade every rig material (the cape shader has a fade uniform)
func apply_fade(a: float) -> void:
	for m in rig.all_mats:
		if m is ShaderMaterial:
			m.set_shader_parameter("fade", a)
		elif m is StandardMaterial3D:
			if m.transparency != BaseMaterial3D.TRANSPARENCY_ALPHA:
				m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.albedo_color.a = a
