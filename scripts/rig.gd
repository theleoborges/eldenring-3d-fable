class_name Rig
extends RefCounted
## Low-poly humanoid rig factory with weapon/shield attachments, ported from
## the JS makeRig(). Meshes hang off the character node; joints are Node3Ds.

var group: Node3D
var spin: Node3D
var torso: MeshInstance3D
var pelvis: MeshInstance3D
var head_g: Node3D
var arm_r: Node3D
var arm_l: Node3D
var leg_l: Node3D
var leg_r: Node3D
var weapon: Node3D
var weapon_tip: Node3D
var shield: Node3D
var cape: MeshInstance3D
var mats := {}
var flashables: Array = []
var all_mats: Array = []

const CAPE_SHADER := "
shader_type spatial;
render_mode cull_disabled;
uniform vec4 albedo : source_color = vec4(0.3, 0.18, 0.15, 1.0);
uniform float phase = 0.0;
uniform float fade = 1.0;
void vertex() {
	float anchor = clamp(0.39 - VERTEX.y, 0.0, 0.8);
	VERTEX.z -= sin(TIME * 2.6 + phase + VERTEX.y * 5.0 + VERTEX.x * 3.0) * 0.055 * anchor;
	VERTEX.x += sin(TIME * 1.9 + phase + VERTEX.y * 4.0) * 0.022 * anchor;
}
void fragment() {
	ALBEDO = albedo.rgb;
	ROUGHNESS = 1.0;
	ALPHA = fade;
}
"


static func std(color: Color, rough := 0.85, metal := 0.08) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	m.emission_enabled = true
	m.emission = Color.BLACK
	return m


static func mi(mesh: Mesh, mat: Material) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	n.mesh = mesh
	n.material_override = mat
	return n


static func box(w: float, h: float, d: float) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = Vector3(w, h, d)
	return b


static func cyl(rt: float, rb: float, h: float, seg := 8) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = rt
	c.bottom_radius = rb
	c.height = h
	c.radial_segments = seg
	c.rings = 1
	return c


static func cap(r: float, h: float) -> CapsuleMesh:
	var c := CapsuleMesh.new()
	c.radius = r
	c.height = maxf(h, r * 2.0)
	return c


static func sph(r: float, seg := 10, rings := 8) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = seg
	s.rings = rings
	return s


