class_name PlayerCharacter
extends BaseCharacter
## The Vagabond. State machine and tuning are a 1:1 port of the JS Player.

var max_stamina := 100.0
var stamina := 100.0
var max_flasks := 3
var flasks := 3
var runes := 0

var state := "move"  # move | roll | attack | drink | stagger | dead
var state_t := 0.0
var attack_id := "light1"
var attack_dur := 0.0
var hit_done := {}
var combo_queued := false
var roll_yaw := 0.0
var iframes := 0.0
var blocking := false
var stamina_delay := 0.0
var lock_target: Node3D = null
var step_dist := 0.0
var stagger_dur := 0.45
var healed := false

var lamp: OmniLight3D


func _init() -> void:
	max_hp = 120.0
	hp = 120.0
	init_char({
		armor = 0x3e4450, cloth = 0x352c24, trim = 0x77623c, helmet = "knight",
		weapon = "longsword", shield = "heater", shield_color = 0x4a3826, cape = 0x4d2e26,
	}, 0, 1.5, PI)

	# torchlight that follows the player so the cave is always readable
	lamp = OmniLight3D.new()
	lamp.light_color = U.hexc(0xffc78a)
	lamp.light_energy = 3.2
	lamp.omni_range = 12.0
	lamp.omni_attenuation = 1.6
	lamp.light_volumetric_fog_energy = 0.12
	lamp.light_bake_mode = Light3D.BAKE_DISABLED  # don't churn the GI as it moves
	lamp.position.y = 2.2
	add_child(lamp)


func hp_frac() -> float:
	return hp / max_hp


func busy() -> bool:
	return state != "move"


func spend_stamina(n: float) -> void:
	stamina = maxf(0.0, stamina - n)
	stamina_delay = 0.7


func start_attack(id: String, dur: float) -> void:
	state = "attack"
	state_t = 0.0
	attack_id = id
	attack_dur = dur
	hit_done.clear()
	combo_queued = false
	spend_stamina(16)


func take_damage(dmg: float, from_pos: Vector3, ctx: Dictionary, opts := {}) -> void:
	if not alive or iframes > 0:
		return
	var sfx: Sfx = ctx.sfx
	var ui = ctx.ui
	var game = ctx.game
	var from_yaw := U.dir_yaw(position, from_pos)
	var facing := U.angle_diff(yaw, from_yaw) < 1.35

	if blocking and facing and not opts.get("unblockable", false):
		var cost: float = dmg * 1.35 * (2.2 if opts.get("guard_crush", false) else 1.0)
		sfx.play("hit_block")
		game.shake(0.12)
		game.vfx.spawn("sparks", position + Vector3(sin(yaw) * 0.45, 1.15, cos(yaw) * 0.45))
		if stamina <= cost:
			stamina = 0
			stamina_delay = 1.2
			state = "stagger"
			state_t = 0
			stagger_dur = 1.1
			blocking = false
			hp = maxf(1.0, hp - dmg * 0.4)
			sfx.play("guard_break")
			ui.damage_flash()
		else:
			spend_stamina(cost)
		return

	hp -= dmg
	iframes = 0.35
	sfx.play("player_hurt")
	ui.damage_flash()
	game.shake(0.25)
	game.vfx.spawn("blood", position + Vector3(0, 1.15, 0))
	if hp <= 0:
		hp = 0
		die(ctx)
	elif state == "move" or state == "drink":
		state = "stagger"
		state_t = 0
		stagger_dur = 0.42


func die(ctx: Dictionary) -> void:
	if not alive:
		return
	alive = false
	state = "dead"
	state_t = 0
	ctx.game.on_player_death()


func respawn(x: float, z: float, yaw0: float) -> void:
	position = Vector3(x, 0, z)
	yaw = yaw0
	vis_yaw = yaw0
	hp = max_hp
	stamina = max_stamina
	flasks = max_flasks
	alive = true
	state = "move"
	state_t = 0
	iframes = 0
	blocking = false
	lock_target = null


