extends Node3D

const YardLayout = preload("res://first_shift/yard_layout.gd")
const MenuSession = preload("res://first_shift/menu_session.gd")
const State = preload("res://first_shift/shift_state.gd")
const Terrain = preload("res://first_shift/dig_terrain.gd")
const Hud = preload("res://first_shift/shift_hud.gd")
const Visual = preload("res://first_shift/item_visual.gd")
const DigTimer = preload("res://first_shift/dig_timer.gd")
const GemFinish = preload("res://first_shift/gem_finish.gd")
var held_cut_key := ""
var held_cut := Sprite3D.new()
const BAG_PRODUCT := &"first_bag_slot"
const REACH := 3.35
const WALK_SPEED := 3.8
const RECEIVING_BIN := Vector3(5, 0, 0) + YardLayout.BUYER_OFFSET
const BAG_DISPLAY := YardLayout.BAG_POSITION
const SACK_DISPLAY := YardLayout.SACK_POSITION
const SACK_DELIVERY := SACK_DISPLAY + YardLayout.DELIVERY_OFFSET
const SHOVEL_DISPLAY := YardLayout.SHOVEL_POSITION
const SHOVEL_DELIVERY := SHOVEL_DISPLAY + YardLayout.DELIVERY_OFFSET
const PICK_DISPLAY := YardLayout.PICK_POSITION
const TOOL_DELIVERY := PICK_DISPLAY + YardLayout.DELIVERY_OFFSET
const WORLD_LAYER := 1
const GOODS_LAYER := 2
const PLAYER_LAYER := 4

var state := State.new()
var player := CharacterBody3D.new()
var camera := Camera3D.new()
var pit_light: SpotLight3D
var held := Node3D.new()
var hud := Hud.new()
var coin_feedback := preload("res://first_shift/coin_feedback.gd").new()
var buyer := Area3D.new()
var terrain := Terrain.new()
var hand_models: Dictionary[StringName, Node3D] = {}
var timer := DigTimer.new()
var left_down := false
var throw_time := 0.0
var throw_item := 0
var throw_delay := 0.28
var full_throw_time := 1.0
var thrown_speed := 7.0
var aiming_bin := false
var digging := false

var body_material := PhysicsMaterial.new()
var aim: Dictionary = {}
var pitch := -0.43
var captured := false
var dig_feedback := preload("res://first_shift/dig_feedback.gd").new()
var work_glove: Node3D
var swing_phase := 0.0
var jump_requested := false
var gravity := 15.0
var jump_height := 1.05
var dig_action := false
var drop_action := false
var shop_action := false
var slot_action := -2
var first_soil_marker: Label3D
var tagged_capacity := -1
var price_tags: Dictionary[StringName,Label3D] = {}
var hand_pulse := 0.0


func _ready() -> void:
	var config := ConfigFile.new()
	if config.load(State.ECONOMY_PATH) == OK:
		gravity = config.get_value("player_movement", "gravity", gravity)
		jump_height = config.get_value("player_movement", "jump_height", jump_height)
		throw_delay = maxf(0.1,config.get_value("throwing", "hold_delay", throw_delay))
		full_throw_time = maxf(throw_delay+0.05,config.get_value("throwing", "full_seconds", full_throw_time))
		thrown_speed = maxf(3.2,config.get_value("throwing", "max_speed", thrown_speed))
	body_material.bounce = 0.03
	body_material.friction = 0.87
	build_gear_stall()
	build_collision()
	build_mine()
	build_buyer()
	build_player()
	add_child(dig_feedback)
	work_glove = dig_feedback.make_glove()
	held.add_child(work_glove)
	work_glove.hide()
	add_child(hud)
	add_child(coin_feedback)
	coin_feedback.setup(self)
	set_capture(true)

func _exit_tree() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		set_capture(false)

func clear_player_input() -> void:
	jump_requested = false
	cancel_throw()
	cancel_dig()
	left_down = false
	dig_action = false
	drop_action = false
	shop_action = false
	slot_action = -2

func set_capture(active: bool) -> void:
	# Web pointer lock requires a canvas gesture and is granted asynchronously.
	# Returning from a menu waits for that gesture too.
	if OS.has_feature("web"):
		active = false
	captured = active
	if not active:
		clear_player_input()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if active else Input.MOUSE_MODE_VISIBLE

