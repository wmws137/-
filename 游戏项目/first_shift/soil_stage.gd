extends Node3D
## One shallow soil slip per world. Inventory milestones grant the opportunity; time alone cannot unlock it.
enum Phase { DORMANT, AVAILABLE, WARNING, OPEN }
signal event_started
signal face_opened

const RIDGE := Vector2(-2.6, -2.65)
const DIG_POINTS := [Vector2(-0.50,-0.30),Vector2(0.38,-0.25),Vector2(-0.18,0.35)]
const FAULT := [Vector2(-0.90,-0.48),Vector2(-0.56,-0.25),Vector2(-0.32,-0.36),Vector2(0.06,-0.06),Vector2(0.20,0.13),Vector2(0.49,0.07),Vector2(0.86,0.32)]
var shift: Node
var phase := Phase.DORMANT
var warning_left := 0.0
var warning_seconds := 3.0
var auto_slots := 2
var auto_enabled := true
var manual_slots := 1
var drop_count := 4
var touch_radius := 0.95
var event_label := Label3D.new()
var crack := MeshInstance3D.new()
var fault_surface := ImmediateMesh.new()
var fault_color := StandardMaterial3D.new()
var previous_heights := PackedFloat32Array()

func _ready() -> void:
	shift = get_parent()
	var config := ConfigFile.new()
	if config.load("res://配置/经济数值.cfg") == OK:
		manual_slots = clampi(int(config.get_value("soil_stage","manual_min_slots",manual_slots)),1,2)
		auto_slots = clampi(int(config.get_value("soil_stage","auto_min_slots",auto_slots)),manual_slots,2)
		auto_enabled = bool(config.get_value("soil_stage","auto_enabled",auto_enabled))
		warning_seconds = clampf(float(config.get_value("soil_stage","warning_seconds",warning_seconds)),1.0,15.0)
		drop_count = clampi(int(config.get_value("soil_stage","loose_clods",drop_count)),1,12)
	fault_color.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fault_color.cull_mode = BaseMaterial3D.CULL_DISABLED
	crack.mesh = fault_surface
	crack.material_override = fault_color
	crack.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(crack)
	event_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	event_label.font = shift.hud.font
	event_label.pixel_size = 0.0047
	event_label.font_size = 30
	event_label.outline_size = 6
	add_child(event_label)
	show_phase()

func ridge_position() -> Vector3:
	return Vector3(RIDGE.x,shift.terrain.ground_height(RIDGE.x,RIDGE.y),RIDGE.y)

func is_complete() -> bool:
	return phase == Phase.OPEN

func looking_at_ridge() -> bool:
	var hit: Dictionary = shift.aim_hit(shift.WORLD_LAYER)
	if hit.get("collider") != shift.terrain:
		return false
	var point: Vector3 = hit.position
	return Vector2(point.x,point.z).distance_to(RIDGE) <= touch_radius

func can_operate() -> bool:
	var manager = shift.get_node("SaveManager")
	return manager.ready_for_save and not manager.finished and not manager.chasing() and not get_tree().paused and not manager.panel.visible and shift.captured and shift.is_processing_input()

func _physics_process(delta: float) -> void:
	if not can_operate():
		return
	if phase == Phase.DORMANT and shift.state.bag_capacity >= manual_slots:
		phase = Phase.AVAILABLE
		show_phase()
		shift.hud.say("背包已开 · 回泥坑西侧，看向土裂按 E 松动土脊",5.0)
	if phase in [Phase.AVAILABLE, Phase.WARNING]:
		var center := ridge_position()
		event_label.position = center + Vector3.UP*0.70
		update_crack()
		if phase == Phase.AVAILABLE and auto_enabled and shift.state.bag_capacity >= auto_slots and shift.player.position.distance_to(center) <= 4.0:
			begin_warning()
		elif phase == Phase.WARNING:
			warning_left = maxf(0.0,warning_left-delta)
			event_label.text = "松土正滑落 · %d" % maxi(1,ceili(warning_left))
			fault_color.albedo_color = Color("f3b265").lerp(Color("725039"),0.5+0.5*cos(warning_left*9.0))
			if warning_left <= 0.0:
				open_ridge()

