class_name RulerGuide
extends RefCounted
## Guides dragged out of the rulers. A page keeps its canvas guides in
## `DesignPage.guides` (offsets in page coordinates) and a top-level frame
## keeps its own in `DesignNode.guides` (offsets from the frame's top-left
## corner, so they move with the frame).
##
## A guide is {"axis": AXIS_X or AXIS_Y, "offset": float}: an AXIS_X guide is
## a vertical line at x = offset, dragged out of the vertical ruler on the
## left; an AXIS_Y guide is a horizontal line from the top ruler.

const AXIS_X := 0
const AXIS_Y := 1
const MAX_OFFSET := 1.0e7


static func make(axis: int, offset: float) -> Dictionary:
	return {"axis": AXIS_Y if axis == AXIS_Y else AXIS_X, "offset": clampf(offset, -MAX_OFFSET, MAX_OFFSET)}


static func normalize(raw: Variant) -> Dictionary:
	if not (raw is Dictionary):
		return {}
	var axis: Variant = raw.get("axis", null)
	var offset: Variant = raw.get("offset", null)
	if not (axis is float or axis is int) or not (offset is float or offset is int) or not is_finite(float(offset)):
		return {}
	if int(axis) != AXIS_X and int(axis) != AXIS_Y:
		return {}
	return make(int(axis), float(offset))


static func normalize_list(raw: Variant) -> Array:
	var out := []
	if raw is Array:
		for item in raw:
			var g := normalize(item)
			if not g.is_empty():
				out.append(g)
	return out