func update_char(dt: float, ctx: Dictionary) -> void:
	var inp: GameInput = ctx.input
	var cam_yaw: float = ctx.cam_yaw
	var world: CaveWorld = ctx.world
	var enemies: Array = ctx.enemies
	var sfx: Sfx = ctx.sfx
	var game = ctx.game

	update_flash(dt)
	iframes = maxf(0.0, iframes - dt)
	state_t += dt

	# stamina regen
	if stamina_delay > 0:
		stamina_delay -= dt
	elif stamina < max_stamina:
		var rate := 14.0 if blocking else 36.0
		stamina = minf(max_stamina, stamina + rate * dt)

	if state == "dead":
		pose_and_sync(dt, 0.0)
		trail.update(dt)
		return

	# camera-relative input direction
	var mv := inp.move_vec()
	var s := sin(cam_yaw)
	var c := cos(cam_yaw)
	var mx := s * mv.y - c * mv.x
	var mz := c * mv.y + s * mv.x
	var moving := mv.x != 0.0 or mv.y != 0.0

	match state:
		"move":
			blocking = inp.held("guard") and stamina > 0
			var sprinting: bool = inp.held("sprint") and moving and stamina > 0 and not blocking
			var speed := 2.9 if blocking else (7.0 if sprinting else 4.7)
			if sprinting:
				spend_stamina(13 * dt)

			if moving:
				var fy := world.try_move(self, mx * speed * dt, mz * speed * dt, position.y)
				position.y += (fy - position.y) * minf(1.0, dt * 14)
				var move_yaw := atan2(mx, mz)
				if lock_target != null and not sprinting:
					yaw = U.angle_lerp(yaw, U.dir_yaw(position, lock_target.position), dt * 10)
				else:
					yaw = U.angle_lerp(yaw, move_yaw, dt * 12)
				walk_phase += dt * (11.5 if sprinting else 8.0)
				step_dist += speed * dt
				if step_dist > 2.1:
					step_dist = 0
					sfx.play("footstep")
			elif lock_target != null:
				yaw = U.angle_lerp(yaw, U.dir_yaw(position, lock_target.position), dt * 10)

			# actions
			if inp.pressed("roll") and stamina > 0:
				state = "roll"
				state_t = 0
				roll_yaw = atan2(mx, mz) if moving else yaw
				yaw = roll_yaw
				iframes = 0.42
				spend_stamina(22)
				blocking = false
				sfx.play("roll")
				game.vfx.spawn("dust", position + Vector3(0, 0.15, 0))
			elif inp.pressed("attack") and stamina > 0:
				start_attack("light1", 0.62)
				blocking = false
				sfx.play("swing")
			elif inp.pressed("flask") and flasks > 0 and hp < max_hp:
				state = "drink"
				state_t = 0
				flasks -= 1
				healed = false
				blocking = false
				sfx.play("flask_drink")

		"roll":
			var k := state_t / 0.55
			if k >= 1:
				state = "move"
				state_t = 0
			else:
				var roll_speed := U.seq(k, [[0.0, 8.6], [0.55, 7.2], [1.0, 2.2]])
				var rx := sin(roll_yaw) * roll_speed * dt
				var rz := cos(roll_yaw) * roll_speed * dt
				var fy := world.try_move(self, rx, rz, position.y)
				position.y += (fy - position.y) * minf(1.0, dt * 14)

		"attack":
			var k := state_t / attack_dur
			if k >= 1:
				if combo_queued and stamina > 0:
					start_attack("light2" if attack_id == "light1" else "light1", 0.58)
					sfx.play("swing")
				else:
					state = "move"
					state_t = 0
			else:
				if inp.pressed("attack") and k > 0.4:
					combo_queued = true
				# small forward lunge during the swing
				if k > 0.2 and k < 0.5:
					var ls := 2.4
					world.try_move(self, sin(yaw) * ls * dt, cos(yaw) * ls * dt, position.y)
				# track lock target during windup
				if lock_target != null and k < 0.25:
					yaw = U.angle_lerp(yaw, U.dir_yaw(position, lock_target.position), dt * 8)
				# active frames
				var a0 := 0.3 if attack_id == "light1" else 0.27
				var a1 := 0.55 if attack_id == "light1" else 0.52
				if k > a0 and k < a1:
					vis_yaw = yaw
					sync_mesh()
					var tip := rig.weapon_tip.global_position
					var mid := tip.lerp(Vector3(position.x, tip.y, position.z), 0.5)
					for e in enemies:
						if not e.alive or hit_done.has(e):
							continue
						if absf(e.position.y - position.y) > 2.5:
							continue
						var rr: float = e.radius + 0.55
						if U.dist_xz(tip, e.position) < rr or U.dist_xz(mid, e.position) < rr:
							hit_done[e] = true
							e.take_damage(22, ctx)
							game.hitstop(0.07)
							game.shake(0.12)

		"drink":
			if moving:
				var fy := world.try_move(self, mx * 1.7 * dt, mz * 1.7 * dt, position.y)
				position.y += (fy - position.y) * minf(1.0, dt * 14)
			if not healed and state_t > 0.55:
				healed = true
				hp = minf(max_hp, hp + 70)
				sfx.play("heal")
			if state_t > 1.1:
				state = "move"
				state_t = 0

		"stagger":
			if state_t > stagger_dur:
				state = "move"
				state_t = 0

	# always track the floor (rides the lift, settles after rolls)
	var floor_y = world.floor_at(position.x, position.z, position.y)
	if floor_y != null:
		position.y += (float(floor_y) - position.y) * minf(1.0, dt * 14)

	pose_and_sync(dt, 1.0 if moving else 0.0)

	if state == "attack":
		var tk := state_t / attack_dur
		if tk > 0.12 and tk < 0.65:
			trail.sample(rig.weapon.global_position, rig.weapon_tip.global_position)
	trail.update(dt)


