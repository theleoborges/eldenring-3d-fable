class_name EnemyCharacter
extends BaseCharacter
## Enemy AI — undead, Stormveil soldiers and the Soldier of Godrick.
## Attack data and the state machine are a 1:1 port of the JS Enemy.

const ATK := {
	overhead = { id = "overhead", dur = 1.5, hits = [{ t = 0.62, dmg = 13.0, range = 2.0, arc = 1.2 }], lunge = { t0 = 0.45, t1 = 0.62, speed = 2.5 } },
	slash = { id = "slash", dur = 1.15, hits = [{ t = 0.58, dmg = 17.0, range = 2.1, arc = 1.3 }], lunge = { t0 = 0.4, t1 = 0.58, speed = 3.2 } },
	thrust = { id = "thrust", dur = 1.3, hits = [{ t = 0.6, dmg = 19.0, range = 2.9, arc = 0.7 }], lunge = { t0 = 0.45, t1 = 0.6, speed = 4.0 } },
	boss_slash = { id = "slash", dur = 1.05, hits = [{ t = 0.55, dmg = 21.0, range = 2.6, arc = 1.4 }], lunge = { t0 = 0.38, t1 = 0.55, speed = 4.5 } },
	boss_combo = { id = "combo", dur = 2.1, hits = [{ t = 0.27, dmg = 20.0, range = 2.6, arc = 1.4 }, { t = 0.62, dmg = 22.0, range = 2.6, arc = 1.4 }], lunge = { t0 = 0.15, t1 = 0.62, speed = 3.4 } },
	boss_thrust = { id = "thrust", dur = 1.25, hits = [{ t = 0.58, dmg = 26.0, range = 3.2, arc = 0.7 }], lunge = { t0 = 0.42, t1 = 0.58, speed = 5.0 } },
	boss_bash = { id = "bash", dur = 0.95, hits = [{ t = 0.5, dmg = 15.0, range = 2.0, arc = 1.5, guard_crush = true }], lunge = { t0 = 0.3, t1 = 0.5, speed = 4.0 } },
	boss_leap = { id = "leap", dur = 1.45, hits = [{ t = 0.78, dmg = 28.0, range = 2.6, arc = 3.2 }], leap = { t0 = 0.35, t1 = 0.72 } },
}

const ENEMY_TYPES := {
	undead = {
		name = "Undead Soldier",
		hp = 40.0, speed = 2.3, runes = 32, aggro = 8.5, scale = 0.97, radius = 0.42,
		attacks = ["overhead"], stagger_chance = 1.0, cool = [0.7, 1.6], guard_chance = 0.0,
		rig = { skin = 0x9b8c72, cloth = 0x2e2620, armor = 0x4a4138, weapon = "rusty", helmet = "none" },
	},
	storm_sword = {
		name = "Stormveil Soldier",
		hp = 85.0, speed = 3.3, runes = 78, aggro = 10.0, scale = 1.04, radius = 0.45,
		attacks = ["slash", "thrust"], stagger_chance = 0.5, cool = [0.5, 1.3], guard_chance = 0.4,
		rig = { armor = 0x555a64, cloth = 0x3a3a30, trim = 0x8a7448, helmet = "soldier", weapon = "longsword", shield = "kite", shield_color = 0x57523e, cape = 0x6b5a35 },
	},
	storm_halberd = {
		name = "Stormveil Soldier",
		hp = 85.0, speed = 3.1, runes = 78, aggro = 10.0, scale = 1.06, radius = 0.45,
		attacks = ["thrust", "slash"], stagger_chance = 0.5, cool = [0.6, 1.4], guard_chance = 0.0,
		rig = { armor = 0x555a64, cloth = 0x3a3a30, trim = 0x8a7448, helmet = "soldier", weapon = "halberd", cape = 0x6b5a35 },
	},
	boss = {
		name = "Soldier of Godrick",
		hp = 280.0, speed = 3.5, runes = 400, aggro = 30.0, scale = 1.24, radius = 0.55,
		attacks = ["boss_combo", "boss_slash", "boss_thrust", "boss_bash"], stagger_chance = 0.0, cool = [0.55, 1.3], guard_chance = 0.0,
		rig = { armor = 0x4e5260, cloth = 0x3c352a, trim = 0xa08a50, helmet = "knight", crest = 0xb89548, weapon = "longsword", shield = "kite", shield_color = 0x6b5b33, cape = 0x8d7335 },
	},
}

