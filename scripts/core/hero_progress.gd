class_name HeroProgress
extends RefCounted
## The hero's level and XP, kept on this computer per hero (user://client.cfg, section [hero:<name>]
## level, xp). Offline only (online/realm storage comes with task O1). docs/GEAR_PROGRESSION.md Phase 1.
## No state until select() is called (dev/sim/raid paths stay at Unit.level 20, nothing saved).

const CFG := "user://client.cfg"
## Level of a hero with no [hero:] section: new heroes and every save from before levels existed.
## H6: level 1 now that the island's monsters have levels (WorldData.MONSTERS level_min..max).
const NEW_HERO_LEVEL := 1

static var active := false
static var path := CFG             # (tests point this at a temp file)
static var hero := ""
static var level := NEW_HERO_LEVEL
static var xp := 0
## Dev (H6c): --level=N sets the hero level in the dev worlds (--hub/--farm/--prologue), where no hero
## is selected and Unit.level would stay 20. 0 = off. Not saved.
static var dev_level := 0


## Switch to this hero (when they enter the world).
static func select(hero_name: String) -> void:
	hero = hero_name
	active = hero_name != ""
	level = NEW_HERO_LEVEL
	xp = 0
	if not active:
		return
	var cf := ConfigFile.new()
	cf.load(path)
	var sec := _section()
	level = clampi(int(cf.get_value(sec, "level", NEW_HERO_LEVEL)), 1, Progression.LEVEL_CAP)
	xp = maxi(0, int(cf.get_value(sec, "xp", 0)))
	if level >= Progression.LEVEL_CAP:
		xp = 0


static func _section() -> String:
	return "hero:" + hero


static func save() -> void:
	if not active:
		return
	var cf := ConfigFile.new()
	cf.load(path)                       # (keep the file's other sections)
	cf.set_value(_section(), "level", level)
	cf.set_value(_section(), "xp", xp)
	cf.save(path)


## Adds XP, handles several level-ups at once, stops at the cap. Returns the levels gained.
static func add_xp(n: float) -> int:
	if not active or level >= Progression.LEVEL_CAP or n <= 0.0:
		return 0
	xp += maxi(1, roundi(n))
	var gained := 0
	while level < Progression.LEVEL_CAP and xp >= Progression.xp_to_next(level):
		xp -= Progression.xp_to_next(level)
		level += 1
		gained += 1
	if level >= Progression.LEVEL_CAP:
		xp = 0
	save()
	return gained


## Quest levels: the hero levels up by finishing set quests (reward.level), not by XP. Raises to n, never lowers.
## Returns the levels gained.
static func set_level(n: int) -> int:
	if not active:
		return 0
	n = clampi(n, 1, Progression.LEVEL_CAP)
	if n <= level:
		return 0
	var gained := n - level
	level = n
	xp = 0
	save()
	return gained
