class_name CharModel
extends Node3D
## A rigged, animated character built from Quaternius parts that share one 65-bone humanoid skeleton:
## an outfit (body, arms, legs, boots; "Ranger" or "Peasant"), the head, eyes and hair of a race body
## ("Orc_Male", "Elf_Female", ...) and the Universal Animation Library.
##
## The packs live in assets/models/quaternius/ (git-ignored: the race kit's licence forbids
## redistributing the raw files). available() says whether they are installed; HeroRig falls back to
## its old procedural body when they are not.
##
## The model faces -Z like every other unit, stands on y = 0 and is about 1.85 m tall.

const DIR := "res://assets/models/quaternius/"
const ANIM_PATH := DIR + "anim/UAL1_Standard.glb"
const HEAD_BONES := ["Head", "neck_01"]
## Clips the base (locomotion) layer can crossfade between.
const LOCO := ["Idle", "Walk", "Jog_Fwd", "Sprint", "Jump", "Sword_Idle", "Spell_Simple_Idle", "Death01",
	"Idle_Talking", "Crouch_Idle", "Fixing_Kneeling", "Idle_Torch",
	# Universal Animation Library 2
	"Idle_Shield", "Idle_FoldArms", "Idle_Rail_Call", "Hit_Knockback", "Farm_Harvest", "Farm_Watering", "Farm_PlantSeed", "Sword_Regular_Combo"]
const ANIM2_PATH := DIR + "anim/UAL2_Standard.glb"
const LOOPED := ["Sword_Idle", "Fixing_Kneeling", "Idle_Rail_Call", "Farm_Harvest", "Farm_Watering", "Farm_PlantSeed", "Sword_Regular_Combo"]

static var _head_cache := {}      # race -> {mesh_name: Mesh}
static var _anim_lib: AnimationLibrary

var skeleton: Skeleton3D
var tree: AnimationTree
var _bt: AnimationNodeBlendTree
var meshes: Array = []            # every MeshInstance3D of the character
var _current := ""


# ------------------------------------------------------------------ loading (cached, threaded)
# A hero's parts take 0.3-0.8 s each to load from disk: they are loaded once and kept (scenes and the
# animation libraries for the whole game, textures for the latest few), and can be loaded ahead on worker
# threads (request + loaded) so building a hero never waits on the disk.

static var _res := {}             # path -> Resource
static var _tex_order: Array = [] # texture paths, oldest first (only the latest TEX_KEEP stay)
const TEX_KEEP := 48


## Start loading these files on worker threads (no wait).
static func request(paths: Array) -> void:
	for p in paths:
		if _res.has(p) or not ResourceLoader.exists(p):
			continue
		if ResourceLoader.load_threaded_get_status(p) == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			ResourceLoader.load_threaded_request(p, "", true)


## Whether these files are loaded (building from them won't touch the disk).
static func loaded(paths: Array) -> bool:
	for p in paths:
		if _res.has(p) or not ResourceLoader.exists(p):
			continue
		if ResourceLoader.load_threaded_get_status(p) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return false
	return true


## A hero part: from the cache, from its threaded load, else loaded now.
static func res(p: String) -> Resource:
	if _res.has(p):
		return _res[p]
	var st := ResourceLoader.load_threaded_get_status(p)
	var r: Resource = ResourceLoader.load_threaded_get(p) if st in [ResourceLoader.THREAD_LOAD_IN_PROGRESS,
		ResourceLoader.THREAD_LOAD_LOADED] else load(p)
	if r != null:
		_res[p] = r
		if r is Texture2D:
			_tex_order.append(p)
			while _tex_order.size() > TEX_KEEP:
				_res.erase(_tex_order.pop_front())
	return r


## Every model file a hero can be built from (start of the game: load them all ahead).
static func all_models() -> Array:
	var out := [ANIM_PATH, ANIM2_PATH]
	for sex in ["Male", "Female"]:
		for o in ["Ranger", "Peasant"]:
			out.append(DIR + "outfits/%s_%s.gltf" % [sex, o])
		for r in ["Elf", "Orc"]:
			out.append(DIR + "%s_%s.glb" % [r, sex])
		out.append(BASE_DIR + "Superhero_%s_FullBody.gltf" % sex)
		for h in HAIR[sex]:
			out.append(BASE_DIR + "hair/%s.gltf" % h)
	return out


## The files create() needs.
static func assets(race: String, outfit: String, opts := {}) -> Array:
	var sex := "Female" if race.ends_with("Female") else "Male"
	var out := [ANIM_PATH, ANIM2_PATH, DIR + "outfits/%s_%s.gltf" % [sex, outfit], DIR + race + ".glb"]
	if opts.has("cloth_tex"):
		out.append(DIR + "outfits/" + String(opts["cloth_tex"]))
	return out


## The files create_dressed() needs (with the worn pieces' textures, the hair and the skin detail).
static func dressed_assets(dressed: Dictionary) -> Array:
	var sex := "Female" if String(dressed.get("body", "Male")) == "Female" else "Male"
	var elf := String(dressed.get("race", "human")) == "elf"
	var out := [ANIM_PATH, ANIM2_PATH, DIR + "Elf_%s.glb" % sex if elf else BASE_DIR + "Superhero_%s_FullBody.gltf" % sex]
	var app := _app(dressed, elf, sex)
	for h in _hair_meshes(app, elf, sex):
		out.append(BASE_DIR + "hair/%s.gltf" % h)
	var det := detail_path(String(app.get("detail", "")), ("Elf_" + sex) if elf else sex)
	if det != "":
		out.append(det)
	for part in ["chest", "legs", "feet", "hands", "shoulders", "waist", "head"]:
		var id := String(dressed.get(part, ""))
		if id != "":
			out.append_array(Items.textures(id, ("Elf_" + sex) if elf else sex).values())
	return out