func sync_web_capture() -> void:
	if OS.has_feature("web"):
		var locked := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
		if captured and not locked:
			clear_player_input()
			var manager := get_node_or_null("SaveManager")
			if manager:
				manager.set_menu(true)
		captured = locked

func _input(event: InputEvent) -> void:
	sync_web_capture()
	if not captured:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			if OS.has_feature("web"):
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			else:
				set_capture(true)
		return
	if event is InputEventMouseMotion:
		player.rotate_y(-event.relative.x * MenuSession.look_speed())
		pitch = clampf(pitch - event.relative.y * MenuSession.look_speed(), -1.43, 1.4)
		camera.rotation.x = pitch
	elif event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		left_down = false
		if state.kind_of(state.hand_id()) != State.SHOVEL:
			cancel_dig()
	elif event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				dig_action = true
				left_down = true
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				var delta_slot := 1 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1
				var current := state.selected_slot() if slot_action == -2 else slot_action
				slot_action = posmod(current + 1 + delta_slot, state.bag_capacity + 1) - 1
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_SPACE: jump_requested = player.is_on_floor()
			KEY_Q: drop_action = true
			KEY_E: shop_action = true
			KEY_1, KEY_2, KEY_3, KEY_4:
				var requested := int(event.physical_keycode) - KEY_1
				if requested < state.bag_capacity:
					slot_action = requested

func _physics_process(delta: float) -> void:
	sync_web_capture()
	var move := Vector3.ZERO
	if captured:
		move.x = float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A))
		move.z = float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))
	move = player.global_basis * move.normalized() * WALK_SPEED
	var vertical_speed := player.velocity.y - gravity * delta
	if captured and jump_requested and player.is_on_floor():
		vertical_speed = sqrt(2.0 * gravity * jump_height)
	jump_requested = false
	player.velocity = Vector3(move.x, vertical_speed, move.z)
	player.move_and_slide()
	_update_pit_light(delta)
	if player.position.y < -10:
		player.position = YardLayout.ARRIVAL
		player.velocity = Vector3.ZERO
	aim = aim_hit()
	aiming_bin = facing_bin()
	if slot_action != -2 or drop_action or shop_action:
		cancel_dig()
		cancel_throw()
	if drop_action:
		drop_current()
	elif slot_action >= -1 and state.bag_capacity > 0:
		var dropped := state.select_slot(slot_action)
		if dropped > 0:
			spawn_thrown(dropped)
	elif shop_action:
		use_context_action()
	elif dig_action:
		interact()
	if digging:
		advance_dig(delta)
	if throw_item != 0:
		if throw_item != state.hand_id():
			cancel_throw()
		elif left_down:
			throw_time = minf(throw_time + delta, full_throw_time)
		else:
			if throw_time >= throw_delay:
				spawn_thrown(state.drop_hand(),lerpf(3.2,thrown_speed,charge_ratio()))
			cancel_throw()
	dig_action = false
	drop_action = false
	shop_action = false
	slot_action = -2
	hand_pulse = move_toward(hand_pulse, 0.0, 6.0 * delta)
	var kind := state.kind_of(state.hand_id())
	for model_kind: StringName in hand_models:
		hand_models[model_kind].visible = model_kind == kind
	var detail: Dictionary = state.world.item_details.get(state.hand_id(),{})
	var cut_stage := int(detail.get("stage",0))
	held_cut.visible = kind == State.GEM and cut_stage > 0
	if held_cut.visible:
		hand_models[State.GEM].hide()
		var key := "%d/%d" % [GemFinish.material_seed(detail,state.hand_id()),cut_stage]
		if key != held_cut_key:
			held_cut.texture = GemFinish.portrait(detail,state.hand_id())
			held_cut_key = key
	pose_mining_tool(delta,kind,captured and digging)
	if throw_item != 0:
		held.position += Vector3(0.035,0.08,0.13)*charge_ratio()
		held.rotation.z += 0.35*charge_ratio()
	if not digging:
		dig_feedback.clear_damage()
	if is_instance_valid(first_soil_marker) and first_soil_marker.is_inside_tree() and not first_soil_marker.is_queued_for_deletion():
		var marked_body := first_soil_marker.get_parent() as RigidBody3D
		if is_instance_valid(marked_body):
			first_soil_marker.global_position = marked_body.global_position + Vector3.UP * 0.37
			first_soil_marker.visible = state.bag_capacity == 0 and state.wallet == 0 and state.hand_id() == 0 and captured
	var filled: int = state.bag.size() - state.bag.count(0)
	hud.tick(delta, state.wallet, state.bag_capacity, filled, item_name(kind), prompt_text())
	update_bag_tag()
	hud.set_slots(state.bag, state.selected_slot(), state.kind_of)

