class_name CaveWorld
extends Node3D
## Level geometry, walkability and scripted machinery (fog gate, portcullis,
## lift, great doors, vista). Layout numbers are a 1:1 port of the JS World;
## rendering is upgraded to Godot's renderer: real shadows, volumetric fog,
## GPU particles, bloom, SSAO and SSR water.

var interactables: Array = []   # {pos, radius, label, action, enabled}
var blockers: Array = []        # {min_x, max_x, min_z, max_z, id}
var torches: Array = []
var graces: Array = []
var t := 0.0
var lift_y := 0.0
var lift_state := "down"        # down | rising | up
var door_state := "closed"      # closed | opening | open
var _door_t := 0.0

var zones: Array = []
var lift_zone: Dictionary

var clouds: Array = []
var _shadow_timer := 0.0

var fog_gate: MeshInstance3D
var fog_glow: MeshInstance3D
var _fog_gate_mat: StandardMaterial3D
var _fog_glow_mat: StandardMaterial3D
var portcullis: Node3D
var portcullis_open := false
var lift: Node3D
var lever_arm: MeshInstance3D
var door_l: Node3D
var door_r: Node3D
var dust: GPUParticles3D


static func _rz(min_x: float, max_x: float, min_z: float, max_z: float, y := 0.0) -> Dictionary:
	return { kind = "r", min_x = min_x, max_x = max_x, min_z = min_z, max_z = max_z, y = y }


static func _cz(x: float, z: float, r: float, y := 0.0) -> Dictionary:
	return { kind = "c", x = x, z = z, r = r, y = y }


func _init() -> void:
	# Walkable zones: union of rects/circles, each with a floor height.
	zones = [
		_cz(0, 0, 6),                        # start chamber
		_rz(-1.6, 1.6, -25, -4.5),           # corridor A
		_rz(-7, 7, -37, -24),                # room B (undead)
		_rz(-2, 2, -53.5, -36),              # corridor B
		_cz(0, -60.5, 8),                    # room C (Stormveil soldiers)
		_rz(-1.8, 1.8, -83.5, -66),          # corridor C (grace + fog gate)
		_cz(0, -96, 13),                     # boss arena
		_rz(-1.6, 1.6, -112, -106),          # gate passage
		_rz(-3, 3, -118.5, -108),            # lift chamber
		_rz(-3, 3, -132, -116.6, 14),        # upper hall
		_rz(-8.5, 8.5, -147, -130.5, 14),    # vista platform
	]
	lift_zone = _rz(-2.2, 2.2, -117.4, -112.6, 0)  # floor height is dynamic


func _ready() -> void:
	_build()


# ---- walkability ---------------------------------------------------------
func zone_contains(z: Dictionary, x: float, zz: float, margin: float) -> bool:
	if z.kind == "r":
		return x > z.min_x + margin and x < z.max_x - margin and zz > z.min_z + margin and zz < z.max_z - margin
	var dx: float = x - z.x
	var dz: float = zz - z.z
	return dx * dx + dz * dz < (z.r - margin) * (z.r - margin)


## returns floor height at (x,z) near ref_y, or null if not walkable
func floor_at(x: float, z: float, ref_y: float, margin := 0.35, ignore_blockers := false) -> Variant:
	if not ignore_blockers:
		for b in blockers:
			if x > b.min_x and x < b.max_x and z > b.min_z and z < b.max_z:
				return null
	if zone_contains(lift_zone, x, z, margin):
		if absf(lift_y - ref_y) < 2.5:
			return lift_y
	for zo in zones:
		if absf(zo.y - ref_y) > 2.5:
			continue
		if zone_contains(zo, x, z, margin):
			return zo.y
	return null


## axis-separated slide movement; mutates the node's position, returns floor y
func try_move(c: Node3D, dx: float, dz: float, ref_y: float, margin := 0.35) -> float:
	var fy = floor_at(c.position.x + dx, c.position.z, ref_y, margin)
	if fy != null:
		c.position.x += dx
	var fy2 = floor_at(c.position.x, c.position.z + dz, ref_y, margin)
	if fy2 != null:
		c.position.z += dz
		fy = fy2
	if fy == null:
		fy = floor_at(c.position.x, c.position.z, ref_y, margin)
		if fy == null:
			fy = ref_y
	return float(fy)


func add_blocker(id: String, min_x: float, max_x: float, min_z: float, max_z: float) -> void:
	blockers.append({ id = id, min_x = min_x, max_x = max_x, min_z = min_z, max_z = max_z })


func remove_blocker(id: String) -> void:
	blockers = blockers.filter(func(b): return b.id != id)


func has_blocker(id: String) -> bool:
	for b in blockers:
		if b.id == id:
			return true
	return false


func add_interactable(opt: Dictionary) -> Dictionary:
	var it := { enabled = true, radius = 2.0 }
	it.merge(opt, true)
	interactables.append(it)
	return it


# ---- shared material helpers ---------------------------------------------
static func _std(color: int, rough := 1.0, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = U.hexc(color)
	m.roughness = rough
	m.metallic = metal
	return m


static func _unshaded(color: int) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = U.hexc(color)
	return m


func _box_at(x: float, y: float, z: float, w: float, h: float, d: float, mat: Material) -> MeshInstance3D:
	var b := BoxMesh.new()
	b.size = Vector3(w, h, d)
	var n := MeshInstance3D.new()
	n.mesh = b
	n.material_override = mat
	n.position = Vector3(x, y, z)
	add_child(n)
	return n


func _mesh_at(mesh: Mesh, mat: Material, pos: Vector3, parent: Node3D = null) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	n.mesh = mesh
	n.material_override = mat
	n.position = pos
	(parent if parent != null else self).add_child(n)
	return n


# ---- construction ---------------------------------------------------------
func _build() -> void:
	_build_environment()
	_build_cave_shell()
	_build_dressing()
	_build_fog_gate()
	_build_portcullis()
	_build_lift()
	_build_upper_hall()
	_build_vista()
	_build_dust()
	# moving geometry must not be baked into the SDFGI field
	for moving in [portcullis, lift, door_l, door_r]:
		_set_dynamic_gi(moving)


static func _set_dynamic_gi(root: Node) -> void:
	var stack: Array = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is MeshInstance3D:
			n.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC


## The big visual upgrade: tonemapping, bloom, SSAO, SSR and volumetric fog.
func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = U.hexc(0x05060a)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = U.hexc(0x5a637e)
	# with SDFGI bounce carrying the fill light, flat ambient can drop
	env.ambient_light_energy = 0.8
	env.sdfgi_enabled = true
	env.sdfgi_read_sky_light = false
	env.sdfgi_bounce_feedback = 0.5
	env.sdfgi_energy = 2.2
	env.sdfgi_cascades = 4
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.15
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.05
	env.adjustment_saturation = 1.12
	env.glow_enabled = true
	env.glow_intensity = 0.9
	env.glow_bloom = 0.08
	env.ssao_enabled = true
	env.ssao_intensity = 2.0
	env.ssr_enabled = true
	env.ssr_max_steps = 56
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.012
	env.volumetric_fog_albedo = Color(0.62, 0.66, 0.74)
	env.volumetric_fog_anisotropy = 0.55
	env.volumetric_fog_length = 72.0
	env.fog_enabled = true
	env.fog_light_color = U.hexc(0x424a63)
	env.fog_density = 0.0004
	env.fog_sky_affect = 0.0
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)


