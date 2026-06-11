class_name GameUI
extends CanvasLayer
## HUD + menus, all built in code — port of the DOM/CSS layer.

signal start_pressed
signal again_pressed
signal resume_pressed

const GOLD := 0xc8a96e
const GOLD_DIM := 0x8a744c
const PARCHMENT := 0xd8c9a8

var hud: Control
var _hp: Dictionary
var _st: Dictionary
var _boss: Dictionary
var flasks_box: HBoxContainer
var runes_panel: PanelContainer
var rune_count: Label
var bossbar: Control
var boss_name_label: Label
var prompt_label: Label
var center_box: Control
var center_band: ColorRect
var center_label: Label
var tutorial_panel: Control
var tutorial_text: RichTextLabel
var vignette: TextureRect
var fader: ColorRect
var enemy_bars_root: Control
var lockdot: TextureRect
var title_screen: Control
var end_screen: Control
var end_bg: ColorRect
var end_stats: Label
var paused_panel: Control

var _ebars := {}
var _center_gen := 0
var _vin_gen := 0
var _last_flasks := -1
var _last_runes := -1
var _fade_tween: Tween


func _ready() -> void:
	layer = 5
	_build_hud()
	_build_center()
	_build_tutorial()
	_build_overlays()
	_build_title()
	_build_paused()
	_build_end()


# ---------------------------------------------------------------------------
# construction helpers
# ---------------------------------------------------------------------------
static func _full_rect(c: Control) -> void:
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE


static func _label(text: String, size: int, color: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", U.hexc(color))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _make_bar(w: float, h: float, fill_top: int, fill_bottom: int, chip_color: int) -> Dictionary:
	var bg := Panel.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.031, 0.024, 0.82)
	sb.border_color = U.hexc(0x5a4a32)
	sb.set_border_width_all(1)
	bg.add_theme_stylebox_override("panel", sb)
	bg.size = Vector2(w, h)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var chip: ColorRect = null
	if chip_color >= 0:
		chip = ColorRect.new()
		chip.color = U.hexc(chip_color)
		chip.position = Vector2(1, 1)
		chip.size = Vector2(w - 2, h - 2)
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bg.add_child(chip)
	var fill := TextureRect.new()
	var fg := Gradient.new()
	fg.offsets = PackedFloat32Array([0.0, 1.0])
	fg.colors = PackedColorArray([U.hexc(fill_top), U.hexc(fill_bottom)])
	var ft := GradientTexture2D.new()
	ft.gradient = fg
	ft.fill_from = Vector2(0, 0)
	ft.fill_to = Vector2(0, 1)
	fill.texture = ft
	fill.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	fill.stretch_mode = TextureRect.STRETCH_SCALE
	fill.position = Vector2(1, 1)
	fill.size = Vector2(w - 2, h - 2)
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.add_child(fill)
	return { bg = bg, fill = fill, chip = chip, w = w, h = h }


