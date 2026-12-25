extends RefCounted

const ECONOMY_PATH := "res://配置/经济数值.cfg"
const SOIL := &"loose_soil"
const GEM := &"unopened_gemstone"
const ORE := &"hard_ore"
const SACK := &"sorting_sack"
const PICK := &"first_pickaxe"
const SHOVEL := &"shovel"

# Share this ledger between players in the same world. Inventory belongs to this player.
class WorldLedger extends RefCounted:
	var coins := 0
	var next_id := 1
	var items: Dictionary[int, StringName] = {}
	var on_ground: Dictionary[int, bool] = {}
	var item_details: Dictionary = {}

var world: WorldLedger
var wallet: int:
	get: return world.coins
var bag: Array[int] = []
var bag_capacity: int:
	get: return bag.size()
var bag_price := -1
var second_bag_price := -1
var soil_price := -1
var sack_price := -1
var sack_capacity := 0
var sack_radius := 0.0
var pick_price := -1
var shovel_price := -1
var gem_price := -1
var ore_price := -1
var feature_config := ConfigFile.new()
var _temporary_id := 0
var _selected_slot := -1

func _init(shared: WorldLedger = null) -> void:
	world = shared if shared != null else WorldLedger.new()
	var config := ConfigFile.new()
	if config.load(ECONOMY_PATH) != OK:
		push_error("无法载入经济配置 %s" % ECONOMY_PATH)
		return
	feature_config = config
	bag_price = _read_price(config, "shop_prices", "first_bag_slot")
	second_bag_price = _read_price(config, "shop_prices", "second_bag_slot")
	pick_price = _read_price(config, "shop_prices", PICK)
	shovel_price = _read_price(config, "shop_prices", SHOVEL)
	sack_price = _read_price(config, "shop_prices", SACK)
	sack_capacity = maxi(0,int(config.get_value("sorting_sack", "capacity", 0)))
	sack_radius = maxf(0.0,float(config.get_value("sorting_sack", "radius", 0.0)))
	soil_price = _read_price(config, "sale_prices", "loose_soil")
	gem_price = _read_price(config, "sale_prices", GEM)
	ore_price = _read_price(config, "sale_prices", "hard_ore")

func _read_price(config: ConfigFile, section: String, key: String) -> int:
	var value: Variant = config.get_value(section, key, -1)
	if typeof(value) == TYPE_INT and value >= 0:
		return value
	push_error("经济配置 %s.%s 应为非负整数" % [section, key])
	return -1

func _spawn_item(kind: StringName) -> int:
	var id := world.next_id
	world.next_id += 1
	world.items[id] = kind
	world.on_ground[id] = true
	return id

func spawn_soil() -> int:
	return _spawn_item(SOIL)

func spawn_gem(seed_value: int = -1) -> int:
	var id := _spawn_item(GEM)
	if seed_value >= 0:
		world.item_details[id] = {"seed":seed_value}
	return id

func spawn_ore() -> int:
	return _spawn_item(ORE)

func kind_of(id: int) -> StringName:
	return world.items.get(id, &"")

func selected_slot() -> int:
	return _selected_slot

func hand_id() -> int:
	if _selected_slot >= 0:
		return bag[_selected_slot]
	return _temporary_id

func pickup(id: int) -> bool:
	if not world.on_ground.has(id):
		return false
	var free_slot := bag.find(0)
	if free_slot >= 0:
		bag[free_slot] = id
		_selected_slot = free_slot
	elif _temporary_id == 0:
		_temporary_id = id
		_selected_slot = -1
	else:
		return false
	world.on_ground.erase(id)
	return true

func drop_hand() -> int:
	var id := hand_id()
	if id != 0:
		world.on_ground[id] = true
		if _selected_slot >= 0:
			bag[_selected_slot] = 0
	_temporary_id = 0
	_selected_slot = -1
	return id

func select_slot(index: int) -> int:
	if index < -1 or index >= bag.size():
		return 0
	var dropped := _temporary_id
	if dropped != 0:
		world.on_ground[dropped] = true
	_temporary_id = 0
	_selected_slot = index
	return dropped