func pose_mining_tool(delta: float, kind: StringName, working: bool) -> void:
	if working:
		swing_phase = fmod(swing_phase + delta * (8.5 if kind == State.PICK else 11.2),TAU)
	else:
		swing_phase = 0.0
	var stroke := (0.5 - 0.5 * cos(swing_phase)) if working else 0.0
	work_glove.visible = kind == &"" and working
	held.rotation.x = -0.10 - 0.38 * hand_pulse + 0.48 * stroke
	held.rotation.z = -0.12 * stroke
	held.position = Vector3(0.27 - 0.085*stroke,-0.21 + 0.045*stroke,-0.49 - 0.06*hand_pulse - 0.085*stroke)

func aim_hit(mask: int = WORLD_LAYER | GOODS_LAYER) -> Dictionary:
	var origin := camera.global_position
	var target := origin - camera.global_basis.z * REACH
	var query := PhysicsRayQueryParameters3D.create(origin, target, mask)
	return get_world_3d().direct_space_state.intersect_ray(query)

func target_body() -> Node3D:
	var body = aim.get("collider")
	if not is_instance_valid(body) or body.is_queued_for_deletion():
		return null
	return body as Node3D

func item_name(kind: StringName) -> String:
	match kind:
		State.SACK: return "分拣矿袋"
		State.PICK: return "镐子"
		State.SHOVEL: return "铁铲"
		State.SOIL: return "泥块"
		State.ORE: return "硬矿"
		State.GEM: return "宝石原石"
	return "空手"

func cancel_throw() -> void:
	throw_item = 0
	throw_time = 0.0

func charge_ratio() -> float:
	return clampf((throw_time - throw_delay)/(full_throw_time - throw_delay),0.0,1.0)

func facing_bin() -> bool:
	var origin := camera.global_position
	var ray := -camera.global_basis.z
	var bounds := AABB(RECEIVING_BIN - Vector3(1,0,1),Vector3(2,0.74,2))
	var entry = bounds.intersects_ray(origin,ray)
	if entry == null or origin.distance_to(entry) > REACH:
		return false
	var obstacle := aim_hit(WORLD_LAYER)
	return obstacle.is_empty() or origin.distance_to(obstacle.position) + 0.04 >= origin.distance_to(entry)

func interact() -> void:
	var kind := state.kind_of(state.hand_id())
	if kind in [State.SOIL, State.ORE, State.GEM]:
		if aiming_bin:
			var before := state.wallet
			if state.sell_held():
				coin_feedback.record_sale(state.wallet-before)
			else:
				hud.say("此物品无法出售")
		elif left_down:
			throw_item = state.hand_id()
			throw_time = 0.0
		return
	if kind == State.SACK:
		use_sack()
		return
	var hit := aim_hit(WORLD_LAYER)
	if hit.get("collider") == terrain:
		digging = left_down or kind == State.SHOVEL

func at_sack_buyer(center: Vector3) -> bool:
	return center.distance_to(RECEIVING_BIN) < 2.5

func collect_sack(inv: RefCounted, center: Vector3) -> int:
	var nearby: Array[RigidBody3D] = []
	for obj in get_tree().get_nodes_in_group("loose_item"):
		if obj.get_parent() != self or obj.is_queued_for_deletion():
			continue
		if obj.global_position.distance_squared_to(center) <= inv.sack_radius * inv.sack_radius:
			nearby.append(obj as RigidBody3D)
	nearby.sort_custom(func(a: RigidBody3D, b: RigidBody3D) -> bool:
		var da := a.global_position.distance_squared_to(center)
		var db := b.global_position.distance_squared_to(center)
		return a.get_meta("item_id") < b.get_meta("item_id") if da == db else da < db)
	var count := 0
	for obj in nearby:
		if inv.sack_count(inv.hand_id()) >= inv.sack_capacity:
			break
		var sight := PhysicsRayQueryParameters3D.create(center + Vector3.UP*0.8, obj.global_position, WORLD_LAYER)
		if get_world_3d().direct_space_state.intersect_ray(sight).is_empty() and inv.pack_into_sack(int(obj.get_meta("item_id"))):
			obj.queue_free()
			count += 1
	return count

