class_name Cursors
## The game's painted mouse cursors (art/tex/cursors.py -> assets/ui/cursors): a gilded arrow with an ember,
## a sword over enemies and a rune ring while placing a ground skill. PlayerController picks one each frame.

const HOTSPOT := {"point": Vector2(1, 1), "attack": Vector2(1, 1), "aim": Vector2(16, 16)}

static var _kind := ""
static var _tex := {}


## Shows that cursor (point, attack or aim); a no-op when it is already showing.
static func use(kind: String) -> void:
	if kind == _kind:
		return
	_kind = kind
	if kind == "hand":   # (the system pointing hand: no painted cursor)
		Input.set_custom_mouse_cursor(null, Input.CURSOR_ARROW)
		Input.set_custom_mouse_cursor(null, Input.CURSOR_POINTING_HAND)
		Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND)
		return
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	Input.set_custom_mouse_cursor(_texture("point"), Input.CURSOR_POINTING_HAND, HOTSPOT["point"])
	Input.set_custom_mouse_cursor(_texture(kind), Input.CURSOR_ARROW, HOTSPOT[kind])


## Called once at start: the arrow everywhere, buttons and links included (text fields keep the I-beam).
static func setup() -> void:
	Input.set_custom_mouse_cursor(_texture("point"), Input.CURSOR_POINTING_HAND, HOTSPOT["point"])
	use("point")


static func _texture(kind: String) -> Texture2D:
	if not _tex.has(kind):
		_tex[kind] = load("res://assets/ui/cursors/%s.png" % kind)
	return _tex[kind]


## Quitting: the system cursors back (the display server keeps a custom cursor's texture until then, past
## the renderer: leaked textures at exit).
static func release() -> void:
	Input.set_custom_mouse_cursor(null, Input.CURSOR_ARROW)
	Input.set_custom_mouse_cursor(null, Input.CURSOR_POINTING_HAND)
	_kind = ""
	_tex.clear()
