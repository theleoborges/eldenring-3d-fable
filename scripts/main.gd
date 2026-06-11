extends Node3D
## Game orchestration — port of the JS Game class. Drives the fixed update
## order (lock-on → player → enemies → separation → interactions → HUD),
## the third-person camera, run state and the scripted sequences.

const MOB_SPAWNS := [
	{ type = "undead", x = -2.5, z = -28.0, yaw = 2.6, dormant = false },
	{ type = "undead", x = 3.0, z = -32.5, yaw = -2.8, dormant = false },
	{ type = "undead", x = 0.6, z = -47.0, yaw = 0.2, dormant = true },
	{ type = "storm_sword", x = -3.2, z = -58.0, yaw = 2.9, dormant = false },
	{ type = "storm_halberd", x = 3.4, z = -62.5, yaw = -2.9, dormant = false },
	{ type = "undead", x = -0.5, z = -66.5, yaw = 3.1, dormant = false },
]

const MESSAGES := [
	{ x = 0.4, z = -2.8, text = "To move, press [b]W A S D[/b]. Hold [b]Shift[/b] to sprint. Move the [b]mouse[/b] to look about thee." },
	{ x = -0.5, z = -13.0, text = "In peril, press [b]Space[/b] to dodge roll. A well-timed roll passes through harm unscathed." },
	{ x = 0.6, z = -22.5, text = "[b]Left click[/b] to attack with thine armament. Press [b]Q[/b] to lock onto a foe. Strike again as a blow lands to chain a combo." },
	{ x = -2.2, z = -31.0, text = "Hold [b]right click[/b] to guard with thy shield. Guarding drains stamina — let it not reach naught, lest thy guard be broken." },
	{ x = 0.5, z = -44.5, text = "Press [b]F[/b] to drink of the [b]Flask of Crimson Tears[/b] and restore HP. Rest at a site of grace to replenish thy flasks." },
	{ x = -0.6, z = -69.5, text = "Ahead waits a fearsome foe, a soldier in Godrick’s service. Traverse the white mist when thou art ready. Shouldst thou fall, thy runes will await thee where thou fell." },
]

const POST_SHADER := "
shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform float grain : hint_range(0.0, 0.2) = 0.045;
uniform float vignette : hint_range(0.0, 1.0) = 0.30;
float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}
void fragment() {
	vec3 c = texture(screen_tex, SCREEN_UV).rgb;
	c += (hash12(SCREEN_UV * 1387.0 + vec2(TIME * 127.0, TIME * 311.0)) - 0.5) * grain;
	vec2 d = SCREEN_UV - vec2(0.5);
	c *= 1.0 - vignette * smoothstep(0.45, 0.95, length(d) * 1.35);
	COLOR = vec4(c, 1.0);
}
"

var world: CaveWorld
var player: PlayerCharacter
var boss: EnemyCharacter
var vfx: Vfx
var mobs: Array = []
var uid := 1
var ui: GameUI
var sfx: Sfx
var inp := GameInput.new()
var null_input: GameInput
var cam: Camera3D

# camera state
var cam_yaw := PI
var cam_pitch := 0.24
var cam_dist := 4.3
var shake_t := 0.0
var hitstop_t := 0.0

# run state
var state := "title"  # title | playing | dead | end
var paused := false
var controls_locked := false
var checkpoint := { x = 0.0, z = 1.5, yaw = PI }
var deaths := 0
var runes_earned := 0
var play_t := 0.0
var boss_active := false
var boss_defeated := false
var boss_bar_visible := false
var limgrave_shown := false
var graveyard_shown := false
var ended := false
var bloodstain = null
var hp_chip := { v = 1.0, delay = 0.0 }
var boss_chip := { v = 1.0, delay = 0.0 }

var grace1: Dictionary
var grace2: Dictionary
var fog_interact: Dictionary
var lift_interact: Dictionary
var door_interact: Dictionary

var args := {}
var test_mode := false
var t := 0.0
var _shot_frames := 0