func _flame_particles(size := 1.0) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = 14
	p.lifetime = 0.55
	p.randomness = 0.4
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3.UP
	pm.spread = 10.0
	pm.initial_velocity_min = 0.6
	pm.initial_velocity_max = 1.1
	pm.gravity = Vector3.ZERO
	pm.scale_min = 0.45
	pm.scale_max = 0.9
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.05
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.35, 1.0])
	ramp.colors = PackedColorArray([Color(1.0, 0.88, 0.5, 1.0), Color(1.0, 0.45, 0.1, 0.85), Color(0.35, 0.05, 0.0, 0.0)])
	var ramp_tex := GradientTexture1D.new()
	ramp_tex.gradient = ramp
	pm.color_ramp = ramp_tex
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.24, 0.24) * size
	var m := U.glow_mat(U.radial_tex(Color(1, 1, 1, 1), Color(1, 1, 1, 0)))
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	q.material = m
	p.draw_pass_1 = q
	return p


func _torch(x: float, y: float, z: float, intensity := 15.0) -> void:
	var g := Node3D.new()
	var stick := CylinderMesh.new()
	stick.top_radius = 0.035
	stick.bottom_radius = 0.05
	stick.height = 0.7
	stick.radial_segments = 6
	_mesh_at(stick, _std(0x3a2c1c), Vector3(0, -0.3, 0), g)

	var flame := _flame_particles()
	flame.position.y = 0.18
	g.add_child(flame)
	var glow := U.glow_quad(Color8(255, 210, 120, 255), Color8(255, 80, 10, 0), Vector2(0.7, 1.0))
	glow.position.y = 0.25
	g.add_child(glow)

	var energy := intensity * 0.34
	var light := OmniLight3D.new()
	light.light_color = U.hexc(0xff9540)
	light.light_energy = energy
	light.omni_range = 16.0
	light.omni_attenuation = 1.5
	light.shadow_enabled = false  # the shadow budget enables the nearest few
	light.position.y = 0.35
	g.add_child(light)

	g.position = Vector3(x, y, z)
	add_child(g)
	torches.append({ light = light, glow = glow, base = energy, seed = TAU * U.hash2(x, z) })


