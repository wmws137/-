extends "res://first_shift/shift.gd"
## Local-network mining yard. Host simulates every miner, collision, tool action and item.
const PORT:=24732
const LAN_PLAYER_LAYER:=8
const PUBLISH_INTERVAL:=0.075
var session:=false
var connected:=false
var miners:Dictionary={}
var ghosts:Dictionary={}
var ground_nodes:Dictionary={}
var transfer_clock:=0.0
var send_clock:=0.0
var stun_remaining:=0.0
var dig_progress:=0.0
var menu:=PanelContainer.new()
var address:=LineEdit.new()
var status_text:=Label.new()
var player_count:=OptionButton.new()
var hud_text:=Label.new()
var port:=PORT

func _ready() -> void:
	super._ready()
	set_capture(false)
	if multiplayer is SceneMultiplayer: multiplayer.server_relay=false
	multiplayer.peer_disconnected.connect(_peer_left)
	multiplayer.connected_to_server.connect(_joined)
	multiplayer.connection_failed.connect(_connection_failed)
	multiplayer.server_disconnected.connect(_connection_failed)
	var overlay:=CanvasLayer.new()
	add_child(overlay)
	overlay.layer=30
	overlay.add_child(menu)
	menu.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	menu.offset_left=-200
	menu.offset_right=200
	menu.offset_top=-160
	menu.offset_bottom=160
	var col:=VBoxContainer.new()
	menu.add_child(col)
	var theme:=Theme.new()
	theme.default_font=hud.font
	menu.theme=theme
	var title:=Label.new()
	title.text="局域网合作矿口 · 2—4 人"
	col.add_child(title)
	var info:=Label.new()
	info.text="独立临时矿场 · 一起开采、运货、交易与打闹"
	col.add_child(info)
	col.add_child(player_count)
	for n in range(2,5): player_count.add_item("%d 人房" % n,n)
	for caption in ["创建房间", "加入好友", "返回单人矿场"]:
		if caption=="加入好友":
			address.placeholder_text="房主局域网 IP，如 192.168.1.2"
			col.add_child(address)
		var btn:=Button.new()
		btn.text=caption
		col.add_child(btn)
		if caption=="创建房间": btn.pressed.connect(func(): host_room(player_count.get_selected_id()))
		elif caption=="加入好友": btn.pressed.connect(func(): join_room(address.text.strip_edges()))
		else: btn.pressed.connect(return_solo)
	col.add_child(status_text)
	status_text.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	overlay.add_child(hud_text)
	hud_text.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	hud_text.offset_left=-420
	hud_text.offset_right=-20
	hud_text.offset_top=18
	hud_text.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
	hud_text.add_theme_font_override("font",hud.font)
	hud_text.add_theme_constant_override("outline_size",4)
	hud.visible=false

func host_room(capacity:int) -> bool:
	if session or capacity<2 or capacity>4: return false
	var p:=ENetMultiplayerPeer.new()
	if p.create_server(port,capacity-1)!=OK:
		status_text.text="该端口正在使用，创建房间失败。"
		return false
	multiplayer.multiplayer_peer=p
	session=true
	connected=true
	_begin_play()
	_register(1)
	return true

func join_room(ip:String) -> bool:
	if session: return false
	if ip=="localhost": ip="127.0.0.1"
	if not ip.is_valid_ip_address():
		status_text.text="请输入房主的局域网 IP。"
		return false
	var p:=ENetMultiplayerPeer.new()
	if p.create_client(ip,port)!=OK: return false
	multiplayer.multiplayer_peer=p
	session=true
	status_text.text="正在连接 %s…" % ip
	return true

func _begin_play() -> void:
	menu.hide()
	hud.show()
	set_capture(true)
	hud.say("WASD 移动 · 长按挖土 · Q 丢出 · E 购买 · F8 离房",4)

func _joined() -> void:
	connected=true
	_begin_play()
	enter_yard.rpc_id(1)

@rpc("any_peer","call_remote","reliable")
func enter_yard() -> void:
	if not multiplayer.is_server(): return
	var id:=multiplayer.get_remote_sender_id()
	if id<=1 or miners.has(id): return
	_register(id)
	sync_surface.rpc_id(id,terrain.levels)
	publish()