func _build_hud() -> void:
	hud = Control.new()
	_full_rect(hud)
	hud.visible = false
	add_child(hud)

	# status: hp / stamina / flasks (top left)
	_hp = _make_bar(270, 12, 0xc33b2e, 0x7d1f16, 0xd8c050)
	_hp.bg.position = Vector2(26, 22)
	hud.add_child(_hp.bg)
	_st = _make_bar(200, 9, 0x3f7d4a, 0x28522f, -1)
	_st.bg.position = Vector2(26, 40)
	hud.add_child(_st.bg)
	flasks_box = HBoxContainer.new()
	flasks_box.position = Vector2(26, 59)
	flasks_box.add_theme_constant_override("separation", 6)
	flasks_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(flasks_box)

	# runes (bottom right)
	runes_panel = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.027, 0.02, 0.75)
	sb.border_color = U.hexc(0x5a4a32)
	sb.set_border_width_all(1)
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	runes_panel.add_theme_stylebox_override("panel", sb)
	runes_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 9)
	row.alignment = BoxContainer.ALIGNMENT_END
	row.custom_minimum_size = Vector2(110, 0)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var glyph_holder := CenterContainer.new()
	glyph_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var glyph := ColorRect.new()
	glyph.color = U.hexc(0x9b8a64)
	glyph.custom_minimum_size = Vector2(9, 9)
	glyph.pivot_offset = Vector2(4.5, 4.5)
	glyph.rotation_degrees = 45
	glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glyph_holder.add_child(glyph)
	row.add_child(glyph_holder)
	rune_count = _label("0", 21, 0xd6c08c)
	row.add_child(rune_count)
	runes_panel.add_child(row)
	# anchor a zero-size holder to the bottom-right corner; the panel hangs off it
	var holder := Control.new()
	holder.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	holder.offset_left = -26
	holder.offset_top = -22
	holder.offset_right = -26
	holder.offset_bottom = -22
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(runes_panel)
	hud.add_child(holder)
	runes_panel.resized.connect(func(): runes_panel.position = -runes_panel.size)

	# boss bar (bottom center)
	bossbar = Control.new()
	bossbar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	bossbar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bossbar.visible = false
	boss_name_label = _label("Soldier of Godrick", 23, 0xe2cf9a)
	boss_name_label.position = Vector2(-358, -95)
	bossbar.add_child(boss_name_label)
	_boss = _make_bar(720, 10, 0xb8a14c, 0x6e5a1d, 0xefe6c0)
	_boss.bg.position = Vector2(-360, -62)
	bossbar.add_child(_boss.bg)
	hud.add_child(bossbar)

	# interaction prompt
	prompt_label = _label("", 21, 0xe6d7ae)
	prompt_label.set_anchors_preset(Control.PRESET_TOP_WIDE)
	prompt_label.anchor_top = 0.83
	prompt_label.anchor_bottom = 0.83
	prompt_label.offset_bottom = 40
	prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt_label.visible = false
	hud.add_child(prompt_label)

	# small enemy hp bars + lock-on dot
	enemy_bars_root = Control.new()
	_full_rect(enemy_bars_root)
	hud.add_child(enemy_bars_root)
	lockdot = TextureRect.new()
	lockdot.texture = U.radial_tex(Color8(255, 248, 224, 255), Color8(200, 169, 110, 0), 32)
	lockdot.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	lockdot.size = Vector2(16, 16)
	lockdot.pivot_offset = Vector2(8, 8)
	lockdot.rotation_degrees = 45
	lockdot.visible = false
	lockdot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(lockdot)


func _build_center() -> void:
	center_box = Control.new()
	center_box.set_anchors_preset(Control.PRESET_TOP_WIDE)
	center_box.offset_top = 200
	center_box.offset_bottom = 340
	center_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center_box.modulate.a = 0.0
	center_box.visible = false
	add_child(center_box)
	center_band = ColorRect.new()
	center_band.color = Color(0, 0, 0, 0.58)
	center_band.set_anchors_preset(Control.PRESET_FULL_RECT)
	center_band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center_box.add_child(center_band)
	center_label = _label("", 96, 0x8c1812)
	center_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	center_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	center_box.add_child(center_label)


func _build_tutorial() -> void:
	tutorial_panel = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.05, 0.035, 0.96)
	sb.border_color = U.hexc(0x6a5638)
	sb.set_border_width_all(1)
	sb.content_margin_left = 34
	sb.content_margin_right = 34
	sb.content_margin_top = 26
	sb.content_margin_bottom = 26
	tutorial_panel.add_theme_stylebox_override("panel", sb)
	tutorial_panel.set_anchors_preset(Control.PRESET_CENTER)
	tutorial_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	tutorial_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	tutorial_panel.visible = false
	tutorial_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var title := _label("M E S S A G E", 15, GOLD_DIM)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	tutorial_text = RichTextLabel.new()
	tutorial_text.bbcode_enabled = true
	tutorial_text.fit_content = true
	tutorial_text.custom_minimum_size = Vector2(500, 0)
	tutorial_text.add_theme_font_size_override("normal_font_size", 23)
	tutorial_text.add_theme_font_size_override("bold_font_size", 23)
	tutorial_text.add_theme_color_override("default_color", U.hexc(PARCHMENT))
	tutorial_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(tutorial_text)
	var close := _label("E — close", 14, 0x776348)
	close.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(close)
	tutorial_panel.add_child(v)
	add_child(tutorial_panel)


func _build_overlays() -> void:
	vignette = TextureRect.new()
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.52, 1.0])
	g.colors = PackedColorArray([Color(0.47, 0.04, 0.02, 0.0), Color(0.47, 0.04, 0.02, 0.55)])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 256
	t.height = 256
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(0.5, -0.21)
	vignette.texture = t
	_full_rect(vignette)
	vignette.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	vignette.stretch_mode = TextureRect.STRETCH_SCALE
	vignette.modulate.a = 0.0
	add_child(vignette)

	fader = ColorRect.new()
	fader.color = Color.BLACK
	_full_rect(fader)
	fader.modulate.a = 0.0
	add_child(fader)