func use_sack() -> void:
	if aiming_bin:
		var balance_before := state.wallet
		var sold := state.sell_sack_contents()
		if sold > 0:
			coin_feedback.record_sale(state.wallet - balance_before)
		else:
			hud.say("矿袋是空的")
	else:
		var packed := collect_sack(state,player.global_position)
		if packed > 0:
			hud.say("装入 %d 件 · %d / %d" % [packed,state.sack_count(state.hand_id()),state.sack_capacity])
		else:
			hud.say("矿袋已满" if state.sack_count(state.hand_id()) >= state.sack_capacity else "附近没有可收的泥土或硬矿")

func cancel_dig() -> void:
	dig_feedback.clear_damage()
	digging = false
	timer.reset()

func advance_dig(delta: float) -> void:
	# Once mining starts, a freshly spawned loose chunk must not intercept the ground ray.
	var hit := aim_hit(WORLD_LAYER)
	if hit.get("collider") != terrain:
		cancel_dig()
		return
	var material := State.ORE if terrain.is_hard(hit.position.y) else State.SOIL
	var held_kind := state.kind_of(state.hand_id())
	var tool := held_kind if held_kind in [State.PICK, State.SHOVEL] else &"hand"
	var reason := terrain.dig_block_reason(hit.position,tool == State.PICK,tool == State.SHOVEL)
	if not reason.is_empty():
		cancel_dig()
		return
	if timer.update(delta, material, tool, hit.position):
		dig_surface(timer.anchor(), hit.normal)
		if not left_down:
			cancel_dig()
	else:
		dig_feedback.mark(terrain,hit,material == State.ORE,tool == State.PICK,timer.progress(),tool == State.SHOVEL)

func dig_surface(point: Vector3, normal: Vector3) -> void:
	var hard := terrain.is_hard(point.y)
	var tool := state.kind_of(state.hand_id())
	if not terrain.dig_at(point, tool == State.PICK, tool == State.SHOVEL):
		cancel_dig()
		hud.say("此处已采尽")
		return
	dig_feedback.impact(point,normal,hard)
	if not terrain.exposed_gems.is_empty():
		for pocket: Vector3 in terrain.exposed_gems:
			var location := Vector3(pocket.x,terrain.ground_height(pocket.x,pocket.z)+0.28,pocket.z)
			loose_item(state.spawn_gem(terrain.gem_seed(pocket)),location)
		hud.say("发现宝石原石")
		return
	var id := state.spawn_ore() if hard else state.spawn_soil()
	var item := loose_item(id,point + normal*0.30 + Vector3.UP*0.12)
	item.linear_velocity = normal*0.42 + Vector3.UP*0.42
	if not hard and state.bag_capacity == 0 and state.wallet == 0:
		mark_first_soil(item)
	hand_pulse = 1.0

func mark_first_soil(item: RigidBody3D) -> void:
	if is_instance_valid(first_soil_marker):
		first_soil_marker.hide()
		first_soil_marker.queue_free()
	first_soil_marker = Label3D.new()
	first_soil_marker.text = "泥块"
	first_soil_marker.font = hud.font
	first_soil_marker.font_size = 25
	first_soil_marker.pixel_size = 0.005
	first_soil_marker.modulate = Color("ffdf9f")
	first_soil_marker.outline_size = 6
	first_soil_marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	# Keep the label above a rolling chunk. It is freed with the chunk on pickup or world change.
	first_soil_marker.top_level = true
	item.add_child(first_soil_marker)
	first_soil_marker.global_position = item.global_position + Vector3.UP * 0.37

func pick_loose(body: RigidBody3D) -> void:
	if body.is_queued_for_deletion():
		return
	var id := int(body.get_meta("item_id"))
	if state.pickup(id):
		body.queue_free()
	else:
		hud.say("手已占用")