func _build_cave_shell() -> void:
	# rasterize ground-floor zones into a grid, walls = blocked cells touching walkable
	var x0 := -28
	var x1 := 28
	var z0 := -124
	var z1 := 8
	var w := x1 - x0
	var d := z1 - z0
	var walk := PackedByteArray()
	walk.resize(w * d)
	for j in d:
		for i in w:
			var x := x0 + i + 0.5
			var z := z0 + j + 0.5
			for zo in zones:
				if zo.y != 0.0:
					continue
				if zone_contains(zo, x, z, -0.45):
					walk[j * w + i] = 1
					break
			if zone_contains(lift_zone, x, z, -0.45):
				walk[j * w + i] = 1
	var wall_cells: Array = []
	for j in d:
		for i in w:
			if walk[j * w + i] == 1:
				continue
			var nb := false
			for oj in range(-1, 2):
				for oi in range(-1, 2):
					if oi == 0 and oj == 0:
						continue
					var ni := i + oi
					var nj := j + oj
					if ni >= 0 and ni < w and nj >= 0 and nj < d and walk[nj * w + ni] == 1:
						nb = true
			if nb:
				wall_cells.append(Vector2(x0 + i + 0.5, z0 + j + 0.5))

	# noise-displaced rock pillars instead of boxes; 3 mesh variants shared
	# across MultiMeshes keep this at 3 draw calls
	var rock_mat := _std(0x595048, 1.0, 0.0)
	rock_mat.vertex_color_use_as_albedo = true
	var variant_cells: Array = [[], [], []]
	for cell in wall_cells:
		variant_cells[int(U.hash2(cell.x * 5, cell.y * 11) * 3.0) % 3].append(cell)
	for v in 3:
		var cells: Array = variant_cells[v]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = _rock_pillar_mesh(v * 17.3 + 3.1)
		mm.instance_count = cells.size()
		for k in cells.size():
			var x: float = cells[k].x
			var z: float = cells[k].y
			var h := 6.4 + U.hash2(x * 3, z * 7) * 1.6
			var r := U.hash2(x * 13, z * 5)
			var basis := Basis.from_euler(Vector3(0, r * TAU, 0)) * Basis.from_scale(Vector3(1.5 + r * 0.4, h, 1.5 + U.hash2(x, z * 3) * 0.4))
			var origin := Vector3(x + (r - 0.5) * 0.3, h / 2 - 0.4, z + (U.hash2(x * 7, z) - 0.5) * 0.3)
			mm.set_instance_transform(k, Transform3D(basis, origin))
			var tint := 0.75 + U.hash2(x * 31, z * 17) * 0.45
			mm.set_instance_color(k, Color(0.36 * tint, 0.32 * tint, 0.285 * tint))
		var walls := MultiMeshInstance3D.new()
		walls.multimesh = mm
		walls.material_override = rock_mat
		add_child(walls)

	# stalactites hanging over the walkable space
	var stal_mesh := _stalactite_mesh()
	var stal_xf: Array = []
	for j in d:
		for i in w:
			if walk[j * w + i] == 0:
				continue
			var sx := x0 + i + 0.5
			var sz := z0 + j + 0.5
			if U.hash2(sx * 3.7, sz * 9.1) > 0.94:
				var sc := 0.6 + U.hash2(sx, sz * 5) * 0.9
				stal_xf.append(Transform3D(
					Basis.from_euler(Vector3((U.hash2(sx, sz) - 0.5) * 0.12, U.hash2(sz, sx) * TAU, (U.hash2(sx * 7, sz) - 0.5) * 0.12)) * Basis.from_scale(Vector3(sc * 0.8, sc, sc * 0.8)),
					Vector3(sx + U.hash2(sx * 2, sz) - 0.5, 6.15, sz + U.hash2(sx, sz * 2) - 0.5)))
	# a few large ones over the boss arena
	for big in [[-4.5, -90.0, 2.6], [5.0, -101.0, 3.2], [-7.0, -99.0, 2.2]]:
		stal_xf.append(Transform3D(
			Basis.from_scale(Vector3(big[2] * 0.55, big[2], big[2] * 0.55)),
			Vector3(big[0], 6.15, big[1])))
	var smm := MultiMesh.new()
	smm.transform_format = MultiMesh.TRANSFORM_3D
	smm.mesh = stal_mesh
	smm.instance_count = stal_xf.size()
	for k in stal_xf.size():
		smm.set_instance_transform(k, stal_xf[k])
	var stals := MultiMeshInstance3D.new()
	stals.multimesh = smm
	stals.material_override = _std(0x534b44, 1.0, 0.0)
	add_child(stals)

	# floor — procedural noise albedo + normal map (upgrade over the canvas speckle)
	var fnoise := FastNoiseLite.new()
	fnoise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	fnoise.frequency = 0.06
	fnoise.fractal_octaves = 5
	var ftex := NoiseTexture2D.new()
	ftex.noise = fnoise
	ftex.seamless = true
	var framp := Gradient.new()
	framp.offsets = PackedFloat32Array([0.0, 1.0])
	framp.colors = PackedColorArray([U.hexc(0x1d1a17), U.hexc(0x3b3630)])
	ftex.color_ramp = framp
	var fnorm := NoiseTexture2D.new()
	fnorm.noise = fnoise
	fnorm.seamless = true
	fnorm.as_normal_map = true
	fnorm.bump_strength = 4.0
	var floor_mat := StandardMaterial3D.new()
	floor_mat.albedo_texture = ftex
	floor_mat.albedo_color = U.hexc(0xbcb4a8)
	floor_mat.roughness = 0.96
	floor_mat.normal_enabled = true
	floor_mat.normal_texture = fnorm
	floor_mat.uv1_scale = Vector3(20, 44, 1)
	var floor_mesh := PlaneMesh.new()
	floor_mesh.size = Vector2(64, 140)
	_mesh_at(floor_mesh, floor_mat, Vector3(0, 0, -58))

	# ceiling with a hole above the lift shaft (four slabs around the opening)
	var ceil_mat := _std(0x2e2a26)
	_box_at(-16.35, 6.2, -58, 27.3, 0.4, 136, ceil_mat)            # x[-30,-2.7]
	_box_at(16.35, 6.2, -58, 27.3, 0.4, 136, ceil_mat)             # x[2.7,30]
	_box_at(0, 6.2, -51, 5.4, 0.4, 122, ceil_mat)                  # z[-112,10]
	_box_at(0, 6.2, -122, 5.4, 0.4, 8, ceil_mat)                   # z[-126,-118]

	# torches along the path
	_torch(3.2, 2.6, 2.8)
	_torch(-1.45, 2.4, -14)
	_torch(1.45, 2.4, -22)
	_torch(-6.4, 2.6, -28)
	_torch(6.4, 2.6, -33)
	_torch(1.85, 2.4, -45)
	_torch(-7.2, 2.6, -58)
	_torch(7.2, 2.6, -63)
	_torch(-1.65, 2.4, -73)
	_torch(9.5, 3.0, -88, 22)
	_torch(-9.5, 3.0, -88, 22)
	_torch(0, 3.2, -107.5, 22)
	_torch(2.6, 2.6, -114)

	# light shaft in the start chamber (the hole you fell through) — the
	# spotlight's volumetric fog contribution draws the beam itself
	var disc := CylinderMesh.new()
	disc.top_radius = 1.4
	disc.bottom_radius = 1.4
	disc.height = 0.02
	disc.radial_segments = 16
	_mesh_at(disc, _unshaded(0xcfe2f2), Vector3(0, 5.95, 1.5))
	var spot := SpotLight3D.new()
	spot.light_color = U.hexc(0xbdd4ec)
	spot.light_energy = 60.0
	spot.spot_range = 30.0
	spot.spot_angle = 26.0
	spot.spot_angle_attenuation = 1.4
	spot.shadow_enabled = true
	spot.light_volumetric_fog_energy = 0.08
	spot.position = Vector3(0, 6, 1.5)
	spot.rotation.x = -PI / 2
	add_child(spot)


## organic rock column: a cylinder grid displaced by FBM, smooth normals.
## Spans y [-0.5, 0.5] so the old box transforms (scale.y = height) still work.
static func _rock_pillar_mesh(seed_: float) -> ArrayMesh:
	var segs := 10
	var rows := 6
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in rows + 1:
		var y := -0.5 + float(j) / rows
		for i in segs:
			var a := TAU * i / segs
			var r := 0.5 + (U.fbm(cos(a) * 1.7 + seed_, y * 2.1 + sin(a) * 1.7 + seed_ * 0.7) - 0.5) * 0.36
			st.add_vertex(Vector3(cos(a) * r, y, sin(a) * r))
	# top dome center
	st.add_vertex(Vector3(0, 0.56, 0))
	var top := (rows + 1) * segs
	for j in rows:
		for i in segs:
			var a0 := j * segs + i
			var a1 := j * segs + (i + 1) % segs
			var b0 := (j + 1) * segs + i
			var b1 := (j + 1) * segs + (i + 1) % segs
			st.add_index(a0)
			st.add_index(b0)
			st.add_index(a1)
			st.add_index(a1)
			st.add_index(b0)
			st.add_index(b1)
	for i in segs:
		st.add_index(rows * segs + i)
		st.add_index(top)
		st.add_index(rows * segs + (i + 1) % segs)
	st.generate_normals()
	return st.commit()


## hanging spike, tip down; origin at the ceiling attachment point
static func _stalactite_mesh() -> ArrayMesh:
	var segs := 7
	var rows := 4
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in rows + 1:
		var k := float(j) / rows           # 0 at ceiling, 1 near tip
		var y := -1.5 * k
		var base_r := 0.22 * (1.0 - k * 0.92)
		for i in segs:
			var a := TAU * i / segs
			var r := base_r * (1.0 + (U.hash2(i * 3.1, j * 7.7) - 0.5) * 0.5)
			st.add_vertex(Vector3(cos(a) * r, y, sin(a) * r))
	st.add_vertex(Vector3(0, -1.62, 0))   # tip
	var tip := (rows + 1) * segs
	for j in rows:
		for i in segs:
			var a0 := j * segs + i
			var a1 := j * segs + (i + 1) % segs
			var b0 := (j + 1) * segs + i
			var b1 := (j + 1) * segs + (i + 1) % segs
			st.add_index(a0)
			st.add_index(b0)
			st.add_index(a1)
			st.add_index(a1)
			st.add_index(b0)
			st.add_index(b1)
	for i in segs:
		st.add_index(rows * segs + i)
		st.add_index(tip)
		st.add_index(rows * segs + (i + 1) % segs)
	st.generate_normals()
	return st.commit()