func _register(id:int) -> void:
	var local:=id==1
	var body:CharacterBody3D=player if local else avatar(id,true)
	var inv=state if local else State.new(state.world)
	if not local: body.position=Vector3(1.15*miners.size(),0.12,1.25)
	miners[id]={"body":body,"inv":inv,"timer":DigTimer.new(),"move":Vector2.ZERO,"yaw":0.0,"pitch":pitch,"dig":false,"jump":false,"stun":0.0,"pulse":Vector3.ZERO,"swing":0.0,"last_input":0.0}

func avatar(id:int, simulated:bool) -> CharacterBody3D:
	var body:=CharacterBody3D.new()
	body.set_meta("peer_id",id)
	body.collision_layer=LAN_PLAYER_LAYER
	body.collision_mask=WORLD_LAYER if simulated else 0
	body.floor_snap_length=0.5
	body.floor_max_angle=deg_to_rad(57)
	var capsule:=CapsuleShape3D.new()
	capsule.radius=0.32
	capsule.height=1.65
	collider(body,capsule,Vector3.UP*0.825)
	add_child(body)
	for i in 2:
		var part:=MeshInstance3D.new()
		var box:=BoxMesh.new()
		box.size=Vector3(0.58,1.02,0.40) if i==0 else Vector3(0.44,0.44,0.42)
		var mat:=StandardMaterial3D.new()
		mat.albedo_color=Color.from_hsv(fmod(id*0.17,1),0.55,0.73) if i==0 else Color("dda959")
		box.material=mat
		part.mesh=box
		part.name=("Coat" if i==0 else "Helmet")
		part.set_meta("base_color",mat.albedo_color)
		part.position.y=0.68 if i==0 else 1.38
		body.add_child(part)
	return body

func dress_peer(body:Node3D,kind:StringName,stunned:bool) -> void:
	var prop=body.get_node_or_null("Cargo")
	if not prop or prop.get_meta("kind",&"")!=kind:
		if prop:
			body.remove_child(prop)
			prop.queue_free()
		prop=Node3D.new() if kind==&"" else Visual.create(kind)
		prop.name="Cargo"
		prop.set_meta("kind",kind)
		body.add_child(prop)
		prop.scale=Vector3.ONE*(0.55 if kind==State.PICK else 0.38)
		prop.position=Vector3(0.24,0.95,-0.30)
	for part_name in ["Coat","Helmet"]:
		var part:MeshInstance3D=body.get_node(part_name)
		var mat:StandardMaterial3D=part.mesh.material
		mat.albedo_color=Color("858785") if stunned else part.get_meta("base_color")

func return_solo() -> void:
	if session: multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer=OfflineMultiplayerPeer.new()
	get_tree().change_scene_to_file("res://first_shift/first_shift.tscn")

func _connection_failed() -> void:
	connected=false
	session=false
	multiplayer.multiplayer_peer=OfflineMultiplayerPeer.new()
	get_tree().change_scene_to_file.call_deferred("res://first_shift/lan_shift.tscn")

func _peer_left(id:int) -> void:
	if not session or not multiplayer.is_server() or not miners.has(id): return
	var m:Dictionary=miners[id]
	var inv:RefCounted=m.inv
	# Leave any held cargo accessible to the remaining crew.
	if inv._temporary_id!=0: _release_item(m,inv.drop_hand(),false)
	for i in inv.bag.size():
		inv.select_slot(i)
		_release_item(m,inv.drop_hand(),false)
	miners.erase(id)
	m.body.queue_free()

func _input(e:InputEvent) -> void:
	if not session or not connected: return
	if e is InputEventKey and e.pressed and not e.echo and e.physical_keycode==KEY_F8:
		multiplayer.multiplayer_peer.close()
		_connection_failed()
		return
	if e is InputEventKey and e.pressed and not e.echo and e.physical_keycode==KEY_ESCAPE:
		set_capture(not captured)
		left_down=false
		return
	if not captured:
		if e is InputEventMouseButton and e.pressed: set_capture(true)
		return
	if e is InputEventMouseMotion:
		player.rotate_y(-e.relative.x*0.002)
		pitch=clampf(pitch-e.relative.y*0.002,-1.43,1.4)
		camera.rotation.x=pitch
	elif e is InputEventMouseButton:
		if e.button_index==MOUSE_BUTTON_LEFT:
			left_down=e.pressed
			if e.pressed: command("use")
		elif e.pressed and e.button_index==MOUSE_BUTTON_RIGHT: command("drop")
		elif e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]: command("cycle")
	elif e is InputEventKey and e.pressed and not e.echo:
		match e.physical_keycode:
			KEY_Q: command("drop")
			KEY_E: command("buy")
			KEY_1: command("slot1")
			KEY_2: command("slot2")
			KEY_0: command("empty")
			KEY_SPACE: command("jump")