func _styled_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.16, 0.13, 0.07, 0.5)
	sb.border_color = U.hexc(0x6a5638)
	sb.set_border_width_all(1)
	sb.content_margin_left = 42
	sb.content_margin_right = 42
	sb.content_margin_top = 12
	sb.content_margin_bottom = 12
	var sbh: StyleBoxFlat = sb.duplicate()
	sbh.border_color = U.hexc(GOLD)
	b.add_theme_stylebox_override("normal", sb)
	b.add_theme_stylebox_override("hover", sbh)
	b.add_theme_stylebox_override("pressed", sbh)
	b.add_theme_font_size_override("font_size", 22)
	b.add_theme_color_override("font_color", U.hexc(0xe8d6a4))
	b.add_theme_color_override("font_hover_color", U.hexc(0xfff3cf))
	return b


func _menu_bg() -> Control:
	var p := Control.new()
	p.set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := TextureRect.new()
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.7])
	g.colors = PackedColorArray([U.hexc(0x17130c), U.hexc(0x060504)])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 256
	t.height = 256
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.3)
	t.fill_to = Vector2(0.5, 1.1)
	bg.texture = t
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(bg)
	return p


func _build_title() -> void:
	title_screen = _menu_bg()
	add_child(title_screen)
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	title_screen.add_child(cc)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	cc.add_child(v)

	var title := _label("E L D E N   R I N G", 72, 0xe8d6a4)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	var sub := _label("Cave of Knowledge — a Godot tribute", 19, 0x9b8a64)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)
	v.add_child(_spacer(14))

	var card := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.055, 0.047, 0.03, 0.6)
	sb.border_color = U.hexc(0x4a3d28)
	sb.set_border_width_all(1)
	sb.content_margin_left = 22
	sb.content_margin_right = 22
	sb.content_margin_top = 14
	sb.content_margin_bottom = 14
	card.add_theme_stylebox_override("panel", sb)
	var cv := VBoxContainer.new()
	cv.add_theme_constant_override("separation", 6)
	for l in [
		_label("V A G A B O N D", 24, 0xd9bf7f),
		_label("A knight exiled from their homeland to wander.\nA solid, armor-clad origin.", 16, 0xa08c62),
		_label("Longsword  ·  Heater Shield  ·  Flask of Crimson Tears ×3", 16, 0xc2ad7f),
	]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cv.add_child(l)
	card.add_child(cv)
	v.add_child(card)
	v.add_child(_spacer(14))

	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 3)
	var pairs := [
		["W A S D", "Move"], ["Mouse", "Camera"],
		["Shift (hold)", "Sprint"], ["Space", "Dodge roll"],
		["Left click", "Attack"], ["Right click (hold)", "Guard"],
		["Q", "Lock on"], ["F", "Flask of Crimson Tears"],
		["E", "Interact"], ["", ""],
	]
	for pr in pairs:
		var k := _label(pr[0], 16, 0xefe0b4)
		k.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		k.custom_minimum_size = Vector2(150, 0)
		grid.add_child(k)
		var d := _label(pr[1], 16, GOLD_DIM)
		d.custom_minimum_size = Vector2(150, 0)
		grid.add_child(d)
	var gw := CenterContainer.new()
	gw.add_child(grid)
	v.add_child(gw)
	v.add_child(_spacer(20))

	var btn := _styled_button("TOUCH GRACE — BEGIN")
	var bw := CenterContainer.new()
	bw.add_child(btn)
	v.add_child(bw)
	btn.pressed.connect(func(): start_pressed.emit())

	var foot := _label("A fan-made, non-commercial homage. Foul Tarnished, prove thyself.", 13, 0x5d4f38)
	foot.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_spacer(16))
	v.add_child(foot)


static func _spacer(h: float) -> Control:
	var s := Control.new()
	s.custom_minimum_size = Vector2(0, h)
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return s


