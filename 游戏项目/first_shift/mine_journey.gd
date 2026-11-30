extends Node3D
## Single-player tomb encounter. The excavation remains the route back to the mine mouth.

enum Phase { BURIED, RUMBLE, REVEALED, CHASE, RESULT }
const EXIT := Vector3(0, 0, 2.6)
const INTERACT_DISTANCE := 1.9
var phase := Phase.BURIED
var inscriptions := 0
var anchor := Vector3.ZERO
var warning_left := 0.0
var confirm_left := 0.0
var escaped := false
var archived := false
var end_elapsed := 0.0
var end_camera := Camera3D.new()
var rising_soul := Node3D.new()
var reveal_depth := 1.55
var warning_time := 2.5
var spirit_speed := 0.95
var fog_speed := 0.18
var shift: Node
var ruins := Node3D.new()
var seals: Array[Node3D] = []
var seal_marks: Array[StandardMaterial3D] = []
var door := Node3D.new()
var pursuit := Node3D.new()
var spirit := Node3D.new()
var fog := Node3D.new()
var outcome := Node3D.new()
var banner := Label.new()
var poll_left := 0.0

func _ready() -> void:
	shift = get_parent()
	var cfg := ConfigFile.new()
	if cfg.load("res://配置/经济数值.cfg") == OK:
		reveal_depth = cfg.get_value("mine_journey", "reveal_depth", reveal_depth)
		warning_time = cfg.get_value("mine_journey", "collapse_warning_seconds", warning_time)
		spirit_speed = cfg.get_value("mine_journey", "spirit_speed", spirit_speed)
		fog_speed = cfg.get_value("mine_journey", "fog_rise_speed", fog_speed)
	add_child(ruins)
	add_child(pursuit)
	add_child(outcome)
	add_child(end_camera)
	end_camera.current=false
	outcome.add_child(rising_soul)
	_box(rising_soul, Vector3(0.32,0.79,0.28),Vector3.UP*0.35,Color(0.59,0.93,0.83,0.68))
	for title in ["日印 · 壹", "月印 · 贰"]:
		var seal := Node3D.new()
		ruins.add_child(seal)
		seals.append(seal)
		_box(seal, Vector3(0.45,0.48,0.32), Vector3(0,0.24,0), Color("837d6a"))
		_seal_mark(seal, seals.size() == 1)
		_sign(seal, title, 0.8)
	ruins.add_child(door)
	for x in [-0.57, 0.57]:
		_box(door,Vector3(0.22,1.65,0.36),Vector3(x,0.83,0),Color("635c50"))
	_box(door,Vector3(1.4,0.29,0.45),Vector3(0,1.7,0),Color("786955"))
	for i in range(5):
		var keystone := _box(door,Vector3(0.22,0.24,0.4),Vector3(-0.54 + i*0.27,1.71,0),Color("9a907a"))
		keystone.rotation.z = (i-2)*0.05
	_sign(door,"日升月落 · 幽门",2.15)
	pursuit.add_child(spirit)
	_box(spirit,Vector3(0.63,0.9,0.46),Vector3.ZERO,Color("496873"))
	_box(spirit,Vector3(0.45,0.39,0.42),Vector3(0,0.64,0),Color("9ed5c3"))
	pursuit.add_child(fog)
	var mist := _box(fog,Vector3(24,0.20,22),Vector3.ZERO,Color(0.32,0.55,0.52,0.38))
	mist.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var exit_marker := Node3D.new()
	pursuit.add_child(exit_marker)
	exit_marker.position=EXIT
	_sign(exit_marker,"矿口 · 逃离",1.7)
	var overlay := CanvasLayer.new()
	add_child(overlay)
	overlay.add_child(banner)
	banner.mouse_filter=Control.MOUSE_FILTER_IGNORE
	banner.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	banner.offset_left=-255
	banner.offset_right=255
	banner.offset_top=76
	banner.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	banner.add_theme_font_override("font",shift.hud.font)
	banner.add_theme_font_size_override("font_size",17)
	banner.add_theme_constant_override("outline_size",5)
	_refresh()

func _box(parent:Node3D, size:Vector3, pos:Vector3, color:Color) -> MeshInstance3D:
	var node:=MeshInstance3D.new()
	var mesh:=BoxMesh.new()
	mesh.size=size
	var mat:=StandardMaterial3D.new()
	mat.albedo_color=color
	if color.a<1.0:
		mat.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
	mesh.material=mat
	node.mesh=mesh
	parent.add_child(node)
	node.position=pos
	return node

func _sign(parent:Node3D, text:String, y:float) -> void:
	var sign_label:=Label3D.new()
	sign_label.text=text
	sign_label.font=shift.hud.font
	sign_label.billboard=BaseMaterial3D.BILLBOARD_ENABLED
	sign_label.pixel_size=0.0048
	sign_label.outline_size=7
	sign_label.modulate=Color("f3d39a")
	parent.add_child(sign_label)
	sign_label.position.y=y

