class_name WorkProps
extends RefCounted
## Which clips are WORK (kneeling to fix, farming): people with them stand at a work site (WorkSites), never on
## a road. `kind` says which site: "farm" (a garden), "craft" (cloth/pottery shed) or "timber" (the workshop).

const WORK_CLIPS := ["Fixing_Kneeling", "Farm_Harvest", "Farm_Watering", "Farm_PlantSeed"]
const CRAFT := ["weaver", "net-mender", "lamp-maker", "bow-maker", "tanner", "chandler", "potter", "glassblower"]


static func is_work(clip: String) -> bool:
	return clip in WORK_CLIPS


static func kind(clip: String, trade := "") -> String:
	if clip.begins_with("Farm_"):
		return "farm"
	return "craft" if trade in CRAFT else "timber"