static func make(o: Dictionary, root: Node3D) -> Rig:
	var r := Rig.new()
	r.group = root
	r.mats = {
		skin = std(U.hexc(o.get("skin", 0xb09a7d)), 1.0, 0.0),
		armor = std(U.hexc(o.get("armor", 0x49505c)), 0.5, 0.5),
		cloth = std(U.hexc(o.get("cloth", 0x3a3128)), 0.95, 0.0),
		trim = std(U.hexc(o.get("trim", 0x8a7448)), 0.4, 0.65),
		metal = std(U.hexc(0x9aa0a8), 0.35, 0.75),
		blade = std(U.hexc(o.get("blade", 0xb7bcc4)), 0.3, 0.85),
		dark = std(U.hexc(0x232120), 0.9, 0.1),
	}
	r.flashables = r.mats.values()

	r.spin = Node3D.new()
	root.add_child(r.spin)

	# rounded breastplate + skirt (capsules read far less "programmer art" than boxes)
	r.torso = mi(cap(0.3, 0.85), r.mats.armor)
	r.torso.scale = Vector3(0.95, 0.8, 0.56)
	r.torso.position.y = 1.22
	r.spin.add_child(r.torso)
	r.pelvis = mi(cap(0.24, 0.5), r.mats.cloth)
	r.pelvis.scale = Vector3(0.95, 0.62, 0.62)
	r.pelvis.position.y = 0.85
	r.spin.add_child(r.pelvis)

	# head
	r.head_g = Node3D.new()
	r.head_g.position.y = 1.64
	r.spin.add_child(r.head_g)
	var head := mi(sph(0.17), r.mats.skin)
	head.position.y = 0.06
	r.head_g.add_child(head)
	var helmet: String = o.get("helmet", "none")
	if helmet == "knight":
		var helm := mi(sph(0.2), r.mats.metal)
		helm.position.y = 0.08
		helm.scale = Vector3(1, 1.05, 1)
		r.head_g.add_child(helm)
		var visor := mi(box(0.3, 0.05, 0.1), r.mats.dark)
		visor.position = Vector3(0, 0.06, 0.16)
		r.head_g.add_child(visor)
		var crest := mi(box(0.05, 0.16, 0.34), std(U.hexc(o.get("crest", 0x7a2a22)), 0.9, 0.0))
		crest.position.y = 0.3
		r.head_g.add_child(crest)
	elif helmet == "soldier":
		var helm := mi(cyl(0.16, 0.2, 0.18, 10), r.mats.metal)
		helm.position.y = 0.16
		r.head_g.add_child(helm)
		var brim := mi(cyl(0.25, 0.27, 0.035, 10), r.mats.metal)
		brim.position.y = 0.08
		r.head_g.add_child(brim)
	else:
		# undead — gaunt, glowing eyes
		for sx in [-1.0, 1.0]:
			var eye_mat := StandardMaterial3D.new()
			eye_mat.albedo_color = Color.BLACK
			eye_mat.emission_enabled = true
			eye_mat.emission = U.hexc(0xc23a18)
			eye_mat.emission_energy_multiplier = 2.5
			var eye := mi(sph(0.025, 6, 6), eye_mat)
			eye.position = Vector3(sx * 0.065, 0.07, 0.15)
			r.head_g.add_child(eye)

	# arms (pivot at shoulder, geometry hangs down -Y)
	r.arm_r = _make_arm(r, 1.0)
	r.arm_l = _make_arm(r, -1.0)

	# legs
	r.leg_l = _make_leg(r, -1.0)
	r.leg_r = _make_leg(r, 1.0)

	# cape — subdivided plane with a vertex-shader wave, anchored at the top
	if o.has("cape"):
		var cape_mat := ShaderMaterial.new()
		var sh := Shader.new()
		sh.code = CAPE_SHADER
		cape_mat.shader = sh
		cape_mat.set_shader_parameter("albedo", U.hexc(o.cape))
		cape_mat.set_shader_parameter("phase", randf() * TAU)
		var q := PlaneMesh.new()
		q.orientation = PlaneMesh.FACE_Z
		q.size = Vector2(0.52, 0.78)
		q.subdivide_width = 4
		q.subdivide_depth = 8
		r.cape = mi(q, cape_mat)
		r.cape.position = Vector3(0, 1.12, -0.19)
		r.cape.rotation.x = 0.12
		r.spin.add_child(r.cape)

	# weapon (built along +Y, held in right hand)
	r.weapon = Node3D.new()
	r.weapon.position = Vector3(0, -0.6, 0.02)
	r.weapon.rotation.x = 2.25  # resting: blade points down-forward
	r.arm_r.add_child(r.weapon)
	r.weapon_tip = Node3D.new()
	var blade_len := 0.0
	if o.get("weapon", "") == "halberd":
		var pole := mi(cyl(0.03, 0.035, 2.1, 6), r.mats.dark)
		pole.position.y = 0.45
		r.weapon.add_child(pole)
		var axe := mi(box(0.32, 0.3, 0.035), r.mats.blade)
		axe.position = Vector3(0.13, 1.12, 0)
		r.weapon.add_child(axe)
		var spike := mi(cyl(0.0, 0.04, 0.3, 6), r.mats.blade)
		spike.position.y = 1.55
		r.weapon.add_child(spike)
		blade_len = 1.6
	else:
		var len := 0.74 if o.get("weapon", "") == "rusty" else 0.98
		var blade_mat: StandardMaterial3D = std(U.hexc(0x6e5b40), 0.7, 0.45) if o.get("weapon", "") == "rusty" else r.mats.blade
		var blade := mi(box(0.075, len, 0.024), blade_mat)
		blade.position.y = len / 2.0 + 0.1
		r.weapon.add_child(blade)
		var guard := mi(box(0.26, 0.05, 0.06), r.mats.trim)
		guard.position.y = 0.08
		r.weapon.add_child(guard)
		var grip := mi(cyl(0.028, 0.028, 0.16, 6), r.mats.dark)
		grip.position.y = -0.02
		r.weapon.add_child(grip)
		blade_len = len + 0.12
	r.weapon_tip.position.y = blade_len
	r.weapon.add_child(r.weapon_tip)

	# shield (held on left arm) — box top + prism point approximates the JS extruded shape
	if o.has("shield"):
		var sh_mat := std(U.hexc(o.get("shield_color", 0x5a4a30)), 0.55, 0.4)
		r.shield = Node3D.new()
		var top := mi(box(0.48, 0.34, 0.045), sh_mat)
		top.position.y = 0.13
		r.shield.add_child(top)
		var prism := PrismMesh.new()
		prism.size = Vector3(0.48, 0.36, 0.045)
		var point := mi(prism, sh_mat)
		point.rotation.z = PI
		point.position.y = -0.22
		r.shield.add_child(point)
		if o.shield == "kite":
			r.shield.scale = Vector3(1.05, 1.45, 1)
		r.shield.position = Vector3(0, -0.38, 0.1)
		r.arm_l.add_child(r.shield)
		var umbo := mi(sph(0.07, 8, 6), r.mats.trim)
		umbo.position = Vector3(0, -0.34, 0.16)
		r.arm_l.add_child(umbo)

	var s: float = o.get("scale", 1.0)
	if s != 1.0:
		r.spin.scale = Vector3.ONE * s

	# collect every material (for the death dissolve) and mark meshes as
	# dynamic for SDFGI — characters move, so they must not voxelize
	var stack: Array = [r.spin]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is MeshInstance3D:
			n.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC
			var m: Material = n.material_override
			if m != null and not r.all_mats.has(m):
				r.all_mats.append(m)

	return r


