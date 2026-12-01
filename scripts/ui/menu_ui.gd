class_name MenuUI
extends CanvasLayer
## The front end, laid out like an MMO's:
##   login    the 3D backdrop, the logo, and a small login box (account, password; the realm address lives
##            behind "Change Realm"); Play Offline and Exit in the corners
##   chars    character select: your heroes on the right, the chosen one standing in 3D, Enter World
##   create   character create: a class on the left, it in 3D, its details on the right, then a name
##   game_menu  Esc in the open world: Return to Game, War Party, Character Select, Log Out, Exit Game
##   party / rejoin  the War Party window and the Rejoin screen (online)
## Offline plays the same flow: its heroes are kept in client.cfg instead of on the realm (Net.my_chars).
## main.gd stands the chosen hero in front of the menu camera (preview_changed) and frames it (view_changed).

signal connect_requested(address: String, port: int)
signal login_requested(user: String, password: String)
signal register_requested(user: String, password: String)
signal play_requested(hero: Dictionary, autoplay: bool)   # {name, class}: Enter World
signal char_select_requested   # game menu: leave the world for character select
signal solo_raid_requested     # game menu, offline: face the dragon with bots
signal logout_requested
signal quit_requested
signal rejoin_requested
signal hub_requested  # close the overlay and walk the open world again
signal preview_changed(class_id: String)   # the hero to stand in 3D ("" = none)
signal preview_weight(weight: float)       # the create screen's build slider moved (main reshapes the hero, no rebuild)
signal view_changed(view: String)          # "login" | "hero" | "" (main frames the menu camera)

const CONFIG_PATH := "user://client.cfg"
const CLASS_ICONS := {
	"warden": "res://assets/icons/raise_shield.svg",
	"arms": "res://assets/icons/mortal_blow.svg",
	"oracle": "res://assets/icons/sanctuary.svg",
	"blademaster": "res://assets/icons/executioners_cut.svg",
	"arcanist": "res://assets/icons/frost_shard.svg",
}
const ROLE_NAMES := {"tank": "Tank", "healer": "Healer", "melee": "Melee DPS", "ranged": "Ranged DPS"}
const RESOURCE_NAMES := {"rage": "Rage", "mana": "Mana", "energy": "Energy"}
const HOME := "Millbrook, the Prologue Isle"   # (where every hero starts; levels and zones come later)
const MAX_CHARS := 6
const RED := Color(1, 0.6, 0.5)

var root: Control
var screens := {}
var offline := false          # character select / create work on the offline roster (client.cfg)
var chars: Array = []         # the roster shown: [{name, class}]
var sel := 0                  # the chosen hero in chars
var registering := false
var _pending: Array = []      # [user, password, register?]: log in as soon as the realm answers
var _cfg := ConfigFile.new()
var _lat_t := 0.0
# login
var user_edit: LineEdit
var pass_edit: LineEdit
var pass2_edit: LineEdit
var pass2_label: Label
var auth_title: Label
var auth_btn: Button
var auth_switch: Button
var auth_status: Label
var login_realm: Label
# realm dialog
var realm_edit: LineEdit
var port_edit: LineEdit
var realm_status: Label
# character select
var chars_list: VBoxContainer
var chars_where: Label
var chars_status: Label
var sel_name: Label
var sel_sub: Label
var enter_btn: Button
var delete_btn: Button
var create_btn: Button
var auto_check: CheckBox
var confirm_box: PanelContainer
var confirm_label: Label
# character create
var create_class := "warden"
var create_race := "human"
var create_sex := "Male"
var race_btns := {}
var sex_btns := {}
var create_look := {}            # the new hero's Appearance (hair, eyes, skin, details, build)
var _info_box: VBoxContainer     # create: the class's story and skills (tab "Class")
var _app_scroll: ScrollContainer # create: the appearance controls (tab "Appearance")
var _app_box: VBoxContainer
var _tab_btns := {}
var info_race: Label
var info_race_desc: Label
var class_list: VBoxContainer
var info_name: Label
var info_role: Label
var info_desc: Label
var info_skills: Label
var name_edit: LineEdit
var create_status: Label
var create_back: Button
# game menu
var gm_hero: Label
var gm_party: Button
# war party + rejoin (built below)
var party_title: Label
var party_info: Label
var party_body: VBoxContainer
var party_foot: HBoxContainer
var party_latency: Label
var rejoin_title: Label
var rejoin_body: Label
var rejoin_stats: Label
var rejoin_icon: TextureRect
var rejoin_hub_btn: Button


func _ready() -> void:
	layer = 5  # above the open world's chat and party box
	_cfg.load(CONFIG_PATH)
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.theme = UITheme.theme()
	add_child(root)
	_build_login()
	_build_realm()
	_build_chars()
	_build_create()
	_build_game_menu()
	_build_party()
	_build_rejoin()
	Net.lobby_changed.connect(_refresh_party)
	Net.status_changed.connect(func(t: String):
		if screens["login"].visible and _pending.size() > 0:
			auth_status.text = t)
	Net.chars_received.connect(_on_chars)
	show_screen("login")


func show_screen(n: String, status := "") -> void:
	visible = true
	for k in screens:
		screens[k].visible = k == n
	match n:
		"login":
			auth_status.text = status
			auth_status.add_theme_color_override("font_color", RED)
			login_realm.text = "Realm   %s:%s" % [_cfg.get_value("client", "realm", "10.10.10.30"),
				_cfg.get_value("client", "port", Net.DEFAULT_PORT)]
			pass_edit.text = ""
			pass2_edit.text = ""
			_set_registering(registering)
			if user_edit.text == "":
				user_edit.grab_focus()
			else:
				pass_edit.grab_focus()
		"realm":
			realm_status.text = status
		"chars":
			chars_status.text = status
			confirm_box.visible = false
			_refresh_chars()
		"create":
			create_status.text = status
			create_back.visible = not chars.is_empty()
			_pick_class(create_class)
			name_edit.text = ""
			name_edit.grab_focus()
		"game_menu":
			_refresh_game_menu()
		"party":
			_refresh_party()
	view_changed.emit("login" if n in ["login", "realm"] else ("hero" if n in ["chars", "create"] else ""))
	if n == "chars":
		preview_changed.emit(String(chars[sel]["class"]) if sel < chars.size() else "")
	elif n == "create":
		preview_changed.emit(create_class)
	elif n in ["login", "realm"]:
		preview_changed.emit("")


func hide_all() -> void:
	visible = false
	for k in screens:
		screens[k].visible = false


func cfg_value(key: String, default = null):
	return _cfg.get_value("client", key, default)


func remember(key: String, value) -> void:
	_cfg.set_value("client", key, value)
	_cfg.save(CONFIG_PATH)


func _in_hub() -> bool:
	return Net.main != null and Net.main.hub != null


