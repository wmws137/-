extends Node3D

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
const RECEIVING_BIN := Vector3(5, 0, 0)
const BAG_DISPLAY := Vector3(0, 1.0, 4.5)
const SACK_DISPLAY := Vector3(1.2, 0.95, 4.5)
const SACK_DELIVERY := Vector3(1.2, 0.65, 3.35)
const PICK_DISPLAY := Vector3(2.4, 1.0, 4.5)
const TOOL_DELIVERY := Vector3(3.45, 0.6, 3.35)
const WORLD_LAYER := 1
const GOODS_LAYER := 2
const PLAYER_LAYER := 4

var state := State.new()
var player := CharacterBody3D.new()
var camera := Camera3D.new()
var held := Node3D.new()
var hud := Hud.new()
var buyer := Area3D.new()
var terrain := Terrain.new()
var hand_models: Dictionary[StringName, Node3D] = {}
var timer := DigTimer.new()
var left_down := false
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
var bag_tag: Label3D
var pick_tag: Label3D
var sack_tag: Label3D
var tagged_capacity := -1
var hand_pulse := 0.0


func _ready() -> void:
	var config := ConfigFile.new()
	if config.load(State.ECONOMY_PATH) == OK:
		gravity = config.get_value("player_movement", "gravity", gravity)
		jump_height = config.get_value("player_movement", "jump_height", jump_height)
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
	hud.say("走进矿场，低头瞄准脚下的泥土，长按左键刨土", 7.0)
	set_capture(true)

func _exit_tree() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		set_capture(false)

func clear_player_input() -> void:
	jump_requested = false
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
		captured = locked

func _input(event: InputEvent) -> void:
	sync_web_capture()
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		set_capture(not captured)
		return
	if not captured:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			if OS.has_feature("web"):
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			else:
				set_capture(true)
		return
	if event is InputEventMouseMotion:
		player.rotate_y(-event.relative.x * 0.002)
		pitch = clampf(pitch - event.relative.y * 0.002, -1.43, 1.4)
		camera.rotation.x = pitch
	elif event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		left_down = false
		cancel_dig()
	elif event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				dig_action = true
				left_down = true
			MOUSE_BUTTON_RIGHT: drop_action = true
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				var delta_slot := 1 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1
				var current := state.selected_slot() if slot_action == -2 else slot_action
				slot_action = posmod(current + 1 + delta_slot, state.bag_capacity + 1) - 1
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_SPACE: jump_requested = player.is_on_floor()
			KEY_Q: drop_action = true
			KEY_E: shop_action = true
			KEY_1: slot_action = 0
			KEY_2: slot_action = 1
			KEY_0: slot_action = -1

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
	if player.position.y < -10:
		player.position = Vector3(0, 0.1, 1)
		player.velocity = Vector3.ZERO
	aim = aim_hit()
	if slot_action != -2 or drop_action or shop_action:
		cancel_dig()
	if slot_action >= -1 and state.bag_capacity > 0:
		var dropped := state.select_slot(slot_action)
		if dropped > 0:
			spawn_thrown(dropped)
	if dig_action:
		interact()
	if digging and left_down:
		advance_dig(delta)
	if drop_action:
		drop_current()
	if shop_action:
		buy_at_shop()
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
	pose_mining_tool(delta,kind,captured and digging and left_down)
	if not digging:
		mark_local_terrain(kind)
	var filled: int = state.bag.size() - state.bag.count(0)
	hud.tick(delta, state.wallet, state.bag_capacity, filled, item_name(kind), prompt_text())
	update_bag_tag()
	hud.set_slots(state.bag, state.selected_slot(), state.kind_of)
	hud.set_dig_progress(timer.progress())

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

func mark_local_terrain(kind: StringName) -> void:
	var marker_hit: Dictionary = aim if captured and (kind == &"" or kind == State.PICK) else {}
	dig_feedback.mark(terrain,marker_hit,marker_hit.has("position") and terrain.is_hard(marker_hit.position.y),kind == State.PICK,0.0)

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
		State.SOIL: return "泥块"
		State.ORE: return "硬矿"
		State.GEM: return "宝石原石"
	return "空手"

func interact() -> void:
	var target := target_body()
	var kind := state.kind_of(state.hand_id())
	if kind == State.SACK:
		use_sack()
	elif target and target.is_in_group("loose_item"):
		pick_loose(target as RigidBody3D)
	elif target and target.is_in_group("gear_product"):
		hud.say(product_prompt(target.get_meta("product")))
	elif kind in [State.SOIL, State.ORE, State.GEM]:
		drop_current()
	elif target == terrain:
		digging = left_down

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
	if at_sack_buyer(player.global_position):
		var balance_before := state.wallet
		var sold := state.sell_sack_contents()
		hud.say("已卸货 %d 件 · +%d 金" % [sold, state.wallet - balance_before] if sold > 0 else "矿袋是空的")
	else:
		var packed := collect_sack(state,player.global_position)
		if packed > 0:
			hud.say("装入 %d 件 · %d / %d" % [packed,state.sack_count(state.hand_id()),state.sack_capacity])
		else:
			hud.say("矿袋已满 · 到收购筐卸货" if state.sack_count(state.hand_id()) >= state.sack_capacity else "附近没有可收的泥土或硬矿")

