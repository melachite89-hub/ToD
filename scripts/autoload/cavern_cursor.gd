# cavern_cursor.gd — res://scripts/autoload/cavern_cursor.gd
#
# Uses original cavern_cursor.png (1056x960, 264x240 per frame)
# Frames are resized to 64x64 in code to stay within Godot's cursor limit
#   Row 0 (frames  0– 3) : Idle    — frame 0 only, static
#   Row 1 (frames  4– 7) : Press   — plays on click down
#   Row 2 (frames  8–11) : Hold    — freezes on frame 8 while held
#   Row 3 (frames 12–15) : Release — plays on click up, returns to idle

extends Node

const SHEET_PATH  := "res://assets/ui/cursors/cavern_cursor.png"
const COLS        := 4
const ROWS        := 4
const FRAME_W     := 264
const FRAME_H     := 240
const CURSOR_SIZE := 64
const HOTSPOT     := Vector2(6, 2)
const ANIM_FPS    := 18.0

const IDLE_FRAME     := 0
const PRESS_FRAMES   := [4, 5, 6, 7]
const HOLD_FRAME     := 8
const RELEASE_FRAMES := [12, 13, 14, 15]

enum State { IDLE, PRESS, HOLD, RELEASE }

var _frames:      Array = []
var _state:       State = State.IDLE
var _anim_index:  int   = 0
var _anim_list:   Array = []
var _anim_timer:  Timer = null

func _ready() -> void:
	_build_frames()
	if _frames.is_empty():
		push_error("CavernCursor: failed to load sheet: " + SHEET_PATH)
		return
	_anim_timer = Timer.new()
	_anim_timer.wait_time = 1.0 / ANIM_FPS
	_anim_timer.autostart = false
	_anim_timer.one_shot  = false
	_anim_timer.timeout.connect(_on_tick)
	add_child(_anim_timer)
	_apply_frame(IDLE_FRAME)

func _build_frames() -> void:
	# Load the full sheet as an Image so we can crop and resize each frame
	var img: Image = Image.load_from_file(
		ProjectSettings.globalize_path(SHEET_PATH))
	if img == null:
		return
	for row in ROWS:
		for col in COLS:
			var cropped: Image = img.get_region(
				Rect2i(col * FRAME_W, row * FRAME_H, FRAME_W, FRAME_H))
			cropped.resize(CURSOR_SIZE, CURSOR_SIZE, Image.INTERPOLATE_LANCZOS)
			var tex := ImageTexture.create_from_image(cropped)
			_frames.append(tex)

func _input(event: InputEvent) -> void:
	if _frames.is_empty():
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_play(PRESS_FRAMES, State.PRESS)
		else:
			if _state == State.HOLD or _state == State.PRESS:
				_play(RELEASE_FRAMES, State.RELEASE)

func _play(frame_list: Array, new_state: State) -> void:
	_state      = new_state
	_anim_list  = frame_list
	_anim_index = 0
	_anim_timer.stop()
	_apply_frame(_anim_list[0])
	_anim_timer.start()

func _on_tick() -> void:
	_anim_index += 1
	if _anim_index >= _anim_list.size():
		match _state:
			State.PRESS:
				if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
					_state = State.HOLD
					_anim_timer.stop()
					_apply_frame(HOLD_FRAME)
				else:
					_go_idle()
			State.RELEASE:
				_go_idle()
		return
	_apply_frame(_anim_list[_anim_index])

func _go_idle() -> void:
	_state      = State.IDLE
	_anim_timer.stop()
	_anim_list  = []
	_anim_index = 0
	_apply_frame(IDLE_FRAME)

func _apply_frame(frame_idx: int) -> void:
	if frame_idx < 0 or frame_idx >= _frames.size():
		return
	Input.set_custom_mouse_cursor(_frames[frame_idx], Input.CURSOR_ARROW, HOTSPOT)