func _unhandled_key_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if not visible or not k.pressed or k.echo or k.keycode != KEY_ESCAPE:
		return
	if get_viewport().gui_get_focus_owner() is LineEdit:
		get_viewport().gui_release_focus()
	elif _in_hub() and (screens["game_menu"].visible or screens["party"].visible or screens["rejoin"].visible):
		hub_requested.emit()
	elif screens["realm"].visible:
		show_screen("login")
	elif screens["create"].visible and not chars.is_empty():
		show_screen("chars")
	elif screens["chars"].visible and confirm_box.visible:
		confirm_box.visible = false
	else:
		return
	get_viewport().set_input_as_handled()


# ------------------------------------------------------------------ helpers

func _center_panel(w: float, h: float) -> PanelContainer:
	var p := PanelContainer.new()
	_anchor(p, 0.5, 0.5, 0.5, 0.5, -w / 2, -h / 2, w / 2, h / 2)
	p.grow_horizontal = Control.GROW_DIRECTION_BOTH
	p.grow_vertical = Control.GROW_DIRECTION_BOTH
	root.add_child(p)
	return p


## A full-screen layer for a screen whose parts sit at the edges.
func _layer(n: String) -> Control:
	var c := Control.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(c)
	screens[n] = c
	return c


static func _anchor(c: Control, l: float, t: float, r: float, b: float, ol: float, ot: float, orr: float, ob: float) -> void:
	c.anchor_left = l
	c.anchor_top = t
	c.anchor_right = r
	c.anchor_bottom = b
	c.offset_left = ol
	c.offset_top = ot
	c.offset_right = orr
	c.offset_bottom = ob


## Dark gradient bands at the top and bottom of the screen so the panels read over the 3D scene.
func _shade(parent: Control, top: float, bottom: float) -> void:
	for edge in [[0.0, top, true], [1.0, bottom, false]]:
		var g := Gradient.new()
		g.set_color(0, Color(0, 0, 0, 0.78) if edge[2] else Color(0, 0, 0, 0))
		g.set_color(1, Color(0, 0, 0, 0) if edge[2] else Color(0, 0, 0, 0.82))
		var gt := GradientTexture2D.new()
		gt.gradient = g
		gt.fill_from = Vector2(0, 0)
		gt.fill_to = Vector2(0, 1)
		var tr := TextureRect.new()
		tr.texture = gt
		tr.stretch_mode = TextureRect.STRETCH_SCALE
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var h := float(edge[1])
		if edge[2]:
			_anchor(tr, 0, 0, 1, 0, 0, 0, 0, h)
		else:
			_anchor(tr, 0, 1, 1, 1, 0, -h, 0, 0)
		parent.add_child(tr)


func _button(text: String, cb: Callable, w := 280.0, h := 42.0) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(w, h)
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	return b


func _text(t: String, size := 17, c := UITheme.TEXT, wrap := true) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", c)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if wrap else TextServer.AUTOWRAP_OFF
	return l


func _vbox(parent: Control, sep := 12) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	parent.add_child(v)
	return v


func _centered(c: Control) -> Control:
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_child(c)
	return h


func _caption(v: Control, t: String) -> void:
	v.add_child(_text(t, 15, UITheme.GOLD_DIM, false))


func _edit(secret := false, max_len := 16) -> LineEdit:
	var e := LineEdit.new()
	e.secret = secret
	e.max_length = max_len
	e.custom_minimum_size = Vector2(0, 40)
	return e


func _header(v: VBoxContainer, title: String, sub := "") -> void:
	var t := UITheme.title(title, 44 if sub != "" else 32)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	if sub != "":
		var s := UITheme.title(sub, 18, UITheme.GOLD_DIM)
		s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(s)
	v.add_child(UITheme.divider())


func _icon(cid: String, size: float) -> TextureRect:
	var icon := TextureRect.new()
	if CLASS_ICONS.has(cid):
		icon.texture = load(CLASS_ICONS[cid])
	icon.custom_minimum_size = Vector2(size, size)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return icon


## A framed, clickable row: class icon, a title and up to two lines under it.
func _slot_button(cid: String, title: String, title_c: Color, lines: Array, selected: bool, cb: Callable) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(0, 70)
	b.focus_mode = Control.FOCUS_NONE
	var hi := Color(1, 0.85, 0.45) if selected else Color(0, 0, 0, 0)
	b.add_theme_stylebox_override("normal", UITheme.slot(hi))
	b.add_theme_stylebox_override("hover", UITheme.slot(Color(0.85, 0.7, 0.35) if not selected else hi))
	b.add_theme_stylebox_override("pressed", UITheme.slot(Color(1, 0.9, 0.6)))
	b.pressed.connect(cb)
	var h := HBoxContainer.new()
	_anchor(h, 0, 0, 1, 1, 10, 6, -10, -6)
	h.add_theme_constant_override("separation", 12)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(h)
	h.add_child(_icon(cid, 56))
	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 0)
	h.add_child(v)
	var t := UITheme.title(title, 21, title_c)
	v.add_child(t)
	for ln in lines:
		var l := _text(String(ln[0]), 14, ln[1], false)
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(l)
	return b


func _corner(parent: Control, c: Control, right: bool) -> void:
	if right:
		_anchor(c, 1, 1, 1, 1, -c.custom_minimum_size.x - 40, -c.custom_minimum_size.y - 36, -40, -36)
	else:
		_anchor(c, 0, 1, 0, 1, 40, -c.custom_minimum_size.y - 36, 40 + c.custom_minimum_size.x, -36)
	parent.add_child(c)


# ------------------------------------------------------------------ login

func _build_login() -> void:
	var L := _layer("login")
	_shade(L, 300, 420)
	var logo := UITheme.title("EMBERFALL", 104)
	logo.add_theme_constant_override("outline_size", 12)
	logo.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_anchor(logo, 0, 0, 1, 0, 0, 46, 0, 170)
	L.add_child(logo)
	var tag := UITheme.title("Vyrathax stirs beneath the Ashen Causeway", 22, UITheme.GOLD_DIM)
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_anchor(tag, 0, 0, 1, 0, 0, 168, 0, 200)
	L.add_child(tag)
	# The login box, low and centred
	var p := PanelContainer.new()
	_anchor(p, 0.5, 1, 0.5, 1, -210, -470, 210, -96)
	p.grow_horizontal = Control.GROW_DIRECTION_BOTH
	p.grow_vertical = Control.GROW_DIRECTION_BEGIN
	L.add_child(p)
	var v := _vbox(p, 6)
	auth_title = UITheme.title("Log In", 28)
	auth_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(auth_title)
	_caption(v, "Account Name")
	user_edit = _edit()
	user_edit.text = str(_cfg.get_value("client", "user", ""))
	user_edit.text_submitted.connect(func(_t): pass_edit.grab_focus())
	v.add_child(user_edit)
	_caption(v, "Password")
	pass_edit = _edit(true, 128)
	pass_edit.text_submitted.connect(func(_t): _submit_auth())
	v.add_child(pass_edit)
	pass2_label = _text("Confirm Password", 15, UITheme.GOLD_DIM, false)
	v.add_child(pass2_label)
	pass2_edit = _edit(true, 128)
	pass2_edit.text_submitted.connect(func(_t): _submit_auth())
	v.add_child(pass2_edit)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 6)
	v.add_child(gap)
	auth_btn = _button("Log In", _submit_auth, 0, 48)
	v.add_child(auth_btn)
	auth_status = _text("", 15, RED)
	auth_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(auth_status)
	auth_switch = _button("Create Account", func(): _set_registering(not registering), 0, 34)
	v.add_child(auth_switch)
	# The realm, under the box
	var rh := HBoxContainer.new()
	rh.alignment = BoxContainer.ALIGNMENT_CENTER
	rh.add_theme_constant_override("separation", 12)
	_anchor(rh, 0.5, 1, 0.5, 1, -300, -84, 300, -46)
	rh.grow_horizontal = Control.GROW_DIRECTION_BOTH
	L.add_child(rh)
	login_realm = UITheme.title("", 17, UITheme.GOLD_DIM)
	rh.add_child(login_realm)
	rh.add_child(_button("Change Realm", func(): show_screen("realm"), 160, 34))
	_corner(L, _button("Play Offline", _go_offline, 220, 46), false)
	_corner(L, _button("Exit Game", func(): quit_requested.emit(), 180, 46), true)
	var ver := _text("Emberfall  ·  the Prologue Isle", 13, UITheme.GOLD_DIM, false)
	_anchor(ver, 0, 1, 0, 1, 42, -30, 400, -10)
	L.add_child(ver)