func _build_paused() -> void:
	paused_panel = Control.new()
	paused_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.016, 0.012, 0.008, 0.78)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	paused_panel.add_child(bg)
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var t := _label("P A U S E D", 42, 0xd9bf7f)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var h := _label("Click to resume", 17, GOLD_DIM)
	h.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(h)
	cc.add_child(v)
	paused_panel.add_child(cc)
	paused_panel.visible = false
	paused_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	paused_panel.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed:
			resume_pressed.emit())
	add_child(paused_panel)


func _build_end() -> void:
	end_screen = Control.new()
	end_screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	end_bg = ColorRect.new()
	end_bg.color = Color(0.012, 0.008, 0.004, 0.0)
	end_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	end_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	end_screen.add_child(end_bg)
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	end_screen.add_child(cc)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	cc.add_child(v)
	var t := _label("L I M G R A V E   A W A I T S", 58, 0xe8d6a4)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var q := _label("“Arise now, ye Tarnished. Ye dead, who yet live.”", 20, 0xa08c62)
	q.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(q)
	end_stats = _label("", 19, 0xc2ad7f)
	end_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(end_stats)
	v.add_child(_spacer(18))
	var btn := _styled_button("BEGIN ANEW")
	var bw := CenterContainer.new()
	bw.add_child(btn)
	v.add_child(bw)
	btn.pressed.connect(func(): again_pressed.emit())
	end_screen.visible = false
	add_child(end_screen)


# ---------------------------------------------------------------------------
# runtime API (mirrors the JS UI class)
# ---------------------------------------------------------------------------
func show_hud(v: bool) -> void:
	hud.visible = v


static func _set_fill(bar: Dictionary, frac: float) -> void:
	bar.fill.size = Vector2((bar.w - 2) * clampf(frac, 0.0, 1.0), bar.h - 2)


static func _set_chip(bar: Dictionary, frac: float) -> void:
	if bar.chip != null:
		bar.chip.size = Vector2((bar.w - 2) * clampf(frac, 0.0, 1.0), bar.h - 2)


func set_hp(frac: float, chip_frac: float) -> void:
	_set_fill(_hp, frac)
	_set_chip(_hp, chip_frac)


func set_stamina(frac: float) -> void:
	_set_fill(_st, frac)


func set_flasks(n: int, max_n: int) -> void:
	if n == _last_flasks:
		return
	_last_flasks = n
	for c in flasks_box.get_children():
		c.queue_free()
	for i in max_n:
		var f := Panel.new()
		var sb := StyleBoxFlat.new()
		var filled := i < n
		sb.bg_color = U.hexc(0xa8232e) if filled else U.hexc(0x1c1714)
		sb.border_color = Color(U.hexc(0xcaa66a), 1.0 if filled else 0.45)
		sb.set_border_width_all(1)
		sb.corner_radius_top_left = 5
		sb.corner_radius_top_right = 5
		sb.corner_radius_bottom_left = 8
		sb.corner_radius_bottom_right = 8
		f.add_theme_stylebox_override("panel", sb)
		f.custom_minimum_size = Vector2(16, 24)
		f.modulate.a = 1.0 if filled else 0.45
		f.mouse_filter = Control.MOUSE_FILTER_IGNORE
		flasks_box.add_child(f)


func set_runes(n: int) -> void:
	if n == _last_runes:
		return
	_last_runes = n
	rune_count.text = str(n)
	runes_panel.pivot_offset = runes_panel.size / 2
	runes_panel.scale = Vector2.ONE
	var tw := create_tween()
	tw.tween_property(runes_panel, "scale", Vector2(1.12, 1.12), 0.1)
	tw.tween_property(runes_panel, "scale", Vector2.ONE, 0.25)


func show_boss(name_: String) -> void:
	boss_name_label.text = name_
	bossbar.visible = true


func set_boss(frac: float, chip_frac: float) -> void:
	_set_fill(_boss, frac)
	_set_chip(_boss, chip_frac)


func hide_boss() -> void:
	bossbar.visible = false


func prompt(text) -> void:
	if text == null or text == "":
		prompt_label.visible = false
		return
	prompt_label.text = text
	prompt_label.visible = true