func _ready() -> void:
	GameInput.setup_actions()
	null_input = GameInput.new()
	null_input.enabled = false
	_parse_args()

	sfx = Sfx.new()
	add_child(sfx)
	world = CaveWorld.new()
	add_child(world)
	vfx = Vfx.new()
	add_child(vfx)
	player = PlayerCharacter.new()
	add_child(player)

	boss = EnemyCharacter.new()
	boss.setup("boss", 0, -99, 0)
	boss.id = "boss"
	add_child(boss)
	spawn_mobs()

	cam = Camera3D.new()
	cam.fov = 58
	cam.near = 0.1
	cam.far = 3200
	add_child(cam)
	cam.current = true

	_build_postfx()
	ui = GameUI.new()
	add_child(ui)
	ui.start_pressed.connect(start)
	ui.again_pressed.connect(func(): get_tree().reload_current_scene())
	ui.resume_pressed.connect(_resume)
	ui.set_flasks(3, 3)
	ui.set_runes(0)

	build_interactables()
	_apply_debug_params()

	if test_mode:
		_run_tests()


## film grain + vignette, drawn under the HUD (layer 4 vs the UI's 5)
func _build_postfx() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 4
	var rect := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = POST_SHADER
	var sm := ShaderMaterial.new()
	sm.shader = sh
	rect.material = sm
	layer.add_child(rect)
	add_child(layer)


func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--") and a.contains("="):
			args[a.substr(2, a.find("=") - 2)] = a.substr(a.find("=") + 1)
		elif a.begins_with("--"):
			args[a.substr(2)] = true
	test_mode = args.has("test")


# ------------------------------------------------------------------
func spawn_mobs() -> void:
	for m in mobs:
		m.queue_free()
		ui.remove_enemy_bar(m.id)
	mobs = []
	for s in MOB_SPAWNS:
		var e := EnemyCharacter.new()
		e.setup(s.type, s.x, s.z, s.yaw, s.dormant)
		e.id = uid
		uid += 1
		add_child(e)
		mobs.append(e)


func all_enemies() -> Array:
	if boss.alive or boss.death_t < 6:
		return mobs + [boss]
	return mobs


func build_interactables() -> void:
	var w := world

	# graces
	grace1 = w.make_grace(0, 2.2, "Cave of Knowledge")
	grace2 = w.make_grace(1.2, -71, "Stranded Graveyard")
	for g in [grace1, grace2]:
		w.add_interactable({
			pos = g.pos, radius = 2.2, label = "Rest at site of grace",
			action = rest_at_grace.bind(g),
		})

	# tutorial messages
	for m in MESSAGES:
		w.make_message(m.x, m.z)
		w.add_interactable({
			pos = Vector3(m.x, 0, m.z), radius = 1.7, label = "Read message",
			action = func():
				sfx.play("message")
				ui.tutorial(m.text),
		})

	# fog gate
	fog_interact = w.add_interactable({
		pos = Vector3(0, 0, -79.2), radius = 2.4, label = "Traverse the white mist",
		action = traverse_mist,
	})

	# lift lever
	lift_interact = w.add_interactable({
		pos = Vector3(0, 0, -115), radius = 2.4, label = "Activate lift",
		enabled = false,
		action = func():
			sfx.play("lever")
			sfx.play("lift_rumble")
			world.start_lift(),
	})

	# the great doors
	door_interact = w.add_interactable({
		pos = Vector3(0, 14, -130.2), radius = 2.8, label = "Open the great doors",
		enabled = false,
		action = func():
			sfx.play("door_creak")
			world.open_doors(),
	})


func _apply_debug_params() -> void:
	if args.has("open"):
		boss_defeated = true
		boss.alive = false
		boss.state = "dead"
		boss.death_t = 99
		boss.visible = false
		world.dissolve_fog()
		world.open_portcullis()
		world.portcullis.position.y = 4.6
		world.lift_y = 14
		world.lift.position.y = 14
		world.lift_state = "up"
		world.door_state = "opening"
		world._door_t = 0.999
	if args.has("pos"):
		var parts: PackedFloat64Array = []
		for p in String(args.pos).split(","):
			parts.append(p.to_float())
		player.position = Vector3(parts[0], parts[2] if parts.size() > 2 else 0.0, parts[1])
	if args.has("autostart") or test_mode:
		start(true)


func start(auto := false) -> void:
	if state != "title":
		return
	sfx.ensure()
	sfx.start_ambient()
	ui.title_screen.visible = false
	ui.show_hud(true)
	state = "playing"
	play_t = 0
	if not auto:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		ui.set_fader_black()
		ui.fade(false, 1400)
		_delayed_area_name()
	if args.has("boss"):
		traverse_mist()


func _delayed_area_name() -> void:
	await get_tree().create_timer(0.6).timeout
	ui.center("Cave of Knowledge", "area", 3.4)