func _set_registering(on: bool) -> void:
	registering = on
	auth_title.text = "Create Account" if on else "Log In"
	auth_btn.text = "Create Account" if on else "Log In"
	auth_switch.text = "Back to Log In" if on else "Create Account"
	pass2_edit.visible = on
	pass2_label.visible = on
	auth_status.text = ""


## Log In: connect to the realm first if we aren't, then send the name and password.
func _submit_auth() -> void:
	var u := user_edit.text.strip_edges()
	var pw := pass_edit.text
	if u == "" or pw == "":
		auth_status.text = "Enter your account name and password."
		return
	if registering:
		var err := Accounts.valid_name(u)
		if err == "":
			err = Accounts.valid_password(pw)
		if err == "" and pw != pass2_edit.text:
			err = "Passwords do not match."
		if err != "":
			auth_status.text = err
			return
	remember("user", u)
	_pending = [u, pw, registering]
	auth_status.add_theme_color_override("font_color", UITheme.GOLD)
	if Net.is_client() and Net.realm_address != "":
		_send_pending()
		return
	auth_status.text = "Connecting to the realm..."
	connect_requested.emit(str(_cfg.get_value("client", "realm", "10.10.10.30")),
		int(_cfg.get_value("client", "port", Net.DEFAULT_PORT)))


## (main: the realm answered the connection)
func on_connected() -> void:
	if _pending.size() > 0:
		_send_pending()
	else:
		show_screen("login")


func _send_pending() -> void:
	var p := _pending
	_pending = []
	auth_status.text = "Logging in..."
	if p[2]:
		register_requested.emit(p[0], p[1])
	else:
		login_requested.emit(p[0], p[1])


func auth_failed(message: String) -> void:
	_pending = []
	show_screen("login", message)


func _go_offline() -> void:
	offline = true
	chars = _offline_chars()
	sel = clampi(int(cfg_value("offline_sel", 0)), 0, maxi(chars.size() - 1, 0))
	show_screen("chars" if not chars.is_empty() else "create")


## (main: logged in) Character select on the realm's roster (it arrives right after login).
func show_online_chars() -> void:
	offline = false
	chars = Net.my_chars.duplicate(true)
	_select_last()
	show_screen("chars" if not chars.is_empty() else "create")


func _select_last() -> void:
	sel = 0
	var last := String(cfg_value("last_hero", ""))
	for i in chars.size():
		if String(chars[i]["name"]) == last:
			sel = i


# ------------------------------------------------------------------ change realm

func _build_realm() -> void:
	var p := _center_panel(520, 340)
	screens["realm"] = p
	var v := _vbox(p, 10)
	_header(v, "Change Realm")
	_caption(v, "Realm address")
	realm_edit = _edit(false, 64)
	realm_edit.text = str(_cfg.get_value("client", "realm", "10.10.10.30"))
	realm_edit.placeholder_text = "e.g. 10.10.10.30"
	v.add_child(realm_edit)
	_caption(v, "Port")
	port_edit = _edit(false, 6)
	port_edit.text = str(_cfg.get_value("client", "port", Net.DEFAULT_PORT))
	v.add_child(port_edit)
	realm_status = _text("", 15, RED)
	v.add_child(realm_status)
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_theme_constant_override("separation", 12)
	h.add_child(_button("Save", _save_realm, 160))
	h.add_child(_button("Cancel", func(): show_screen("login"), 160))
	v.add_child(h)


func _save_realm() -> void:
	var addr := realm_edit.text.strip_edges()
	if addr == "" or int(port_edit.text) <= 0:
		realm_status.text = "Type the realm address and port."
		return
	remember("realm", addr)
	remember("port", int(port_edit.text))
	if Net.is_client():
		Net.leave()   # (the next Log In connects to the new realm)
	show_screen("login")


# ------------------------------------------------------------------ character select

func _build_chars() -> void:
	var L := _layer("chars")
	_shade(L, 130, 230)
	chars_where = UITheme.title("", 20, UITheme.GOLD_DIM)
	chars_where.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_anchor(chars_where, 0, 0, 1, 0, 0, 22, 0, 52)
	L.add_child(chars_where)
	# The roster, right
	var p := PanelContainer.new()
	_anchor(p, 1, 0, 1, 1, -440, 80, -40, -110)
	L.add_child(p)
	var v := _vbox(p, 8)
	var t := UITheme.title("Your Heroes", 30)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	v.add_child(UITheme.divider())
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(sc)
	chars_list = VBoxContainer.new()
	chars_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chars_list.add_theme_constant_override("separation", 6)
	sc.add_child(chars_list)
	v.add_child(UITheme.divider())
	create_btn = _button("Create New Hero", func(): show_screen("create"), 0)
	v.add_child(create_btn)
	delete_btn = _button("Delete Hero", _ask_delete, 0, 34)
	v.add_child(delete_btn)
	# The chosen hero's name and Enter World, bottom centre
	var c := VBoxContainer.new()
	c.alignment = BoxContainer.ALIGNMENT_END
	c.add_theme_constant_override("separation", 4)
	_anchor(c, 0.5, 1, 0.5, 1, -240, -230, 240, -36)
	c.grow_horizontal = Control.GROW_DIRECTION_BOTH
	L.add_child(c)
	sel_name = UITheme.title("", 40)
	sel_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	c.add_child(sel_name)
	sel_sub = UITheme.title("", 18, UITheme.GOLD_DIM)
	sel_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	c.add_child(sel_sub)
	enter_btn = _button("Enter World", _enter_world, 360, 58)
	enter_btn.add_theme_font_size_override("font_size", 24)
	c.add_child(_centered(enter_btn))
	auto_check = CheckBox.new()
	auto_check.text = "Autopilot (a bot plays your hero)"
	auto_check.focus_mode = Control.FOCUS_NONE
	c.add_child(_centered(auto_check))
	chars_status = _text("", 15, RED)
	chars_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	c.add_child(chars_status)
	_corner(L, _button("Back", _chars_back, 180, 46), false)
	# Delete confirmation, over everything
	confirm_box = PanelContainer.new()
	_anchor(confirm_box, 0.5, 0.5, 0.5, 0.5, -230, -110, 230, 110)
	confirm_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	confirm_box.grow_vertical = Control.GROW_DIRECTION_BOTH
	confirm_box.visible = false
	L.add_child(confirm_box)
	var cv := _vbox(confirm_box, 14)
	confirm_label = _text("", 18)
	confirm_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cv.add_child(confirm_label)
	var ch := HBoxContainer.new()
	ch.alignment = BoxContainer.ALIGNMENT_CENTER
	ch.add_theme_constant_override("separation", 12)
	ch.add_child(_button("Delete", _delete_hero, 160))
	ch.add_child(_button("Keep", func(): confirm_box.visible = false, 160))
	cv.add_child(ch)