# Settle only the selected object. Invalid goods stay exactly where they were.
func sell_held() -> bool:
	var id := hand_id()
	if id == 0 or world.on_ground.has(id):
		return false
	world.on_ground[id] = true
	if not sell(id):
		world.on_ground.erase(id)
		return false
	if _selected_slot >= 0:
		bag[_selected_slot] = 0
	_selected_slot = -1
	_temporary_id = 0
	return true

func sell(id: int) -> bool:
	if not str(world.item_details.get(id, {}).get("archive_key", "")).is_empty():
		return false
	var kind := kind_of(id)
	if kind != SOIL and kind != ORE and kind != GEM:
		return false
	var price := soil_price if kind == SOIL else ore_price
	if kind == GEM:
		price = int(world.item_details.get(id, {}).get("quote", gem_price))
	if price < 0 or not world.on_ground.erase(id):
		return false
	world.items.erase(id)
	world.item_details.erase(id)
	world.coins += price
	return true

func next_bag_price() -> int:
	match bag_capacity:
		0: return bag_price
		1: return second_bag_price
		_: return -1

# Unlocks only govern purchases. Saved items, slot counts and owned stations stay usable.
func purchase_lock(product: StringName) -> String:
	var enabled: Variant = feature_config.get_value("feature_unlocks",str(product)+"_enabled",false)
	var minimum: Variant = feature_config.get_value("feature_unlocks",str(product)+"_min_bag_slots",-1)
	if typeof(enabled) != TYPE_BOOL or typeof(minimum) != TYPE_INT or minimum < 0 or minimum > 2:
		return "投放配置无效"
	if not enabled:
		return "本次未投放"
	if bag_capacity < minimum:
		return "需先开启 %d 格个人背包" % minimum
	return ""

func bag_product() -> StringName:
	return &"first_bag_slot" if bag_capacity == 0 else &"second_bag_slot"

func try_pay(product: StringName, price: int) -> bool:
	if price < 0 or world.coins < price or not purchase_lock(product).is_empty():
		return false
	world.coins -= price
	return true

func buy_bag() -> bool:
	var price := next_bag_price()
	if not try_pay(bag_product(),price):
		return false
	bag.append(_temporary_id)
	if _temporary_id != 0:
		_selected_slot = bag.size() - 1
		_temporary_id = 0
	return true

func buy_sack() -> int:
	if sack_capacity <= 0 or sack_radius <= 0.0 or not try_pay(SACK, sack_price):
		return 0
	var id := _spawn_item(SACK)
	world.item_details[id] = {"contents": []}
	return id

func sack_count(id: int) -> int:
	return world.item_details.get(id, {}).get("contents", []).size()

func pack_into_sack(item_id: int) -> bool:
	var sack_id := hand_id()
	if kind_of(sack_id) != SACK or kind_of(item_id) not in [SOIL, ORE]:
		return false
	if world.item_details.get(item_id, {}).has("archive_key") or sack_count(sack_id) >= sack_capacity:
		return false
	if not world.on_ground.erase(item_id):
		return false
	world.item_details[sack_id].contents.append(item_id)
	return true

func sell_sack_contents() -> int:
	var sack_id := hand_id()
	if kind_of(sack_id) != SACK:
		return 0
	var contents: Array = world.item_details[sack_id].contents
	var payment := 0
	for item_id: int in contents:
		var unit_price := soil_price if kind_of(item_id) == SOIL else ore_price
		if unit_price < 0:
			return 0
		payment += unit_price
	var delivered := contents.size()
	for item_id: int in contents:
		world.items.erase(item_id)
		world.item_details.erase(item_id)
	contents.clear()
	world.coins += payment
	return delivered

func product_price(product: StringName) -> int:
	match product:
		&"first_bag_slot": return next_bag_price()
		SHOVEL: return shovel_price
		PICK: return pick_price
		SACK: return sack_price
	return -1

func buy_shovel() -> int:
	if not try_pay(SHOVEL,shovel_price):
		return 0
	return _spawn_item(SHOVEL)

func buy_pickaxe() -> int:
	if not try_pay(PICK,pick_price):
		return 0
	return _spawn_item(PICK)