func command(verb:String) -> void:
	if multiplayer.is_server(): execute(1,verb,player.rotation.y,pitch)
	else: action.rpc_id(1,verb,player.rotation.y,pitch)

@rpc("any_peer","call_remote","reliable")
func action(verb:String,yaw:float,looking:float) -> void:
	if multiplayer.is_server(): execute(multiplayer.get_remote_sender_id(),verb,yaw,looking)

func execute(id:int,verb:String,yaw:float,looking:float) -> void:
	if not miners.has(id) or not is_finite(yaw) or not is_finite(looking): return
	var m:Dictionary=miners[id]
	if m.stun>0: return
	m.yaw=yaw
	m.pitch=clampf(looking,-1.43,1.4)
	var inv:RefCounted=m.inv
	if verb=="jump":
		m.jump=m.body.is_on_floor()
		return
	if verb in ["slot1","slot2","empty","cycle"]:
		var idx:={"slot1":0,"slot2":1,"empty":-1,"cycle":(inv.selected_slot()+2)%(inv.bag.size()+1)-1}
		_release_item(m,inv.select_slot(idx[verb]),false)
		m.timer.reset()
		return
	if verb=="drop":
		_release_item(m,inv.drop_hand(),true)
		return
	if verb=="use" and inv.kind_of(inv.hand_id())==State.SACK:
		var feet: Vector3 = m.body.global_position
		if at_sack_buyer(feet):
			inv.sell_sack_contents()
		else:
			collect_sack(inv,feet)
		return
	var hit:=_ray(m,WORLD_LAYER|GOODS_LAYER|LAN_PLAYER_LAYER|PLAYER_LAYER)
	if hit.is_empty(): return
	var target:Node3D=hit.collider
	if verb=="buy" and target.is_in_group("gear_product"):
		var product: StringName = target.get_meta("product")
		if product==BAG_PRODUCT:
			inv.buy_bag()
		elif product==State.SACK:
			var sack: int = inv.buy_sack()
			if sack>0: loose_item(sack,SACK_DELIVERY)
		elif product==State.PICK:
			var pick:int=inv.buy_pickaxe()
			if pick>0: loose_item(pick,TOOL_DELIVERY)
	elif verb=="use":
		if target.is_in_group("loose_item") and not target.is_queued_for_deletion():
			var item_id:int=target.get_meta("item_id")
			if inv.pickup(item_id): target.queue_free()
		elif target==player or target.has_meta("peer_id"):
			if inv.hand_id()==0 or inv.kind_of(inv.hand_id())==State.PICK:
				if m.swing<=0:
					stun(int(target.get_meta("peer_id",1)),m.body.position)
					m.swing=0.55
			else: _release_item(m,inv.drop_hand(),true)
		elif inv.hand_id()>0 and inv.kind_of(inv.hand_id())!=State.PICK:
			_release_item(m,inv.drop_hand(),true)

func _look(m:Dictionary) -> Vector3:
	return Basis(Vector3.UP,m.yaw)*Basis(Vector3.RIGHT,m.pitch)*Vector3.FORWARD

func _ray(m:Dictionary,mask:int) -> Dictionary:
	var eye:Vector3=m.body.position+Vector3.UP*1.57
	var q:=PhysicsRayQueryParameters3D.create(eye,eye+_look(m)*REACH,mask,[m.body.get_rid()])
	return get_world_3d().direct_space_state.intersect_ray(q)

func _release_item(m:Dictionary,id:int,thrown:bool) -> void:
	if id<=0: return
	var item:=loose_item(id,m.body.position+Vector3.UP*1.15+_look(m)*0.58)
	if thrown:
		item.linear_velocity=_look(m)*4.5+Vector3.UP*0.3
		item.set_meta("thrower",m.body.get_instance_id())
		item.contact_monitor=true
		item.max_contacts_reported=4
		item.collision_mask |= LAN_PLAYER_LAYER|PLAYER_LAYER
		item.body_entered.connect(_impact.bind(item))

func _impact(other:Node,item:RigidBody3D) -> void:
	if not item.has_meta("thrower"): return
	if other.get_instance_id()==item.get_meta("thrower"): return
	item.remove_meta("thrower")
	if other==player or other.has_meta("peer_id"):
		stun(int(other.get_meta("peer_id",1)),item.position)