func _refresh_chars() -> void:
	chars_where.text = "Offline  ·  your heroes on this computer" if offline else \
		"Realm %s  ·  %s" % [Net.realm_address, Net.my_name]
	for c in chars_list.get_children():
		c.queue_free()
	sel = clampi(sel, 0, maxi(chars.size() - 1, 0))
	for i in chars.size():
		var h: Dictionary = chars[i]
		var cls: Dictionary = GameData.CLASSES.get(String(h["class"]), GameData.CLASSES["warden"])
		var idx := i
		chars_list.add_child(_slot_button(String(h["class"]), String(h["name"]), cls["color"],
			[["  ·  ".join(([Races.label(Races.of(h))] if not Races.of(h).is_empty() else []) + [cls["name"], ROLE_NAMES.get(cls["role"], "")]),
				UITheme.TEXT], [HOME.get_slice(",", 0), UITheme.GOLD_DIM]],
			i == sel, func(): _select(idx)))
	var any := not chars.is_empty()
	create_btn.disabled = chars.size() >= MAX_CHARS
	create_btn.text = "Create New Hero" if chars.size() < MAX_CHARS else "Roster Full (%d)" % MAX_CHARS
	delete_btn.disabled = not any
	enter_btn.disabled = not any
	auto_check.visible = offline
	if any:
		var h: Dictionary = chars[sel]
		var cls: Dictionary = GameData.CLASSES.get(String(h["class"]), {})
		sel_name.text = String(h["name"])
		sel_name.add_theme_color_override("font_color", cls.get("color", UITheme.GOLD))
		var lk := Races.label(Races.of(h))
		sel_sub.text = ("%s  ·  " % lk if lk != "" else "") + "%s  ·  %s  ·  %s" % [cls.get("name", ""),
			ROLE_NAMES.get(cls.get("role", ""), ""), HOME]
	else:
		sel_name.text = ""
		sel_sub.text = "Create a hero to begin."


func _select(i: int) -> void:
	sel = i
	_refresh_chars()
	preview_changed.emit(String(chars[sel]["class"]))


func _enter_world() -> void:
	if sel >= chars.size():
		return
	var h: Dictionary = chars[sel]
	remember("last_hero", String(h["name"]))
	if offline:
		remember("offline_sel", sel)
	chars_status.text = ""
	play_requested.emit(h.duplicate(), offline and auto_check.button_pressed)


func _chars_back() -> void:
	if offline:
		offline = false
		show_screen("login")
	else:
		logout_requested.emit()


func _ask_delete() -> void:
	if sel >= chars.size():
		return
	var h: Dictionary = chars[sel]
	confirm_label.text = "Delete %s the %s?\nThis cannot be undone." % [h["name"],
		GameData.CLASSES.get(String(h["class"]), {}).get("name", "hero")]
	confirm_box.visible = true


func _delete_hero() -> void:
	confirm_box.visible = false
	var nm := String(chars[sel]["name"])
	if offline:
		var list := _offline_chars().filter(func(c): return String(c["name"]) != nm)
		remember("offline_chars", list)
		chars = list
		sel = maxi(sel - 1, 0)
		if chars.is_empty():
			show_screen("create")
		else:
			_refresh_chars()
			preview_changed.emit(String(chars[sel]["class"]))
	else:
		chars_status.text = "Deleting..."
		Net.request("delete_char", [nm])


## The realm's answer to a roster change (or the roster right after login).
func _on_chars(list: Array, err: String) -> void:
	if offline:
		return
	var had := chars.map(func(c): return String(c["name"]))
	chars = list.duplicate(true)
	if screens["create"].visible:
		if err != "":
			create_status.text = err
			return
		# The new hero: select it and go back to the roster
		for i in chars.size():
			if not had.has(String(chars[i]["name"])):
				sel = i
		show_screen("chars")
		return
	if screens["chars"].visible:
		if had.is_empty() and chars.size() > 0:
			_select_last()
		show_screen("chars" if not chars.is_empty() else "create", err)


## Offline: keep where this hero stands ([x, y, z, facing]) with it in client.cfg.
func set_offline_pos(hero: String, pos: Array) -> void:
	var list := _offline_chars()
	for h in list:
		if String(h["name"]) == hero:
			h["pos"] = pos
	remember("offline_chars", list)
	for h in chars:
		if String(h["name"]) == hero:
			h["pos"] = pos


func _offline_chars() -> Array:
	var v = cfg_value("offline_chars", [])
	return (v as Array).duplicate(true) if v is Array else []


# ------------------------------------------------------------------ character create

