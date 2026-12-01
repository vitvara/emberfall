class_name Accounts
extends RefCounted
## Realm accounts, stored on the server only (user://accounts.json).
## Passwords are never stored: each account keeps a random salt and a PBKDF2-HMAC-SHA256 hash.
## Each account keeps up to MAX_CHARS heroes ("chars": [{name, class, created}]); hero names are unique
## across the realm, as in an MMO.

const PATH := "user://accounts.json"
const ITERATIONS := 12000
const MAX_CHARS := 6

var _db := {}
var _crypto := Crypto.new()


func _init() -> void:
	if FileAccess.file_exists(PATH):
		var f := FileAccess.open(PATH, FileAccess.READ)
		var data = JSON.parse_string(f.get_as_text())
		if data is Dictionary:
			_db = data


func count() -> int:
	return _db.size()


static func valid_name(n: String) -> String:
	if n.length() < 3 or n.length() > 16:
		return "Name must be 3-16 characters."
	var re := RegEx.create_from_string("^[A-Za-z0-9_]+$")
	if re.search(n) == null:
		return "Name may use letters, numbers and _ only."
	return ""


## A hero's name: 3-12 letters, a capital first (it reads as a name above the hero's head).
static func valid_hero_name(n: String) -> String:
	if n.length() < 3 or n.length() > 12:
		return "Hero names are 3-12 letters."
	if RegEx.create_from_string("^[A-Za-z]+$").search(n) == null:
		return "Hero names use letters only."
	return ""


## "aeLwyn" -> "Aelwyn"
static func hero_case(n: String) -> String:
	n = n.strip_edges()
	return n.substr(0, 1).to_upper() + n.substr(1).to_lower() if n != "" else n


## The heroes of an account (a copy).
func chars(user: String) -> Array:
	return (_db.get(user.to_lower(), {}).get("chars", []) as Array).duplicate(true)


func find_char(user: String, hero: String) -> Dictionary:
	for c in chars(user):
		if String(c["name"]).to_lower() == hero.to_lower():
			return c
	return {}


func char_taken(hero: String) -> bool:
	for k in _db:
		for c in _db[k].get("chars", []):
			if String(c["name"]).to_lower() == hero.to_lower():
				return true
	return false


## Returns "" on success, otherwise the reason.
## look: the hero's Appearance as Appearance.encode's code ("" = the race's defaults).
func add_char(user: String, hero: String, cid: String, race := "", sex := "", look := "") -> String:
	var rec: Dictionary = _db.get(user.to_lower(), {})
	if rec.is_empty():
		return "No such account."
	hero = hero_case(hero)
	var err := valid_hero_name(hero)
	if err != "":
		return err
	if not GameData.CLASSES.has(cid):
		return "Unknown class."
	var list: Array = rec.get("chars", [])
	if list.size() >= MAX_CHARS:
		return "You have %d heroes already. Delete one first." % MAX_CHARS
	if char_taken(hero):
		return "That name is already taken."
	var rec_h := {"name": hero, "class": cid, "created": Time.get_datetime_string_from_system(true)}
	var rl := Races.of({"race": race, "sex": sex, "look": look})
	if not rl.is_empty():
		rec_h["race"] = rl["race"]
		rec_h["sex"] = rl["sex"]
		rec_h["look"] = Appearance.encode(rl["look"])   # (checked and clamped: never a client's raw string)
	list.append(rec_h)
	rec["chars"] = list
	_save()
	return ""


## Where a hero last stood in the open world: [x, y, z, facing] (hub-local). Written when they leave
## the world, when a raid starts (so they come back to where they joined it) and now and then.
func set_char_pos(user: String, hero: String, pos: Array) -> void:
	for c in _db.get(user.to_lower(), {}).get("chars", []):
		if String(c["name"]).to_lower() == hero.to_lower():
			c["pos"] = pos
			_save()
			return


func delete_char(user: String, hero: String) -> String:
	var rec: Dictionary = _db.get(user.to_lower(), {})
	var list: Array = rec.get("chars", [])
	for i in list.size():
		if String(list[i]["name"]).to_lower() == hero.to_lower():
			list.remove_at(i)
			rec["chars"] = list
			_save()
			return ""
	return "No such hero."


static func valid_password(p: String) -> String:
	if p.length() < 6:
		return "Password must be at least 6 characters."
	if p.length() > 128:
		return "Password is too long."
	return ""


## Returns "" on success, otherwise the reason.
func register(user: String, password: String) -> String:
	var err := valid_name(user)
	if err == "":
		err = valid_password(password)
	if err != "":
		return err
	var key := user.to_lower()
	if _db.has(key):
		return "That name is already taken."
	var salt := _crypto.generate_random_bytes(16)
	_db[key] = {"name": user, "salt": salt.hex_encode(), "iter": ITERATIONS,
		"hash": _pbkdf2(password, salt, ITERATIONS).hex_encode(), "created": Time.get_datetime_string_from_system(true)}
	_save()
	return ""


## Returns the account's display name on success, or "" if the name/password is wrong.
func verify(user: String, password: String) -> String:
	var rec: Dictionary = _db.get(user.to_lower(), {})
	if rec.is_empty():
		_pbkdf2(password, PackedByteArray([1, 2, 3]), ITERATIONS)  # same work either way
		return ""
	var expect: PackedByteArray = String(rec["hash"]).hex_decode()
	var got := _pbkdf2(password, String(rec["salt"]).hex_decode(), int(rec["iter"]))
	return String(rec["name"]) if _same(expect, got) else ""


func _save() -> void:
	var tmp := PATH + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	f.store_string(JSON.stringify(_db, "\t"))
	f.close()
	DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(PATH))


func _pbkdf2(password: String, salt: PackedByteArray, iters: int) -> PackedByteArray:
	var key := password.to_utf8_buffer()
	var block := salt.duplicate()
	block.append_array(PackedByteArray([0, 0, 0, 1]))
	var u := _crypto.hmac_digest(HashingContext.HASH_SHA256, key, block)
	var out := u.duplicate()
	for i in range(1, iters):
		u = _crypto.hmac_digest(HashingContext.HASH_SHA256, key, u)
		for j in out.size():
			out[j] = out[j] ^ u[j]
	return out


static func _same(a: PackedByteArray, b: PackedByteArray) -> bool:
	if a.size() != b.size():
		return false
	var diff := 0
	for i in a.size():
		diff |= a[i] ^ b[i]
	return diff == 0