# ------------------------------------------------------------------
func rest_at_grace(g: Dictionary) -> void:
	var p := player
	p.hp = p.max_hp
	p.stamina = p.max_stamina
	p.flasks = p.max_flasks
	checkpoint = { x = g.pos.x, z = g.pos.z + 1.2, yaw = PI }
	spawn_mobs()
	sfx.play("grace")
	if not g.discovered:
		g.discovered = true
		ui.center("LOST GRACE DISCOVERED", "felled", 2.6)
		_grace_name_later(g)
	else:
		ui.center("HP and flasks restored", "notice", 1.8)


func _grace_name_later(g: Dictionary) -> void:
	await get_tree().create_timer(2.8).timeout
	ui.center(g.name, "area", 2.4)


func traverse_mist() -> void:
	if boss_active or boss_defeated:
		return
	controls_locked = true
	fog_interact.enabled = false
	await ui.fade(true, 380)
	player.position = Vector3(0, 0, -85.2)
	player.yaw = PI
	player.vis_yaw = PI
	boss_active = true
	await ui.fade(false, 380)
	controls_locked = false
	sfx.play("boss_roar")
	ui.show_boss(boss.enemy_name)
	boss_bar_visible = true
	boss_chip = { v = 1.0, delay = 0.0 }
	sfx.start_boss_music()
	await get_tree().create_timer(0.75).timeout
	if boss_active and boss.state == "waiting":
		boss.state = "chase"
		boss.state_t = 0


func reset_boss_fight() -> void:
	boss_active = false
	boss_bar_visible = false
	ui.hide_boss()
	sfx.stop_boss_music()
	world.restore_fog()
	fog_interact.enabled = true
	var b := boss
	b.hp = b.max_hp
	b.phase = 1
	b.alive = true
	b.state = "waiting"
	b.state_t = 0
	b.cool = 1
	b.position = Vector3(b.home.x, 0, b.home.z)
	b.yaw = b.home.yaw
	b.vis_yaw = b.home.yaw


func on_enemy_death(e: EnemyCharacter) -> void:
	if e.is_boss:
		boss_active = false
		boss_defeated = true
		sfx.stop_boss_music()
		_boss_death_sequence()
	_award_runes(e)


func _boss_death_sequence() -> void:
	await get_tree().create_timer(0.6).timeout
	sfx.play("felled")
	ui.center("GREAT ENEMY FELLED", "felled", 3.6)
	await get_tree().create_timer(1.8).timeout
	boss_bar_visible = false
	ui.hide_boss()
	world.dissolve_fog()
	world.open_portcullis()
	lift_interact.enabled = true
	sfx.play("thud")


func _award_runes(e: EnemyCharacter) -> void:
	await get_tree().create_timer(0.5).timeout
	player.runes += e.cfg.runes
	runes_earned += e.cfg.runes
	sfx.play("rune_pickup")


func on_player_death() -> void:
	deaths += 1
	if player.runes > 0:
		drop_bloodstain()
	if boss_active:
		reset_boss_fight()
	state = "dead"
	sfx.play("died")
	_death_sequence()


func _death_sequence() -> void:
	await get_tree().create_timer(0.5).timeout
	ui.center("YOU DIED", "died", 2.8)
	await get_tree().create_timer(2.9).timeout
	await ui.fade(true, 800)
	player.respawn(checkpoint.x, checkpoint.z, checkpoint.yaw)
	spawn_mobs()
	ui.clear_enemy_bars()
	ui.set_lock_dot(0, 0, false)
	cam_yaw = checkpoint.yaw
	cam_pitch = 0.24
	state = "playing"
	await ui.fade(false, 800)


func drop_bloodstain() -> void:
	if bloodstain == null:
		var spr := U.glow_quad(Color8(190, 255, 190, 242), Color8(60, 140, 70, 0), Vector2(1.0, 1.0))
		add_child(spr)
		bloodstain = { spr = spr, value = 0, active = false }
	var b: Dictionary = bloodstain
	b.spr.visible = true
	b.spr.position = Vector3(player.position.x, player.position.y + 0.45, player.position.z)
	b.value = player.runes
	b.active = true
	player.runes = 0


# ------------------------------------------------------------------
func shake(n: float) -> void:
	shake_t = maxf(shake_t, n)


func hitstop(n: float) -> void:
	hitstop_t = maxf(hitstop_t, n)


func make_ctx(active_input: GameInput) -> Dictionary:
	return {
		input = active_input,
		cam_yaw = cam_yaw,
		world = world,
		enemies = all_enemies(),
		player = player,
		sfx = sfx,
		ui = ui,
		game = self,
	}


