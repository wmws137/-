extends Node3D
## Four exhibits are owned by this local player. Public stone IDs continue to belong to the world ledger.
const Visual = preload("res://first_shift/item_visual.gd")
const Finish = preload("res://first_shift/gem_finish.gd")
const Kind = preload("res://first_shift/shift_state.gd")
const CAPACITY := 4
const ARCHIVE_VERSION := 1
var shift: Node
var exhibits: Array[int] = [0,0,0,0]
var locked := false
var shelf := Node3D.new()
var dialog := PanelContainer.new()
var tray := HBoxContainer.new()
var library := ItemList.new()
var archive_preview := TextureRect.new()
var feedback := Label.new()
var bring := Button.new()
var saved_records := {}
var menu_open := false

func _ready() -> void:
	shift = get_parent()
	position = Vector3(-5.8,0,5.5)
	add_child(shelf)
	var wood := BoxMesh.new()
	wood.size = Vector3(3.35,0.82,0.8)
	var base := MeshInstance3D.new()
	base.mesh = wood
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("826146")
	base.material_override = material
	base.position.y = 0.42
	add_child(base)
	shift.call_deferred("world_label","个人收藏柜 · C",position + Vector3.UP*2.0,Color("d8efa8"))
	_build_menu()

func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	if menu_open:
		if event.physical_keycode == KEY_C or event.physical_keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			set_menu(false)
	elif event.physical_keycode == KEY_C and not locked and shift.captured and shift.player.global_position.distance_to(global_position) < 3.0:
		get_viewport().set_input_as_handled()
		set_menu(true)

func _build_menu() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 18
	add_child(layer)
	layer.add_child(dialog)
	dialog.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	dialog.offset_left = -242
	dialog.offset_right = 242
	dialog.offset_top = -204
	dialog.offset_bottom = 204
	dialog.theme = Theme.new()
	dialog.theme.default_font = shift.hud.font
	var wood_frame := StyleBoxFlat.new()
	wood_frame.bg_color = Color("25312ef8")
	wood_frame.border_color = Color("9c8460")
	wood_frame.set_border_width_all(2)
	wood_frame.set_corner_radius_all(5)
	for side in [SIDE_LEFT,SIDE_TOP,SIDE_RIGHT,SIDE_BOTTOM]:
		wood_frame.set_content_margin(side, 12)
	dialog.add_theme_stylebox_override("panel", wood_frame)
	var box := VBoxContainer.new()
	dialog.add_child(box)
	var title := Label.new()
	title.text = "个人收藏柜 · 四格"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 7)
	title.add_theme_color_override("font_color", Color("f3d8a7"))
	title.add_theme_font_size_override("font_size", 22)
	box.add_child(title)
	box.add_child(tray)
	var caption := Label.new()
	caption.text = "局外收藏 · 选择一件查看或带入展示"
	box.add_child(caption)
	var row := HBoxContainer.new()
	box.add_child(row)
	library.custom_minimum_size = Vector2(340,138)
	row.add_child(library)
	archive_preview.custom_minimum_size = Vector2(112,112)
	archive_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	archive_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	archive_preview.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	row.add_child(archive_preview)
	library.item_selected.connect(_inspect_record)
	bring.text = "将选中的旧藏放入空格"
	bring.pressed.connect(_bring_selected)
	box.add_child(bring)
	box.add_child(feedback)
	var close := Button.new()
	close.text = "返回矿场"
	close.pressed.connect(set_menu.bind(false))
	box.add_child(close)
	dialog.hide()

func set_menu(open: bool) -> void:
	if menu_open == open:
		return
	menu_open = open
	shift.set_capture(not open)
	shift.set_process_input(not open)
	var manager = shift.get_node_or_null("SaveManager")
	if manager:
		manager.set_process_input(not open)
	dialog.visible = open
	shift.hud.visible = not open
	if open:
		_read_library()
		_update_menu()
		feedback.text = "选择柜位存取石头。首次完成墓穴结局后，藏品会出现在局外收藏。" if saved_records.is_empty() else "选择柜位存取石头，或从局外收藏带入展示件。"

func _item_name(kind: StringName, details: Dictionary) -> String:
	if kind == Kind.GEM:
		var stage := int(details.get("stage",0))
		if stage >= Finish.CUTS: return "抛光宝石"
		if stage > 0: return "半成品 · 第%d刀" % stage
		return "未开原石"
	return "硬矿" if kind == Kind.ORE else "泥石"