## cls: died | felled | area | notice
func center(text: String, cls: String, hold := 2.4) -> void:
	_center_gen += 1
	var gen := _center_gen
	var vp := get_viewport().get_visible_rect().size
	var y_frac := 0.42
	var half_h := 80.0
	match cls:
		"died":
			center_label.add_theme_font_size_override("font_size", 92)
			center_label.add_theme_color_override("font_color", U.hexc(0x8c1812))
			center_band.visible = true
		"felled":
			center_label.add_theme_font_size_override("font_size", 54)
			center_label.add_theme_color_override("font_color", U.hexc(0xd9bf7f))
			center_band.visible = true
			half_h = 55.0
		"area":
			center_label.add_theme_font_size_override("font_size", 54)
			center_label.add_theme_color_override("font_color", U.hexc(0xe3cf9c))
			center_band.visible = false
			y_frac = 0.30
			half_h = 55.0
		_:
			center_label.add_theme_font_size_override("font_size", 26)
			center_label.add_theme_color_override("font_color", U.hexc(0xe3cf9c))
			center_band.visible = false
			y_frac = 0.60
			half_h = 30.0
	center_label.text = text
	center_box.offset_top = vp.y * y_frac - half_h
	center_box.offset_bottom = vp.y * y_frac + half_h
	center_box.visible = true
	var tw_in := create_tween()
	tw_in.tween_property(center_box, "modulate:a", 1.0, 0.7)
	_center_hold(gen, hold)


func _center_hold(gen: int, hold: float) -> void:
	await get_tree().create_timer(hold).timeout
	if gen != _center_gen:
		return
	var tw := create_tween()
	tw.tween_property(center_box, "modulate:a", 0.0, 0.8)
	await tw.finished
	if gen == _center_gen:
		center_box.visible = false


func tutorial(bbcode) -> void:
	if bbcode == null or bbcode == "":
		tutorial_panel.visible = false
		return
	tutorial_text.text = "[center]%s[/center]" % bbcode
	tutorial_panel.visible = true


func tutorial_open() -> bool:
	return tutorial_panel.visible


func damage_flash() -> void:
	_vin_gen += 1
	var gen := _vin_gen
	vignette.modulate.a = 1.0
	await get_tree().create_timer(0.18).timeout
	if gen == _vin_gen:
		var tw := create_tween()
		tw.tween_property(vignette, "modulate:a", 0.0, 0.12)


func fade(to_black: bool, dur_ms := 600.0) -> void:
	if _fade_tween != null and _fade_tween.is_valid():
		_fade_tween.kill()
	_fade_tween = create_tween()
	_fade_tween.tween_property(fader, "modulate:a", 1.0 if to_black else 0.0, dur_ms / 1000.0)
	await _fade_tween.finished


func set_fader_black() -> void:
	if _fade_tween != null and _fade_tween.is_valid():
		_fade_tween.kill()
	fader.modulate.a = 1.0


# ---- small enemy hp bars, projected each frame ----
func enemy_bar(id, x: float, y: float, frac: float, visible_: bool) -> void:
	var d: Dictionary = _ebars.get(id, {})
	if not visible_:
		if not d.is_empty():
			d.bg.visible = false
		return
	if d.is_empty():
		var bg := Panel.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.04, 0.03, 0.024, 0.85)
		sb.border_color = Color(U.hexc(0x5a4a32), 0.9)
		sb.set_border_width_all(1)
		bg.add_theme_stylebox_override("panel", sb)
		bg.size = Vector2(64, 5)
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var fill := ColorRect.new()
		fill.color = U.hexc(0xb03126)
		fill.position = Vector2(1, 1)
		fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bg.add_child(fill)
		enemy_bars_root.add_child(bg)
		d = { bg = bg, fill = fill }
		_ebars[id] = d
	d.bg.visible = true
	d.bg.position = Vector2(x - 32, y - 2.5)
	d.fill.size = Vector2(62 * clampf(frac, 0.0, 1.0), 3)


func remove_enemy_bar(id) -> void:
	var d: Dictionary = _ebars.get(id, {})
	if not d.is_empty():
		d.bg.queue_free()
		_ebars.erase(id)


func clear_enemy_bars() -> void:
	for id in _ebars:
		_ebars[id].bg.queue_free()
	_ebars.clear()


func set_lock_dot(x: float, y: float, visible_: bool) -> void:
	lockdot.visible = visible_
	if visible_:
		lockdot.position = Vector2(x - 8, y - 8)


func show_paused(v: bool) -> void:
	paused_panel.visible = v


func show_end(stats: String) -> void:
	end_stats.text = stats
	end_screen.visible = true
	var tw := create_tween()
	tw.tween_property(end_bg, "color:a", 0.82, 2.0)