func _build_dressing() -> void:
	var stone_mat := _std(0x4e4a44)
	var old_wood := _std(0x33271a)

	# scattered coffins / rubble
	for cf in [[-3.4, 2.4, 0.7, 0.12], [4.0, -0.8, -0.4, 0.0], [-5.2, -29.5, 1.2, 0.2], [5.6, -26.5, 0.2, 0.0], [-5.8, -62.5, 2.2, 0.15]]:
		var cb := BoxMesh.new()
		cb.size = Vector3(0.7, 0.5, 2.0)
		var c := _mesh_at(cb, old_wood, Vector3(cf[0], 0.22, cf[1]))
		c.rotation = Vector3(cf[3], cf[2], 0)

	for rb in [[2.8, -8.0, 0.4], [-4.8, -25.5, 0.55], [5.9, -31.0, 0.4], [-1.5, -50.0, 0.32], [6.4, -57.5, 0.5], [-6.6, -64.0, 0.45], [9.8, -92.0, 0.7], [-9.4, -100.0, 0.8], [7.5, -103.5, 0.6]]:
		var s: float = rb[2]
		var rm := SphereMesh.new()
		rm.radius = s
		rm.height = s * 2
		rm.radial_segments = 7
		rm.rings = 4
		var r := _mesh_at(rm, stone_mat, Vector3(rb[0], s * 0.5, rb[1]))
		r.rotation = Vector3(U.hash2(rb[0], rb[1]) * 3, U.hash2(rb[1], rb[0]) * 3, 0)

	# cool light falling over the arena from a crevice above
	var arena_spot := SpotLight3D.new()
	arena_spot.light_color = U.hexc(0xa8c0dc)
	arena_spot.light_energy = 200.0
	arena_spot.spot_range = 34.0
	arena_spot.spot_angle = 60.0
	arena_spot.spot_angle_attenuation = 1.2
	arena_spot.shadow_enabled = true
	arena_spot.light_volumetric_fog_energy = 0.025
	arena_spot.position = Vector3(0, 7.5, -96)
	arena_spot.rotation.x = -PI / 2
	add_child(arena_spot)
	# faint haze over the arena so the crevice light reads as a beam
	var fv := FogVolume.new()
	fv.size = Vector3(26, 8, 26)
	var fm := FogMaterial.new()
	fm.density = 0.03
	fm.albedo = Color(0.66, 0.72, 0.82)
	fv.material = fm
	fv.position = Vector3(0, 4, -96)
	add_child(fv)

	# shallow water in the boss arena (SSR picks up the torch light)
	var water_mesh := CylinderMesh.new()
	water_mesh.top_radius = 12.2
	water_mesh.bottom_radius = 12.2
	water_mesh.height = 0.02
	water_mesh.radial_segments = 40
	var water_mat := StandardMaterial3D.new()
	water_mat.albedo_color = U.hexc(0x0a1016)
	water_mat.roughness = 0.12
	water_mat.metallic = 0.7
	_mesh_at(water_mesh, water_mat, Vector3(0, 0.03, -96))

	# puddles along the path — SSR catches the torch light
	var puddle_mat := StandardMaterial3D.new()
	puddle_mat.albedo_color = U.hexc(0x0c1014)
	puddle_mat.roughness = 0.07
	puddle_mat.metallic = 0.5
	for pd in [[1.2, -10.0, 1.1], [-1.5, -27.0, 1.4], [2.2, -44.0, 0.9], [-3.0, -57.0, 1.5], [0.8, -70.0, 1.0]]:
		var pud := CylinderMesh.new()
		pud.top_radius = pd[2]
		pud.bottom_radius = pd[2]
		pud.height = 0.012
		pud.radial_segments = 14
		var pn := _mesh_at(pud, puddle_mat, Vector3(pd[0], 0.016, pd[1]))
		pn.scale = Vector3(1, 1, 0.55 + U.hash2(pd[0], pd[1]) * 0.4)
		pn.rotation.y = U.hash2(pd[1], pd[0]) * TAU

	# water dripping from the ceiling (matches the ambient drip sounds)
	for dp in [[1.0, -12.0], [-4.0, -30.0], [1.5, -48.0], [-5.0, -61.0]]:
		var drip := GPUParticles3D.new()
		drip.amount = 3
		drip.lifetime = 1.05
		drip.randomness = 0.9
		var dpm := ParticleProcessMaterial.new()
		dpm.direction = Vector3.DOWN
		dpm.spread = 0.0
		dpm.initial_velocity_min = 0.2
		dpm.initial_velocity_max = 0.4
		dpm.gravity = Vector3(0, -9.8, 0)
		dpm.color = Color(0.7, 0.8, 0.95, 0.6)
		drip.process_material = dpm
		var dq := QuadMesh.new()
		dq.size = Vector2(0.035, 0.035)
		var dm := U.glow_mat(U.radial_tex(Color(1, 1, 1, 1), Color(1, 1, 1, 0)))
		dm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		dm.vertex_color_use_as_albedo = true
		dq.material = dm
		drip.draw_pass_1 = dq
		drip.position = Vector3(dp[0], 5.7, dp[1])
		add_child(drip)

	# broken pillars ringing the arena
	for i in 7:
		var a := (i / 7.0) * TAU + 0.3
		var pr := 11.6
		var h := 1.5 + U.hash2(i, 7) * 3.4
		var pm := CylinderMesh.new()
		pm.top_radius = 0.55
		pm.bottom_radius = 0.65
		pm.height = h
		pm.radial_segments = 8
		var pil := _mesh_at(pm, stone_mat, Vector3(sin(a) * pr, h / 2, -96 + cos(a) * pr))
		pil.rotation.z = (U.hash2(i, 3) - 0.5) * 0.14