## The resolved look (Appearance.resolve) of a dressed hero: dressed["look"] (an Appearance), else defaults.
static func _app(dressed: Dictionary, elf: bool, sex: String) -> Dictionary:
	var race := "elf" if elf else "human"
	var a := Appearance.of({"look": dressed.get("look", {})}, race, sex)
	if dressed.has("weight"):          # (dev sheets: a build straight on the dressed dictionary)
		a["weight"] = float(dressed["weight"])
	return Appearance.resolve(a, race, sex)


## The hair pack meshes for a look ("Elf": the elf body's own hair, not a pack).
static func _hair_meshes(app: Dictionary, elf: bool, sex: String) -> Array:
	var style := String(app.get("hair_style", "Elf" if elf else ("SimpleParted" if sex == "Male" else "Long")))
	var out := []
	if style != "Bald" and style != "Elf":
		out.append("Hair_" + style)
	if app.get("beard", sex == "Male" and not elf):
		out.append("Hair_Beard")
	return out


## A skin detail's overlay for a body ("" when none is made): assets/chars/skin/<id>_<body>.png.
static func detail_path(id: String, tex_key: String) -> String:
	if id == "":
		return ""
	var p := "res://assets/chars/skin/%s_%s.png" % [id, tex_key.to_lower()]
	return p if ResourceLoader.exists(p) else ""


static func available() -> bool:
	return ResourceLoader.exists(ANIM_PATH) and ResourceLoader.exists(DIR + "outfits/Male_Ranger.gltf")


## race: "Orc_Male" | "Orc_Female" | "Elf_Male" | "Elf_Female"; outfit: "Ranger" | "Peasant".
## opts: hood (bool), pauldron (bool), tint (Color: multiplies the outfit cloth),
##       cloth_tex (outfit base-colour variant file name), skin_tint (Color for the bare arms/legs).
static func create(race: String, outfit: String, opts := {}) -> CharModel:
	var cm := CharModel.new()
	cm._build(race, outfit, opts)
	return cm


const BASE_DIR := DIR + "base/"
const LAYER_SHADER := "res://shaders/outfit_layers.gdshader"
const HAIR := {"Male": ["Hair_SimpleParted", "Hair_Beard"], "Female": ["Hair_Long"]}   # (the default looks')
const HAIR_TINT := Color(0.42, 0.27, 0.16)
## Hair styles that sit close enough to the scalp to stay on under a hood that has no pressed-in version of
## them (art/models/hood.py makes those for the default hair only).
const HOOD_SAFE := ["Hair_Buzzed", "Hair_BuzzedFemale", "Hair_Beard"]

var body_mat: ShaderMaterial      # dressed heroes: the body's layered outfit material
var _piece_meshes := {}           # dressed heroes: slot -> MeshInstance3D of a piece with its own mesh (boots, gloves)
var look := {}                    # dressed heroes: {body, race, tex, chest, legs, ...}
var app := {}                     # dressed heroes: the resolved Appearance (hair_style, hair_tint, eye_tint, ...)
var pad_hinge: PadHinge           # dressed heroes: swings the shoulder pads' bones (keep it after HeroIK)
var flap_hinge: FlapHinge         # dressed heroes: simulates the belt's front and back plates (swing, legs push)
var _body_mi: MeshInstance3D      # dressed heroes: the body mesh (shaped first: the rest follow its skin)
var shape_key := ""               # (BodyShape's body: "Male", "Elf_Female", "outfit_human_Male_Ranger"...)
var _body_parts: Array = []       # outfit NPCs: the meshes that are the body (shaped first, the rest follow)
var weight := 0.0                 # dressed heroes: the build, -1 slim .. +1 heavy (BodyShape, every skinned mesh)
const HIDE_SLOTS := ["feet", "hands", "head"]   # (pieces that hide the body under them: the shader's <slot>_hide;
	# a head piece only when its mesh has a mask: hoods tuck the elves' ears in, helms hide nothing)


## Whether an elf can wear outfit pieces (their elf fittings are made: armor_kit.py base=Elf_*).
static func elf_dressed_available() -> bool:
	return ResourceLoader.exists("res://assets/chars/painted/painted_elf_male_mask.png") and ResourceLoader.exists(DIR + "Elf_Male.glb")


static func dressed_available() -> bool:
	return ResourceLoader.exists(BASE_DIR + "Superhero_Male_FullBody.gltf") and ResourceLoader.exists(ANIM_PATH)


## A hero dressed in outfit pieces (Items): the Quaternius base body (Superhero_<Male|Female>_FullBody),
## its hair, and the pieces painted on the body by the layering shader.
## dressed: {"body": "Male" | "Female", "chest": item id or "", "legs": item id or ""}
static func create_dressed(dressed: Dictionary) -> CharModel:
	var cm := CharModel.new()
	cm._build_dressed(dressed)
	return cm