var type := ""
var cfg: Dictionary
var enemy_name := ""
var is_boss := false
var home := { x = 0.0, z = 0.0, yaw = 0.0 }
var id = 0

var state := "idle"
var state_t := 0.0
var cool := 1.0
var attack = null
var hit_fired: Array = []
var strafe_dir := 1.0
var guarding := false
var last_damaged := -99.0
var death_t := 0.0
var phase := 1
var leap_from := Vector3.ZERO
var leap_to := Vector3.ZERO
var _ashed := false


func setup(type_: String, x: float, z: float, yaw0 := 0.0, dormant := false) -> void:
	type = type_
	cfg = ENEMY_TYPES[type_]
	var rig_opts: Dictionary = cfg.rig.duplicate()
	rig_opts.scale = cfg.scale
	init_char(rig_opts, x, z, yaw0)

	enemy_name = cfg.name
	hp = cfg.hp
	max_hp = cfg.hp
	radius = cfg.radius
	is_boss = type_ == "boss"
	home = { x = x, z = z, yaw = yaw0 }

	state = "dormant" if dormant else ("waiting" if is_boss else "idle")
	strafe_dir = 1.0 if U.fract_hash(x * 7 + z) > 0.5 else -1.0
	match type_:
		"boss":
			trail.color = Color(0.95, 0.85, 0.5)
		"undead":
			trail.color = Color(0.65, 0.5, 0.32)


func take_damage(dmg: float, ctx: Dictionary) -> void:
	if not alive:
		return
	var sfx: Sfx = ctx.sfx
	var game = ctx.game
	if guarding and U.fract_hash(state_t * 100) < 0.85:
		sfx.play("hit_block")
		hp -= dmg * 0.2
		game.vfx.spawn("sparks", position + Vector3(sin(yaw) * 0.4, 1.1 * cfg.scale, cos(yaw) * 0.4))
	else:
		sfx.play("hit_flesh")
		hp -= dmg
		flash()
		game.vfx.spawn("blood", position + Vector3(0, 1.1 * cfg.scale, 0))
		var stagger_chance: float = cfg.stagger_chance * (0.55 if state == "attack" else 1.0)
		if not is_boss and randf() < stagger_chance:
			state = "stagger"
			state_t = 0
			attack = null
	last_damaged = Time.get_ticks_msec() / 1000.0
	if state == "dormant":
		state = "wake"
		state_t = 0
	if state == "idle":
		state = "chase"
		state_t = 0
		sfx.play("enemy_alert")
	if is_boss:
		var new_phase := 2 if hp < max_hp * 0.5 else 1
		if new_phase != phase:
			phase = 2
			sfx.play("boss_roar")
			game.shake(0.3)
	if hp <= 0:
		die(ctx)


func die(ctx: Dictionary) -> void:
	alive = false
	state = "dead"
	state_t = 0
	guarding = false
	ctx.sfx.play("enemy_die")
	ctx.game.vfx.blood_decal(position)
	ctx.game.on_enemy_death(self)


func start_attack(atk: Dictionary) -> void:
	state = "attack"
	# deep-clone so per-fight tweaks (phase-2 combo extension) never touch shared data
	attack = atk.duplicate(true)
	state_t = 0
	hit_fired = []
	for h in atk.hits:
		hit_fired.append(false)
	guarding = false
	if atk.has("leap"):
		leap_from = position