func pose_and_sync(dt: float, moving_amp: float) -> void:
	var r := rig
	Rig.reset_pose(r)

	match state:
		"move":
			if moving_amp > 0:
				Rig.pose_walk(r, walk_phase, 1.0)
			else:
				r.arm_r.rotation.x = -0.22 + sin(Time.get_ticks_msec() * 0.0012) * 0.03
				r.arm_l.rotation.x = -0.3
			if blocking:
				r.arm_l.rotation = Vector3(-1.3, 0.35, 0.25)
		"roll":
			var k := minf(1.0, state_t / 0.55)
			r.spin.rotation.x = k * TAU
			r.spin.position.y = sin(k * PI) * 0.35
			r.leg_l.rotation.x = -0.8
			r.leg_r.rotation.x = -0.8
			r.arm_r.rotation.x = -0.6
			r.arm_l.rotation.x = -0.6
		"attack":
			Rig.pose_attack(r, attack_id, minf(1.0, state_t / attack_dur))
			r.arm_l.rotation.x = -0.45
		"drink":
			var k := state_t / 1.1
			r.arm_l.rotation.x = U.seq(k, [[0.0, -0.3], [0.25, -2.3], [0.8, -2.3], [1.0, -0.3]])
			r.head_g.rotation.x = U.seq(k, [[0.0, 0.0], [0.3, -0.3], [0.8, -0.3], [1.0, 0.0]])
			if moving_amp > 0:
				Rig.pose_walk_legs_only(r, walk_phase)
		"stagger":
			r.torso.rotation.x = U.seq(state_t / stagger_dur, [[0.0, -0.5], [0.6, -0.3], [1.0, 0.0]])
			r.head_g.rotation.x = -0.2
		"dead":
			var k := minf(1.0, state_t / 0.7)
			r.spin.rotation.x = -k * k * 1.5
			r.spin.position.y = -k * 0.15
			r.arm_r.rotation.x = -0.4 * k
			r.arm_l.rotation.x = -0.5 * k

	vis_yaw = U.angle_lerp(vis_yaw, yaw, dt * 18)
	sync_mesh()
