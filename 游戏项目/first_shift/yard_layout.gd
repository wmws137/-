extends RefCounted
## Coordinates shared by trading counters, signage and the cliff perimeter.
const REVISION := 1
const WEST := -9.0
const EAST := 12.5
const NORTH := -12.0
const SOUTH := 8.0
const ARRIVAL := Vector3(0.0,0.05,1.0)
const ARRIVAL_YAW := -0.46
const FENCE_HEIGHT := 2.75
const FENCE_THICKNESS := 0.28
const BUYER_OFFSET := Vector3(1.8, 0.0, -2.5)
# Both counters face west toward the starting side of the yard.
const STALL_YAW := PI / 2.0
const STALL_ORIGIN := Vector3(8.1, 0.0, 4.6)
const STALL_ALONG := Vector3.FORWARD * 1.2
const STALL_FRONT := Vector3.LEFT
const STALL_BASE := Vector3(0,0,4.5)
const BAG_POSITION := STALL_ORIGIN + Vector3.UP
const SACK_POSITION := STALL_ORIGIN + STALL_ALONG + Vector3.UP * 0.95
const SHOVEL_POSITION := STALL_ORIGIN + STALL_ALONG * 2.0 + Vector3.UP
const PICK_POSITION := STALL_ORIGIN + STALL_ALONG * 3.0 + Vector3.UP
const DELIVERY_OFFSET := STALL_FRONT * 1.15 + Vector3.DOWN * 0.35
const DRILL_COUNTER := Vector3(10.35, 0.0, 0.2)

static func contains_point(point: Vector3, clearance: float) -> bool:
	return Rect2(WEST + clearance, NORTH + clearance, EAST - WEST - 2.0 * clearance, SOUTH - NORTH - 2.0 * clearance).has_point(Vector2(point.x, point.z))