func _build_dressed(dressed: Dictionary) -> void:
	var sex := "Female" if String(dressed.get("body", "Male")) == "Female" else "Male"
	var elf := String(dressed.get("race", "human")) == "elf"
	app = _app(dressed, elf, sex)
	var path := DIR + "Elf_%s.glb" % sex if elf else BASE_DIR + "Superhero_%s_FullBody.gltf" % sex
	var body: Node3D = (res(path) as PackedScene).instantiate()
	body.rotation.y = PI   # (faces +Z like the outfit packs)
	add_child(body)
	skeleton = body.get_node("Armature/Skeleton3D") as Skeleton3D
	var hair_tint: Color = app.get("hair_tint", HAIR_TINT)
	for c in skeleton.get_children():
		var mi := c as MeshInstance3D
		if mi == null:
			continue
		var nm := String(mi.name)
		if nm.ends_with("_Horns"):
			mi.queue_free()           # (the race kit's horns: not on heroes)
			continue
		if nm.ends_with("_Hair") and app.get("hair_style", "Elf") != "Elf":
			# an elf with another style: its own hair goes, its brows (the same mesh) stay
			mi.mesh = _brows_only(mi.mesh, skeleton)
			mi.name = nm.replace("_Hair", "_Brows")
			nm = String(mi.name)
		if nm.to_lower().begins_with("superhero") or nm.ends_with("_Body"):
			body_mat = _layer_material(mi.get_active_material(0) as BaseMaterial3D)
			_body_mi = mi
			for s in mi.mesh.get_surface_count():
				mi.set_surface_override_material(s, body_mat)
		else:
			_tint_mesh(mi, {}, null)
			if nm.ends_with("Eyes"):     # (no rim light on the eyeballs: it whitens them)
				for s in mi.mesh.get_surface_count():
					var m := mi.get_surface_override_material(s) as BaseMaterial3D
					if m != null:
						m.rim_enabled = false
						m.emission_energy_multiplier = 0.04
						if app.has("eye_tint") and m.albedo_texture != null:
							m.albedo_texture = AppearanceTex.eye(m.albedo_texture, app["eye_tint"])
							m.emission_texture = m.albedo_texture
			elif nm.ends_with("_Hair") or nm.ends_with("_Brows"):  # (an elf's own hair: its atlas greyed, then dyed)
				for s in mi.mesh.get_surface_count():
					var m := mi.get_surface_override_material(s) as BaseMaterial3D
					if m != null and m.albedo_texture != null:
						m.albedo_texture = AppearanceTex.grey(m.albedo_texture)
						m.albedo_color = hair_tint * 1.15
						m.emission = m.albedo_color
						m.emission_texture = m.albedo_texture
			elif nm == "Eyebrows":       # (the base bodies' brows: the hair's colour)
				for s in mi.mesh.get_surface_count():
					var m := mi.get_surface_override_material(s) as BaseMaterial3D
					if m != null:
						m.albedo_color = hair_tint
						m.emission = hair_tint
		meshes.append(mi)
	for h in _hair_meshes(app, elf, sex):   # (the hair packs are skinned to the same 65 bones, by name)
		var hs: Node = (res(BASE_DIR + "hair/%s.gltf" % h) as PackedScene).instantiate()
		for src in hs.find_children("*", "MeshInstance3D", true, false):
			var mi := MeshInstance3D.new()
			mi.name = h
			mi.mesh = src.mesh
			mi.skin = src.skin
			for s in mi.mesh.get_surface_count():
				var m := src.get_active_material(s) as BaseMaterial3D
				if m != null:
					m = m.duplicate() as BaseMaterial3D
					m.albedo_color = hair_tint
					stylize(m, 0.08)
					mi.set_surface_override_material(s, m)
			skeleton.add_child(mi)
			mi.skeleton = NodePath("..")
			meshes.append(mi)
		hs.free()
	PadHinge.add_bones(skeleton)            # (the shoulder pads' bones, before any pad is bound to them)
	pad_hinge = PadHinge.new()
	pad_hinge.name = "PadHinge"
	skeleton.add_child(pad_hinge)
	FlapHinge.add_bones(skeleton)           # (the belt plates' hinges, before any belt is bound to them)
	flap_hinge = FlapHinge.new()
	flap_hinge.name = "FlapHinge"
	skeleton.add_child(flap_hinge)
	look = {"body": sex, "race": "elf" if elf else "human", "tex": ("Elf_" + sex) if elf else sex}
	shape_key = look["tex"]
	_body_parts = [_body_mi]
	_set_skin()
	weight = clampf(float(app.get("weight", 0.0)), -1.0, 1.0)
	if weight != 0.0:
		BodyShape.apply(_body_mi, skeleton, weight, shape_key, true)   # (first: the pieces follow its skin)
	set_outfit(dressed)
	set_weight(weight)
	_build_tree(body)


# ------------------------------------------------------------------ NPCs in the downloaded outfits

const DYE_SHADER := "res://shaders/outfit_dye.gdshader"


## An NPC in a downloaded prebuilt outfit (Quaternius Ranger / Peasant), dyed and patterned (OutfitDye), with
## a hero-like head: the base body's (human) or the race kit's (elf) head, hair, eyes and skin (Appearance).
## spec: {"race": "human" | "elf", "body": "Male" | "Female", "outfit": "Ranger" | "Peasant",
##        "look": Appearance, "dye": OutfitDye dye, "hood": bool, "pauldron": bool, "show_regions": bool (dev)}
static func create_outfit(spec: Dictionary) -> CharModel:
	var cm := CharModel.new()
	cm._build_outfit(spec)
	return cm


## The files create_outfit() needs.
static func outfit_assets(spec: Dictionary) -> Array:
	var sex := "Female" if String(spec.get("body", "Male")) == "Female" else "Male"
	var elf := String(spec.get("race", "human")) == "elf"
	var outfit := String(spec.get("outfit", "Peasant"))
	var out := [ANIM_PATH, ANIM2_PATH, DIR + "outfits/%s_%s.gltf" % [sex, outfit],
		DIR + "Elf_%s.glb" % sex if elf else BASE_DIR + "Superhero_%s_FullBody.gltf" % sex,
		OutfitDye.DIR + outfit.to_lower() + "_regions_a.png", OutfitDye.DIR + outfit.to_lower() + "_regions_b.png",
		OutfitDye.DIR + "%s_%s_pos.exr" % [outfit.to_lower(), sex.to_lower()]]
	var app := _app(spec, elf, sex)
	for h in _hair_meshes(app, elf, sex):
		out.append(BASE_DIR + "hair/%s.gltf" % h)
	var det := detail_path(String(app.get("detail", "")), ("Elf_" + sex) if elf else sex)
	if det != "":
		out.append(det)
	return out