func cancel_dig() -> void:
	digging = false
	timer.reset()

func advance_dig(delta: float) -> void:
	# Once mining starts, a freshly spawned loose chunk must not intercept the ground ray.
	var hit := aim_hit(WORLD_LAYER)
	if hit.get("collider") != terrain:
		cancel_dig()
		return
	var material := State.ORE if terrain.is_hard(hit.position.y) else State.SOIL
	var tool := State.PICK if state.kind_of(state.hand_id()) == State.PICK else &"hand"
	if material == State.ORE and tool == &"hand":
		hud.say("这层硬岩需要镐子")
		cancel_dig()
		return
	dig_feedback.mark(terrain,hit,material==State.ORE,tool==State.PICK,timer.progress())
	if timer.update(delta, material, tool, hit.position):
		dig_surface(hit.position, hit.normal)

func dig_surface(point: Vector3, normal: Vector3) -> void:
	var hard := terrain.is_hard(point.y)
	var pick := state.kind_of(state.hand_id()) == State.PICK
	if not terrain.dig_at(point, pick):
		hud.say("这层硬岩需要镐子" if hard and not pick else "这里挖不动了，试试旁边的矿面")
		return
	dig_feedback.impact(point,normal,hard)
	if not terrain.exposed_gems.is_empty():
		for pocket: Vector3 in terrain.exposed_gems:
			var location := Vector3(pocket.x,terrain.ground_height(pocket.x,pocket.z)+0.28,pocket.z)
			loose_item(state.spawn_gem(terrain.gem_seed(pocket)),location)
		hud.say("色带下露出了宝石原石 · 瞄准后拾取")
		return
	var id := state.spawn_ore() if hard else state.spawn_soil()
	var item := loose_item(id,point + normal*0.30 + Vector3.UP*0.12)
	item.linear_velocity = normal*0.42 + Vector3.UP*0.42
	hand_pulse = 1.0
	hud.say("%s已挖出，左键拾取" % item_name(state.kind_of(id)))

func pick_loose(body: RigidBody3D) -> void:
	if body.is_queued_for_deletion():
		return
	var id := int(body.get_meta("item_id"))
	if state.pickup(id):
		body.queue_free()
		match state.kind_of(id):
			State.SACK: hud.say("左键收拢附近的泥土和硬矿，回收购筐旁按左键卸货")
			State.PICK: hud.say("已拿起镐子，左键开采，Q 可丢回地面")
			_: hud.say("带到右侧橙棚的收购筐，按 Q 投入")
	else:
		hud.say("工具需要一个空背包格" if state.kind_of(id) in [State.PICK,State.SACK] else "手和背包都已装满")

func drop_current() -> void:
	var id := state.drop_hand()
	if id > 0:
		spawn_thrown(id)

func spawn_thrown(id: int) -> void:
	var forward := -camera.global_basis.z
	# Start in front of the player's eyes; goods never collide with the player.
	var origin := camera.global_position
	var space := get_world_3d().direct_space_state
	var obstruction := space.intersect_ray(PhysicsRayQueryParameters3D.create(origin, origin + forward * 0.75, WORLD_LAYER))
	var offset := 0.5
	if not obstruction.is_empty():
		offset = clampf(origin.distance_to(obstruction.position) - 0.23, 0.0, 0.5)
	var item := loose_item(id, origin + forward * offset)
	item.linear_velocity = forward * 3.2 + Vector3.UP * 0.25
	hand_pulse = 1.0

func buy_at_shop() -> void:
	var target := target_body()
	if not target or not target.is_in_group("gear_product"):
		hud.say("在装备摊瞄准商品，按 E 购买")
		return
	var product: StringName = target.get_meta("product")
	if product == BAG_PRODUCT:
		if state.buy_bag():
			hud.say("个人背包第 %d 格已开启" % state.bag_capacity, 4.0)
		else:
			hud.say(product_prompt(product))
	elif product == State.SACK:
		var id := state.buy_sack()
		if id != 0:
			loose_item(id, SACK_DELIVERY)
			hud.say("分拣矿袋已交付 · 瞄准摊前矿袋拾取")
		else:
			hud.say(product_prompt(product))
	elif product == State.PICK:
		var id := state.buy_pickaxe()
		if id != 0:
			loose_item(id, TOOL_DELIVERY)
			hud.say("镐已交付 · 在镐架旁的地上拾取", 4.0)
		else:
			hud.say(product_prompt(product))

func product_prompt(product: StringName) -> String:
	var bag := product == BAG_PRODUCT
	var caption := "个人背包第 %d 格" % (state.bag_capacity + 1) if bag else item_name(product)
	var price := state.next_bag_price() if bag else (state.sack_price if product == State.SACK else state.pick_price)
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
		if state.bag_capacity == 0 and state.purchase_lock(BAG_PRODUCT).is_empty() and state.wallet >= state.bag_price:
			hud.say("金币已够 · 到蓝棚瞄准背包按 E 购买", 4.5)
		else:
			hud.say("成交  +%d 金币" % (state.wallet-balance_before))

