class_name LongPress
extends Control
## Detects a left click held still, and draws its progress under the cursor.

signal triggered(position: Vector2)

const DURATION := 0.6                     # seconds
const VISIBLE_AFTER := 0.15               # no ring on ordinary clicks
const TOLERANCE := 8.0                    # pixels

var _pressed := false
var _start := Vector2.ZERO
var _time := 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## Only sees events the interface did not use. Never consumes them.
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT and event.pressed and not event.shift_pressed:
			_pressed = true
			_start = event.position
			_time = 0.0
		else:
			cancel()
	elif event is InputEventMouseMotion and _pressed:
		if event.position.distance_to(_start) > TOLERANCE:
			cancel()


func _process(delta: float) -> void:
	if not _pressed:
		return
	# The release can be lost, for example over the interface.
	if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		cancel()
		return
	_time += delta
	queue_redraw()
	if _time >= DURATION:
		cancel()
		triggered.emit(_start)


func cancel() -> void:
	_pressed = false
	queue_redraw()


func _draw() -> void:
	if not _pressed or _time < VISIBLE_AFTER:
		return
	var progress := (_time - VISIBLE_AFTER) / (DURATION - VISIBLE_AFTER)
	draw_arc(_start, 22.0, 0.0, TAU, 48, Color(0, 0, 0, 0.5), 6.0, true)
	draw_arc(_start, 22.0, -PI / 2.0, -PI / 2.0 + TAU * progress, 48, Color.WHITE, 3.0, true)