func _build_outfit(spec: Dictionary) -> void:
	var sex := "Female" if String(spec.get("body", "Male")) == "Female" else "Male"
	var elf := String(spec.get("race", "human")) == "elf"
	var outfit := String(spec.get("outfit", "Peasant"))
	if not outfit in OutfitDye.OUTFITS:
		outfit = "Peasant"
	app = _app(spec, elf, sex)
	var hood := bool(spec.get("hood", false)) and outfit == "Ranger"
	var body: Node3D = (res(DIR + "outfits/%s_%s.gltf" % [sex, outfit]) as PackedScene).instantiate()
	body.rotation.y = PI   # the packs face +Z
	add_child(body)
	skeleton = body.get_node("Armature/Skeleton3D") as Skeleton3D
	look = {"body": sex, "race": "elf" if elf else "human", "tex": ("Elf_" + sex) if elf else sex, "outfit": outfit}
	shape_key = "outfit_%s_%s_%s" % [look["race"], sex, outfit]
	_body_parts = []
	var dye := _dye_material(outfit, sex, spec.get("dye", {}), bool(spec.get("show_regions", false)))
	for c in skeleton.get_children():
		var mi := c as MeshInstance3D
		if mi == null:
			continue
		var nm := String(mi.name)
		if (nm.contains("Hood") and not hood) or (nm.contains("Pauldron") and not spec.get("pauldron", false)):
			mi.queue_free()
			continue
		for si in mi.mesh.get_surface_count():
			var src := mi.get_active_material(si) as BaseMaterial3D
			if src != null and String(src.resource_name).contains("Regular"):
				var sm := _layer_material(src)       # (bare arms and hands: the hero's skin tone)
				_tone(sm)
				mi.set_surface_override_material(si, sm)
			else:
				mi.set_surface_override_material(si, dye)
		meshes.append(mi)
		if not (nm.contains("Belt") or nm.contains("Bracer") or nm.contains("Acc") or nm.contains("Hood")):
			_body_parts.append(mi)          # (the outfit's torso, arms, legs, feet: the body itself)
	# the head: cut from the hero body (same skeleton, bound by bone names), its eyes and brows
	var hsrc: Node = (res(DIR + "Elf_%s.glb" % sex if elf else BASE_DIR + "Superhero_%s_FullBody.gltf" % sex) as PackedScene).instantiate()
	var hsk := hsrc.get_node("Armature/Skeleton3D") as Skeleton3D
	var hair_tint: Color = app.get("hair_tint", HAIR_TINT)
	for c in hsk.get_children():
		var src := c as MeshInstance3D
		if src == null:
			continue
		var nm := String(src.name)
		if nm.ends_with("_Horns"):
			continue
		var mi := MeshInstance3D.new()
		mi.name = nm
		mi.skin = src.skin
		if nm.to_lower().begins_with("superhero") or nm.ends_with("_Body"):
			mi.name = "Head"
			mi.mesh = _head_cached(src.mesh, src.skin)
			body_mat = _layer_material(src.get_active_material(0) as BaseMaterial3D)
			for si in mi.mesh.get_surface_count():
				mi.set_surface_override_material(si, body_mat)
			_body_mi = mi
		elif nm.ends_with("_Hair"):
			if app.get("hair_style", "Elf") != "Elf" or hood:
				mi.mesh = _brows_only(src.mesh, hsk)
				mi.name = nm.replace("_Hair", "_Brows")
			else:
				mi.mesh = src.mesh
			_dye_hair(mi, src, hair_tint, true)
		else:
			mi.mesh = src.mesh
			_tint_mesh_from(mi, src)
			if nm.ends_with("Eyes"):
				for si in mi.mesh.get_surface_count():
					var m := mi.get_surface_override_material(si) as BaseMaterial3D
					if m != null:
						m.rim_enabled = false
						m.emission_energy_multiplier = 0.04
						if app.has("eye_tint") and m.albedo_texture != null:
							m.albedo_texture = AppearanceTex.eye(m.albedo_texture, app["eye_tint"])
							m.emission_texture = m.albedo_texture
			elif nm == "Eyebrows":
				_dye_hair(mi, src, hair_tint, false)
		skeleton.add_child(mi)
		mi.skeleton = NodePath("..")
		meshes.append(mi)
	hsrc.free()
	_body_parts.append(_body_mi)
	for h in _hair_meshes(app, elf, sex):
		var hs: Node = (res(BASE_DIR + "hair/%s.gltf" % h) as PackedScene).instantiate()
		for src in hs.find_children("*", "MeshInstance3D", true, false):
			var mi := MeshInstance3D.new()
			mi.name = h
			mi.mesh = src.mesh
			mi.skin = src.skin
			_dye_hair(mi, src, hair_tint, false)
			skeleton.add_child(mi)
			mi.skeleton = NodePath("..")
			meshes.append(mi)
		hs.free()
	_set_skin()
	if hood:    # (the hood's own pressed-in hair; long styles without one tucked away; elf ears under it)
		var hide := "res://assets/chars/hood/hide_%s.png" % String(look["tex"]).to_lower()
		body_mat.set_shader_parameter("head_hide_on", elf and ResourceLoader.exists(hide))
		if elf and ResourceLoader.exists(hide):
			body_mat.set_shader_parameter("head_hide", res(hide) as Texture2D)
		for mi in meshes:
			if is_instance_valid(mi) and String(mi.name).contains("Hair") and not String(mi.name).ends_with("_Brows"):
				var pressed := _hood_hair(mi as MeshInstance3D, true)
				(mi as Node3D).visible = pressed or String(mi.name) in HOOD_SAFE
	weight = clampf(float(app.get("weight", 0.0)), -1.0, 1.0)
	set_weight(weight)
	_build_tree(body)


## Change an outfit NPC's dye (no rebuild).
func set_dye(dye: Dictionary) -> void:
	var outfit := String(look.get("outfit", ""))
	if outfit == "":
		return
	var p := OutfitDye.params(outfit, dye)
	for mi in meshes:
		if not is_instance_valid(mi):
			continue
		for si in (mi as MeshInstance3D).mesh.get_surface_count():
			var m := (mi as MeshInstance3D).get_surface_override_material(si) as ShaderMaterial
			if m != null and m.shader != null and m.shader.resource_path == DYE_SHADER:
				for k in p:
					m.set_shader_parameter(k, p[k])
				m.set_shader_parameter("albedo_tex", _outfit_albedo(outfit, int(dye.get("tex", 0))))
				return


static func _outfit_albedo(outfit: String, variant: int) -> Texture2D:
	var f := "T_%s_BaseColor.png" % outfit
	if variant == 1:
		f = "T_%s_BaseColor.png" % ("Ranger_3" if outfit == "Ranger" else "Peasant_2")
	return res(DIR + "outfits/" + f) as Texture2D


