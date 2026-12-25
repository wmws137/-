extends RefCounted

const CONFIG_PATH := "res://配置/经济数值.cfg"
# Small first-person aim movement stays on the same excavation spot.
const AIM_TOLERANCE := 0.40

var _config := ConfigFile.new()
var _target_material: StringName
var _tool: StringName
var _anchor := Vector3.ZERO
var _elapsed := 0.0
var _new_stroke := false
var _required := 0.0

func _init() -> void:
	if _config.load(CONFIG_PATH) != OK:
		push_error("无法载入开采数值配置 %s" % CONFIG_PATH)

func _positive_value(section: String, key: StringName) -> float:
	var value: Variant = _config.get_value(section, key, 0.0)
	if typeof(value) != TYPE_FLOAT and typeof(value) != TYPE_INT:
		return 0.0
	var amount := float(value)
	return amount if amount > 0.0 and is_finite(amount) else 0.0

func duration(material: StringName, tool: StringName) -> float:
	var efficiency := _positive_value("dig_efficiency", tool)
	if efficiency <= 0.0:
		return 0.0
	var seconds := _positive_value("dig_hardness", material) / efficiency
	return seconds if is_finite(seconds) else 0.0

func reset() -> void:
	_new_stroke = false
	_elapsed = 0.0
	_required = 0.0
	_target_material = &""
	_tool = &""

func anchor() -> Vector3:
	return _anchor

func progress() -> float:
	return clampf(_elapsed / _required, 0.0, 1.0) if _required > 0.0 else 0.0

# Call only for a valid reachable target. The scene resets on release or a miss.
func update(delta: float, material: StringName, tool: StringName, world_hit: Vector3) -> bool:
	if not world_hit.is_finite() or not is_finite(delta) or delta <= 0.0:
		return false
	if _target_material != material or _tool != tool or _anchor.distance_squared_to(world_hit) > AIM_TOLERANCE * AIM_TOLERANCE:
		_target_material = material
		_tool = tool
		_anchor = world_hit
		_required = duration(material, tool)
		_elapsed = 0.0
	if _new_stroke:
		_anchor = world_hit
		_new_stroke = false
	if _required <= 0.0:
		return false
	_elapsed += delta
	if _elapsed < _required and not is_equal_approx(_elapsed, _required):
		return false
	# Preserve at most one physics tick of fractional time for continuous digging.
	_elapsed = clampf(_elapsed - _required, 0.0, minf(delta, _required))
	_new_stroke = true
	return true
