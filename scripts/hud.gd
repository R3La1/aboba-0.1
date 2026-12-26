extends CanvasLayer

@onready var cursor_hint: Label = $CursorHint

func _process(_delta: float) -> void:
	cursor_hint.visible = Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and DisplayServer.get_name() != "headless"