func _refresh_shelf() -> void:
	for old in shelf.get_children():
		shelf.remove_child(old)
		old.queue_free()
	for i in CAPACITY:
		var id := exhibits[i]
		if id <= 0: continue
		var kind: StringName = shift.state.kind_of(id)
		var obj: Node3D
		if kind == Kind.GEM:
			var gem := Sprite3D.new()
			gem.texture = Finish.portrait(shift.state.world.item_details.get(id,{}),id)
			gem.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			gem.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
			gem.pixel_size = 0.008
			obj = gem
		else:
			obj = Visual.create(kind)
			obj.scale = Vector3.ONE * 0.56
		obj.position = Vector3((i-1.5)*0.78,1.15,0)
		shelf.add_child(obj)

func _update_menu() -> void:
	for c in tray.get_children():
		tray.remove_child(c)
		c.queue_free()
	for i in CAPACITY:
		var id := exhibits[i]
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(112,68)
		btn.text = "%d · 空位\n存入" % (i+1) if id==0 else "%d · %s\n取出" % [i+1,_item_name(shift.state.kind_of(id),shift.state.world.item_details.get(id,{}))]
		if id > 0:
			var kind: StringName = shift.state.kind_of(id)
			btn.icon = Finish.portrait(shift.state.world.item_details.get(id,{}),id) if kind == Kind.GEM else shift.hud.item_thumbnail(kind)
			btn.add_theme_constant_override("icon_max_width", 31)
		btn.disabled = locked or (id == 0 and shift.state.kind_of(shift.state.hand_id()) not in [Kind.GEM,Kind.ORE,Kind.SOIL])
		btn.pressed.connect(_use_slot.bind(i))
		tray.add_child(btn)
	bring.disabled = true
	library.clear()
	archive_preview.texture = null
	for key in saved_records:
		var rec: Dictionary = saved_records[key]
		var time := Time.get_datetime_string_from_unix_time(int(rec.time), true)
		var idx := library.add_item("%s   %s UTC" % [rec.name,time])
		library.set_item_metadata(idx,key)

func _inspect_record(index: int) -> void:
	var rec: Dictionary = saved_records[library.get_item_metadata(index)]
	archive_preview.texture = Finish.portrait(rec.details,rec.id) if rec.kind == Kind.GEM else shift.hud.item_thumbnail(rec.kind)
	bring.disabled = exhibits.find(0) < 0
	feedback.text = "%s　·　%s UTC" % [rec.name,Time.get_datetime_string_from_unix_time(rec.time,true)]

func _use_slot(i: int) -> void:
	var ok := put(i) if exhibits[i]==0 else take(i)
	if ok: _update_menu()
	feedback.text = "柜位已更新" if ok else "请先拿起一块本局石头或展示件。"

func put(i: int) -> bool:
	if locked or i<0 or i>=CAPACITY or exhibits[i]!=0: return false
	var id: int = shift.state.hand_id()
	if shift.state.kind_of(id) not in [Kind.SOIL,Kind.ORE,Kind.GEM]: return false
	shift.state.drop_hand()
	shift.state.world.on_ground.erase(id)
	exhibits[i] = id
	_refresh_shelf()
	return true

func take(i: int) -> bool:
	if locked or i<0 or i>=CAPACITY or exhibits[i]==0: return false
	var id := exhibits[i]
	exhibits[i] = 0
	shift.state.world.on_ground[id] = true
	if not shift.state.pickup(id):
		shift.loose_item(id,global_position+Vector3(0,0.5,-1.0))
	_refresh_shelf()
	return true

func stored_ids() -> Array[int]:
	var ids: Array[int] = []
	for id in exhibits:
		if id>0: ids.append(id)
	return ids

func save_module() -> Dictionary:
	return {"slots":exhibits.duplicate(),"held_ids":stored_ids(),"locked":locked}

static func valid_module(data: Dictionary, kinds: Dictionary) -> bool:
	if data.is_empty():
		return true
	if not data.get("slots") is Array or data.slots.size() != CAPACITY or not data.get("locked",false) is bool:
		return false
	var ids: Array[int] = []
	for id in data.slots:
		if not id is int or id < 0:
			return false
		if id != 0:
			if ids.has(id) or kinds.get(id) not in [Kind.SOIL,Kind.ORE,Kind.GEM]:
				return false
			ids.append(id)
	return not data.has("held_ids") or (data.held_ids is Array and ids == data.held_ids)