func update_lock_on() -> void:
	var p := player
	var enemies := all_enemies()
	if inp.pressed("lock_on") and state == "playing" and not paused:
		var candidates := enemies.filter(func(e):
			return e.alive and absf(e.position.y - p.position.y) < 2.5 \
				and U.dist_xz(e.position, p.position) < 22 \
				and e.state != "dormant" and e.state != "waiting")
		if candidates.is_empty():
			p.lock_target = null
		elif p.lock_target == null:
			candidates.sort_custom(func(a, b):
				return U.dist_xz(a.position, p.position) < U.dist_xz(b.position, p.position))
			p.lock_target = candidates[0]
		else:
			var i := candidates.find(p.lock_target)
			if i == -1:
				p.lock_target = candidates[0]
			elif candidates.size() > 1:
				p.lock_target = candidates[(i + 1) % candidates.size()]
			else:
				p.lock_target = null
	var tgt = p.lock_target
	if tgt != null and (not tgt.alive or U.dist_xz(tgt.position, p.position) > 26):
		if not tgt.alive:
			var near := all_enemies().filter(func(e):
				return e.alive and U.dist_xz(e.position, p.position) < 12 \
					and absf(e.position.y - p.position.y) < 2.5)
			p.lock_target = near[0] if not near.is_empty() else null
		else:
			p.lock_target = null


func update_camera(dt: float) -> void:
	var p := player
	if not paused and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		cam_yaw -= inp.dx * 0.0022
		cam_pitch = clampf(cam_pitch + inp.dy * 0.0022, -0.3, 1.15)
	if p.lock_target != null:
		var want := U.dir_yaw(p.position, p.lock_target.position)
		cam_yaw = U.angle_lerp(cam_yaw, want, dt * 4.5)
		cam_pitch += (0.3 - cam_pitch) * minf(1.0, dt * 3)

	var target := Vector3(p.position.x, p.position.y + 1.65, p.position.z)
	var f := Vector3(sin(cam_yaw), 0, cos(cam_yaw))
	var desired := target - f * (cam_dist * cos(cam_pitch))
	desired.y += cam_dist * sin(cam_pitch)

	# pull the camera in if the line of sight leaves walkable space
	var steps := 14
	var k := 1.0
	for i in range(3, steps + 1):
		var q := float(i) / steps
		var sx := target.x + (desired.x - target.x) * q
		var sz := target.z + (desired.z - target.z) * q
		if world.floor_at(sx, sz, p.position.y, 0.18, true) == null:
			k = float(i - 1) / steps
			break
	var cpos := target.lerp(desired, maxf(0.18, k))
	var floor_here = world.floor_at(cpos.x, cpos.z, p.position.y, 0.1, true)
	if floor_here != null:
		cpos.y = minf(cpos.y, float(floor_here) + 5.4)
		cpos.y = maxf(cpos.y, float(floor_here) + 0.4)
	if shake_t > 0:
		shake_t = maxf(0.0, shake_t - dt * 1.6)
		cpos += Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5) * shake_t * 0.3
	if cpos.distance_to(target) > 0.001:
		cam.look_at_from_position(cpos, target, Vector3.UP)


func update_interactions() -> void:
	if state != "playing" or controls_locked:
		ui.prompt(null)
		return
	var p := player

	if ui.tutorial_open():
		ui.prompt(null)
		if inp.pressed("interact"):
			ui.tutorial(null)
		return

	lift_interact.enabled = boss_defeated and world.lift_state == "down"
	lift_interact.pos = Vector3(lift_interact.pos.x, world.lift_y, lift_interact.pos.z)
	door_interact.enabled = world.door_state == "closed" and boss_defeated
	fog_interact.enabled = not boss_active and not boss_defeated

	var best = null
	var best_d := 1e9
	for it in world.interactables:
		if not it.enabled:
			continue
		var d := U.dist_xz(it.pos, p.position)
		if d < it.radius and absf(it.pos.y - p.position.y) < 2.5 and d < best_d:
			best = it
			best_d = d
	if best != null and p.alive and not p.busy():
		ui.prompt("E — %s" % best.label)
		if inp.pressed("interact"):
			best.action.call()
	else:
		ui.prompt(null)