func _dye_material(outfit: String, sex: String, dye: Dictionary, show := false) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(DYE_SHADER) as Shader
	m.set_shader_parameter("albedo_tex", _outfit_albedo(outfit, int(dye.get("tex", 0))))
	m.set_shader_parameter("normal_tex", res(DIR + "outfits/T_%s_Normal.png" % outfit) as Texture2D)
	m.set_shader_parameter("orm_tex", res(DIR + "outfits/T_%s_ORM.png" % outfit) as Texture2D)
	var o := OutfitDye.DIR + outfit.to_lower()
	m.set_shader_parameter("regions_a", res(o + "_regions_a.png") as Texture2D)
	m.set_shader_parameter("regions_b", res(o + "_regions_b.png") as Texture2D)
	m.set_shader_parameter("pos_map", res(o + "_%s_pos.exr" % sex.to_lower()) as Texture2D)
	var p := OutfitDye.params(outfit, dye)
	for k in p:
		m.set_shader_parameter(k, p[k])
	if app.has("skin_tone"):
		var c: Color = app["skin_tone"]
		m.set_shader_parameter("skin_tone", Vector3(c.r, c.g, c.b))
	m.set_shader_parameter("show_regions", show)
	return m


## The skin tone on a layering material (no outfit layers: bare outfit skin).
func _tone(m: ShaderMaterial) -> void:
	if not app.has("skin_tone"):
		return
	var c: Color = app["skin_tone"]
	m.set_shader_parameter("tone_on", true)
	m.set_shader_parameter("skin_tone", Vector3(c.r, c.g, c.b))
	m.set_shader_parameter("skin_ref", AppearanceTex.skin_ref(m.get_shader_parameter("skin_albedo")))


## A hair (or brow) mesh's materials dyed; atlas: an elf's colour atlas (greyed first).
func _dye_hair(mi: MeshInstance3D, src: MeshInstance3D, tint: Color, atlas: bool) -> void:
	for si in mi.mesh.get_surface_count():
		var m := src.get_active_material(si) as BaseMaterial3D
		if m == null:
			continue
		m = m.duplicate() as BaseMaterial3D
		stylize(m, 0.08)
		if atlas and m.albedo_texture != null:
			m.albedo_texture = AppearanceTex.grey(m.albedo_texture)
			m.emission_texture = m.albedo_texture
			m.albedo_color = tint * 1.15
		else:
			m.albedo_color = tint
		m.emission = m.albedo_color
		mi.set_surface_override_material(si, m)


func _tint_mesh_from(mi: MeshInstance3D, src: MeshInstance3D) -> void:
	for si in mi.mesh.get_surface_count():
		var m := src.get_active_material(si) as BaseMaterial3D
		if m != null:
			m = m.duplicate() as BaseMaterial3D
			stylize(m)
			mi.set_surface_override_material(si, m)


## A body mesh cut down to its head and neck, kept.
static func _head_cached(mesh: Mesh, skin: Skin) -> ArrayMesh:
	var key := "headcut|%d" % mesh.get_instance_id()
	if not _head_cache.has(key):
		_head_cache[key] = _head_only(mesh, skin)
	return _head_cache[key]


## The skin's tone and its painted detail (the layering shader: before any outfit piece goes on top).
func _set_skin() -> void:
	if body_mat == null:
		return
	var tone_on := app.has("skin_tone")
	body_mat.set_shader_parameter("tone_on", tone_on)
	if tone_on:
		var c: Color = app["skin_tone"]
		body_mat.set_shader_parameter("skin_tone", Vector3(c.r, c.g, c.b))
		body_mat.set_shader_parameter("skin_ref", AppearanceTex.skin_ref(body_mat.get_shader_parameter("skin_albedo")))
	var det := detail_path(String(app.get("detail", "")), String(look["tex"]))
	body_mat.set_shader_parameter("detail_on", det != "")
	if det != "":
		body_mat.set_shader_parameter("detail_tex", res(det) as Texture2D)


## The hero's build (-1 slim .. +1 heavy) on the body, the hair and every piece worn.
func set_weight(w: float) -> void:
	weight = clampf(w, -1.0, 1.0)
	for mi in _body_parts:
		BodyShape.apply(mi as MeshInstance3D, skeleton, weight, shape_key, true)
	for mi in meshes:
		if is_instance_valid(mi) and not (mi in _body_parts):
			BodyShape.apply(mi as MeshInstance3D, skeleton, weight, shape_key)


## A piece with its own mesh (boots: "feet", gloves: "hands", pauldrons: "shoulders"): the mesh fitted to this
## body, rebound to the skeleton by bone names, its item's textures; the body's own surface under it hidden
## (the shader's <slot>_hide mask; a pad floating over the shoulder hides nothing). Pauldrons ride their own
## bones (PadHinge), put where the mesh was bound.
func _set_mesh_piece(slot: String, id: String) -> void:
	if _piece_meshes.has(slot):
		(_piece_meshes[slot] as Node).queue_free()
		meshes.erase(_piece_meshes[slot])
		_piece_meshes.erase(slot)
	var tex := Items.textures(id, look["tex"]) if id != "" else {}
	var ok := not tex.is_empty() and tex.has("mesh") and ResourceLoader.exists(tex["mesh"])
	if slot in HIDE_SLOTS:
		var hide := ok and ResourceLoader.exists(String(tex.get("hide", "")))
		body_mat.set_shader_parameter(slot + "_hide_on", hide)
		if hide:
			body_mat.set_shader_parameter(slot + "_hide", res(tex["hide"]) as Texture2D)
	look[slot] = id if ok else ""
	if not ok:
		return
	var src: Node = (res(tex["mesh"]) as PackedScene).instantiate()
	var srcm := src.find_children("*", "MeshInstance3D", true, false)
	if srcm.is_empty():
		src.free()
		return
	var mi := MeshInstance3D.new()
	mi.name = "Piece_" + slot
	mi.mesh = srcm[0].mesh
	mi.skin = srcm[0].skin
	if slot == "shoulders":
		PadHinge.fit_rest(skeleton, mi.skin)
	elif slot == "waist":
		FlapHinge.fit_rest(skeleton, mi.skin)
		if flap_hinge != null:
			flap_hinge.reset()
			flap_hinge.fit_widths(skeleton, mi.mesh, mi.skin)
	var m := StandardMaterial3D.new()
	m.albedo_texture = res(tex["basecolor"]) as Texture2D
	m.normal_enabled = true
	m.normal_texture = res(tex["normal"]) as Texture2D
	var orm := res(tex["orm"]) as Texture2D
	m.roughness = 0.72       # (painted metal: the colour and the shine are in the paint, not sky reflections)
	m.metallic = 0.1
	m.metallic_specular = 0.25
	m.ao_enabled = true
	m.ao_texture = orm
	m.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	stylize(m, 0.1)
	m.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY   # (a glow OF the paint: ADD would add white)
	m.rim = 0.12
	for s in mi.mesh.get_surface_count():
		mi.set_surface_override_material(s, m)
	skeleton.add_child(mi)
	mi.skeleton = NodePath("..")
	meshes.append(mi)
	_piece_meshes[slot] = mi
	src.free()
	if weight != 0.0:
		BodyShape.apply(mi, skeleton, weight, shape_key)