func _build_create() -> void:
	var L := _layer("create")
	_shade(L, 130, 230)
	var t := UITheme.title("Create a Hero", 40)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_anchor(t, 0, 0, 1, 0, 0, 20, 0, 70)
	L.add_child(t)
	# Classes, left
	var lp := PanelContainer.new()
	_anchor(lp, 0, 0, 0, 1, 40, 80, 420, -110)
	L.add_child(lp)
	var lv := _vbox(lp, 8)
	# race and body, above the classes
	for row in [["Race", Races.ORDER, race_btns, _pick_race], ["Body", Races.SEXES, sex_btns, _pick_sex]]:
		var rt := UITheme.title(row[0], 22)
		rt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lv.add_child(rt)
		var hb := HBoxContainer.new()
		hb.alignment = BoxContainer.ALIGNMENT_CENTER
		hb.add_theme_constant_override("separation", 6)
		lv.add_child(hb)
		for k in row[1]:
			var b := Button.new()
			b.text = Races.RACES[k]["name"] if Races.RACES.has(k) else ("Man" if k == "Male" else "Woman")
			b.toggle_mode = true
			b.focus_mode = Control.FOCUS_NONE
			b.custom_minimum_size = Vector2(108, 40)
			b.pressed.connect((row[3] as Callable).bind(k))
			hb.add_child(b)
			(row[2] as Dictionary)[k] = b
	lv.add_child(UITheme.divider())
	var lt := UITheme.title("Class", 24)
	lt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lv.add_child(lt)
	lv.add_child(UITheme.divider())
	class_list = VBoxContainer.new()
	class_list.add_theme_constant_override("separation", 6)
	lv.add_child(class_list)
	# The class's story and skills, right
	var rp := PanelContainer.new()
	_anchor(rp, 1, 0, 1, 1, -440, 80, -40, -110)
	L.add_child(rp)
	var rroot := _vbox(rp, 6)
	var tabs := HBoxContainer.new()
	tabs.alignment = BoxContainer.ALIGNMENT_CENTER
	tabs.add_theme_constant_override("separation", 6)
	rroot.add_child(tabs)
	for tk in ["Class", "Appearance"]:
		var tb := Button.new()
		tb.text = tk
		tb.toggle_mode = true
		tb.focus_mode = Control.FOCUS_NONE
		tb.custom_minimum_size = Vector2(160, 38)
		tb.pressed.connect(_show_tab.bind(tk))
		tabs.add_child(tb)
		_tab_btns[tk] = tb
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 8)
	rroot.add_child(rv)
	_info_box = rv
	_app_scroll = ScrollContainer.new()
	_app_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_app_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rroot.add_child(_app_scroll)
	_app_box = VBoxContainer.new()
	_app_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_app_box.add_theme_constant_override("separation", 6)
	_app_scroll.add_child(_app_box)
	_show_tab("Class")
	info_name = UITheme.title("", 34)
	info_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rv.add_child(info_name)
	info_role = UITheme.title("", 18, UITheme.GOLD_DIM)
	info_role.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rv.add_child(info_role)
	info_race = UITheme.title("", 18)
	info_race.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rv.add_child(info_race)
	rv.add_child(UITheme.divider())
	info_desc = _text("", 17)
	rv.add_child(info_desc)
	var sk := UITheme.title("Skills", 22)
	rv.add_child(sk)
	info_skills = _text("", 16, UITheme.TEXT)
	rv.add_child(info_skills)
	rv.add_child(UITheme.divider())
	info_race_desc = _text("", 15, UITheme.GOLD_DIM)
	rv.add_child(info_race_desc)
	# Name and Create, bottom centre
	var c := VBoxContainer.new()
	c.alignment = BoxContainer.ALIGNMENT_END
	c.add_theme_constant_override("separation", 6)
	_anchor(c, 0.5, 1, 0.5, 1, -230, -190, 230, -36)
	c.grow_horizontal = Control.GROW_DIRECTION_BOTH
	L.add_child(c)
	var nh := HBoxContainer.new()
	nh.add_theme_constant_override("separation", 8)
	c.add_child(nh)
	name_edit = _edit(false, 12)
	name_edit.placeholder_text = "Name your hero"
	name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_edit.text_submitted.connect(func(_t): _create_hero())
	nh.add_child(name_edit)
	var dice := _button("Random", func(): name_edit.text = random_name(), 110, 40)
	dice.tooltip_text = "Pick a random name"
	nh.add_child(dice)
	var cb := _button("Create Hero", _create_hero, 360, 54)
	cb.add_theme_font_size_override("font_size", 22)
	c.add_child(_centered(cb))
	create_status = _text("", 15, RED)
	create_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	c.add_child(create_status)
	create_back = _button("Back", func(): show_screen("chars"), 180, 46)
	_corner(L, create_back, false)
	var lo := _button("Log In Screen", func():
		if offline:
			offline = false
			show_screen("login")
		else:
			logout_requested.emit(), 200, 46)
	_corner(L, lo, true)


func _pick_class(cid: String) -> void:
	create_class = cid
	for ch in class_list.get_children():
		ch.queue_free()
	for k in GameData.CLASS_ORDER:
		var cls: Dictionary = GameData.CLASSES[k]
		var key: String = k
		class_list.add_child(_slot_button(k, cls["name"], cls["color"], [[ROLE_NAMES.get(cls["role"], ""), UITheme.GOLD_DIM]],
			k == cid, func(): _pick_class(key)))
	var c: Dictionary = GameData.CLASSES[cid]
	info_name.text = c["name"]
	info_name.add_theme_color_override("font_color", c["color"])
	info_role.text = "%s  ·  %s" % [ROLE_NAMES.get(c["role"], ""), RESOURCE_NAMES.get(c["resource"], "")]
	info_desc.text = String(c["desc"])
	var names: Array = []
	for aid in c["abilities"]:
		names.append("•  " + String(GameData.ABILITIES.get(aid, {}).get("name", aid)))
	info_skills.text = "\n".join(names)
	_refresh_look()


func _pick_race(r: String) -> void:
	var same := r == create_race
	create_race = r
	_reset_look(not same)
	_refresh_look()


func _pick_sex(s: String) -> void:
	create_sex = s
	_reset_look(false)
	_refresh_look()


# ------------------------------------------------------------------ appearance (create screen)

func _show_tab(tab: String) -> void:
	for k in _tab_btns:
		(_tab_btns[k] as Button).button_pressed = k == tab
		(_tab_btns[k] as Button).modulate = Color(1, 1, 1) if k == tab else Color(0.6, 0.57, 0.52)
	_info_box.visible = tab == "Class"
	_app_scroll.visible = tab == "Appearance"
	if screens.has("create") and screens["create"].visible:
		view_changed.emit("hero_close" if tab == "Appearance" else "hero")   # (closer: faces and builds)
	if tab == "Appearance":
		_build_appearance()


## A new race or body: its defaults, keeping what still applies (colours, details, build; the skin only on
## the same race).
func _reset_look(new_race: bool) -> void:
	var keep := create_look.duplicate()
	create_look = Appearance.defaults(create_race, create_sex)
	if not keep.is_empty():
		for k in ["hair_color", "eyes", "detail", "weight"] + ([] if new_race else ["skin"]):
			create_look[k] = keep[k]
	create_look = Appearance.clamp_look(create_look, create_race, create_sex)


func _set_look(k: String, v) -> void:
	create_look[k] = v
	create_look = Appearance.clamp_look(create_look, create_race, create_sex)
	_build_appearance()
	preview_changed.emit(create_class)


