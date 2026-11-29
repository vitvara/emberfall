class_name TreeSpots
extends RefCounted
## Where generated trees may stand. Every tree generator (zone forests, the farm's wood, villages, the
## jungle, the roadside woods) hands its trees to HubWorld, which places them all at once after the
## land is laid out (HubWorld._place_trees): an ordinary tree is dropped if its trunk would stand on a
## painted track, road, field or yard, inside a house or anything else solid (HubWorld._blockers), or
## on a tree that already stands there. Special trees (landmarks placed by hand: the village oak on
## its square, the farm's trees and scorched trunks) always stand, and ordinary trees keep clear of them.

const CELL := 16.0
## Clearance (m, at scale 1) each species needs round its trunk: two trees stand at least the sum apart.
const CLEARANCE := {"oak": 1.3, "birch": 0.9, "pine": 1.1, "dead": 1.0, "jungle": 1.8}
const PATH_MARGIN := 1.5    # bare verge between a track's painted edge and a tree
const YARD_MARGIN := 1.0
const BLOCK_MARGIN := 0.5
const MAX_CLEAR := 3.0      # (largest tree clearance: how far past its shape a capsule is bucketed)

var _shapes := {}   # Vector2i cell -> [[Vector2 a, Vector2 b, radius]]: capsules nothing grows in
var _trees := {}    # Vector2i cell -> [[Vector2 trunk, clearance]]


func _init(hub: HubWorld) -> void:
	if hub.terrain != null:
		for r in hub.terrain.paint_paths:   # roads, zone tracks, jungle trails, the farm road and fields
			_add(r[0], r[1], float(r[2]) + PATH_MARGIN)
		for y in hub.terrain.paint_yards:   # village squares, farmyards, beasts' clearings
			_add(y[0], y[0], float(y[1]) + YARD_MARGIN)
	for b in hub._blockers:                 # houses, wells, posts, rocks, people
		_add(b[0], b[1], float(b[2]) + BLOCK_MARGIN)


## The clearance a generated tree ("tree/<species>_<n>") needs at scale k.
static func clearance(nm: String, k: float) -> float:
	return float(CLEARANCE.get(nm.get_file().get_slice("_", 0), 1.0)) * k


## Can a tree needing clearance `cr` stand at hub point p?
func free_at(p: Vector2, cr: float) -> bool:
	var k := _cell(p)
	for s in _shapes.get(k, []):
		if _seg_dist(p, s[0], s[1]) < float(s[2]) + cr:
			return false
	for dx in [-1, 0, 1]:
		for dz in [-1, 0, 1]:
			for t in _trees.get(k + Vector2i(dx, dz), []):
				if p.distance_to(t[0]) < float(t[1]) + cr:
					return false
	return true


## A tree now stands at p: later trees keep clear of it.
func take(p: Vector2, cr: float) -> void:
	var k := _cell(p)
	if not _trees.has(k):
		_trees[k] = []
	(_trees[k] as Array).append([p, cr])


func _add(a: Vector2, b: Vector2, r: float) -> void:
	var box := Rect2(a, Vector2.ZERO).expand(b).grow(r + MAX_CLEAR)
	var c0 := _cell(box.position)
	var c1 := _cell(box.end)
	for cx in range(c0.x, c1.x + 1):
		for cz in range(c0.y, c1.y + 1):
			var k := Vector2i(cx, cz)
			if not _shapes.has(k):
				_shapes[k] = []
			(_shapes[k] as Array).append([a, b, r])


static func _cell(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / CELL), floori(p.y / CELL))


static func _seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var t := 0.0
	if ab.length_squared() > 0.0001:
		t = clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
	return p.distance_to(a + ab * t)