## A hair mesh swapped for its hooded version (art/models/hood.py: the same hair pressed in under the hood,
## assets/chars/hood/hair_<body>_<name>.glb) or back to its own. Materials stay (same surfaces).
## Returns whether a pressed-in version was put on.
func _hood_hair(mi: MeshInstance3D, on: bool) -> bool:
	if mi == null:
		return false
	if not mi.has_meta("own_mesh"):
		mi.set_meta("own_mesh", mi.mesh)
		mi.set_meta("own_skin", mi.skin)
	var mesh: Mesh = mi.get_meta("own_mesh")
	var skin: Skin = mi.get_meta("own_skin")
	var path := "res://assets/chars/hood/hair_%s_%s.glb" % [String(look["tex"]).to_lower(), mi.name]
	var pressed := false
	if on and ResourceLoader.exists(path):
		var src: Node = (res(path) as PackedScene).instantiate()
		var found := src.find_children("*", "MeshInstance3D", true, false)
		if not found.is_empty() and (found[0] as MeshInstance3D).mesh.get_surface_count() == mesh.get_surface_count():
			mesh = (found[0] as MeshInstance3D).mesh
			skin = (found[0] as MeshInstance3D).skin
			pressed = true
		src.free()
	BodyShape.reset(mi)
	mi.mesh = mesh
	mi.skin = skin
	if weight != 0.0:
		BodyShape.apply(mi, skeleton, weight, shape_key)
	return pressed


## The layering material, starting from the body's own skin material.
func _layer_material(skin: BaseMaterial3D) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(LAYER_SHADER) as Shader
	if skin != null:
		m.set_shader_parameter("skin_albedo", skin.albedo_texture)
		if skin.normal_texture != null:
			m.set_shader_parameter("skin_normal", skin.normal_texture)
			m.set_shader_parameter("has_skin_normal", true)
		if skin.roughness_texture != null:
			m.set_shader_parameter("skin_rough", skin.roughness_texture)
	return m


## Wear these pieces (a dressed hero only): {"chest", "legs", "feet", "hands", "shoulders": id or ""}; the
## body stays.
func set_outfit(dressed: Dictionary) -> void:
	if body_mat == null:
		return
	for slot in ["feet", "hands", "shoulders", "waist", "head"]:
		_set_mesh_piece(slot, String(dressed.get(slot, "")))
	# (a helmet worn: the hair and beard are under it; a hood: the hair stays, pressed in under the cloth)
	var head_id := String(look.get("head", ""))
	var hooded := head_id != "" and String(Items.get_item(head_id).get("mesh", "")) == "hood"
	for mi in meshes:
		if is_instance_valid(mi) and String(mi.name).contains("Hair") and not String(mi.name).ends_with("_Brows"):
			var pressed := _hood_hair(mi as MeshInstance3D, hooded)
			(mi as Node3D).visible = head_id == "" or (hooded and (pressed or String(mi.name) in HOOD_SAFE))
	for part in ["chest", "legs"]:
		var id := String(dressed.get(part, ""))
		var tex := Items.textures(id, look["tex"]) if id != "" else {}
		var ok := not tex.is_empty() and ResourceLoader.exists(tex["basecolor"])
		body_mat.set_shader_parameter(part + "_on", ok)
		if ok:
			for k in ["basecolor", "normal", "orm", "mask"]:
				body_mat.set_shader_parameter(part + "_" + ("albedo" if k == "basecolor" else k), res(tex[k]) as Texture2D)
		look[part] = id if ok else ""


func _build(race: String, outfit: String, opts: Dictionary) -> void:
	var sex := "Female" if race.ends_with("Female") else "Male"
	var body: Node3D = (res(DIR + "outfits/%s_%s.gltf" % [sex, outfit]) as PackedScene).instantiate()
	body.rotation.y = PI   # the packs face +Z
	add_child(body)
	skeleton = body.get_node("Armature/Skeleton3D") as Skeleton3D
	var cloth_tex: Texture2D = null
	if opts.has("cloth_tex"):
		cloth_tex = res(DIR + "outfits/" + String(opts["cloth_tex"])) as Texture2D
	for c in skeleton.get_children():
		var mi := c as MeshInstance3D
		if mi == null:
			continue
		var nm := String(mi.name)
		if nm.contains("Hood") and not opts.get("hood", false):
			mi.queue_free()
			continue
		if nm.contains("Pauldron") and not opts.get("pauldron", true):
			mi.queue_free()
			continue
		_tint_mesh(mi, opts, cloth_tex)
		meshes.append(mi)
	# Head, eyes and hair from the race body, bound to the outfit's skeleton (same bone names and order)
	var parts := _race_parts(race, opts.get("hood", false) or opts.get("no_hair", false))
	for p in parts:
		var mi := MeshInstance3D.new()
		mi.name = p["name"]
		mi.mesh = p["mesh"]
		mi.skin = p["skin"]
		for s in mi.mesh.get_surface_count():
			var m = p["mats"][s] if s < p["mats"].size() else null
			if m != null:
				mi.set_surface_override_material(s, m)
		skeleton.add_child(mi)
		mi.skeleton = NodePath("..")
		meshes.append(mi)
	_build_tree(body)