func update_char(dt: float, ctx: Dictionary) -> void:
	var player: PlayerCharacter = ctx.player
	var world: CaveWorld = ctx.world
	var sfx: Sfx = ctx.sfx

	update_flash(dt)
	state_t += dt

	if not alive:
		death_t += dt
		# dissolve into golden ash after the body settles
		if not _ashed and death_t > 0.9:
			_ashed = true
			ctx.game.vfx.spawn("ash", position + Vector3(0, 0.7 * cfg.scale, 0))
		var fade := clampf((death_t - 0.9) / 1.1, 0.0, 1.0)
		if fade > 0.0:
			apply_fade(1.0 - fade)
			if fade >= 1.0 and visible:
				visible = false
		pose(dt, 0.0)
		trail.update(dt)
		return

	var dist := U.dist_xz(position, player.position)
	var same_floor := absf(player.position.y - position.y) < 2.5
	var speed_mul := 1.18 if is_boss and phase == 2 else 1.0
	var cool_mul := 0.6 if is_boss and phase == 2 else 1.0
	var moving_amp := 0.0

	match state:
		"dormant":
			if same_floor and dist < 3.2 and player.alive:
				state = "wake"
				state_t = 0
				sfx.play("enemy_alert")

		"wake":
			if state_t > 0.9:
				state = "chase"
				state_t = 0

		"waiting":  # boss before fight
			pass

		"idle":
			if same_floor and dist < cfg.aggro and player.alive:
				state = "chase"
				state_t = 0
				sfx.play("enemy_alert")

		"chase":
			if not player.alive:
				guarding = false
			else:
				cool -= dt * cool_mul
				var to_yaw := U.dir_yaw(position, player.position)
				yaw = U.angle_lerp(yaw, to_yaw, dt * 6)

				# pick an attack
				var attacked := false
				if cool <= 0 and same_floor:
					if is_boss and dist > 3.6 and dist < 9.5 and randf() < 0.45:
						start_attack(ATK.boss_leap)
						sfx.play("swing_big")
						attacked = true
					else:
						var avail: Array = []
						for an in cfg.attacks:
							var a: Dictionary = ATK[an]
							if dist < a.hits[0].range + 0.7:
								avail.append(a)
						if not avail.is_empty():
							start_attack(avail[randi() % avail.size()])
							sfx.play("swing")
							attacked = true
				if not attacked:
					var desired := "strafe" if cool > 0 and dist < 3 else "approach"
					var vx := 0.0
					var vz := 0.0
					if desired == "approach" and dist > 1.4:
						vx = sin(to_yaw) * cfg.speed * speed_mul
						vz = cos(to_yaw) * cfg.speed * speed_mul
						moving_amp = 1.0
					elif desired == "strafe":
						var sy := to_yaw + PI / 2 * strafe_dir
						vx = sin(sy) * 1.3
						vz = cos(sy) * 1.3
						moving_amp = 0.45
						if randf() < dt * 0.25:
							strafe_dir *= -1
					if vx != 0.0 or vz != 0.0:
						var fy := world.try_move(self, vx * dt, vz * dt, position.y)
						position.y += (fy - position.y) * minf(1.0, dt * 12)
					guarding = cfg.guard_chance > 0 and cool > 0 and dist < 3.5 \
						and U.fract_hash(floorf(state_t * 0.7) + home.x) < cfg.guard_chance
					walk_phase += dt * 7 * moving_amp

		"attack":
			var atk: Dictionary = attack
			var k := state_t / float(atk.dur)
			if k >= 1:
				state = "chase"
				state_t = 0
				cool = cfg.cool[0] + randf() * (cfg.cool[1] - cfg.cool[0])
			else:
				# track the player during windup, commit once the strike starts
				if state_t < atk.hits[0].t - 0.12:
					yaw = U.angle_lerp(yaw, U.dir_yaw(position, player.position), dt * 3.5)
				# leap movement
				if atk.has("leap"):
					if state_t < atk.leap.t0 * atk.dur:
						leap_to = player.position
					elif state_t < atk.leap.t1 * atk.dur:
						var lk: float = (state_t - atk.leap.t0 * atk.dur) / ((atk.leap.t1 - atk.leap.t0) * atk.dur)
						var nx: float = leap_from.x + (leap_to.x - leap_from.x) * lk
						var nz: float = leap_from.z + (leap_to.z - leap_from.z) * lk
						if world.floor_at(nx, nz, position.y) != null:
							position.x = nx
							position.z = nz
						var ly := U.dir_yaw(leap_from, leap_to)
						if ly != 0.0:
							yaw = ly
				elif atk.has("lunge") and state_t > atk.lunge.t0 and state_t < atk.lunge.t1 + 0.12:
					var fy := world.try_move(self, sin(yaw) * atk.lunge.speed * dt, cos(yaw) * atk.lunge.speed * dt, position.y)
					position.y += (fy - position.y) * minf(1.0, dt * 12)
				# hits
				for i in atk.hits.size():
					var h: Dictionary = atk.hits[i]
					if hit_fired[i] or state_t < h.t:
						continue
					hit_fired[i] = true
					if atk.has("leap"):
						sfx.play("thud")
						ctx.game.shake(0.3)
						ctx.game.vfx.spawn("dust", position + Vector3(0, 0.15, 0))
					if not player.alive or not same_floor:
						continue
					var d := U.dist_xz(position, player.position)
					var within: bool
					if atk.has("leap"):
						within = d < h.range
					else:
						within = d < h.range and U.angle_diff(yaw, U.dir_yaw(position, player.position)) < h.arc
					if within:
						player.take_damage(h.dmg, position, ctx, { guard_crush = h.get("guard_crush", false) })
				# boss phase 2: the two-hit combo gains a third strike
				if is_boss and phase == 2 and atk.id == "combo" and hit_fired.size() == 2 and hit_fired[1]:
					hit_fired.append(false)
					atk.hits.append({ t = 1.25, dmg = 24.0, range = 2.7, arc = 1.5 })
					atk.dur = 2.4

		"stagger":
			if state_t > 0.48:
				state = "chase"
				state_t = 0
				cool = maxf(cool, 0.35)

	pose(dt, moving_amp)

	if state == "attack" and attack != null:
		var h0: float = attack.hits[0].t
		var h1: float = attack.hits[attack.hits.size() - 1].t
		if state_t > h0 - 0.35 and state_t < h1 + 0.15:
			trail.sample(rig.weapon.global_position, rig.weapon_tip.global_position)
	trail.update(dt)