func prompt_text() -> String:
	if not captured:
		return "单击游戏画面锁定鼠标 · Esc 释放" if OS.has_feature("web") else "点击画面继续游玩"
	var target := target_body()
	var kind := state.kind_of(state.hand_id())
	if kind == State.SACK and not (target and target.is_in_group("gear_product")):
		var label := "左键卸货" if at_sack_buyer(player.global_position) else "左键收拢泥土和硬矿"
		return "%s · %d/%d" % [label,state.sack_count(state.hand_id()),state.sack_capacity]
	if target and target.is_in_group("loose_item"):
		return "左键  拾取%s" % item_name(state.kind_of(int(target.get_meta("item_id"))))
	if target and target.is_in_group("gear_product"):
		return product_prompt(target.get_meta("product"))
	if player.global_position.distance_to(RECEIVING_BIN) < 2.5:
		if kind in [State.SOIL, State.ORE, State.GEM]:
			return "对准收购筐 · Q 投入"
		return "收购筐 · 在蓝棚装备摊选购商品"
	if target == terrain:
		if kind == State.PICK:
			return "长按左键  挥镐开采"
		if kind == &"":
			return "硬岩 · 需要镐子" if terrain.is_hard(aim.position.y) else "长按左键  刨开脚下的土"
	return ""

func build_player() -> void:
	player.name = "Player"
	player.position = Vector3(0,0.05,1)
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
	camera.add_child(held)
	held_cut.texture_filter=BaseMaterial3D.TEXTURE_FILTER_NEAREST
	held_cut.pixel_size=0.0035
	held_cut.visible=false
	held.add_child(held_cut)
	for kind: StringName in [State.SOIL, State.ORE, State.GEM, State.PICK, State.SACK]:
		var model: Node3D = Visual.create(kind)
		model.scale = Vector3.ONE * (0.44 if kind == State.PICK else 0.24)
		model.rotation.z = -0.38 if kind == State.PICK else 0.0
		model.visible = false
		held.add_child(model)
		hand_models[kind] = model

func build_collision() -> void:
	# Four fixed yard slabs meet the rim. The entire dig site below them is open.
	static_box(Vector3(-7.5,-0.25,-3.5),Vector3(5,0.5,9))
	static_box(Vector3(7.5,-0.25,-3.5),Vector3(5,0.5,9))
	static_box(Vector3(0,-0.25,4.5),Vector3(20,0.5,7))
	static_box(Vector3(0,-0.25,-9),Vector3(20,0.5,2))
	static_box(Vector3(-10,3,0), Vector3(0.5,6,22))
	static_box(Vector3(10,3,0), Vector3(0.5,6,22))
	static_box(Vector3(0,3,7.8), Vector3(20,6,0.5))
	static_box(Vector3(0,3,-9.8), Vector3(20,6,0.5))

func build_mine() -> void:
	terrain.name = "Excavation"
	add_child(terrain)

func build_gear_stall() -> void:
	for product: StringName in [BAG_PRODUCT,State.PICK,State.SACK]:
		var bag := product == BAG_PRODUCT
		var pos := BAG_DISPLAY if bag else (SACK_DISPLAY if product == State.SACK else PICK_DISPLAY)
		var display := StaticBody3D.new()
		display.position = pos
		display.rotation.y = 0.0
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
		var caption := "背包格" if bag else item_name(product)
		var price := state.bag_price if bag else (state.sack_price if product == State.SACK else state.pick_price)
		var tag := world_label("%s  %d 金" % [caption,price],pos+Vector3(0,0.78,-0.06),Color("fff0c8"))
		if bag:
			bag_tag = tag
		elif product == State.SACK:
			sack_tag = tag
		else:
			pick_tag = tag
		tag.font_size = 32
		tag.pixel_size = 0.0048

func update_bag_tag() -> void:
	if tagged_capacity == state.bag_capacity:
		return
	tagged_capacity = state.bag_capacity
	var sack_lock := state.purchase_lock(State.SACK)
	sack_tag.text = "分拣矿袋  %d 金" % state.sack_price if sack_lock.is_empty() else "分拣矿袋 · " + sack_lock
	var pick_lock := state.purchase_lock(State.PICK)
	pick_tag.text = "采矿镐  %d 金" % state.pick_price if pick_lock.is_empty() else "采矿镐 · " + pick_lock
	var bag_lock := state.purchase_lock(state.bag_product())
	if tagged_capacity < 2 and not bag_lock.is_empty():
		bag_tag.text = "个人背包 · " + bag_lock
	elif tagged_capacity >= 2:
		bag_tag.text = "个人背包 · 已购满"
	else:
		bag_tag.text = "背包第 %d 格  %d 金" % [tagged_capacity + 1, state.next_bag_price()]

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
	world_label("收 购 筐",RECEIVING_BIN+Vector3.UP*2.25,Color("ffda80"))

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

func static_box(pos: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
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
	if kind == State.PICK:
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