static func _make_arm(r: Rig, side: float) -> Node3D:
	var g := Node3D.new()
	g.position = Vector3(side * 0.345, 1.45, 0)
	var arm := mi(cap(0.085, 0.62), r.mats.armor if side > 0 else r.mats.cloth)
	arm.position.y = -0.3
	g.add_child(arm)
	var pauldron := mi(sph(0.135, 10, 8), r.mats.armor)
	pauldron.scale = Vector3(1.0, 0.78, 1.0)
	pauldron.position = Vector3(side * 0.01, 0.03, 0)
	g.add_child(pauldron)
	var hand := mi(sph(0.07, 6, 6), r.mats.skin)
	hand.position.y = -0.62
	g.add_child(hand)
	r.spin.add_child(g)
	return g


static func _make_leg(r: Rig, side: float) -> Node3D:
	var g := Node3D.new()
	g.position = Vector3(side * 0.15, 0.86, 0)
	var leg := mi(cap(0.098, 0.84), r.mats.cloth)
	leg.position.y = -0.41
	g.add_child(leg)
	var boot := mi(box(0.2, 0.12, 0.3), r.mats.dark)
	boot.position = Vector3(0, -0.8, 0.04)
	g.add_child(boot)
	r.spin.add_child(g)
	return g


# ---------------------------------------------------------------------------
# posing
# ---------------------------------------------------------------------------
static func reset_pose(r: Rig) -> void:
	r.spin.rotation = Vector3.ZERO
	r.spin.position = Vector3.ZERO
	r.torso.rotation = Vector3.ZERO
	r.head_g.rotation = Vector3.ZERO
	r.arm_r.rotation = Vector3.ZERO
	r.arm_l.rotation = Vector3.ZERO
	r.leg_l.rotation = Vector3.ZERO
	r.leg_r.rotation = Vector3.ZERO
	r.weapon.rotation = Vector3(2.25, 0, 0)


static func pose_walk(r: Rig, phase: float, amp: float, arm_amp := 0.45) -> void:
	var s := sin(phase)
	r.leg_l.rotation.x = s * 0.62 * amp
	r.leg_r.rotation.x = -s * 0.62 * amp
	r.arm_r.rotation.x = -0.25 - s * arm_amp * amp * 0.5
	r.arm_l.rotation.x = -0.35 + s * arm_amp * amp
	r.spin.position.y = absf(cos(phase)) * 0.05 * amp
	r.torso.rotation.y = s * 0.07 * amp


static func pose_walk_legs_only(r: Rig, phase: float) -> void:
	var s := sin(phase)
	r.leg_l.rotation.x = s * 0.4
	r.leg_r.rotation.x = -s * 0.4