func drop_current() -> void:
	var id := state.drop_hand()
	if id > 0:
		spawn_thrown(id)

func spawn_thrown(id: int, speed := 0.0) -> void:
	var forward := -camera.global_basis.z
	# Start in front of the player's eyes; goods never collide with the player.
	var origin := camera.global_position
	var space := get_world_3d().direct_space_state
	var obstruction := space.intersect_ray(PhysicsRayQueryParameters3D.create(origin, origin + forward * 0.75, WORLD_LAYER))
	var offset := 0.5
	if not obstruction.is_empty():
		offset = clampf(origin.distance_to(obstruction.position) - 0.23, 0.0, 0.5)
	var item := loose_item(id, origin + forward * offset)
	if speed <= 0.0:
		item.linear_velocity = Vector3.DOWN * 0.4
	else:
		item.linear_velocity = forward * speed + Vector3.UP * 0.25
	hand_pulse = 1.0

# Only this dispatcher handles the play-mode interaction key.
func use_context_action() -> void:
	var manager := get_node_or_null("SaveManager")
	if not captured or get_tree().paused or (manager and (manager.finished or manager.chasing())):
		return
	var rig := get_node_or_null("AutoMiner")
	if rig and rig.visible and rig.carried:
		rig.handle_equipment()
		return
	var target := target_body()
	if target and target.is_in_group("loose_item"):
		pick_loose(target as RigidBody3D)
		return
	if target and target.is_in_group("gear_product"):
		buy_at_shop()
		return
	if rig and rig.visible and player.position.distance_to(rig.position) < 2.5 and facing_fixture(rig.position):
		rig.handle_equipment()
		return
	var soil := get_node_or_null("SoilStage")
	if soil and soil.phase == soil.Phase.AVAILABLE and soil.looking_at_ridge():
		soil.begin_warning()
		return
	var journey := get_node_or_null("MineJourney")
	if journey and journey.phase == journey.Phase.REVEALED:
		var index: int = journey.closest_station()
		if index >= 0:
			journey.interact(index)
			return
	var cabinet := get_node_or_null("Cabinet")
	var bench := get_node_or_null("CuttingBench")
	var cupboard_distance := player.position.distance_to(cabinet.position) if cabinet and cabinet.available else INF
	var bench_distance := player.position.distance_to(bench.position) if bench and bench.visible else INF
	if cupboard_distance < 3.0 and (bench_distance >= 2.65 or cupboard_distance <= bench_distance) and not cabinet.locked:
		cabinet.set_menu(true)
	elif bench_distance < 2.65:
		bench.use_station()

func facing_fixture(pos: Vector3) -> bool:
	return -camera.global_basis.z.dot((pos + Vector3.UP*0.65 - camera.global_position).normalized()) > 0.90

func buy_at_shop() -> void:
	var target := target_body()
	if not target or not target.is_in_group("gear_product"):
		hud.say("在装备摊瞄准商品，按 E 购买")
		return
	var product: StringName = target.get_meta("product")
	if product == BAG_PRODUCT:
		if state.buy_bag():
			hud.say("个人背包 +1 格" if state.bag_capacity == 1 else "个人背包第 %d 格已开启" % state.bag_capacity, 4.0)
		else:
			hud.say(product_prompt(product))
	elif product == State.SACK:
		var id := state.buy_sack()
		if id != 0:
			loose_item(id, SACK_DELIVERY)
			hud.say("分拣矿袋已交付")
		else:
			hud.say(product_prompt(product))
	elif product in [State.PICK, State.SHOVEL]:
		var id := state.buy_pickaxe() if product == State.PICK else state.buy_shovel()
		if id != 0:
			loose_item(id, TOOL_DELIVERY if product == State.PICK else SHOVEL_DELIVERY)
			hud.say("%s已交付" % item_name(product))
		else:
			hud.say(product_prompt(product))

