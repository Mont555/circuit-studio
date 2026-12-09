class_name Wire
extends RefCounted
## A wire is a polyline of grid points joined by axis-aligned segments.
## It connects only at its own points (ends and corners) and at pins.

var id: int = -1
var points: Array[Vector2i] = []
## Cosmetic only (except for the Colourblind Client boss).
var color: int = 0


func _init(p_points: Array = []) -> void:
	points.assign(p_points)


func segment_count() -> int:
	return maxi(points.size() - 1, 0)


## L-shaped route used by the wire tool: horizontal then vertical (or the reverse).
static func l_route(from: Vector2i, to: Vector2i, horizontal_first: bool = true) -> Array[Vector2i]:
	var out: Array[Vector2i] = [from]
	var corner := Vector2i(to.x, from.y) if horizontal_first else Vector2i(from.x, to.y)
	if corner != from and corner != to:
		out.append(corner)
	if to != from:
		out.append(to)
	return out


## Drops repeated points and straight-through corners in place. Returns self.
## Safe for connectivity: anything touching a dropped corner lies on the merged
## segment's interior, which the Netlist joins as a T-junction.
func normalize() -> Wire:
	points = normalized_points(points)
	return self


## collapse_backtracks also folds legs that double back on themselves
## (a -> b -> c on one line, c behind b). Used when a wire end follows a moved part;
## not by default, since it shortens the wire.
static func normalized_points(pts: Array, collapse_backtracks: bool = false) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for item: Variant in pts:
		var q: Vector2i = item
		if not out.is_empty() and out[-1] == q:
			continue
		if out.size() >= 2 and (_passes_through(out[-2], out[-1], q)
				or (collapse_backtracks and _collinear(out[-2], out[-1], q))):
			out[-1] = q
			if out[-2] == q:
				out.pop_back()
		else:
			out.append(q)
	return out


static func _collinear(a: Vector2i, b: Vector2i, c: Vector2i) -> bool:
	return (a.x == b.x and b.x == c.x) or (a.y == b.y and b.y == c.y)


## True when b lies strictly between a and c on one axis-aligned line.
static func _passes_through(a: Vector2i, b: Vector2i, c: Vector2i) -> bool:
	if a.x == b.x and b.x == c.x:
		return (b.y - a.y) * (c.y - b.y) > 0
	if a.y == b.y and b.y == c.y:
		return (b.x - a.x) * (c.x - b.x) > 0
	return false


## Point on the axis-aligned segment a-b, ends included.
static func point_on_segment(a: Vector2i, b: Vector2i, p: Vector2i) -> bool:
	if a.x == b.x and p.x == a.x:
		return p.y >= mini(a.y, b.y) and p.y <= maxi(a.y, b.y)
	if a.y == b.y and p.y == a.y:
		return p.x >= mini(a.x, b.x) and p.x <= maxi(a.x, b.x)
	return false


## Index of the first segment containing p (ends included), or -1.
func segment_at(p: Vector2i) -> int:
	for i in segment_count():
		if point_on_segment(points[i], points[i + 1], p):
			return i
	return -1


func has_point_on(p: Vector2i) -> bool:
	if points.size() == 1:
		return points[0] == p
	return segment_at(p) >= 0


## Point lists on either side of segment i once it is removed: [before, after].
## A side with fewer than 2 points has no segments left.
func split_at_segment(i: int) -> Array:
	var before: Array[Vector2i] = []
	var after: Array[Vector2i] = []
	before.assign(points.slice(0, i + 1))
	after.assign(points.slice(i + 1))
	return [before, after]


func translate(delta: Vector2i) -> void:
	for i in points.size():
		points[i] += delta


func to_dict() -> Dictionary:
	var pts: Array = []
	for p: Vector2i in points:
		pts.append([p.x, p.y])
	return {"id": id, "points": pts, "color": color}


static func from_dict(d: Dictionary) -> Wire:
	var pts: Array[Vector2i] = []
	for p: Array in d.get("points", []):
		pts.append(Vector2i(int(p[0]), int(p[1])))
	var wire := Wire.new(pts)
	wire.id = int(d.get("id", -1))
	wire.color = int(d.get("color", 0))
	return wire