func begin_warning() -> void:
	if phase != Phase.AVAILABLE: return
	phase = Phase.WARNING
	warning_left = warning_seconds
	show_phase()
	shift.hud.say("松土即将滑落",warning_seconds)
	event_started.emit()

func open_ridge() -> void:
	if phase != Phase.WARNING: return
	phase = Phase.OPEN
	warning_left = 0.0
	var loosened := false
	for offset: Vector2 in DIG_POINTS:
		var loc := RIDGE + offset
		for pulse in 2:
			var surface_y: float = shift.terrain.ground_height(loc.x,loc.y)
			if shift.terrain.dig_at(Vector3(loc.x,surface_y,loc.y), false):
				loosened = true
	# If this patch has already been stripped to rock, loosen the closest remaining shoulder.
	var deposit := RIDGE
	if not loosened:
		var shoulders := [Vector2(-3.9,-2.0),Vector2(-1.4,-2.25),Vector2(-3.9,-3.3),Vector2(-1.9,-1.60)]
		for shoulder: Vector2 in shoulders:
			var y: float = shift.terrain.ground_height(shoulder.x,shoulder.y)
			if shift.terrain.dig_at(Vector3(shoulder.x,y,shoulder.y),false):
				deposit = shoulder
				loosened = true
				break
	if not loosened:
		# The unexcavated west lip remains a source of debris even when the pit is bare rock.
		# Start clods above the sloped edge so the player can see them slide into the pit.
		deposit = Vector2(-4.4,-2.5)
	for i in drop_count:
		var angle := TAU*(float(i)+0.25)/drop_count
		var loc := deposit + Vector2(cos(angle),sin(angle))*0.42
		var at := Vector3(loc.x,shift.terrain.ground_height(loc.x,loc.y)+0.4,loc.y)
		var clod: RigidBody3D = shift.loose_item(shift.state.spawn_soil(),at if loosened else Vector3(loc.x,0.70,loc.y))
		if not loosened:
			clod.linear_velocity = Vector3(0.9,0.0,sin(angle)*0.30)
	show_phase()
	shift.hud.say("土脊已松开" if loosened else "西岸松土已滑落",5.0)
	face_opened.emit()

func update_crack() -> void:
	var heights := PackedFloat32Array()
	var points := PackedVector3Array()
	for offset: Vector2 in FAULT:
		var p := RIDGE+offset
		var h: float = shift.terrain.ground_height(p.x,p.y)
		heights.append(h)
		points.append(Vector3(p.x,h+0.045,p.y))
	if heights == previous_heights: return
	previous_heights = heights
	fault_surface.clear_surfaces()
	fault_surface.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in points.size()-1:
		var a := points[i]
		var b := points[i+1]
		var edge := (b-a).cross(Vector3.UP).normalized()*0.038
		for v: Vector3 in [a-edge,b-edge,a+edge,b-edge,b+edge,a+edge]:
			fault_surface.surface_add_vertex(v)
	fault_surface.surface_end()

func show_phase() -> void:
	var live := phase in [Phase.AVAILABLE,Phase.WARNING]
	crack.visible = live
	event_label.visible = live
	event_label.text = "松动的土脊 · E 探一探" if phase == Phase.AVAILABLE else "松土正在滑落"
	fault_color.albedo_color = Color("714e36")
	if live:
		event_label.position = ridge_position()+Vector3.UP*0.7
		update_crack()

func save_module() -> Dictionary:
	return {"phase":phase,"warning_left":warning_left}

func load_module(data: Dictionary) -> void:
	phase = clampi(int(data.get("phase",Phase.DORMANT)),Phase.DORMANT,Phase.OPEN)
	warning_left = clampf(float(data.get("warning_left",0.0)),0.0,warning_seconds)
	show_phase()