func make_grace(x: float, z: float, name_: String) -> Dictionary:
	var g := Node3D.new()
	var spr := U.glow_quad(Color8(255, 233, 170, 255), Color8(214, 160, 60, 0), Vector2(1.5, 1.5))
	spr.position.y = 0.75
	g.add_child(spr)
	var core := U.glow_quad(Color8(255, 255, 235, 255), Color8(255, 220, 130, 0), Vector2(0.5, 0.5))
	core.position.y = 0.75
	g.add_child(core)

	# rising golden motes
	var p := GPUParticles3D.new()
	p.amount = 20
	p.lifetime = 2.4
	p.preprocess = 2.4
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3.UP
	pm.spread = 20.0
	pm.initial_velocity_min = 0.25
	pm.initial_velocity_max = 0.6
	pm.gravity = Vector3.ZERO
	pm.scale_min = 0.3
	pm.scale_max = 0.7
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.35
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.6, 1.0])
	ramp.colors = PackedColorArray([Color(1.0, 0.92, 0.6, 1.0), Color(1.0, 0.82, 0.4, 0.7), Color(1.0, 0.7, 0.3, 0.0)])
	var ramp_tex := GradientTexture1D.new()
	ramp_tex.gradient = ramp
	pm.color_ramp = ramp_tex
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.07, 0.07)
	var qm := U.glow_mat(U.radial_tex(Color(1, 1, 1, 1), Color(1, 1, 1, 0)))
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	qm.vertex_color_use_as_albedo = true
	q.material = qm
	p.draw_pass_1 = q
	p.position.y = 0.5
	g.add_child(p)

	var light := OmniLight3D.new()
	light.light_color = U.hexc(0xf2cd7a)
	light.light_energy = 1.5
	light.omni_range = 11.0
	light.omni_attenuation = 1.8
	light.position.y = 1
	g.add_child(light)
	g.position = Vector3(x, 0, z)
	add_child(g)
	var grace := { group = g, spr = spr, core = core, name = name_, pos = Vector3(x, 0, z), discovered = false }
	graces.append(grace)
	return grace


func make_message(x: float, z: float) -> Node3D:
	var g := Node3D.new()
	var stone := CylinderMesh.new()
	stone.top_radius = 0.34
	stone.bottom_radius = 0.4
	stone.height = 0.07
	stone.radial_segments = 10
	_mesh_at(stone, _std(0x3b2a30, 0.9), Vector3(0, 0.035, 0), g)
	var glow := U.glow_quad(Color8(255, 120, 60, 130), Color8(180, 40, 30, 0), Vector2(0.62, 0.62))
	glow.position.y = 0.22
	g.add_child(glow)
	g.position = Vector3(x, 0, z)
	add_child(g)
	return g


func _build_fog_gate() -> void:
	var geo := QuadMesh.new()
	geo.size = Vector2(3.8, 5.0)
	_fog_gate_mat = StandardMaterial3D.new()
	_fog_gate_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_fog_gate_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_fog_gate_mat.albedo_color = Color(U.hexc(0xd8c894), 0.2)
	_fog_gate_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	fog_gate = _mesh_at(geo, _fog_gate_mat, Vector3(0, 2.2, -80))

	_fog_glow_mat = StandardMaterial3D.new()
	_fog_glow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_fog_glow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_fog_glow_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_fog_glow_mat.albedo_color = Color(U.hexc(0xf5e6b0), 0.12)
	_fog_glow_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var geo2 := QuadMesh.new()
	geo2.size = Vector2(3.8, 5.0)
	fog_glow = _mesh_at(geo2, _fog_glow_mat, Vector3(0, 2.2, -80.04))

	add_blocker("fog", -2.2, 2.2, -80.45, -79.55)


func _build_portcullis() -> void:
	portcullis = Node3D.new()
	var mat := _std(0x2c2c30, 0.5, 0.7)
	for i in range(-3, 4):
		var bar := CylinderMesh.new()
		bar.top_radius = 0.055
		bar.bottom_radius = 0.055
		bar.height = 5.2
		bar.radial_segments = 6
		_mesh_at(bar, mat, Vector3(i * 0.48, 2.6, 0), portcullis)
	for y in [0.9, 2.6, 4.3]:
		var hb := BoxMesh.new()
		hb.size = Vector3(3.4, 0.12, 0.12)
		_mesh_at(hb, mat, Vector3(0, y, 0), portcullis)
	portcullis.position = Vector3(0, 0, -109.4)
	add_child(portcullis)
	portcullis_open = false
	add_blocker("portcullis", -2.2, 2.2, -109.9, -108.9)


func _build_lift() -> void:
	var mat := _std(0x4a4540, 0.8, 0.3)
	var trim := _std(0x7a6a45, 0.5, 0.6)
	lift = Node3D.new()
	var plate := BoxMesh.new()
	plate.size = Vector3(4.4, 0.3, 4.8)
	_mesh_at(plate, mat, Vector3(0, -0.15, 0), lift)
	for pp in [[-2.0, -2.2], [2.0, -2.2], [-2.0, 2.2], [2.0, 2.2]]:
		var post := CylinderMesh.new()
		post.top_radius = 0.08
		post.bottom_radius = 0.08
		post.height = 1.1
		post.radial_segments = 6
		_mesh_at(post, trim, Vector3(pp[0], 0.55, pp[1]), lift)
	# center lever
	var lever := Node3D.new()
	var base := CylinderMesh.new()
	base.top_radius = 0.18
	base.bottom_radius = 0.24
	base.height = 0.5
	base.radial_segments = 8
	_mesh_at(base, mat, Vector3(0, 0.25, 0), lever)
	var arm := CylinderMesh.new()
	arm.top_radius = 0.035
	arm.bottom_radius = 0.035
	arm.height = 0.8
	arm.radial_segments = 6
	lever_arm = _mesh_at(arm, trim, Vector3(0, 0.8, 0), lever)
	lever_arm.rotation.z = 0.4
	lever.position = Vector3(0, 0, -1.6)
	lift.add_child(lever)

	lift.position = Vector3(0, 0, -115)
	add_child(lift)

	# shaft walls (cave walls cover y<6; these cover the ride above)
	var shaft_mat := _std(0x3c3835)
	_box_at(-3.1, 9.75, -115, 1, 19.5, 6.4, shaft_mat)   # left side
	_box_at(3.1, 9.75, -115, 1, 19.5, 6.4, shaft_mat)    # right side
	_box_at(0, 12.75, -112.1, 5.4, 13.5, 1, shaft_mat)   # chamber side: open y0-6 (entrance), sealed above
	_box_at(0, 7, -117.9, 5.4, 14, 1, shaft_mat)         # hall side: sealed y0-14, open above (exit into hall)


