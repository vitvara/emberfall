class_name CharKit
extends Node3D
## A character generated from code (art/models/characters.py, docs/CHARACTERS.md): a race body on the
## Universal Animation Library skeleton, with armour pieces and a weapon put on it, animated with the same
## clips as CharModel (CharModel._library()).
##
## The body is split into regions (material slots skin_head, skin_torso, skin_arms, skin_hands, skin_legs,
## skin_feet, underwear); a piece of armour hides the regions it covers. Shading is painted into vertex
## colours, so the materials here only set the colour: the race's skin, its hair, the underwear's cloth.
##
## Faces -Z like every other unit, stands on y = 0, about 1.8 m tall.

const DIR := "res://assets/chars/"
const SKIN := {"human": Color(0.86, 0.64, 0.5), "elf": Color(0.9, 0.8, 0.78)}
const HAIR := {"human": Color(0.42, 0.27, 0.15), "elf": Color(0.95, 0.92, 0.82)}   # (× the strand texture)
const UNDERWEAR := Color(0.42, 0.33, 0.2)

static var _hidden: ShaderMaterial

var race := ""
var skeleton: Skeleton3D
var anim: AnimationPlayer
var body: MeshInstance3D
var _root: Node3D


static func available(r: String) -> bool:
	return ResourceLoader.exists(DIR + "body_%s.glb" % r)


static func create(r: String) -> CharKit:
	var ck := CharKit.new()
	ck._build(r)
	return ck


func _build(r: String) -> void:
	race = r
	_root = (load(DIR + "body_%s.glb" % r) as PackedScene).instantiate()
	_root.rotation.y = PI   # (built facing -Y in Blender: +Z here; units face -Z)
	add_child(_root)
	skeleton = _root.get_node("Armature/Skeleton3D") as Skeleton3D
	for c in skeleton.get_children():
		var mi := c as MeshInstance3D
		if mi == null:
			continue
		if String(mi.name).begins_with("Body"):
			body = mi
		for s in mi.mesh.get_surface_count():
			mi.set_surface_override_material(s, _material(_slot(mi, s)))
	anim = AnimationPlayer.new()
	anim.name = "AnimationPlayer"
	_root.add_child(anim)
	anim.root_node = NodePath("..")   # (the clips address "Armature/Skeleton3D:<bone>")
	anim.add_animation_library("", CharModel._library())


func _slot(mi: MeshInstance3D, s: int) -> String:
	var m := mi.mesh.surface_get_material(s)
	return String(m.resource_name) if m != null else ""


func _material(slot: String) -> Material:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.75
	if slot.begins_with("skin") or slot == "underwear":   # (painted: art/models/characters.py paint_skin_texture)
		m.vertex_color_use_as_albedo = false
		m.albedo_texture = load(DIR + "tex/skin_%s.png" % race)
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		m.roughness = 0.85
		m.metallic_specular = 0.3
	elif slot == "hair":   # (a painted strand texture, its UVs running the way the hair grows)
		m.albedo_color = HAIR.get(race, Color.BLACK)
		m.albedo_texture = load(DIR + "tex/hair_strands.png")
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		m.roughness = 0.85
		m.metallic_specular = 0.25   # (a soft sheen is painted in; no hard highlight)
	elif slot == "hair_card":   # (thin plates over the cap: painted clumps, pointed see-through tips, both sides)
		m.albedo_color = HAIR.get(race, Color.BLACK)
		m.albedo_texture = load(DIR + "tex/hair_card.png")
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		m.alpha_scissor_threshold = 0.5
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.roughness = 0.85
		m.metallic_specular = 0.25
	elif slot == "brow":   # (brows, moustache: one feathered clump on the skin)
		m.albedo_color = HAIR.get(race, Color.BLACK) * 0.75
		m.albedo_texture = load(DIR + "tex/brow.png")
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		m.alpha_scissor_threshold = 0.5
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.roughness = 0.9
	elif slot == "eye":
		m.roughness = 0.3
	CharModel.stylize(m, 0.06)
	return m


## Hide body regions (under armour): slot names from REGIONS in characters.py.
func hide_regions(slots: Array) -> void:
	if _hidden == null:
		var sh := Shader.new()
		sh.code = "shader_type spatial;\nrender_mode unshaded;\nvoid fragment() { discard; }\n"
		_hidden = ShaderMaterial.new()
		_hidden.shader = sh
	for s in body.mesh.get_surface_count():
		var slot := _slot(body, s)
		body.set_surface_override_material(s, _hidden if slot in slots else _material(slot))


func play(clip: String, speed := 1.0) -> void:
	if anim.has_animation(clip):
		anim.play(clip, 0.2, speed)


## Attach a node to a bone (it follows the animated bone every frame).
func attach(bone_name: String) -> BoneAttachment3D:
	var ba := BoneAttachment3D.new()
	ba.bone_name = bone_name
	skeleton.add_child(ba)
	return ba