## shared attack animations, k = normalized time 0..1
static func pose_attack(r: Rig, id: String, k: float) -> void:
	match id:
		"light1":  # diagonal overhead slash
			r.arm_r.rotation.x = U.seq(k, [[0.0, -0.4], [0.28, -2.9], [0.5, 0.55], [0.75, 0.6], [1.0, -0.25]])
			r.arm_r.rotation.z = U.seq(k, [[0.0, 0.0], [0.28, 0.5], [0.5, -0.35], [1.0, 0.0]])
			r.torso.rotation.y = U.seq(k, [[0.0, 0.3], [0.28, 0.55], [0.55, -0.6], [1.0, 0.0]])
			r.weapon.rotation.x = U.seq(k, [[0.0, 2.25], [0.28, 2.9], [0.5, 1.55], [1.0, 2.25]])
		"light2":  # horizontal sweep
			r.arm_r.rotation.x = U.seq(k, [[0.0, -0.3], [0.25, -1.5], [0.5, -1.2], [1.0, -0.25]])
			r.arm_r.rotation.y = U.seq(k, [[0.0, 0.0], [0.25, -1.0], [0.52, 1.1], [1.0, 0.0]])
			r.torso.rotation.y = U.seq(k, [[0.0, -0.4], [0.25, -0.7], [0.55, 0.7], [1.0, 0.0]])
			r.weapon.rotation.x = U.seq(k, [[0.0, 2.25], [0.25, 1.5], [0.6, 1.5], [1.0, 2.25]])
		"overhead":  # slow heavy chop (undead)
			r.arm_r.rotation.x = U.seq(k, [[0.0, -0.3], [0.45, -3.0], [0.62, 0.5], [0.8, 0.55], [1.0, -0.25]])
			r.torso.rotation.x = U.seq(k, [[0.0, 0.0], [0.45, -0.25], [0.62, 0.45], [1.0, 0.0]])
			r.weapon.rotation.x = U.seq(k, [[0.0, 2.25], [0.45, 3.0], [0.62, 1.5], [1.0, 2.25]])
		"slash":
			r.arm_r.rotation.x = U.seq(k, [[0.0, -0.35], [0.4, -2.6], [0.58, 0.4], [1.0, -0.25]])
			r.arm_r.rotation.z = U.seq(k, [[0.0, 0.0], [0.4, 0.45], [0.58, -0.3], [1.0, 0.0]])
			r.torso.rotation.y = U.seq(k, [[0.0, 0.25], [0.4, 0.5], [0.62, -0.55], [1.0, 0.0]])
			r.weapon.rotation.x = U.seq(k, [[0.0, 2.25], [0.4, 2.9], [0.58, 1.5], [1.0, 2.25]])
		"thrust":
			r.arm_r.rotation.x = U.seq(k, [[0.0, -0.3], [0.45, -0.9], [0.6, -1.65], [0.78, -1.5], [1.0, -0.25]])
			r.torso.rotation.y = U.seq(k, [[0.0, 0.0], [0.45, 0.55], [0.6, -0.35], [1.0, 0.0]])
			r.torso.rotation.x = U.seq(k, [[0.0, 0.0], [0.6, 0.3], [1.0, 0.0]])
			r.weapon.rotation.x = U.seq(k, [[0.0, 2.25], [0.45, 1.45], [0.6, 1.5], [1.0, 2.25]])
		"bash":  # shield bash
			r.arm_l.rotation.x = U.seq(k, [[0.0, -0.4], [0.3, -0.8], [0.5, -1.7], [0.75, -1.3], [1.0, -0.35]])
			r.torso.rotation.y = U.seq(k, [[0.0, 0.0], [0.3, -0.4], [0.5, 0.3], [1.0, 0.0]])
		"leap":  # jump slam
			r.arm_r.rotation.x = U.seq(k, [[0.0, -0.4], [0.35, -3.0], [0.72, -3.0], [0.85, 0.55], [1.0, -0.25]])
			r.leg_l.rotation.x = U.seq(k, [[0.0, 0.0], [0.4, -0.9], [0.85, 0.0], [1.0, 0.0]])
			r.leg_r.rotation.x = U.seq(k, [[0.0, 0.0], [0.4, -0.5], [0.85, 0.0], [1.0, 0.0]])
			r.weapon.rotation.x = U.seq(k, [[0.0, 2.25], [0.35, 3.0], [0.85, 1.5], [1.0, 2.25]])