## Animation graph: a crossfading locomotion state, then two one-shot action layers on top of it,
## one for the whole body (standing still) and one for the upper body only (attacking on the move).
func _build_tree(body: Node3D) -> void:
	tree = AnimationTree.new()
	tree.name = "AnimationTree"
	body.add_child(tree)
	tree.root_node = NodePath("..")   # the library's tracks address "Armature/Skeleton3D:<bone>"
	tree.add_animation_library("", _library())
	_bt = AnimationNodeBlendTree.new()
	var tr := AnimationNodeTransition.new()
	tr.xfade_time = 0.2
	_bt.add_node("loco", tr)
	for i in LOCO.size():
		tr.add_input(LOCO[i])
		var a := AnimationNodeAnimation.new()
		a.animation = LOCO[i]
		_bt.add_node("a_" + LOCO[i], a)
		_bt.connect_node("loco", i, "a_" + LOCO[i])
	_bt.add_node("loco_speed", AnimationNodeTimeScale.new())
	_bt.connect_node("loco_speed", 0, "loco")
	var prev := "loco_speed"
	for k in ["full", "up"]:
		var act := AnimationNodeAnimation.new()
		act.animation = "Sword_Attack"
		_bt.add_node("act_" + k, act)
		_bt.add_node("act_speed_" + k, AnimationNodeTimeScale.new())
		_bt.connect_node("act_speed_" + k, 0, "act_" + k)
		var os := AnimationNodeOneShot.new()
		os.fadein_time = 0.08
		os.fadeout_time = 0.2
		if k == "up":
			os.filter_enabled = true
			var spine := skeleton.find_bone("spine_01")
			for b in skeleton.get_bone_count():
				if b == spine or _descends(b, spine):
					os.set_filter_path(NodePath("Armature/Skeleton3D:" + skeleton.get_bone_name(b)), true)
		_bt.add_node("os_" + k, os)
		_bt.connect_node("os_" + k, 0, prev)
		_bt.connect_node("os_" + k, 1, "act_speed_" + k)
		prev = "os_" + k
	_bt.connect_node("output", 0, prev)
	tree.tree_root = _bt
	tree.active = true


func _descends(b: int, ancestor: int) -> bool:
	var p := skeleton.get_bone_parent(b)
	while p >= 0:
		if p == ancestor:
			return true
		p = skeleton.get_bone_parent(p)
	return false


func _tint_mesh(mi: MeshInstance3D, opts: Dictionary, cloth_tex: Texture2D) -> void:
	for s in mi.mesh.get_surface_count():
		var src := mi.get_active_material(s) as BaseMaterial3D
		if src == null:
			continue
		var m := src.duplicate() as BaseMaterial3D
		var tex_path := m.albedo_texture.resource_path if m.albedo_texture else ""
		var is_skin := tex_path.contains("Regular_") or String(m.resource_name).to_lower().contains("skin")
		if is_skin:
			if opts.has("skin_tint"):
				m.albedo_color = opts["skin_tint"]
		else:
			if cloth_tex != null:
				m.albedo_texture = cloth_tex
			if opts.has("tint"):
				m.albedo_color = Color.WHITE.lerp(opts["tint"], 0.7)   # dye the cloth, keep leather and metal readable
		stylize(m)
		mi.set_surface_override_material(s, m)


## Readable in the game's dim, fire-lit scenes: a rim light and a soft glow of the material's own
## colours, so the character never turns into a black silhouette against the lava.
static func stylize(m: BaseMaterial3D, glow := 0.12) -> void:
	m.rim_enabled = true
	m.rim = 0.3
	m.rim_tint = 0.5
	m.emission_enabled = true
	m.emission = m.albedo_color
	m.emission_texture = m.albedo_texture
	m.emission_energy_multiplier = glow


## The race body's head (cut out of the full body: only triangles skinned to the head and neck),
## plus its eyes and hair (not hair under a hood). Cached per race.
static func _race_parts(race: String, hooded: bool) -> Array:
	var key := race + (":hood" if hooded else "")
	if _head_cache.has(key):
		return _head_cache[key]
	var src: Node = (res(DIR + race + ".glb") as PackedScene).instantiate()
	var sk := src.get_node("Armature/Skeleton3D") as Skeleton3D
	var out := []
	for c in sk.get_children():
		var mi := c as MeshInstance3D
		if mi == null:
			continue
		var nm := String(mi.name)
		if nm.ends_with("_Horns") or (hooded and nm.ends_with("_Hair")):
			continue
		var mesh: Mesh = mi.mesh
		if nm.ends_with("_Body"):
			mesh = _head_only(mi.mesh, mi.skin)
		var mats := []
		for s in mi.mesh.get_surface_count():
			var m := mi.get_active_material(s) as BaseMaterial3D
			if m != null:
				m = m.duplicate() as BaseMaterial3D
				stylize(m, 0.06 if nm.ends_with("_Eyes") else 0.1)
			mats.append(m)
		out.append({"name": nm.replace("_Body", "_Head"), "mesh": mesh, "skin": mi.skin, "mats": mats})
	src.free()
	_head_cache[key] = out
	return out