## The appearance controls, built for the race and body chosen (their hair styles and skin tones).
func _build_appearance() -> void:
	if _app_box == null or not _app_scroll.visible:
		return
	if create_look.is_empty():
		_reset_look(true)
	for c in _app_box.get_children():
		c.queue_free()
	var styles := Appearance.hair_styles(create_race, create_sex)
	_app_box.add_child(_stepper("Hair", styles.map(func(h): return Appearance.HAIR_NAMES.get(h, h)), "hair"))
	_app_box.add_child(_swatches("Hair colour", Appearance.HAIR_COLORS, "hair_color", 0.55))
	if create_sex == "Male":
		var bd := CheckButton.new()
		bd.text = "Beard"
		bd.focus_mode = Control.FOCUS_NONE
		bd.button_pressed = int(create_look["beard"]) == 1
		bd.toggled.connect(func(on): _set_look("beard", 1 if on else 0))
		_app_box.add_child(bd)
	_app_box.add_child(_swatches("Eyes", Appearance.EYE_COLORS, "eyes", 1.0))
	_app_box.add_child(_swatches("Skin", Appearance.skins(create_race), "skin", 1.25))
	_app_box.add_child(_stepper("Skin details", Appearance.DETAILS.map(func(d): return d[1]), "detail"))
	_caption(_app_box, "Build")
	var bh := HBoxContainer.new()
	bh.add_theme_constant_override("separation", 8)
	bh.add_child(_text("Slim", 14, UITheme.GOLD_DIM, false))
	var sl := HSlider.new()
	sl.min_value = -1.0
	sl.max_value = 1.0
	sl.step = 0.05
	sl.value = float(create_look["weight"])
	sl.focus_mode = Control.FOCUS_NONE
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.custom_minimum_size = Vector2(0, 30)
	sl.value_changed.connect(func(v):
		create_look["weight"] = v
		preview_weight.emit(v))
	bh.add_child(sl)
	bh.add_child(_text("Heavy", 14, UITheme.GOLD_DIM, false))
	_app_box.add_child(bh)
	var rb := HBoxContainer.new()
	rb.alignment = BoxContainer.ALIGNMENT_CENTER
	rb.add_theme_constant_override("separation", 8)
	rb.add_child(_button("Randomize", func():
		create_look = Appearance.clamp_look(Appearance.random(create_race, create_sex), create_race, create_sex)
		_build_appearance()
		preview_changed.emit(create_class), 150, 38))
	rb.add_child(_button("Reset", func():
		create_look = Appearance.defaults(create_race, create_sex)
		_build_appearance()
		preview_changed.emit(create_class), 110, 38))
	_app_box.add_child(rb)


## A caption and a ◀ value ▶ row stepping through names (an index into the list, kept in create_look[k]).
func _stepper(caption: String, names: Array, k: String) -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	_caption(v, caption)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	v.add_child(h)
	var i := int(create_look[k])
	h.add_child(_button("◀", func(): _set_look(k, posmod(i - 1, names.size())), 42, 34))
	var l := _text(String(names[i]), 17, UITheme.GOLD, false)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(l)
	h.add_child(_button("▶", func(): _set_look(k, posmod(i + 1, names.size())), 42, 34))
	return v


## A caption and a row of colour swatches ([name, colour] entries; shown at colour * show).
func _swatches(caption: String, list: Array, k: String, show: float) -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	var i := int(create_look[k])
	_caption(v, "%s: %s" % [caption, list[i][0]])
	var f := HFlowContainer.new()
	f.add_theme_constant_override("h_separation", 5)
	f.add_theme_constant_override("v_separation", 5)
	v.add_child(f)
	for j in list.size():
		var b := Button.new()
		b.custom_minimum_size = Vector2(30, 30)
		b.focus_mode = Control.FOCUS_NONE
		b.tooltip_text = String(list[j][0])
		var c: Color = list[j][1]
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(c.r * show, c.g * show, c.b * show).clamp()
		sb.set_corner_radius_all(4)
		sb.set_border_width_all(3 if j == i else 1)
		sb.border_color = UITheme.GOLD if j == i else Color(0, 0, 0, 0.7)
		for st in ["normal", "hover", "pressed"]:
			b.add_theme_stylebox_override(st, sb)
		var jj := j
		b.pressed.connect(func(): _set_look(k, jj))
		f.add_child(b)
	return v


## The race and body buttons, the race line and story, and the hero standing in 3D.
func _refresh_look() -> void:
	for d in [[race_btns, create_race], [sex_btns, create_sex]]:
		for k in d[0]:
			var b: Button = d[0][k]
			b.button_pressed = k == d[1]
			b.modulate = Color(1, 1, 1) if k == d[1] else Color(0.55, 0.52, 0.5)   # (the chosen one stands out)
	if create_look.is_empty():
		_reset_look(true)
	_build_appearance()
	var look := {"race": create_race, "sex": create_sex}
	info_race.text = Races.label(look)
	info_race.add_theme_color_override("font_color", Races.RACES[create_race]["color"])
	var outfit := ""
	if create_race == "human":
		var st := Races.starter(create_class)
		outfit = "\n\nStarts in the %s and %s." % [Items.get_item(st["chest"])["name"], Items.get_item(st["legs"])["name"]]
	info_race_desc.text = String(Races.RACES[create_race]["desc"]) + outfit
	if screens.has("create") and screens["create"].visible:
		preview_changed.emit(create_class)


## The look of the hero standing in the menu (main asks when it stands them).
func preview_look() -> Dictionary:
	if screens.has("create") and screens["create"].visible:
		# (no helm on the create screen: the face being made shows)
		return {"race": create_race, "sex": create_sex, "look": create_look.duplicate(), "no_helm": true}
	if sel < chars.size():
		return Races.of(chars[sel])
	return {}


func _create_hero() -> void:
	var nm := Accounts.hero_case(name_edit.text)
	var err := Accounts.valid_hero_name(nm)
	if err != "":
		create_status.text = err
		return
	if offline:
		var list := _offline_chars()
		if list.size() >= MAX_CHARS:
			create_status.text = "You have %d heroes already. Delete one first." % MAX_CHARS
			return
		for h in list:
			if String(h["name"]).to_lower() == nm.to_lower():
				create_status.text = "You already have a hero called %s." % nm
				return
		list.append({"name": nm, "class": create_class, "race": create_race, "sex": create_sex,
			"look": Appearance.encode(create_look)})
		remember("offline_chars", list)
		chars = list
		sel = list.size() - 1
		show_screen("chars")
	else:
		create_status.add_theme_color_override("font_color", UITheme.GOLD)
		create_status.text = "Asking the realm..."
		Net.request("create_char", [nm, create_class, create_race, create_sex, Appearance.encode(create_look)])


## A fantasy name from two syllables (Aelwyn, Brannoc, Ysolde...).
static func random_name() -> String:
	var a := ["Ael", "Bran", "Cael", "Dor", "Ely", "Fen", "Gar", "Hal", "Isol", "Jor", "Kael", "Lor", "Mira", "Nor",
		"Ory", "Per", "Quel", "Ros", "Syl", "Tor", "Ul", "Vael", "Wyn", "Yso", "Zan"]
	var b := ["wyn", "noc", "dris", "ith", "ra", "vyn", "eth", "ande", "ric", "wen", "dor", "lin", "mar", "is", "ael",
		"orn", "ia", "ek", "ryn", "da"]
	return a[randi() % a.size()] + b[randi() % b.size()]


# ------------------------------------------------------------------ game menu (Esc in the open world)

