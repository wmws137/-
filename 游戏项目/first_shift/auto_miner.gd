extends Node3D

const DEPOT := Vector3(-3.5,0,4.7)
const SAMPLE_COUNT := 8
var shift: Node
var owned := false
var carried := false
var working := false
var price := -1
var radius := 1.5
var period := 4.0
var cursor := 0
var elapsed := 0.0
var label := Label3D.new()
var rotor := MeshInstance3D.new()

func _ready() -> void:
	shift = get_parent()
	position = DEPOT
	var cfg := ConfigFile.new()
	if cfg.load("res://配置/经济数值.cfg") == OK:
		price = int(cfg.get_value("shop_prices","auto_miner",-1))
		radius = clampf(float(cfg.get_value("auto_mining","working_radius",radius)),0.3,3.0)
		period = maxf(float(cfg.get_value("auto_mining","seconds_per_cut",period)),0.25)
	for x in [-0.43,0.43]:
		part(Vector3(x,0.24,0),Vector3(0.18,0.46,0.81),Color("4c5350"))
	part(Vector3(0,0.61,0),Vector3(1.0,0.46,0.77),Color("b9803c"))
	part(Vector3(0,1.05,0),Vector3(0.16,0.81,0.16),Color("4d6261"))
	var head := CylinderMesh.new()
	head.top_radius=0.24
	head.bottom_radius=0.07
	head.height=0.6
	head.radial_segments=5
	rotor.mesh=head
	rotor.position=Vector3(0,0.48,-0.61)
	var steel := StandardMaterial3D.new()
	steel.albedo_color=Color("8da3a0")
	rotor.material_override=steel
	add_child(rotor)
	add_child(label)
	label.position=Vector3(0,1.7,0)
	label.billboard=BaseMaterial3D.BILLBOARD_ENABLED
	label.pixel_size=0.0045
	label.font_size=31
	label.modulate=Color("f2d09b")
	call_deferred("set_font")
	update_label()

func part(at:Vector3,size:Vector3,tint:Color) -> void:
	var n := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size=size
	n.mesh=mesh
	n.position=at
	var mat := StandardMaterial3D.new()
	mat.albedo_color=tint
	n.material_override=mat
	add_child(n)

func set_font() -> void:
	label.font=shift.hud.font

func _input(event: InputEvent) -> void:
	if not shift.captured or get_tree().paused or not event is InputEventKey or not event.pressed or event.echo or event.physical_keycode != KEY_G:
		return
	var storage = shift.get_node_or_null("SaveManager")
	if storage and (storage.finished or storage.chasing()): return
	if carried or shift.player.global_position.distance_to(global_position)<2.5:
		get_viewport().set_input_as_handled()
		handle_equipment()

func handle_equipment() -> void:
	if not owned:
		if not shift.state.try_pay(&"auto_miner",price):
			var lock: String = shift.state.purchase_lock(&"auto_miner")
			shift.hud.say(lock if not lock.is_empty() else "范围钻机需要 %d 金" % price)
			return
		owned=true
		shift.hud.say("钻机已交付 · 靠近按 G 搬运")
	elif carried:
		var placement: Vector3 = shift.player.global_position + (-shift.player.global_basis.z)*1.25
		if not in_pit(placement):
			shift.hud.say("走到开采场内，把钻机放在矿面附近")
			return
		global_position=Vector3(placement.x,shift.terrain.ground_height(placement.x,placement.z),placement.z)
		carried=false
		working=true
		elapsed=0.0
		cursor=0
		scale=Vector3.ONE
	else:
		carried=true
		working=false
		scale=Vector3.ONE*0.52
		shift.hud.say("搬运中 · 到目标矿面按 G 放下钻机")
	update_label()

func in_pit(p:Vector3) -> bool:
	return p.x > -4.5 and p.x < 4.5 and p.z > -7.5 and p.z < 0.5

var observed_slots := -1

func _physics_process(delta:float) -> void:
	if not owned:
		if observed_slots != shift.state.bag_capacity:
			observed_slots = shift.state.bag_capacity
			update_label()
		return
	if carried:
		global_position=shift.camera.to_global(Vector3(-0.72,-0.67,-1.25))
		return
	var storage=shift.get_node_or_null("SaveManager")
	if not working or (storage and (storage.finished or storage.chasing())): return
	rotor.rotate_y(delta*3.3)
	elapsed+=delta
	if elapsed>=period:
		elapsed-=period
		mine_once()

func mine_once() -> void:
	if not owned or not working or carried: return
	# Sample a fixed local ring. Exhaustion is observed through the terrain's own dig result.
	for i in SAMPLE_COUNT:
		var a:=TAU*cursor/SAMPLE_COUNT
		cursor=(cursor+1)%SAMPLE_COUNT
		var p:=global_position+Vector3(cos(a),0,sin(a))*radius
		if not in_pit(p): continue
		p.y=shift.terrain.ground_height(p.x,p.z)
		var hard:bool=shift.terrain.is_hard(p.y)
		if not shift.terrain.dig_at(p,true): continue
		if shift.terrain.exposed_gems.is_empty():
			var id:int=shift.state.spawn_ore() if hard else shift.state.spawn_soil()
			shift.loose_item(id,p+Vector3.UP*0.4)
		else:
			for gem:Vector3 in shift.terrain.exposed_gems:
				shift.loose_item(shift.state.spawn_gem(shift.terrain.gem_seed(gem)),Vector3(gem.x,shift.terrain.ground_height(gem.x,gem.z)+0.33,gem.z))
		global_position.y=shift.terrain.ground_height(global_position.x,global_position.z)
		return
	working=false
	update_label()

func update_label() -> void:
	if not owned:
		var lock: String = shift.state.purchase_lock(&"auto_miner")
		label.text="范围钻机 · G 购买 %d 金" % price if lock.is_empty() else "范围钻机 · "+lock
	elif carried:
		label.text="G 布置"
	elif working:
		label.text="采矿中 · G 搬运"
	else:
		label.text="范围钻机 · G 搬运"

func save_module() -> Dictionary:
	return {"owned":owned,"carried":carried,"working":working,"position":global_position,"cursor":cursor,"elapsed":elapsed}

func load_module(d: Dictionary) -> void:
	owned=d.get("owned",false)
	carried=owned and d.get("carried",false)
	working=owned and not carried and d.get("working",false)
	global_position=d.get("position",DEPOT)
	cursor=clampi(int(d.get("cursor",0)),0,SAMPLE_COUNT-1)
	elapsed=clampf(float(d.get("elapsed",0)),0.0,period)
	scale=Vector3.ONE*0.52 if carried else Vector3.ONE
	update_label()