## An elf hair mesh cut down to its brows (the triangles over the eyes, in front of the forehead). Cached.
static func _brows_only(mesh: Mesh, sk: Skeleton3D) -> ArrayMesh:
	var key := "brows|%d" % mesh.get_instance_id()
	if _head_cache.has(key):
		return _head_cache[key]
	var hb := sk.get_bone_global_rest(sk.find_bone("Head")).origin
	var out := ArrayMesh.new()
	for s in mesh.get_surface_count():
		var arrays: Array = mesh.surface_get_arrays(s)
		for c in [Mesh.ARRAY_CUSTOM0, Mesh.ARRAY_CUSTOM1, Mesh.ARRAY_CUSTOM2, Mesh.ARRAY_CUSTOM3]:
			arrays[c] = null
		var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var kept := PackedInt32Array()
		for t in range(0, idx.size(), 3):
			var ok := true
			for k in 3:
				var p := v[idx[t + k]] - hb
				ok = ok and p.z > 0.06 and p.y > 0.08 and p.y < 0.13 and absf(p.x) < 0.058
			if ok:
				kept.append_array([idx[t], idx[t + 1], idx[t + 2]])
		if kept.is_empty():
			continue
		arrays[Mesh.ARRAY_INDEX] = kept
		var per := (arrays[Mesh.ARRAY_BONES] as PackedInt32Array).size() / maxi(v.size(), 1)
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {},
			Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS if per == 8 else 0)
		out.surface_set_material(out.get_surface_count() - 1, mesh.surface_get_material(s))
	_head_cache[key] = out
	return out


static func _head_only(mesh: Mesh, skin: Skin) -> ArrayMesh:
	var keep_bind := {}
	for i in skin.get_bind_count():
		if String(skin.get_bind_name(i)) in HEAD_BONES:
			keep_bind[i] = true
	var out := ArrayMesh.new()
	for s in mesh.get_surface_count():
		var arrays: Array = mesh.surface_get_arrays(s)
		for c in [Mesh.ARRAY_CUSTOM0, Mesh.ARRAY_CUSTOM1, Mesh.ARRAY_CUSTOM2, Mesh.ARRAY_CUSTOM3]:
			arrays[c] = null       # (spare glTF channels: added back they need their formats)
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var vcount: int = (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		var per := bones.size() / maxi(vcount, 1)
		var is_head := PackedByteArray()
		is_head.resize(vcount)
		for v in vcount:
			var best := 0
			var bw := -1.0
			for k in per:
				if weights[v * per + k] > bw:
					bw = weights[v * per + k]
					best = bones[v * per + k]
			is_head[v] = 1 if keep_bind.has(best) else 0
		var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var kept := PackedInt32Array()
		for t in range(0, idx.size(), 3):
			if is_head[idx[t]] and is_head[idx[t + 1]] and is_head[idx[t + 2]]:
				kept.append_array([idx[t], idx[t + 1], idx[t + 2]])
		arrays[Mesh.ARRAY_INDEX] = kept
		var flags := Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS if per == 8 else 0
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
	return out


## Both Universal Animation Libraries (same skeleton) merged into one; library 2 is optional.
static func _library() -> AnimationLibrary:
	if _anim_lib == null:
		_anim_lib = AnimationLibrary.new()
		for path in [ANIM_PATH, ANIM2_PATH]:
			if not ResourceLoader.exists(path):
				continue
			var src: Node = (res(path) as PackedScene).instantiate()
			var ap := src.get_node("AnimationPlayer") as AnimationPlayer
			for n in ap.get_animation_list():
				if _anim_lib.has_animation(n):
					continue
				var a: Animation = ap.get_animation(n).duplicate()
				if n in LOOPED:  # (Godot already loops the "_Loop" clips and drops the suffix)
					a.loop_mode = Animation.LOOP_LINEAR
				_anim_lib.add_animation(n, a)
			src.free()
		# One-shot twins of the looping clips: a looped clip in a OneShot never finishes (frozen pose)
		for n in _anim_lib.get_animation_list():
			var la := _anim_lib.get_animation(n)
			if la.loop_mode != Animation.LOOP_NONE and not n.ends_with("_Once"):
				var once := la.duplicate() as Animation
				once.loop_mode = Animation.LOOP_NONE
				_anim_lib.add_animation(n + "_Once", once)
		# Locomotion inputs whose clip is missing (library 2 not installed) fall back to Idle
		for n in LOCO:
			if not _anim_lib.has_animation(n):
				_anim_lib.add_animation(n, _anim_lib.get_animation("Idle"))
	return _anim_lib


func has_clip(nm: String) -> bool:
	return tree.has_animation(nm)


## Crossfade the base layer to a locomotion clip (one of LOCO); a non-looping one (Death01) holds
## its last frame.
func play_loop(nm: String, speed := 1.0) -> void:
	tree.set("parameters/loco_speed/scale", speed)
	if _current == nm:
		return
	_current = nm
	tree.set("parameters/loco/transition_request", nm)


## Play a one-shot clip over the base layer, then blend back. upper: arms and torso only, so the
## legs keep walking.
func play_once(nm: String, speed := 1.0, upper := false) -> void:
	var k := "up" if upper else "full"
	var other := "full" if upper else "up"
	if _anim_lib.has_animation(nm + "_Once"):
		nm += "_Once"   # never feed a looping clip to a one-shot
	tree.set("parameters/os_%s/request" % other, AnimationNodeOneShot.ONE_SHOT_REQUEST_FADE_OUT)
	(_bt.get_node("act_" + k) as AnimationNodeAnimation).animation = nm
	tree.set("parameters/act_speed_%s/scale" % k, speed)
	tree.set("parameters/os_%s/request" % k, AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)


func stop_once() -> void:
	for k in ["full", "up"]:
		tree.set("parameters/os_%s/request" % k, AnimationNodeOneShot.ONE_SHOT_REQUEST_FADE_OUT)


func clip_length(nm: String) -> float:
	if _anim_lib.has_animation(nm + "_Once"):
		nm += "_Once"
	var a := tree.get_animation(nm)
	return a.length if a != null else 1.0


func current() -> String:
	return _current


func bone(nm: String) -> int:
	return skeleton.find_bone(nm)


## Attach a node to a bone (it follows the animated bone every frame).
func attach(bone_name: String) -> BoneAttachment3D:
	var ba := BoneAttachment3D.new()
	ba.bone_name = bone_name
	skeleton.add_child(ba)
	return ba