func _seal_mark(seal: Node3D, sun: bool) -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("edb970") if sun else Color("a8ccd5")
	mat.emission_enabled = true
	mat.emission = mat.albedo_color
	mat.emission_energy_multiplier = 0.1
	seal_marks.append(mat)
	var points := 12 if sun else 9
	for i in points:
		var angle := TAU*i/points if sun else lerpf(0.72,TAU-0.72,float(i)/(points-1))
		var ray := _box(seal,Vector3(0.035,0.065 if sun else 0.055,0.025),Vector3(0.14*cos(angle),0.28+0.14*sin(angle),0.174),mat.albedo_color)
		ray.rotation.z = angle-PI*0.5 if sun else angle
		ray.material_override = mat

func _refresh_marks() -> void:
	for i in seal_marks.size():
		seal_marks[i].emission_energy_multiplier = 1.5 if i < inscriptions else 0.1

func _refresh() -> void:
	_refresh_marks()
	ruins.visible=phase>=Phase.REVEALED
	pursuit.visible=phase==Phase.CHASE
	outcome.visible=phase==Phase.RESULT
	banner.text=""
	if ruins.visible:
		place_ruins()

func place_ruins() -> void:
	var offsets: Array[Vector3]=[Vector3(-1.25,0,0.6),Vector3(1.25,0,0.6),Vector3(0,0,-0.65)]
	var props: Array[Node3D]=[seals[0],seals[1],door]
	for i in offsets.size():
		var pos:=anchor+offsets[i]
		pos.y=shift.terrain.ground_height(pos.x,pos.z)
		props[i].position=pos

func _physics_process(delta:float) -> void:
	match phase:
		Phase.BURIED:
			poll_left-=delta
			if poll_left<=0:
				poll_left=0.35
				watch_depth()
		Phase.RUMBLE:
			warning_left-=delta
			if warning_left<=0: collapse()
		Phase.REVEALED:
			place_ruins()
			confirm_left=maxf(0,confirm_left-delta)
			update_clue()
		Phase.CHASE:
			update_chase(delta)
		Phase.RESULT:
			end_elapsed=minf(end_elapsed+delta,2.0)
			door.rotation.z=-0.24*end_elapsed
			door.position.y=shift.terrain.ground_height(door.position.x,door.position.z)-0.55*end_elapsed
			rising_soul.position.y=1.3+end_elapsed*1.6

func watch_depth() -> void:
	var terrain=shift.terrain
	for z in range(1,terrain.ROWS-1):
		for x in range(1,terrain.COLS-1):
			if terrain.levels[z*terrain.COLS+x]<=-reveal_depth:
				anchor=Vector3(clampf(terrain.MIN_X+x*terrain.STEP,-3.0,3.0),0,clampf(terrain.MIN_Z+z*terrain.STEP,-6.4,-2.5))
				phase=Phase.RUMBLE
				warning_left=warning_time
				banner.text="地下传来回响。碎石正在滑落……"
				return

func collapse() -> void:
	for offset in [Vector3(-1.25,0,0.6),Vector3(1.25,0,0.6),Vector3(0,0,-0.65)]:
		var p:Vector3=anchor+offset
		for _i in 3:
			p.y=shift.terrain.ground_height(p.x,p.z)
			if shift.terrain.dig_at(p,true):
				for gem: Vector3 in shift.terrain.exposed_gems:
					var pos := Vector3(gem.x,shift.terrain.ground_height(gem.x,gem.z)+0.33,gem.z)
					shift.loose_item(shift.state.spawn_gem(shift.terrain.gem_seed(gem)),pos)
	shift.terrain.seed_collapsed_face(anchor)
	phase=Phase.REVEALED
	_refresh()
	shift.hud.say("落土露出墓门和两枚石印 · 靠近日印按 T",5.0)

func closest_station() -> int:
	var best:=INTERACT_DISTANCE
	var idx:=-1
	var nodes:Array[Node3D]=[seals[0],seals[1],door]
	for i in nodes.size():
		var dist:float=shift.player.position.distance_to(nodes[i].position)
		if dist<best:
			idx=i
			best=dist
	return idx

func update_clue() -> void:
	var idx:=closest_station()
	if idx==2 and inscriptions==2:
		banner.text="门开将锁定收藏、启动追逐。再按 T 开门" if confirm_left>0 else "T 阅读墓门警示 · 开门前可回去整理收藏"
	elif idx>=0 and idx<2:
		banner.text="T 触摸%s · 门上刻着‘日升月落’" % ("日印" if idx==0 else "月印")
	elif idx==2:
		banner.text="门上刻着‘日升月落’ · 附近有两枚石印"
	else:
		banner.text="墓门已经露出 · 下坑查看石印" if shift.player.position.distance_to(anchor)<7 else ""