func load_module(data: Dictionary) -> void:
	if not valid_module(data,shift.state.world.items):
		push_error("Invalid cabinet snapshot")
		return
	if menu_open: set_menu(false)
	exhibits.assign(data.get("slots",[0,0,0,0]))
	locked = data.get("locked",false)
	_refresh_shelf()

func lock_exhibits() -> void:
	if menu_open: set_menu(false)
	locked = true

func _archive_dir() -> String:
	return str(shift.get_node("SaveManager").directory).path_join("collection")

# One immutable file per finished world commits all records together, including an empty case.
func archive_locked(world_uid: String, escaped: bool) -> bool:
	if not locked or world_uid.is_empty(): return false
	var records := {}
	var timestamp := int(Time.get_unix_time_from_system())
	for id in stored_ids():
		var kind: StringName = shift.state.kind_of(id)
		var details: Dictionary = shift.state.world.item_details.get(id,{}).duplicate(true)
		if not str(details.get("archive_key","" )).is_empty(): continue
		if kind not in [Kind.SOIL,Kind.ORE,Kind.GEM]: return false
		if kind == Kind.GEM: details.seed = Finish.material_seed(details,id)
		var key := "%s/%d" % [world_uid,id]
		records[key] = {"id":id,"kind":kind,"details":details,"time":timestamp,"name":_item_name(kind,details)}
	var dir_path := ProjectSettings.globalize_path(_archive_dir())
	if DirAccess.make_dir_recursive_absolute(dir_path)!=OK: return false
	var path := dir_path.path_join(world_uid.sha256_text()+".collection")
	if FileAccess.file_exists(path): return not _read_archive(path,world_uid).is_empty()
	var tmp := path+".tmp"
	var file := FileAccess.open(tmp,FileAccess.WRITE)
	if file == null: return false
	file.store_var({"version":ARCHIVE_VERSION,"world":world_uid,"escaped":escaped,"records":records},false)
	file.flush()
	file.close()
	if _read_archive(tmp,world_uid).is_empty(): return false
	return DirAccess.rename_absolute(tmp,path)==OK

func _read_archive(path: String, expected_world: String = "") -> Dictionary:
	var f := FileAccess.open(path,FileAccess.READ)
	if f==null: return {}
	var data = f.get_var(false)
	if not data is Dictionary or data.get("version")!=ARCHIVE_VERSION or not data.get("world") is String or (not expected_world.is_empty() and data.world!=expected_world) or not data.get("records") is Dictionary: return {}
	for key in data.records:
		var rec = data.records[key]
		if not rec is Dictionary or not rec.get("details") is Dictionary or not rec.get("time") is int or not rec.get("id") is int or not rec.get("name") is String or not rec.get("kind") in [Kind.SOIL,Kind.ORE,Kind.GEM] or key != "%s/%d"%[data.world,rec.id]: return {}
	return data

func _read_library() -> void:
	saved_records.clear()
	var dir := DirAccess.open(_archive_dir())
	if dir == null: return
	for name_ in dir.get_files():
		if name_.ends_with(".collection"):
			var data := _read_archive(_archive_dir().path_join(name_))
			if not data.is_empty(): saved_records.merge(data.records)

func _bring_selected() -> void:
	var idx := library.get_selected_items()
	if idx.is_empty(): return
	var ok := bring_display(str(library.get_item_metadata(idx[0])))
	if ok: _update_menu()
	feedback.text = "展示件已入柜" if ok else "需留出柜位，同一旧藏每个世界只展示一件。"

func bring_display(key: String) -> bool:
	var open_slot := exhibits.find(0)
	if locked or open_slot<0 or not saved_records.has(key): return false
	for details in shift.state.world.item_details.values():
		if details.get("archive_key","")==key: return false
	var rec: Dictionary = saved_records[key]
	var id: int = shift.state._spawn_item(rec.kind)
	shift.state.world.on_ground.erase(id)
	var details: Dictionary = rec.details.duplicate(true)
	details.archive_key = key
	details.quote = 0
	shift.state.world.item_details[id] = details
	exhibits[open_slot] = id
	_refresh_shelf()
	return true