func product_prompt(product: StringName) -> String:
	var bag := product == BAG_PRODUCT
	var caption := "个人背包第 %d 格" % (state.bag_capacity + 1) if bag else item_name(product)
	var price := state.product_price(product)
	if bag and state.bag_capacity >= 2:
		return "个人背包 · 两格已开启"
	if price < 0:
		return "%s · 暂未上架" % caption
	var lock := state.purchase_lock(state.bag_product() if bag else product)
	if not lock.is_empty():
		return "%s · %s" % [caption,lock]
	if state.wallet < price:
		return "%s · %d 金 · 还差 %d 金" % [caption,price,price-state.wallet]
	return "E 购买 %s · %d 金" % [caption,price]

func accept_sale(body: Node3D) -> void:
	if body.is_queued_for_deletion() or not body.is_in_group("loose_item"):
		return
	var balance_before := state.wallet
	if state.sell(int(body.get_meta("item_id"))):
		body.queue_free()
		coin_feedback.record_sale(state.wallet - balance_before)

func prompt_text() -> String:
	if not captured:
		return "点击进入矿场" if OS.has_feature("web") else "点击画面继续游玩"
	var target := target_body()
	var kind := state.kind_of(state.hand_id())
	if throw_item != 0 and throw_time >= throw_delay:
		return "松开投出"
	if aiming_bin and kind in [State.SOIL,State.ORE,State.GEM]:
		if state.world.item_details.get(state.hand_id(),{}).has("archive_key"):
			return "展示件 · 不可出售"
		return "左键  出售%s" % item_name(kind)
	if target and target.is_in_group("loose_item"):
		if state.selected_slot() < 0 and state.hand_id() != 0 and not state.bag.has(0):
			return "Q  放下%s" % item_name(kind)
		return "E  拾取%s" % item_name(state.kind_of(int(target.get_meta("item_id"))))
	if target and target.is_in_group("gear_product"):
		return product_prompt(target.get_meta("product"))
	if kind == State.SACK:
		var label := "左键卸货" if aiming_bin else "左键收拢土矿"
		return "%s · %d/%d" % [label,state.sack_count(state.hand_id()),state.sack_capacity]
	if target and target.is_in_group("yard_paving"):
		return "商贸区 · 不可开采"
	if target and (target.is_in_group("yard_bedrock") or target.is_in_group("yard_stone")):
		return "岩层"
	if target == terrain and kind in [&"",State.PICK,State.SHOVEL]:
		var reason := terrain.dig_block_reason(aim.position,kind == State.PICK,kind == State.SHOVEL)
		if not reason.is_empty():
			return reason
		if kind == State.PICK:
			return "长按左键  挥镐开采"
		return "左键  铲土" if kind == State.SHOVEL else "长按左键  刨土"
	return ""

func build_player() -> void:
	player.name = "Player"
	player.position = YardLayout.ARRIVAL
	if has_node("SaveManager"):
		player.rotation.y = YardLayout.ARRIVAL_YAW
		pitch = -0.32
	player.floor_max_angle = deg_to_rad(57.0)
	player.floor_snap_length = 0.5
	player.collision_layer = PLAYER_LAYER
	player.collision_mask = WORLD_LAYER
	add_child(player)
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.34
	capsule.height = 1.72
	collider(player, capsule, Vector3.UP * 0.86)
	camera.position.y = 1.57
	camera.rotation.x = pitch
	camera.fov = 73
	camera.current = true
	player.add_child(camera)
	if has_node("SaveManager"):
		pit_light = SpotLight3D.new()
		pit_light.name = "PitFill"
		pit_light.position = Vector3(-0.21,0.12,0.11)
		pit_light.light_color = Color("ffe1b6")
		pit_light.light_energy = 0.0
		pit_light.spot_range = 6.2
		pit_light.spot_angle = 42.0
		pit_light.spot_attenuation = 1.25
		pit_light.spot_angle_attenuation = 1.65
		camera.add_child(pit_light)
	camera.add_child(held)
	held_cut.texture_filter=BaseMaterial3D.TEXTURE_FILTER_NEAREST
	held_cut.pixel_size=0.0035
	held_cut.visible=false
	held.add_child(held_cut)
	for kind: StringName in [State.SOIL, State.ORE, State.GEM, State.PICK, State.SHOVEL, State.SACK]:
		var model: Node3D = Visual.create(kind)
		if kind in [State.PICK, State.SHOVEL]:
			model.scale = Vector3.ONE * 0.44
			model.rotation.z = -0.38 if kind == State.PICK else 0.45
		else:
			model.scale = Vector3.ONE * 0.24
		model.visible = false
		held.add_child(model)
		hand_models[kind] = model