func _build_game_menu() -> void:
	var p := _center_panel(400, 580)
	screens["game_menu"] = p
	var v := _vbox(p, 10)
	var t := UITheme.title("Game Menu", 32)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	gm_hero = UITheme.title("", 17, UITheme.GOLD_DIM)
	gm_hero.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(gm_hero)
	v.add_child(UITheme.divider())
	v.add_child(_button("Return to Game", func(): hub_requested.emit(), 0, 46))
	gm_party = _button("War Party", func():
		if Net.logged_in:
			show_screen("party")
		else:
			solo_raid_requested.emit(), 0, 46)
	v.add_child(gm_party)
	for row in [["Master", "master"], ["Music", "music"], ["Effects", "sfx"]]:
		v.add_child(_volume_row(row[0], row[1]))
	v.add_child(_gfx_row())
	v.add_child(UITheme.divider())
	v.add_child(_button("Character Select", func(): char_select_requested.emit(), 0, 46))
	v.add_child(_button("Log Out", func(): logout_requested.emit(), 0, 46))
	v.add_child(_button("Exit Game", func(): quit_requested.emit(), 0, 46))


## Graphics: Low / Medium / High (Gfx), applied at once and saved.
func _gfx_row() -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	var l := UITheme.title("Graphics", 15)
	l.custom_minimum_size = Vector2(80, 0)
	h.add_child(l)
	var group := ButtonGroup.new()
	for i in 3:
		var b := _button(["Low", "Medium", "High"][i], func(): Gfx.set_level(i, get_tree()), 0, 30)
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = Gfx.level == i
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.focus_mode = Control.FOCUS_NONE
		h.add_child(b)
	return h


func _volume_row(title: String, kind: String) -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	var l := UITheme.title(title, 15)
	l.custom_minimum_size = Vector2(80, 0)
	h.add_child(l)
	var sl := HSlider.new()
	sl.max_value = 1.0
	sl.step = 0.01
	sl.value = float(Sfx.volumes[kind])
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.custom_minimum_size = Vector2(150, 26)
	sl.focus_mode = Control.FOCUS_NONE
	sl.value_changed.connect(func(x: float): Sfx.set_volume(kind, x))
	sl.drag_ended.connect(func(_c: bool): Sfx.set_volume(kind, sl.value, true))
	h.add_child(sl)
	return h


func _refresh_game_menu() -> void:
	var nm := String(cfg_value("last_hero", ""))
	var cid := ""
	if Net.main != null and Net.main.hub != null and Net.main.hub.player != null:
		nm = Net.main.hub.player.unit_name
		cid = Net.main.hub.player.class_id
	var cls: Dictionary = GameData.CLASSES.get(cid, {})
	gm_hero.text = "%s  ·  %s" % [nm, cls.get("name", "")] if cid != "" else nm
	gm_party.text = "War Party" if Net.logged_in else "Face the Dragon (with bots)"
	gm_party.tooltip_text = "Form or join a party for the raid." if Net.logged_in else \
		"Practice the raid against Vyrathax with four bots. You come back here afterwards."


# ------------------------------------------------------------------ war party window (online)

func _build_party() -> void:
	var p := _center_panel(1000, 640)
	screens["party"] = p
	var v := _vbox(p, 8)
	party_title = UITheme.title("War Parties", 34)
	party_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(party_title)
	party_info = _text("", 15, UITheme.GOLD_DIM)
	party_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(party_info)
	v.add_child(UITheme.divider())
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	party_body = VBoxContainer.new()
	party_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	party_body.add_theme_constant_override("separation", 8)
	scroll.add_child(party_body)
	v.add_child(UITheme.divider())
	party_foot = HBoxContainer.new()
	party_foot.alignment = BoxContainer.ALIGNMENT_CENTER
	party_foot.add_theme_constant_override("separation", 14)
	v.add_child(party_foot)
	party_latency = _text("", 15, UITheme.TEXT, false)
	party_latency.add_theme_font_override("font", UITheme.title_font())
	party_latency.tooltip_text = "Latency to the realm (round trip)"
	party_latency.mouse_filter = Control.MOUSE_FILTER_PASS
	party_latency.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(party_latency)


## A framed row: class icon, a title and a sub line, then whatever buttons go on the right.
func _row(cid: String, title: String, title_c: Color, sub: String, sub_c: Color, mine := false) -> HBoxContainer:
	var row := PanelContainer.new()
	row.add_theme_stylebox_override("panel", UITheme.slot(Color(0.85, 0.7, 0.35) if mine else Color(0, 0, 0, 0)))
	party_body.add_child(row)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	row.add_child(h)
	h.add_child(_icon(cid, 52))
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(info)
	info.add_child(UITheme.title(title, 18, title_c))
	info.add_child(_text(sub, 15, sub_c, false))
	return h


func _refresh_party() -> void:
	if party_body == null:
		return
	for c in party_body.get_children():
		c.queue_free()
	for c in party_foot.get_children():
		c.queue_free()
	if Net.in_party():
		_show_my_party()
	else:
		_show_party_list()
	party_foot.add_child(_button("Game Menu", func(): show_screen("game_menu"), 180))
	party_foot.add_child(_button("Return to Game", func(): hub_requested.emit(), 200))
	if visible and screens.has("rejoin") and screens["rejoin"].visible and not Net.can_rejoin() \
			and (Net.main == null or Net.main.world == null):
		# Still on the rejoin screen but the raid ended meanwhile
		if _in_hub():
			hub_requested.emit()
		else:
			show_online_chars()


func _show_party_list() -> void:
	party_title.text = "War Parties"
	party_info.text = "Join a war party, or form your own and lead it against Vyrathax."
	var list: Array = Net.lobby.get("parties", [])
	if list.is_empty():
		var l := _text("No war parties yet — be the first to form one.", 17, UITheme.GOLD_DIM)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		party_body.add_child(l)
	for e in list:
		var pid := int(e[0])
		var classes: Array = e[5]
		var names: Array = []
		for cid in classes:
			names.append(GameData.CLASSES[cid]["name"] if GameData.CLASSES.has(cid) else "?")
		var in_raid: bool = e[4]
		var sub := "%d %s  ·  %s" % [int(e[2]), "player" if int(e[2]) == 1 else "players", ", ".join(names) if not names.is_empty() else "no heroes yet"]
		var lead_cid: String = classes[0] if not classes.is_empty() else ""
		var h := _row(lead_cid, "%s's party   %d / %d" % [e[1], int(e[3]), Net.PARTY_SIZE], UITheme.GOLD, sub, UITheme.TEXT)
		if in_raid:
			h.add_child(_text("In battle", 16, Color(1, 0.55, 0.4), false))
		elif int(e[3]) >= Net.PARTY_SIZE and int(e[2]) >= Net.PARTY_SIZE:
			h.add_child(_text("Full", 16, UITheme.GOLD_DIM, false))
		else:
			h.add_child(_button("Join", func(): Net.request("join_party", [pid]), 120))
	party_foot.add_child(_button("Create Party", func(): Net.request("create_party"), 220))