func stun(id:int,from:Vector3) -> void:
	if not miners.has(id): return
	var m:Dictionary=miners[id]
	if m.stun>0: return
	m.stun=0.65
	m.dig=false
	m.timer.reset()
	var away:Vector3=m.body.position-from
	away.y=0
	m.pulse=away.normalized()*4.0
	if m.inv._temporary_id>0: _release_item(m,m.inv.drop_hand(),false)

@rpc("any_peer","call_remote","unreliable_ordered",1)
func controls(direction:Vector2,yaw:float,looking:float,held_down:bool) -> void:
	if not multiplayer.is_server(): return
	set_controls(multiplayer.get_remote_sender_id(),direction,yaw,looking,held_down)

func set_controls(id:int,direction:Vector2,yaw:float,looking:float,held_down:bool) -> void:
	if not miners.has(id) or not direction.is_finite() or not is_finite(yaw) or not is_finite(looking): return
	var m:Dictionary=miners[id]
	m.move=direction.limit_length(1.0)
	m.yaw=yaw
	m.pitch=clampf(looking,-1.43,1.4)
	m.dig=held_down
	m.last_input=0.0

func _physics_process(delta:float) -> void:
	if not session or not connected: return
	var direction:=Vector2.ZERO
	if captured:
		direction=Vector2(float(Input.is_physical_key_pressed(KEY_D))-float(Input.is_physical_key_pressed(KEY_A)),float(Input.is_physical_key_pressed(KEY_S))-float(Input.is_physical_key_pressed(KEY_W)))
	if multiplayer.is_server():
		set_controls(1,direction,player.rotation.y,pitch,left_down and captured)
		for id in miners: simulate(miners[id],delta)
		transfer_clock+=delta
		if transfer_clock>=PUBLISH_INTERVAL:
			transfer_clock=0
			publish()
	else:
		send_clock+=delta
		if send_clock>=0.04:
			send_clock=0
			controls.rpc_id(1,direction,player.rotation.y,pitch,left_down and captured)
	stun_remaining=maxf(0,stun_remaining-delta)
	var local_id:=multiplayer.get_unique_id()
	var n:int=miners.size() if multiplayer.is_server() else ghosts.size()+1
	hud_text.text="%s  ·  %d 人  ·  F8 离房" % ["房主" if multiplayer.is_server() else "矿工",n]
	var fraction:float=miners[local_id].timer.progress() if multiplayer.is_server() else dig_progress
	aim=aim_hit()
	var hint:=prompt_text()
	var disabled:bool=miners[1].stun>0 if multiplayer.is_server() else stun_remaining>0
	hud.tick(delta,state.wallet,state.bag_capacity,state.bag.size()-state.bag.count(0),item_name(state.kind_of(state.hand_id())),"晕倒 · 正在起身" if disabled else hint)
	hud.set_slots(state.bag,state.selected_slot(),state.kind_of)
	hud.set_dig_progress(fraction)
	var local_kind := state.kind_of(state.hand_id())
	for k in hand_models: hand_models[k].visible=local_kind==k
	var working := captured and left_down and not disabled and fraction>0.0
	pose_mining_tool(delta,local_kind,working)
	if working and target_body()==terrain:
		dig_feedback.mark(terrain,aim,terrain.is_hard(aim.position.y),local_kind==State.PICK,fraction)
	elif disabled:
		dig_feedback.reticle.hide()
	else:
		mark_local_terrain(local_kind)
	update_bag_tag()

