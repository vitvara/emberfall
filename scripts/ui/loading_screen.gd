class_name LoadingScreen
extends CanvasLayer
## Shown while the open world is built (HubWorld.setup): a dark painted backdrop, the place's name, the
## current step and a framed progress bar. HubWorld spreads its work over frames (await step()), so the
## window keeps drawing and answering the OS; the screen lifts only when every village is standing.

var _step: Label
var _bar: ProgressBar
var _text := ""
var _t := 0.0
const HINTS := [
	"Every village is built of its own stone, brick, timber or straw.",
	"Roads run two to four minutes' walk from one village to the next.",
	"Climb the mountains beside the road for the view.",
	"The deep river can only be crossed at the bridge.",
]


func _init() -> void:
	layer = 90
	process_mode = Node.PROCESS_MODE_ALWAYS
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP   # (nothing behind it takes clicks while loading)
	add_child(root)
	var bg := TextureRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.texture = _backdrop()
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	root.add_child(bg)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	box.anchor_left = 0.5
	box.anchor_right = 0.5
	box.anchor_top = 1.0
	box.anchor_bottom = 1.0
	box.offset_left = -330
	box.offset_right = 330
	box.offset_top = -210
	box.offset_bottom = -70
	box.add_theme_constant_override("separation", 12)
	root.add_child(box)
	var title := UITheme.title("The Prologue Isle", 40)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	_step = UITheme.title("Preparing the world", 20, UITheme.TEXT)
	_step.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_step)
	_bar = ProgressBar.new()
	_bar.custom_minimum_size = Vector2(660, 22)
	_bar.show_percentage = false
	_bar.max_value = 1.0
	_bar.add_theme_stylebox_override("background", UITheme.bar_bg())
	_bar.add_theme_stylebox_override("fill", UITheme.bar_fill(Color(0.85, 0.55, 0.2)))
	box.add_child(_bar)
	var hint := UITheme.title(HINTS[randi() % HINTS.size()], 16, UITheme.GOLD_DIM)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(hint)


func set_step(text: String, f: float) -> void:
	_text = text
	_step.text = text
	_bar.value = clampf(maxf(f, _bar.value), 0.0, 1.0)


func _process(delta: float) -> void:
	_t += delta
	_step.text = _text + ".".repeat(int(_t * 2.5) % 4)   # (moving dots: the game is alive)


## Fade out and free.
func finish() -> void:
	set_step("Ready", 1.0)
	var root: Control = get_child(0)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tw := create_tween()
	tw.tween_property(root, "modulate:a", 0.0, 0.6)
	tw.tween_callback(queue_free)


## A dark, warm vignette with soft painted clouds (made once, small, scaled up).
static func _backdrop() -> ImageTexture:
	var w := 320
	var h := 180
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGB8)
	var n := FastNoiseLite.new()
	n.frequency = 0.012
	n.fractal_octaves = 4
	var top := Color(0.08, 0.07, 0.09)
	var low := Color(0.2, 0.12, 0.07)
	for y in h:
		for x in w:
			var f := float(y) / h
			var c := top.lerp(low, smoothstep(0.2, 1.0, f))
			var cl := n.get_noise_2d(x, y * 1.8) * 0.5 + 0.5
			c = c.lerp(Color(0.32, 0.22, 0.14), smoothstep(0.55, 0.9, cl) * 0.5 * (1.0 - f * 0.5))
			var v := Vector2(x / float(w) - 0.5, y / float(h) - 0.5).length()
			c = c.darkened(smoothstep(0.3, 0.75, v) * 0.7)
			img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)