func separation() -> void:
	var chars: Array = ([player] + all_enemies()).filter(func(c):
		return c.alive and c.state != "dormant")
	for i in chars.size():
		for j in range(i + 1, chars.size()):
			var a: Node3D = chars[i]
			var b: Node3D = chars[j]
			if absf(a.position.y - b.position.y) > 2:
				continue
			var dx: float = b.position.x - a.position.x
			var dz: float = b.position.z - a.position.z
			var d := Vector2(dx, dz).length()
			var min_d: float = a.radius + b.radius
			if d > 0.0001 and d < min_d:
				var push := (min_d - d) / 2
				var nx := dx / d
				var nz := dz / d
				world.try_move(a, -nx * push, -nz * push, a.position.y)
				world.try_move(b, nx * push, nz * push, b.position.y)


func project(v: Vector3) -> Dictionary:
	return {
		x = cam.unproject_position(v).x,
		y = cam.unproject_position(v).y,
		behind = cam.is_position_behind(v),
	}


static func _chip(c: Dictionary, frac: float, dt: float) -> float:
	if frac < c.v - 0.001:
		c.delay -= dt
		if c.delay <= 0:
			c.v = maxf(frac, c.v - dt * 0.5)
	else:
		c.v = frac
		c.delay = 0.55
	return c.v


func update_hud(dt: float) -> void:
	var p := player
	ui.set_hp(p.hp_frac(), _chip(hp_chip, p.hp_frac(), dt))
	ui.set_stamina(p.stamina / p.max_stamina)
	ui.set_flasks(p.flasks, p.max_flasks)
	ui.set_runes(p.runes)

	if boss_bar_visible:
		var bf := maxf(0.0, boss.hp / boss.max_hp)
		ui.set_boss(bf, _chip(boss_chip, bf, dt))

	# small hp bars over recently-damaged mobs
	var now := Time.get_ticks_msec() / 1000.0
	for e in mobs:
		var show: bool = e.alive and now - e.last_damaged < 5
		if not show:
			ui.enemy_bar(e.id, 0, 0, 0, false)
			continue
		var head := Vector3(e.position.x, e.position.y + 2.1 * e.cfg.scale, e.position.z)
		var s := project(head)
		ui.enemy_bar(e.id, s.x, s.y, e.hp / e.max_hp, not s.behind)

	# lock-on reticle
	var tgt = p.lock_target
	if tgt != null and tgt.alive:
		var s := project(Vector3(tgt.position.x, tgt.position.y + 1.35 * tgt.cfg.scale, tgt.position.z))
		ui.set_lock_dot(s.x, s.y, not s.behind)
	else:
		ui.set_lock_dot(0, 0, false)


func update_triggers() -> void:
	var p := player

	# bloodstain pickup
	var b = bloodstain
	if b != null and b.active and p.alive \
			and U.dist_xz(b.spr.position, p.position) < 1.2 \
			and absf(b.spr.position.y - p.position.y) < 2:
		b.active = false
		b.spr.visible = false
		p.runes += b.value
		sfx.play("rune_pickup")
		ui.center("Runes recovered", "notice", 1.5)

	# lift arrival
	if world.lift_state == "up" and not graveyard_shown and p.position.y > 12:
		graveyard_shown = true
		ui.center("Stranded Graveyard", "area", 3.0)

	# stepping out into Limgrave
	if world.door_state == "open" and not limgrave_shown and p.position.z < -133 and p.position.y > 12:
		limgrave_shown = true
		sfx.play("felled")
		ui.center("LIMGRAVE", "area", 4.5)
	if limgrave_shown and not ended and p.position.z < -141.5:
		end_game()


func end_game() -> void:
	ended = true
	state = "end"
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	ui.prompt(null)
	var mins := int(play_t / 60)
	var secs := str(int(play_t) % 60).pad_zeros(2)
	_show_end_later("Soldier of Godrick felled — the tutorial is complete.\nTime: %d:%s   ·   Deaths: %d   ·   Runes earned: %d" % [mins, secs, deaths, runes_earned])


func _show_end_later(stats: String) -> void:
	await get_tree().create_timer(1.5).timeout
	ui.show_end(stats)


# ------------------------------------------------------------------
func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		inp.dx += event.relative.x
		inp.dy += event.relative.y


func _pause_game() -> void:
	paused = true
	ui.show_paused(true)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _resume() -> void:
	paused = false
	ui.show_paused(false)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _process(delta: float) -> void:
	if test_mode:
		return
	if Input.is_action_just_pressed("ui_cancel"):
		if ui.tutorial_open():
			ui.tutorial(null)
		elif state == "playing" and not paused:
			_pause_game()
	var dt := minf(0.05, delta)
	if paused:
		dt = 0.0
	tick(dt)
	inp.end_frame()
	# debug: --shot=path.png saves a screenshot after a few frames and quits
	if args.has("shot"):
		_shot_frames += 1
		if _shot_frames == 30:
			get_viewport().get_texture().get_image().save_png(String(args.shot))
			get_tree().quit()