func _build_upper_hall() -> void:
	var stone := _std(0x57524c, 0.95)
	var dark := _std(0x37332f)
	var gold := _std(0x8a7448, 0.4, 0.7)

	# hall floor / walls / ceiling (floor at y=14)
	_box_at(0, 13.7, -125, 8.2, 0.6, 15.2, stone)          # floor slab z[-132.6,-117.4]
	_box_at(-3.6, 16.75, -124.3, 1.2, 6.5, 16.6, dark)
	_box_at(3.6, 16.75, -124.3, 1.2, 6.5, 16.6, dark)
	_box_at(0, 20.3, -124.3, 8.4, 1.2, 16.6, dark)         # ceiling

	# door wall at z=-131 with a 5-wide, 5.5-high opening
	_box_at(-4.05, 17, -131.2, 3.2, 7.2, 1.4, dark)
	_box_at(4.05, 17, -131.2, 3.2, 7.2, 1.4, dark)
	_box_at(0, 20.0, -131.2, 5.0, 1.4, 1.4, dark)          # lintel above opening

	# ornate door frame
	_box_at(-2.55, 16.7, -131.2, 0.25, 5.6, 1.5, gold)
	_box_at(2.55, 16.7, -131.2, 0.25, 5.6, 1.5, gold)
	_box_at(0, 19.45, -131.2, 5.3, 0.25, 1.5, gold)

	# the great doors — hinged panels
	var door_mat := _std(0x4a3b28, 0.7, 0.25)
	door_l = _make_door(-1.0, door_mat, gold)
	door_r = _make_door(1.0, door_mat, gold)
	add_blocker("doors", -3.2, 3.2, -131.7, -130.5)

	# torches in the hall
	_torch(-2.9, 16.6, -121)
	_torch(2.9, 16.6, -126)

	# ---- vista platform (outside the doors) ----
	_box_at(0, 13.5, -139, 19, 1.1, 18, stone)             # platform slab
	_box_at(0, 5, -139.5, 17, 17, 15, dark)                # cliff mass below
	# broken columns on the platform edges
	for cc in [[-7.5, -132.5, 2.6], [7.5, -132.5, 3.4], [-7.6, -145.0, 1.8], [7.6, -145.5, 2.2]]:
		var h: float = cc[2]
		var cm := CylinderMesh.new()
		cm.top_radius = 0.5
		cm.bottom_radius = 0.6
		cm.height = h
		cm.radial_segments = 8
		_mesh_at(cm, stone, Vector3(cc[0], 14 + h / 2, cc[1]))

	# warm "sunlight" spot that only covers the platform area
	var sun := SpotLight3D.new()
	sun.light_color = U.hexc(0xffe3b2)
	sun.light_energy = 110.0
	sun.spot_range = 130.0
	sun.spot_angle = 41.0
	sun.spot_angle_attenuation = 1.3
	sun.shadow_enabled = true
	sun.shadow_bias = 0.15
	sun.shadow_normal_bias = 3.0
	sun.light_volumetric_fog_energy = 0.02  # faint warm haze on the platform
	sun.position = Vector3(12, 48, -112)
	add_child(sun)
	sun.look_at(Vector3(0, 14, -140), Vector3.UP)


func _make_door(side: float, door_mat: Material, gold: Material) -> Node3D:
	var pivot := Node3D.new()
	pivot.position = Vector3(side * 2.5, 14, -131)
	var panel := BoxMesh.new()
	panel.size = Vector3(2.5, 5.4, 0.22)
	_mesh_at(panel, door_mat, Vector3(-side * 1.25, 2.7, 0), pivot)
	for yy in [1.2, 2.7, 4.2]:
		var band := BoxMesh.new()
		band.size = Vector3(2.4, 0.16, 0.26)
		_mesh_at(band, gold, Vector3(-side * 1.25, yy, 0), pivot)
	add_child(pivot)
	return pivot


