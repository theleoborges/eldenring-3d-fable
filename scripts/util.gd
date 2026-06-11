class_name U
## Shared math/texture helpers ported from the original JS modules.


static func hexc(h: int) -> Color:
	return Color8((h >> 16) & 0xFF, (h >> 8) & 0xFF, h & 0xFF)


static func dist_xz(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


static func dir_yaw(from: Vector3, to: Vector3) -> float:
	return atan2(to.x - from.x, to.z - from.z)


static func angle_lerp(a: float, b: float, k: float) -> float:
	var d := fmod(b - a, TAU)
	if d > PI:
		d -= TAU
	if d < -PI:
		d += TAU
	return a + d * minf(1.0, k)


static func angle_diff(a: float, b: float) -> float:
	var d := fmod(b - a, TAU)
	if d > PI:
		d -= TAU
	if d < -PI:
		d += TAU
	return absf(d)


## keyframe sequence: keys = [[t, value], ...], smoothstep between
static func seq(t: float, keys: Array) -> float:
	if t <= keys[0][0]:
		return keys[0][1]
	for i in range(1, keys.size()):
		if t <= keys[i][0]:
			var t0: float = keys[i - 1][0]
			var v0: float = keys[i - 1][1]
			var t1: float = keys[i][0]
			var v1: float = keys[i][1]
			var k := (t - t0) / (t1 - t0)
			k = k * k * (3.0 - 2.0 * k)
			return v0 + (v1 - v0) * k
	return keys[keys.size() - 1][1]


static func fract_hash(n: float) -> float:
	var s := sin(n * 127.1) * 43758.5453
	return s - floorf(s)


static func hash2(x: float, z: float) -> float:
	var s := sin(x * 127.1 + z * 311.7) * 43758.5453
	return s - floorf(s)


static func vnoise(x: float, z: float) -> float:
	var xi := floorf(x)
	var zi := floorf(z)
	var xf := x - xi
	var zf := z - zi
	var u := xf * xf * (3.0 - 2.0 * xf)
	var v := zf * zf * (3.0 - 2.0 * zf)
	var a := hash2(xi, zi)
	var b := hash2(xi + 1, zi)
	var c := hash2(xi, zi + 1)
	var d := hash2(xi + 1, zi + 1)
	return a + (b - a) * u + (c - a) * v + (a - b - c + d) * u * v


static func fbm(x: float, z: float) -> float:
	var v := 0.0
	var amp := 0.5
	var f := 1.0
	for i in 4:
		v += amp * vnoise(x * f, z * f)
		amp *= 0.5
		f *= 2.1
	return v


## radial gradient texture, replaces the JS canvas textures
static func radial_tex(inner: Color, outer: Color, size := 128) -> GradientTexture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 1.0])
	g.colors = PackedColorArray([inner, outer])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = size
	t.height = size
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	return t


static func glow_mat(tex: Texture2D, additive := true) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if additive:
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.albedo_texture = tex
	m.disable_receive_shadows = true
	return m


## billboarded glow sprite (replaces THREE.Sprite + radial canvas texture)
static func glow_quad(inner: Color, outer: Color, size: Vector2, additive := true) -> MeshInstance3D:
	var q := QuadMesh.new()
	q.size = size
	var n := MeshInstance3D.new()
	n.mesh = q
	n.material_override = glow_mat(radial_tex(inner, outer), additive)
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return n