func _update_pit_light(delta: float) -> void:
	if pit_light == null:
		return
	var p := player.global_position
	var in_excavation := absf(p.x) < -Terrain.MIN_X and p.z > Terrain.MIN_Z and p.z < Terrain.LIP_Z
	var target := smoothstep(0.65,2.60,-p.y)*1.58 if in_excavation else 0.0
	pit_light.light_energy = move_toward(pit_light.light_energy,target,4.5*delta)
	pit_light.visible = pit_light.light_energy > 0.001

func build_collision() -> void:
	var west := YardLayout.WEST
	var east := YardLayout.EAST
	var north := YardLayout.NORTH
	var south := YardLayout.SOUTH
	var cx := (west+east)*0.5
	var cz := (north+south)*0.5
	var height := YardLayout.FENCE_HEIGHT
	var thick := YardLayout.FENCE_THICKNESS
	# Dedicated foundations distinguish protected structures from the surrounding rock.
	static_box(RECEIVING_BIN + Vector3.DOWN*0.048, Vector3(3.5,0.12,3.8), "yard_paving")
	static_box(YardLayout.STALL_ORIGIN + Vector3(0,-0.048,-1.8), Vector3(3.0,0.12,5.5), "yard_paving")
	# Four floor strips leave the saved dig grid open beneath the whole patch.
	static_box(Vector3((west-5)*0.5,-0.25,-3.5), Vector3(-5-west,0.5,9))
	static_box(Vector3((east+5)*0.5,-0.25,-3.5), Vector3(east-5,0.5,9))
	static_box(Vector3(cx,-0.25,(south+1)*0.5), Vector3(east-west,0.5,south-1))
	static_box(Vector3(cx,-0.25,(north-8)*0.5), Vector3(east-west,0.5,-8-north))
	for x in [west,east]:
		static_box(Vector3(x,height*0.5,cz),Vector3(thick,height,south-north+thick))
	for z in [north,south]:
		static_box(Vector3(cx,height*0.5,z),Vector3(east-west+thick,height,thick))

func build_mine() -> void:
	terrain.name = "Excavation"
	add_child(terrain)

func build_gear_stall() -> void:
	var rack: Dictionary[StringName, Vector3] = {
		BAG_PRODUCT: BAG_DISPLAY, State.SACK: SACK_DISPLAY, State.PICK: PICK_DISPLAY,
	}
	if has_node("SaveManager"):
		rack[State.SHOVEL] = SHOVEL_DISPLAY
	for product in rack:
		var pos: Vector3 = rack[product]
		var display := StaticBody3D.new()
		display.position = pos
		display.rotation.y = YardLayout.STALL_YAW
		display.add_to_group("gear_product")
		display.set_meta("product", product)
		display.collision_layer = WORLD_LAYER
		display.collision_mask = PLAYER_LAYER | GOODS_LAYER
		add_child(display)
		var shape := BoxShape3D.new()
		shape.size = Vector3(1.10,1.05,0.75)
		collider(display,shape,Vector3.ZERO)
		var model: Node3D = Visual.create(product)
		model.scale = Vector3.ONE * 0.94
		display.add_child(model)
		var price := state.product_price(product)
		var tag := world_label("%d 金" % price, Vector3(pos.x-0.57,0.435,pos.z),Color("ffdda1"))
		price_tags[product] = tag
		var sign := MeshInstance3D.new()
		var board := BoxMesh.new()
		board.size = Vector3(0.85,0.245,0.045)
		var material := StandardMaterial3D.new()
		material.albedo_color = Color("18362f")
		board.material = material
		sign.mesh = board
		sign.position = tag.position+Vector3(0.028,0,0)
		sign.rotation.y = YardLayout.STALL_YAW
		add_child(sign)
		tag.billboard = BaseMaterial3D.BILLBOARD_DISABLED
		tag.rotation.y = -YardLayout.STALL_YAW
		tag.outline_size = 2
		tag.visibility_range_end = 7.0
		tag.font_size = 32
		tag.pixel_size = 0.0043

