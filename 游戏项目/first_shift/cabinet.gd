extends Node3D
## Four exhibits are owned by this local player. Public stone IDs continue to belong to the world ledger.
const Visual = preload("res://first_shift/item_visual.gd")
const Finish = preload("res://first_shift/gem_finish.gd")
const Kind = preload("res://first_shift/shift_state.gd")
const Panels = preload("res://first_shift/mining_panels.gd")
const CAPACITY := 4
const ARCHIVE_VERSION := 1
var shift: Node
var exhibits: Array[int] = [0,0,0,0]
var locked := false
var shelf: Node3D
var dialog: PanelContainer
var tray: HBoxContainer
var library: ItemList
var archive_preview: TextureRect
var feedback: Label
var bring: Button
var saved_records := {}
var menu_open := false
var available := false

func _ready() -> void:
	shift = get_parent()
	position = Vector3(-5.8,0,5.5)
	var tuning := ConfigFile.new()
	available = tuning.load(Kind.ECONOMY_PATH) == OK and tuning.get_value("feature_unlocks", "collection_cabinet_enabled", false) == true
	visible = available
	if not available:
		set_process_input(false)
		return
	shelf = Node3D.new()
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
	_build_cabinet_trim()
	var counter := StaticBody3D.new()
	counter.add_to_group("yard_fixture")
	counter.collision_mask = 6
	add_child(counter)
	var shape := BoxShape3D.new()
	shape.size = wood.size
	shift.collider(counter,shape,base.position)
	shift.call_deferred("world_label","个人收藏柜 · E",position + Vector3.UP*2.0,Color("d8efa8"))
	_build_menu()

func _build_cabinet_trim() -> void:
	var lid_mat := StandardMaterial3D.new()
	lid_mat.albedo_color = Color("a27852")
	lid_mat.roughness = 0.88
	var top := MeshInstance3D.new()
	var top_mesh := BoxMesh.new()
	top_mesh.size = Vector3(3.46,0.09,0.89)
	top.mesh = top_mesh
	top.material_override = lid_mat
	top.position = Vector3(0,0.865,0)
	add_child(top)
	for side: float in [-1.0,1.0]:
		for foot_x: float in [-1.36,1.36]:
			var leg := MeshInstance3D.new()
			var leg_mesh := BoxMesh.new()
			leg_mesh.size = Vector3(0.18,0.20,0.84)
			leg.mesh = leg_mesh
			leg.material_override = lid_mat
			leg.position = Vector3(foot_x,0.10,side*0.02)
			add_child(leg)
	var label := Label3D.new()
	label.font = shift.hud.font
	label.text = "珍 藏 陈 列"
	label.font_size = 25
	label.pixel_size = 0.005
	label.modulate = Color("ffe3a8")
	label.outline_size = 2
	label.position = Vector3(0,0.45,-0.412)
	add_child(label)
	var lamp := OmniLight3D.new()
	lamp.position = Vector3(0,1.35,-0.55)
	lamp.light_color = Color("ffd38b")
	lamp.light_energy = 0.35
	lamp.omni_range = 2.8
	add_child(lamp)

func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	if menu_open:
		if event.physical_keycode == KEY_E or event.physical_keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			set_menu(false)

func _build_menu() -> void:
	dialog = PanelContainer.new()
	tray = HBoxContainer.new()
	library = ItemList.new()
	archive_preview = TextureRect.new()
	feedback = Label.new()
	bring = Button.new()
	var layer := CanvasLayer.new()
	layer.layer = 18
	add_child(layer)
	Panels.prepare(layer, dialog, shift.hud.font)
	dialog.offset_left = -450
	dialog.offset_right = -24
	dialog.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	var box := VBoxContainer.new()
	dialog.add_child(box)
	var title := Label.new()
	title.text = "个人收藏柜"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 7)
	title.add_theme_color_override("font_color", Color("f3d8a7"))
	title.add_theme_font_size_override("font_size", 22)
	box.add_child(title)
	box.add_child(tray)
	var caption := Label.new()
	caption.text = "局外收藏"
	caption.modulate = Panels.GOLD
	box.add_child(caption)
	var row := HBoxContainer.new()
	box.add_child(row)
	library.custom_minimum_size = Vector2(328,96)
	library.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	library.add_theme_stylebox_override("panel", Panels.surface(Color("102421"),Color("33554a"),5))
	row.add_child(library)
	archive_preview.custom_minimum_size = Vector2(96,96)
	archive_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	archive_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	archive_preview.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	row.add_child(archive_preview)
	library.item_selected.connect(_inspect_record)
	bring.text = "放入空位"
	Panels.style_button(bring)
	bring.pressed.connect(_bring_selected)
	box.add_child(bring)
	feedback.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	feedback.add_theme_font_size_override("font_size",14)
	feedback.modulate = Panels.MUTED
	box.add_child(feedback)
	var close := Button.new()
	close.text = "返回矿场"
	Panels.style_button(close,true)
	close.pressed.connect(set_menu.bind(false))
	box.add_child(close)
	dialog.hide()

func set_menu(open: bool) -> void:
	if not available or menu_open == open:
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
		feedback.text = "本局暂存，结局时带出"

func _item_name(kind: StringName, details: Dictionary) -> String:
	if kind == Kind.GEM:
		var stage := int(details.get("stage",0))
		if stage >= Finish.CUTS: return "抛光宝石"
		if stage > 0: return "半成品 · 第%d刀" % stage
		return "未开原石"
	return "硬矿" if kind == Kind.ORE else "泥石"

func _refresh_shelf() -> void:
	if not available:
		return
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
		btn.custom_minimum_size = Vector2(115,70)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		Panels.style_button(btn)
		var available: bool = shift.state.kind_of(shift.state.hand_id()) in [Kind.GEM,Kind.ORE,Kind.SOIL]
		btn.add_theme_font_size_override("font_size",14)
		if id == 0:
			btn.text = "存入" if available else "空位"
		else:
			var detail: Dictionary = shift.state.world.item_details.get(id,{})
			var caption := _item_name(shift.state.kind_of(id),detail).replace("半成品 · 第","切至")
			btn.text = caption + ("\n取回旧藏" if detail.has("archive_key") else "\n取出")
		if id > 0:
			var kind: StringName = shift.state.kind_of(id)
			btn.icon = Finish.portrait(shift.state.world.item_details.get(id,{}),id) if kind == Kind.GEM else shift.hud.item_thumbnail(kind)
			btn.add_theme_constant_override("icon_max_width", 31)
		btn.disabled = locked or (id == 0 and not available)
		btn.pressed.connect(_use_slot.bind(i))
		tray.add_child(btn)
	bring.visible = not saved_records.is_empty()
	archive_preview.visible = bring.visible
	bring.disabled = true
	library.clear()
	if saved_records.is_empty():
		var empty := library.add_item("暂无局外收藏")
		library.set_item_selectable(empty,false)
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
	if not available or locked or i<0 or i>=CAPACITY or exhibits[i]!=0: return false
	var id: int = shift.state.hand_id()
	if shift.state.kind_of(id) not in [Kind.SOIL,Kind.ORE,Kind.GEM]: return false
	shift.state.drop_hand()
	shift.state.world.on_ground.erase(id)
	exhibits[i] = id
	_refresh_shelf()
	return true

func take(i: int) -> bool:
	if not available or locked or i<0 or i>=CAPACITY or exhibits[i]==0: return false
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
	if not available or locked or open_slot<0 or not saved_records.has(key): return false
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