func _input(event:InputEvent) -> void:
	if phase==Phase.RESULT and event is InputEventKey and event.pressed and not event.echo:
		if archived and event.physical_keycode==KEY_ENTER:
			get_tree().paused=false
			get_tree().reload_current_scene.call_deferred()
		elif not archived and event.physical_keycode==KEY_T:
			commit_ending()
		return
	if not shift or get_tree().paused or not shift.captured: return
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode==KEY_T:
		if phase==Phase.REVEALED:
			interact(closest_station())
		elif phase==Phase.RESULT and not archived:
			commit_ending()

func interact(idx:int) -> void:
	if phase!=Phase.REVEALED: return
	match idx:
		0:
			inscriptions=1
			shift.hud.say("日印点亮，下方浮出月纹")
		1:
			if inscriptions==1:
				inscriptions=2
				shift.hud.say("月印与日印相应。墓门已解开")
			elif inscriptions==0: shift.hud.say("月印冰凉，石上刻着初升的太阳")
		2:
			if inscriptions!=2: return
			if confirm_left<=0:
				confirm_left=6.0
				update_clue()
			else:
				start_chase()

	_refresh_marks()

func start_chase() -> void:
	var cabinet=shift.get_node_or_null("Cabinet")
	if not cabinet or not cabinet.has_method("lock_exhibits"):
		shift.hud.say("收藏柜暂不可用")
		return
	var manager = shift.get_node_or_null("SaveManager")
	if manager == null or not manager.save_current():
		shift.hud.say("无法保存开门前进度 · 请稍后再试")
		return
	cabinet.lock_exhibits()
	phase=Phase.CHASE
	_refresh()
	spirit.position=door.position+Vector3(0,0.85,-3.1)
	fog.position=Vector3(0,door.position.y-2.0,-2)
	banner.text="灵雾正在上升 · 沿来路跑向南侧矿口"

func is_chasing() -> bool:
	return phase==Phase.CHASE or phase==Phase.RESULT

func update_chase(delta:float) -> void:
	var pos:Vector3=shift.player.position
	if Vector2(pos.x-EXIT.x,pos.z-EXIT.z).length()<1.25 and pos.y>-0.3:
		end_chase(true)
		return
	spirit.position=spirit.position.move_toward(pos+Vector3.UP*0.76,spirit_speed*delta)
	fog.position.y+=fog_speed*delta
	if spirit.position.distance_to(pos+Vector3.UP*0.76)<0.60 or fog.position.y>pos.y+1.15:
		end_chase(false)

func end_chase(survived:bool) -> void:
	escaped=survived
	phase=Phase.RESULT
	end_elapsed=0.0
	_refresh()
	outcome.position=shift.player.position
	rising_soul.visible=not escaped
	end_camera.position=shift.player.position+Vector3(1.8,2.6,2.7)
	end_camera.position.y=maxf(end_camera.position.y,shift.terrain.ground_height(end_camera.position.x,end_camera.position.z)+0.8)
	end_camera.look_at(outcome.position+Vector3.UP*0.82)
	end_camera.current=true
	shift.hud.hide()
	var manager = shift.get_node_or_null("SaveManager")
	if manager:
		manager.help.hide()
	if escaped:
		_box(outcome,Vector3(0.56,0.86,0.4),Vector3.UP*0.68,Color("5d7167"))
		_box(outcome,Vector3(0.38,0.36,0.36),Vector3.UP*1.30,Color("d5a97d"))
	if not escaped:
		outcome.position=shift.player.position
		_box(outcome,Vector3(0.64,1.05,0.42),Vector3(0,0.55,0),Color("ad7758"))
		_box(outcome,Vector3(0.41,0.41,0.4),Vector3(0,1.32,0),Color("bb8e72"))
	banner.text="一名矿工冲出矿口。身后墓门塌落。" if escaped else "灵魂飞出矿井，肉身化作兵马俑。"
	shift.set_capture(false)
	process_mode=Node.PROCESS_MODE_ALWAYS
	get_tree().paused=true
	commit_ending()

func commit_ending() -> void:
	var manager=shift.get_node_or_null("SaveManager")
	if manager and manager.has_method("finish_world"):
		archived=manager.finish_world(escaped)
	if archived:
		banner.text += "　·　Enter 再次进矿"
	else:
		banner.text="结算尚未保存 · 按 T 重试"

func save_module() -> Dictionary:
	return {"phase":phase,"inscriptions":inscriptions,"anchor":anchor,"warning":warning_left}

func load_module(d:Dictionary) -> void:
	phase=clampi(d.get("phase",Phase.BURIED),Phase.BURIED,Phase.REVEALED)
	inscriptions=clampi(d.get("inscriptions",0),0,2)
	anchor=d.get("anchor",Vector3.ZERO)
	warning_left=d.get("warning",warning_time)
	confirm_left=0.0
	archived=false
	for child in outcome.get_children():
		if child!=rising_soul: child.queue_free()
	door.rotation=Vector3.ZERO
	_refresh()