func update_bag_tag() -> void:
	var target := target_body()
	var focused: StringName = target.get_meta("product") if target and target.is_in_group("gear_product") else &""
	for product in price_tags:
		price_tags[product].modulate = Color("fffde9") if product == focused else Color("ffce76")
	if tagged_capacity == state.bag_capacity:
		return
	tagged_capacity = state.bag_capacity
	for product in price_tags:
		var price := state.product_price(product)
		var key := state.bag_product() if product == BAG_PRODUCT else product
		if product == BAG_PRODUCT and tagged_capacity >= 2:
			price_tags[product].text = "已购满"
		elif price < 0 or not state.purchase_lock(key).is_empty():
			price_tags[product].text = "未开放"
		else:
			price_tags[product].text = "%d 金" % price

func build_buyer() -> void:
	buyer.name = "Buyer"
	buyer.position = RECEIVING_BIN + Vector3.UP*0.28
	buyer.collision_layer = 0
	buyer.collision_mask = GOODS_LAYER
	add_child(buyer)
	var shape := BoxShape3D.new()
	shape.size = Vector3(2.0,0.56,2.0)
	collider(buyer,shape,Vector3.ZERO)
	buyer.body_entered.connect(accept_sale)
	for side in [-1.0,1.0]:
		rim(Vector3(RECEIVING_BIN.x+side,0.17,RECEIVING_BIN.z),Vector3(0.10,0.32,2.1))
		rim(Vector3(RECEIVING_BIN.x,0.17,RECEIVING_BIN.z+side),Vector3(2.0,0.32,0.10))
	world_label("收 购 筐",RECEIVING_BIN+Vector3(-0.90,1.90,0),Color("ffda80"))

func rim(pos: Vector3, size: Vector3) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var node := MeshInstance3D.new()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("e9a34d")
	mesh.material = mat
	node.position = pos
	node.mesh = mesh
	add_child(node)
	static_box(pos,size,"yard_fixture")

func world_label(text: String, pos: Vector3, tint: Color) -> Label3D:
	var sign_label := Label3D.new()
	sign_label.font = hud.font
	sign_label.text = text
	sign_label.modulate = tint
	sign_label.outline_modulate = Color("332c26")
	sign_label.outline_size = 7
	sign_label.font_size = 40
	sign_label.pixel_size = 0.012
	sign_label.position = pos
	sign_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	add_child(sign_label)
	return sign_label

func static_box(pos: Vector3, size: Vector3, group := "yard_bedrock") -> void:
	var body := StaticBody3D.new()
	body.add_to_group(group)
	body.position = pos
	body.collision_layer = WORLD_LAYER
	body.collision_mask = PLAYER_LAYER | GOODS_LAYER
	add_child(body)
	var shape := BoxShape3D.new()
	shape.size = size
	collider(body,shape,Vector3.ZERO)

func collider(body: CollisionObject3D, shape: Shape3D, offset: Vector3) -> void:
	var c := CollisionShape3D.new()
	c.shape = shape
	c.position = offset
	body.add_child(c)

func loose_item(id: int, pos: Vector3) -> RigidBody3D:
	var node := RigidBody3D.new()
	node.position = pos
	node.mass = 0.45
	node.continuous_cd = true
	node.linear_damp = 0.9
	node.angular_damp = 2.5
	node.collision_layer = GOODS_LAYER
	node.collision_mask = WORLD_LAYER | GOODS_LAYER
	node.set_meta("item_id", id)
	node.add_to_group("loose_item")
	node.physics_material_override = body_material
	var shape := SphereShape3D.new()
	var kind := state.kind_of(id)
	var model: Node3D
	var data: Dictionary = state.world.item_details.get(id,{})
	if kind==State.GEM and int(data.get("stage",0))>0:
		var sprite := Sprite3D.new()
		sprite.texture = GemFinish.portrait(data,id)
		sprite.pixel_size = 0.012
		sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		model=sprite
	else:
		model=Visual.create(kind)
	if kind in [State.PICK, State.SHOVEL]:
		model.rotation.z = PI * 0.43
		model.scale = Vector3.ONE * 0.82
		shape.radius = 0.26
	else:
		model.scale = Vector3.ONE * 0.43
		shape.radius = 0.20
	node.add_child(model)
	collider(node,shape,Vector3.ZERO)
	add_child(node)
	return node