func simulate(m:Dictionary,delta:float) -> void:
	m.last_input+=delta
	m.stun=maxf(0,m.stun-delta)
	m.swing=maxf(0,m.swing-delta)
	var body:CharacterBody3D=m.body
	var move:Vector2=m.move if m.last_input<0.45 and m.stun<=0 else Vector2.ZERO
	var desired:=Basis(Vector3.UP,m.yaw)*Vector3(move.x,0,move.y)*WALK_SPEED
	if body!=player:
		body.rotation.y=m.yaw
		dress_peer(body,m.inv.kind_of(m.inv.hand_id()),m.stun>0)
	body.velocity=Vector3(desired.x,body.velocity.y-gravity*delta,desired.z)+m.pulse
	m.pulse=m.pulse.move_toward(Vector3.ZERO,10.0*delta)
	if m.jump and body.is_on_floor() and m.stun<=0: body.velocity.y=sqrt(2*gravity*jump_height)
	m.jump=false
	body.move_and_slide()
	if body.position.y < -10:
		body.position=Vector3(0,0.1,1)
		body.velocity=Vector3.ZERO
	var inv:RefCounted=m.inv
	var pick:bool=inv.kind_of(inv.hand_id())==State.PICK
	if not m.dig or m.last_input>0.45 or m.stun>0 or (inv.hand_id()!=0 and not pick):
		m.timer.reset()
		return
	var hit:=_ray(m,WORLD_LAYER|GOODS_LAYER|LAN_PLAYER_LAYER|PLAYER_LAYER)
	if hit.is_empty() or hit.collider!=terrain:
		m.timer.reset()
		return
	var hard:bool=terrain.is_hard(hit.position.y)
	if hard and not pick: return
	if m.timer.update(delta, &"hard_ore" if hard else &"loose_soil", &"first_pickaxe" if pick else &"hand",hit.position):
		if terrain.dig_at(hit.position,pick):
			loose_item(inv.spawn_ore() if hard else inv.spawn_soil(),hit.position+hit.normal*0.32+Vector3.UP*0.1)
			sync_surface.rpc(terrain.levels)
			if body==player:
				dig_feedback.impact(hit.position,hit.normal,hard)
			else:
				mining_impact.rpc_id(int(body.get_meta("peer_id")),hit.position,hit.normal,hard)

# Only the miner receives this local burst. The host has already created the actual item.
@rpc("authority","call_remote","reliable",2)
func mining_impact(point: Vector3, normal: Vector3, hard: bool) -> void:
	dig_feedback.impact(point,normal,hard)

@rpc("authority","call_remote","reliable",2)
func sync_surface(heights:PackedFloat32Array) -> void:
	if heights.size()!=terrain.levels.size(): return
	terrain.levels=heights.duplicate()
	terrain._rebuild()

func publish() -> void:
	if not multiplayer.is_server(): return
	var crew:Dictionary={}
	for id in miners:
		var m:Dictionary=miners[id]
		var inv=m.inv
		crew[id]=[m.body.position,m.yaw,m.stun,inv.bag,inv.selected_slot(),inv._temporary_id,m.timer.progress()]
	var ground:Dictionary={}
	for obj in get_tree().get_nodes_in_group("loose_item"):
		if obj.get_parent()==self and not obj.is_queued_for_deletion(): ground[int(obj.get_meta("item_id"))]=obj.transform
	var sack_details := {}
	for item_id in state.world.item_details:
		if state.kind_of(item_id)==State.SACK:
			sack_details[item_id] = state.world.item_details[item_id]
	sync_yard.rpc(state.wallet,crew,ground,state.world.items,sack_details)

@rpc("authority","call_remote","unreliable_ordered",3)
func sync_yard(coins:int,crew:Dictionary,ground:Dictionary,types:Dictionary,sack_details:Dictionary) -> void:
	var id:=multiplayer.get_unique_id()
	if not crew.has(id): return
	state.world.coins=coins
	state.world.items.assign(types)
	state.world.item_details.assign(sack_details)
	var me:Array=crew[id]
	player.position=me[0]
	state.bag.assign(me[3])
	state._selected_slot=me[4]
	state._temporary_id=me[5]
	stun_remaining=me[2]
	dig_progress=me[6]
	for peer_id in crew:
		if peer_id==id: continue
		if not ghosts.has(peer_id): ghosts[peer_id]=avatar(peer_id,false)
		ghosts[peer_id].position=crew[peer_id][0]
		ghosts[peer_id].rotation.y=crew[peer_id][1]
		var remote:Array=crew[peer_id]
		var selected:int=remote[4]
		var item_id:int=remote[3][selected] if selected>=0 else remote[5]
		dress_peer(ghosts[peer_id],state.kind_of(item_id),remote[2]>0)
	for peer_id in ghosts.keys():
		if not crew.has(peer_id):
			ghosts[peer_id].queue_free()
			ghosts.erase(peer_id)
	for item_id in ground:
		if not ground_nodes.has(item_id):
			var obj:=loose_item(item_id,ground[item_id].origin)
			obj.freeze=true
			ground_nodes[item_id]=obj
		ground_nodes[item_id].transform=ground[item_id]
	for item_id in ground_nodes.keys():
		if not ground.has(item_id):
			ground_nodes[item_id].queue_free()
			ground_nodes.erase(item_id)

func accept_sale(body:Node3D) -> void:
	if not session or not multiplayer.is_server(): return
	super.accept_sale(body)