func _build_vista() -> void:
	# sky dome (vertex-colored gradient, seen through the great doors)
	var sm := SphereMesh.new()
	sm.radius = 1450
	sm.height = 2900
	sm.radial_segments = 24
	sm.rings = 16
	var arrays := sm.get_mesh_arrays()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var cols := PackedColorArray()
	cols.resize(verts.size())
	var top := U.hexc(0x3a5b94)
	var mid := U.hexc(0x9db4d2)
	var hor := U.hexc(0xddb877)
	for i in verts.size():
		var y := verts[i].y / 1450.0
		if y > 0.25:
			cols[i] = mid.lerp(top, minf(1.0, (y - 0.25) / 0.6))
		else:
			cols[i] = hor.lerp(mid, maxf(0.0, (y + 0.12) / 0.37))
	arrays[Mesh.ARRAY_COLOR] = cols
	var sky_mesh := ArrayMesh.new()
	sky_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var sky_mat := StandardMaterial3D.new()
	sky_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sky_mat.vertex_color_use_as_albedo = true
	sky_mat.cull_mode = BaseMaterial3D.CULL_FRONT
	_mesh_at(sky_mesh, sky_mat, Vector3(0, 0, -300))

	# sun glow
	var sun_spr := U.glow_quad(Color8(255, 250, 225, 255), Color8(255, 200, 110, 0), Vector2(260, 260))
	sun_spr.position = Vector3(480, 260, -1150)
	add_child(sun_spr)

	# terrain (vertex-colored, light baked into colors like the original)
	var sx := 110
	var sz := 80
	var tw := 1700.0
	var td := 1150.0
	var grass := U.hexc(0x70803d)
	var tgold := U.hexc(0xa6924c)
	var rock := U.hexc(0x6e675c)
	var dirt := U.hexc(0x57543a)
	var sun_dir := Vector3(0.5, 0.75, 0.45).normalized()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in range(sz + 1):
		for i in range(sx + 1):
			var x := -tw / 2 + tw * i / sx
			var z := -td / 2 + td * j / sz - 690.0  # world z [-1265,-115]
			var h := _vista_height(x, z)
			var e := 6.0
			var hx := _vista_height(x + e, z) - _vista_height(x - e, z)
			var hz := _vista_height(x, z + e) - _vista_height(x, z - e)
			var n := Vector3(-hx / (2 * e), 1, -hz / (2 * e)).normalized()
			var light := maxf(0.25, n.dot(sun_dir)) * 1.15
			var slope := 1.0 - n.y
			var mix := U.vnoise(x * 0.03, z * 0.03)
			var cv := grass.lerp(tgold, mix * 0.9)
			if slope > 0.18:
				cv = cv.lerp(rock, minf(1.0, (slope - 0.18) * 4))
			if h < -2:
				cv = cv.lerp(dirt, 0.5)
			cv = Color(cv.r * light, cv.g * light, cv.b * light)
			st.set_color(cv)
			st.add_vertex(Vector3(x, h, z))
	for j in sz:
		for i in sx:
			var a := j * (sx + 1) + i
			var b := a + 1
			var c := a + (sx + 1)
			var d := c + 1
			st.add_index(a)
			st.add_index(c)
			st.add_index(b)
			st.add_index(b)
			st.add_index(c)
			st.add_index(d)
	var terr_mat := StandardMaterial3D.new()
	terr_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	terr_mat.vertex_color_use_as_albedo = true
	terr_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mesh_at(st.commit(), terr_mat, Vector3.ZERO)

	# scattered trees (dark cones — distant woods)
	var tree_mesh := CylinderMesh.new()
	tree_mesh.top_radius = 0.0
	tree_mesh.bottom_radius = 3.2
	tree_mesh.height = 9
	tree_mesh.radial_segments = 6
	var tree_mm := MultiMesh.new()
	tree_mm.transform_format = MultiMesh.TRANSFORM_3D
	tree_mm.mesh = tree_mesh
	var placements: Array = []
	var attempts := 0
	while placements.size() < 160 and attempts < 1200:
		attempts += 1
		var x := (U.hash2(attempts, 7) - 0.5) * 1500
		var z := -210 - U.hash2(attempts, 13) * 850
		if Vector2(x - STORM_X, z - STORM_Z).length() < 190:
			continue
		if Vector2(x - 190, z + 640).length() < 160:
			continue  # keep Erdtree base clear
		var h := _vista_height(x, z)
		var s := 0.8 + U.hash2(attempts, 3) * 1.6
		placements.append(Transform3D(Basis.from_scale(Vector3.ONE * s), Vector3(x, h + 4.5 * s - 0.5, z)))
	tree_mm.instance_count = placements.size()
	for k in placements.size():
		tree_mm.set_instance_transform(k, placements[k])
	var trees := MultiMeshInstance3D.new()
	trees.multimesh = tree_mm
	trees.material_override = _unshaded(0x2e3b26)
	add_child(trees)

	_build_erdtree()
	_build_castle()

	# a few clouds, slowly drifting
	for cl in [[-350.0, 260.0, -900.0, 420.0], [240.0, 300.0, -1000.0, 520.0], [-40.0, 230.0, -820.0, 300.0], [500.0, 260.0, -880.0, 380.0]]:
		var c := U.glow_quad(Color8(255, 248, 235, 140), Color8(255, 248, 235, 0), Vector2(cl[3], cl[3] * 0.32), false)
		c.position = Vector3(cl[0], cl[1], cl[2])
		add_child(c)
		clouds.append({ node = c, speed = 1.2 + U.hash2(cl[0], cl[2]) * 2.2 })

	# golden leaves drifting across the vista platform
	var leaves := GPUParticles3D.new()
	leaves.amount = 70
	leaves.lifetime = 7.0
	leaves.preprocess = 7.0
	var lpm := ParticleProcessMaterial.new()
	lpm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	lpm.emission_box_extents = Vector3(13, 4, 9)
	lpm.direction = Vector3(-1, -0.15, 0)
	lpm.spread = 18.0
	lpm.initial_velocity_min = 0.7
	lpm.initial_velocity_max = 1.8
	lpm.gravity = Vector3(0, -0.3, 0)
	lpm.turbulence_enabled = true
	lpm.turbulence_noise_strength = 0.7
	lpm.turbulence_noise_scale = 2.5
	lpm.scale_min = 0.6
	lpm.scale_max = 1.2
	var lramp := Gradient.new()
	lramp.offsets = PackedFloat32Array([0.0, 0.8, 1.0])
	lramp.colors = PackedColorArray([Color(1.0, 0.82, 0.38, 0.9), Color(0.95, 0.7, 0.25, 0.8), Color(0.8, 0.55, 0.15, 0.0)])
	var lramp_tex := GradientTexture1D.new()
	lramp_tex.gradient = lramp
	lpm.color_ramp = lramp_tex
	leaves.process_material = lpm
	var lq := QuadMesh.new()
	lq.size = Vector2(0.08, 0.08)
	var lm := U.glow_mat(U.radial_tex(Color(1, 1, 1, 1), Color(1, 1, 1, 0)))
	lm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	lm.vertex_color_use_as_albedo = true
	lq.material = lm
	leaves.draw_pass_1 = lq
	leaves.position = Vector3(0, 17.5, -139)
	add_child(leaves)


const STORM_X := -230.0
const STORM_Z := -480.0


## height function shared by terrain + props
func _vista_height(x: float, z: float) -> float:
	var h := U.fbm(x * 0.012, z * 0.012) * 26 - 6
	var sd := Vector2(x - STORM_X, z - STORM_Z).length()
	h += 46 * exp(-(sd * sd) / (150.0 * 150.0))      # Stormveil hill
	var near_d := maxf(0.0, -z - 165)                # flatten near the cliff
	h *= minf(1.0, near_d / 130) * 0.85 + 0.15
	if z > -165:
		h = minf(h, 2)
	if absf(x) < 34 and z > -152:
		h = minf(h, -0.8)  # keep the terrain out of the cave + platform footprint
	return h


func _build_erdtree() -> void:
	# THE ERDTREE — emissive so it blooms golden against the sky
	var erd := Node3D.new()
	var trunk_mat := StandardMaterial3D.new()
	trunk_mat.albedo_color = Color.BLACK
	trunk_mat.emission_enabled = true
	trunk_mat.emission = U.hexc(0xcab183)
	trunk_mat.emission_energy_multiplier = 0.9
	var trunk := CylinderMesh.new()
	trunk.top_radius = 9
	trunk.bottom_radius = 22
	trunk.height = 210
	trunk.radial_segments = 10
	_mesh_at(trunk, trunk_mat, Vector3(0, 105, 0), erd)
	for i in 5:
		var a := i * 1.7
		var br := CylinderMesh.new()
		br.top_radius = 2.5
		br.bottom_radius = 5
		br.height = 90
		br.radial_segments = 6
		var b := _mesh_at(br, trunk_mat, Vector3(sin(a) * 38, 195, cos(a) * 38), erd)
		b.rotation.z = sin(a) * 0.7
		b.rotation.x = cos(a) * 0.7
	var canopy_mat := StandardMaterial3D.new()
	canopy_mat.albedo_color = Color.BLACK
	canopy_mat.emission_enabled = true
	canopy_mat.emission = U.hexc(0xf2cd78)
	canopy_mat.emission_energy_multiplier = 1.35
	for blob in [[0.0, 255.0, 0.0, 105.0], [-65.0, 225.0, 12.0, 66.0], [62.0, 230.0, -10.0, 62.0], [-30.0, 215.0, -52.0, 55.0], [35.0, 218.0, 52.0, 57.0], [0.0, 285.0, 0.0, 70.0], [-80.0, 200.0, -30.0, 44.0], [85.0, 205.0, 28.0, 46.0]]:
		var bm := SphereMesh.new()
		bm.radius = blob[3]
		bm.height = blob[3] * 2
		bm.radial_segments = 10
		bm.rings = 8
		var bl := _mesh_at(bm, canopy_mat, Vector3(blob[0], blob[1], blob[2]), erd)
		bl.scale.y = 0.62
	var erd_glow := U.glow_quad(Color8(255, 225, 140, 100), Color8(255, 200, 90, 0), Vector2(380, 380))
	erd_glow.position.y = 250
	erd.add_child(erd_glow)
	erd.scale = Vector3.ONE * 0.72  # keep the canopy inside the doorway framing
	var erd_x := 105.0
	var erd_z := -620.0
	erd.position = Vector3(erd_x, maxf(0.0, _vista_height(erd_x, erd_z)) - 4, erd_z)
	add_child(erd)


