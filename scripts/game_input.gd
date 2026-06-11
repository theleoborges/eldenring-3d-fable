class_name GameInput
extends RefCounted
## Thin wrapper over Godot's Input singleton so the game can swap in a
## disabled instance (the JS nullInput) while control is locked.

var enabled := true
var dx := 0.0
var dy := 0.0


static func setup_actions() -> void:
	_key("move_forward", KEY_W)
	_key("move_back", KEY_S)
	_key("move_left", KEY_A)
	_key("move_right", KEY_D)
	_key("sprint", KEY_SHIFT)
	_key("roll", KEY_SPACE)
	_key("lock_on", KEY_Q)
	_key("flask", KEY_F)
	_key("interact", KEY_E)
	_mouse("attack", MOUSE_BUTTON_LEFT)
	_mouse("guard", MOUSE_BUTTON_RIGHT)


static func _key(action: String, key: Key) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action)
	var ev := InputEventKey.new()
	ev.physical_keycode = key
	InputMap.action_add_event(action, ev)


static func _mouse(action: String, btn: MouseButton) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action)
	var ev := InputEventMouseButton.new()
	ev.button_index = btn
	InputMap.action_add_event(action, ev)


func held(action: String) -> bool:
	return enabled and Input.is_action_pressed(action)


func pressed(action: String) -> bool:
	return enabled and Input.is_action_just_pressed(action)


## direction in input space: x = strafe right, y = forward
func move_vec() -> Vector2:
	if not enabled:
		return Vector2.ZERO
	var x := 0.0
	var y := 0.0
	if Input.is_action_pressed("move_forward"):
		y += 1.0
	if Input.is_action_pressed("move_back"):
		y -= 1.0
	if Input.is_action_pressed("move_left"):
		x -= 1.0
	if Input.is_action_pressed("move_right"):
		x += 1.0
	var l := Vector2(x, y).length()
	return Vector2(x / l, y / l) if l > 0.0 else Vector2.ZERO


func end_frame() -> void:
	dx = 0.0
	dy = 0.0