func pose(dt: float, moving_amp: float) -> void:
	var r := rig
	Rig.reset_pose(r)
	match state:
		"dormant":
			r.spin.position.y = -0.52
			r.leg_l.rotation.x = -1.45
			r.leg_r.rotation.x = -1.3
			r.torso.rotation.x = 0.25
			r.head_g.rotation.x = 0.45
			r.arm_r.rotation.x = -0.15
			r.arm_l.rotation.x = -0.15
		"wake":
			var k := minf(1.0, state_t / 0.9)
			var e := 1.0 - k
			r.spin.position.y = -0.52 * e
			r.leg_l.rotation.x = -1.45 * e
			r.leg_r.rotation.x = -1.3 * e
			r.torso.rotation.x = 0.25 * e
			r.head_g.rotation.x = 0.45 * e
		"idle", "waiting":
			r.arm_r.rotation.x = -0.2 + sin(Time.get_ticks_msec() * 0.001 + home.x) * 0.04
			r.arm_l.rotation.x = -0.25
			if type == "undead":
				r.torso.rotation.x = 0.22
				r.head_g.rotation.x = 0.18
		"chase":
			Rig.pose_walk(r, walk_phase, maxf(0.3, moving_amp))
			if type == "undead":
				r.torso.rotation.x = 0.18
			if guarding:
				r.arm_l.rotation = Vector3(-1.25, 0.3, 0.2)
		"attack":
			var atk: Dictionary = attack
			var aid: String = atk.id
			var k := minf(1.0, state_t / float(atk.dur))
			if aid == "combo":
				# two/three chained slashes mapped onto sub-timelines
				if state_t < 0.42:
					aid = "slash"
					k = state_t / 0.42 * 0.7
				elif state_t < 0.85:
					aid = "light2"
					k = (state_t - 0.42) / 0.43
				elif hit_fired.size() > 2:
					aid = "slash"
					k = minf(1.0, (state_t - 0.85) / 0.6)
				else:
					aid = "slash"
					k = 0.9 + minf(0.1, (state_t - 0.85) / 1.2)
			Rig.pose_attack(r, aid, k)
			if atk.has("leap"):
				var lk := clampf((state_t / float(atk.dur) - 0.35) / 0.37, 0.0, 1.0)
				r.spin.position.y = sin(lk * PI) * 1.7
		"stagger":
			r.torso.rotation.x = U.seq(state_t / 0.48, [[0.0, -0.55], [0.6, -0.3], [1.0, 0.0]])
			r.head_g.rotation.x = -0.25
		"dead":
			var k := minf(1.0, death_t / 0.65)
			r.spin.rotation.x = -k * k * 1.55
			r.spin.position.y = -k * 0.12

	vis_yaw = U.angle_lerp(vis_yaw, yaw, dt * 14)
	sync_mesh()