func _build_castle() -> void:
	# Stormveil Castle silhouette on its hill
	var castle := Node3D.new()
	var c_mat := _unshaded(0x4b4a55)
	var c_dark := _unshaded(0x3c3b45)
	var boxes := [
		[0.0, 22.0, 0.0, 80.0, 44.0, 60.0, true],   # keep
		[-50.0, 32.0, 10.0, 22.0, 64.0, 22.0, false],  # towers
		[48.0, 38.0, -8.0, 20.0, 76.0, 20.0, false],
		[10.0, 44.0, 18.0, 16.0, 56.0, 16.0, false],
		[-20.0, 50.0, -14.0, 13.0, 60.0, 13.0, false],
	]
	for bb in boxes:
		var m := BoxMesh.new()
		m.size = Vector3(bb[3], bb[4], bb[5])
		_mesh_at(m, c_dark if bb[6] else c_mat, Vector3(bb[0], bb[1], bb[2]), castle)
	for tt in [[-50.0, 10.0, 22.0], [48.0, -8.0, 20.0], [10.0, 18.0, 16.0], [-20.0, -14.0, 13.0]]:
		var cone := CylinderMesh.new()
		cone.top_radius = 0.0
		cone.bottom_radius = tt[2] * 0.75
		cone.height = tt[2] * 1.1
		cone.radial_segments = 4
		_mesh_at(cone, c_dark, Vector3(tt[0], 70.0 if tt[1] == 10.0 else 82.0, tt[1]), castle)
	castle.position = Vector3(STORM_X, _vista_height(STORM_X, STORM_Z), STORM_Z)
	add_child(castle)


func _build_dust() -> void:
	dust = GPUParticles3D.new()
	dust.amount = 220
	dust.lifetime = 16.0
	dust.preprocess = 16.0
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(12, 2.2, 63)
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 180.0
	pm.initial_velocity_min = 0.02
	pm.initial_velocity_max = 0.1
	pm.gravity = Vector3.ZERO
	pm.color = Color(0.63, 0.55, 0.38, 0.5)
	dust.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.05, 0.05)
	var m := U.glow_mat(U.radial_tex(Color(1, 1, 1, 1), Color(1, 1, 1, 0)))
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	q.material = m
	dust.draw_pass_1 = q
	dust.position = Vector3(0, 2.5, -57)
	add_child(dust)


# ---- runtime --------------------------------------------------------------
func open_portcullis() -> void:
	portcullis_open = true
	remove_blocker("portcullis")


func dissolve_fog() -> void:
	remove_blocker("fog")
	fog_gate.visible = false
	fog_glow.visible = false


func restore_fog() -> void:
	if not has_blocker("fog"):
		add_blocker("fog", -2.2, 2.2, -80.45, -79.55)
	fog_gate.visible = true
	fog_glow.visible = true


func start_lift() -> void:
	if lift_state != "down":
		return
	lift_state = "rising"
	lever_arm.rotation.z = -0.4


func open_doors() -> void:
	if door_state != "closed":
		return
	door_state = "opening"


## performance: only the handful of torches nearest the player cast shadows
func _update_torch_shadows(p: Vector3) -> void:
	var ds: Array = []
	for i in torches.size():
		ds.append({ i = i, d = torches[i].light.global_position.distance_squared_to(p) })
	ds.sort_custom(func(a, b): return a.d < b.d)
	for k in ds.size():
		var want: bool = k < 6 and ds[k].d < 900.0
		var light: OmniLight3D = torches[ds[k].i].light
		if light.shadow_enabled != want:
			light.shadow_enabled = want


func update(dt: float, t_: float, player_pos := Vector3.ZERO) -> void:
	t = t_
	_shadow_timer -= dt
	if _shadow_timer <= 0.0:
		_shadow_timer = 0.4
		_update_torch_shadows(player_pos)
	# cloud drift
	for cl in clouds:
		cl.node.position.x += cl.speed * dt
		if cl.node.position.x > 850.0:
			cl.node.position.x = -850.0
	# torch flicker
	for to in torches:
		var f: float = sin(t * 11 + to.seed) * 0.5 + sin(t * 23 + to.seed * 2) * 0.3
		to.light.light_energy = to.base * (1 + f * 0.18)
		to.glow.scale = Vector3(1.0 + f * 0.09, 1.0 + f * 0.12, 1.0)
	# grace pulse
	for gr in graces:
		var p: float = 1 + sin(t * 2.2 + gr.pos.x) * 0.12
		gr.spr.scale = Vector3(p, p, 1)
		gr.core.position.y = 0.75 + sin(t * 1.4) * 0.06
	# fog shimmer
	if fog_gate.visible:
		_fog_gate_mat.albedo_color.a = 0.19 + sin(t * 1.7) * 0.04
		_fog_glow_mat.albedo_color.a = 0.07 + sin(t * 2.3 + 1) * 0.03
	# portcullis slide
	if portcullis_open and portcullis.position.y < 4.6:
		portcullis.position.y = minf(4.6, portcullis.position.y + dt * 1.4)
	# lift
	if lift_state == "rising":
		lift_y = minf(14.0, lift_y + dt * 2.3)
		lift.position.y = lift_y
		if lift_y >= 14:
			lift_state = "up"
	# doors
	if door_state == "opening":
		_door_t = minf(1.0, _door_t + dt / 2.6)
		var k := _door_t * _door_t * (3 - 2 * _door_t)
		door_l.rotation.y = -k * 1.9
		door_r.rotation.y = k * 1.9
		if _door_t >= 1:
			door_state = "open"
			remove_blocker("doors")
	# dust drift
	dust.position.y = 2.5 + sin(t * 0.25) * 0.3