func tick(dt: float) -> void:
	if hitstop_t > 0:
		hitstop_t -= dt
		dt *= 0.12
	t += dt
	if state == "playing":
		play_t += dt

	world.update(dt, t, player.position)

	if state != "title":
		var playing := state == "playing" and not paused
		var p_input := inp if playing and not controls_locked and not ui.tutorial_open() else null_input
		var ctx := make_ctx(p_input)

		update_lock_on()
		player.update_char(dt, ctx)
		for e in all_enemies():
			e.update_char(dt, ctx)
		separation()
		update_interactions()
		update_triggers()
		update_hud(dt)

	update_camera(dt)


# ------------------------------------------------------------------
# headless smoke test: godot --headless -- --test
# Steps the sim deterministically; results are printed as PASS/FAIL.
# ------------------------------------------------------------------
func _step(secs: float) -> void:
	for i in int(round(secs * 60)):
		tick(1.0 / 60.0)


func _run_tests() -> void:
	await get_tree().process_frame
	var ctx := make_ctx(null_input)
	_step(0.5)

	# T1: player melee connects
	var e: EnemyCharacter = mobs[0]
	player.position = Vector3(e.position.x, 0, e.position.z + 1.3)
	player.yaw = PI
	player.vis_yaw = PI
	player.start_attack("light1", 0.62)
	_step(0.8)
	print("T1 player-hits-enemy: %s hp=%s" % ["PASS" if e.hp < e.max_hp else "FAIL", e.hp])

	# T2/T3: enemy aggros and lands a hit on a passive player
	_step(5)
	print("T2 enemy-aggro: %s state=%s" % ["PASS" if e.state != "idle" else "FAIL", e.state])
	print("T3 player-damaged: %s hp=%d" % ["PASS" if player.hp < player.max_hp else "FAIL", roundi(player.hp)])

	# T4: boss fight starts after traversing the mist
	player.hp = player.max_hp
	await traverse_mist()
	await get_tree().create_timer(0.9).timeout
	_step(1.5)
	print("T4 boss-active: %s bstate=%s" % ["PASS" if boss_active and boss.state != "waiting" else "FAIL", boss.state])

	# T5/T6: boss death opens the way and awards runes
	boss.take_damage(9999, ctx)
	await get_tree().create_timer(3.0).timeout
	_step(3)
	var gate_open := not world.has_blocker("portcullis") and not world.has_blocker("fog")
	print("T5 boss-death-unlocks: %s" % ["PASS" if boss_defeated and gate_open else "FAIL"])
	print("T6 runes-awarded: %s runes=%d" % ["PASS" if player.runes >= 400 else "FAIL", player.runes])

	# T7: lift carries the player up; T8: doors open and player reaches Limgrave
	player.position = Vector3(0, 0, -115)
	world.start_lift()
	_step(8)
	print("T7 lift-carries-player: %s lift=%.1f py=%.1f" % ["PASS" if world.lift_y >= 14 and player.position.y > 12 else "FAIL", world.lift_y, player.position.y])
	world.open_doors()
	_step(3.5)
	player.position = Vector3(0, 14, -134)
	_step(0.5)
	var doors_open := world.door_state == "open" and not world.has_blocker("doors")
	print("T8 doors-open+limgrave: %s door=%s" % ["PASS" if doors_open and limgrave_shown else "FAIL", world.door_state])

	# T9: player death → YOU DIED → respawn at checkpoint, bloodstain dropped
	player.position = Vector3(0, 0, -30)
	player.runes = 50
	player.take_damage(9999, Vector3.ZERO, ctx)
	await get_tree().create_timer(5.5).timeout
	_step(1)
	var stain_active: bool = bloodstain != null and bloodstain.active
	var respawned: bool = player.alive and player.hp == player.max_hp and deaths == 1 \
		and absf(player.position.z - checkpoint.z) < 0.5 and stain_active
	print("T9 death-respawn: %s alive=%s deaths=%d stain=%s" % ["PASS" if respawned else "FAIL", player.alive, deaths, stain_active])
	print("TESTS DONE")
	get_tree().quit()