func _show_my_party() -> void:
	var party := Net.my_party()
	var slots: Array = party["slots"]
	var leader := int(party["leader"])
	var me := Net.my_id()
	var i_lead := Net.is_leader()
	var in_raid: bool = party["in_raid"]
	party_title.text = "%s's War Party" % Net.peer_name(leader)
	var roles := {"tank": 0, "healer": 0, "melee": 0, "ranged": 0}
	for i in slots.size():
		var s: Dictionary = slots[i]
		var peer := int(s["peer"])
		var cid: String = s["class"]
		var filled: bool = peer != 0 or s["bot"]
		if filled and cid != "":
			roles[GameData.CLASSES[cid]["role"]] += 1
		var title := "Seat %d — open" % (i + 1)
		var tc := UITheme.GOLD_DIM
		if filled and cid != "":
			title = "%s  ·  %s" % [GameData.CLASSES[cid]["name"], ROLE_NAMES[GameData.CLASSES[cid]["role"]]]
			tc = GameData.CLASSES[cid]["color"]
		var who := ""
		var who_c := UITheme.TEXT
		if peer != 0:
			who = Net.peer_name(peer)
			if peer == leader:
				who += "  ♛ leader"
			if peer == me:
				who += "  — you"
			who_c = Color(1, 0.95, 0.8)
		elif s["bot"]:
			who = "Bot" if String(s.get("away", "")) == "" else "Bot covering for %s" % s["away"]
			who_c = Color(0.65, 0.8, 1)
		else:
			who = "Empty — a bot fills it when the raid starts"
			who_c = Color(0.6, 0.58, 0.52)
		var h := _row(cid if filled else "", title, tc, who, who_c, peer == me)
		if in_raid or not i_lead or peer != 0:
			continue
		if s["bot"]:
			h.add_child(_bot_picker(i, cid))
			h.add_child(_button("Remove", func(): Net.request("set_bot", [i, false]), 110))
		else:
			h.add_child(_button("Add Bot", func(): Net.request("set_bot", [i, true]), 120))
	var parts: Array = ["Tanks %d" % roles["tank"], "Healers %d" % roles["healer"],
		"Damage %d" % (roles["melee"] + roles["ranged"])]
	var warn := ""
	if roles["tank"] == 0:
		warn += "   No tank — a bot tank will fill an empty seat."
	if roles["healer"] == 0:
		warn += "   No healer — a bot healer will fill an empty seat."
	var comp := _text("Party: " + "  ·  ".join(parts) + warn, 16, UITheme.GOLD)
	party_body.add_child(comp)
	if Net.can_rejoin():
		party_info.text = "Your party still fights — a bot is playing your hero. Rejoin to take it back."
		party_foot.add_child(_button("Rejoin Raid", func(): rejoin_requested.emit(), 220))
	elif in_raid:
		party_info.text = "Your party is fighting Vyrathax."
	elif i_lead:
		party_info.text = "You lead this party. Add bots if you like, then start the raid when everyone is ready."
		party_foot.add_child(_button("Start Raid", func(): Net.request("start"), 200))
	else:
		party_info.text = "Waiting for %s to start the raid. Use Change Hero to switch your class." % Net.peer_name(leader)
	if not in_raid or Net.can_rejoin():
		party_foot.add_child(_button("Leave Party", func(): Net.request("leave_party"), 170))


func _bot_picker(slot: int, current: String) -> OptionButton:
	var ob := OptionButton.new()
	ob.focus_mode = Control.FOCUS_NONE
	ob.custom_minimum_size = Vector2(190, 40)
	ob.add_theme_font_override("font", UITheme.title_font())
	ob.add_theme_font_size_override("font_size", 14)
	for i in GameData.CLASS_ORDER.size():
		var cid: String = GameData.CLASS_ORDER[i]
		ob.add_item("%s  (%s)" % [GameData.CLASSES[cid]["name"], ROLE_NAMES[GameData.CLASSES[cid]["role"]]], i)
		if cid == current:
			ob.select(i)
	ob.item_selected.connect(func(idx: int): Net.request("set_bot_class", [slot, GameData.CLASS_ORDER[idx]]))
	return ob


# ------------------------------------------------------------------ rejoin

func _build_rejoin() -> void:
	var p := _center_panel(640, 420)
	screens["rejoin"] = p
	var v := _vbox(p, 14)
	rejoin_title = UITheme.title("Raid in Progress", 38)
	rejoin_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(rejoin_title)
	var sub := UITheme.title("Your party still fights Vyrathax", 18, UITheme.GOLD_DIM)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)
	v.add_child(UITheme.divider())
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_theme_constant_override("separation", 18)
	v.add_child(h)
	rejoin_icon = _icon("", 72)
	h.add_child(rejoin_icon)
	rejoin_body = _text("", 17)
	rejoin_body.custom_minimum_size = Vector2(440, 0)
	h.add_child(rejoin_body)
	rejoin_stats = _text("", 18, UITheme.GOLD)
	rejoin_stats.add_theme_font_override("font", UITheme.title_font())
	rejoin_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(rejoin_stats)
	v.add_child(UITheme.divider())
	v.add_child(_centered(_button("Rejoin Raid", func(): rejoin_requested.emit(), 300)))
	var bh := HBoxContainer.new()
	bh.alignment = BoxContainer.ALIGNMENT_CENTER
	bh.add_theme_constant_override("separation", 12)
	rejoin_hub_btn = _button("Not Now", func(): hub_requested.emit(), 240)
	bh.add_child(rejoin_hub_btn)
	bh.add_child(_button("Log Out", func(): logout_requested.emit(), 160))
	v.add_child(bh)
	var hint := _text("You can also rejoin later from the War Party window (Esc) while the raid lasts.", 14, UITheme.GOLD_DIM)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(hint)


## info from the realm: {slot, class, boss_pct, time, alive, party, hero_alive, finished, started}
func show_rejoin(info: Dictionary) -> void:
	show_screen("rejoin")
	var cid: String = info.get("class", "")
	var cls: Dictionary = GameData.CLASSES.get(cid, {})
	rejoin_icon.texture = load(CLASS_ICONS[cid]) if CLASS_ICONS.has(cid) else null
	var hero := "Your %s" % cls.get("name", "hero")
	if info.get("finished", false):
		rejoin_title.text = "Raid Over"
		rejoin_body.text = "%s's fight has ended. Rejoin to see the results with your party." % hero
	elif not info.get("hero_alive", true):
		rejoin_title.text = "Raid in Progress"
		rejoin_body.text = "%s has fallen, but the fight goes on — a healer may still revive you." % hero
	else:
		rejoin_title.text = "Raid in Progress"
		rejoin_body.text = "%s is still in the fight. A bot has been playing it while you were away." % hero
	rejoin_stats.text = "Vyrathax %d%%   ·   %s   ·   %d of %d standing" % [roundi(float(info.get("boss_pct", 1.0)) * 100.0),
		("Fight " + RaidWorld.fmt_time(float(info.get("time", 0.0)))) if info.get("started", false) else "Before the pull",
		int(info.get("alive", 0)), int(info.get("party", 5))]


func _process(delta: float) -> void:
	if not visible or not screens["party"].visible:
		return
	_lat_t -= delta
	if _lat_t <= 0.0:
		_lat_t = 0.5
		var lt: Array = Net.latency_text()
		party_latency.text = lt[0]
		party_latency.add_theme_color_override("font_color", lt[1])
