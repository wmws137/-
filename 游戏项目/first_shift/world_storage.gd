extends CanvasLayer
## Host-local single-player world slots. Two alternating generations keep the last good copy on disk.
const State = preload("res://first_shift/shift_state.gd")
const SLOT_COUNT := 3
const SAVE_VERSION := 1
const SAVE_DIRECTORY := "user://first_shift_worlds"
const MAX_BYTES := 16000000
var active_slot := 1
var directory := SAVE_DIRECTORY
var ready_for_save := false
var world_uid := ""
var finished := false
const MODULE_NAMES := ["CuttingBench", "Cabinet", "MineJourney", "AutoMiner"]

func make_uid() -> String:
	return Crypto.new().generate_random_bytes(16).hex_encode()

func chasing() -> bool:
	var journey = shift.get_node_or_null("MineJourney")
	return journey != null and journey.is_chasing()
var shift: Node
var panel := PanelContainer.new()
var help := Label.new()
var status_line := Label.new()
var slot_buttons: Array[Button] = []
var initial: Dictionary

func _ready() -> void:
	shift = get_parent()
	shift.hud.visibility_changed.connect(_sync_help_visibility)
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 20
	_build_panel()
	call_deferred("_open_starting_world")

func _open_starting_world() -> void:
	world_uid = make_uid()
	shift.terrain.seed_world(world_uid)
	initial = snapshot()
	if initial.is_empty():
		return
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(directory)) != OK:
		shift.hud.say("无法建立存档目录")
		return
	var first_unused := 0
	var recent := -1
	var candidate: Dictionary = {}
	for slot in range(1, SLOT_COUNT + 1):
		var saved := latest(slot)
		_release_completed(slot)
		if first_unused == 0 and not FileAccess.file_exists(_file(slot,0)) and not FileAccess.file_exists(_file(slot,1)):
			first_unused = slot
		if not saved.is_empty() and saved.saved_at > recent:
			recent = saved.saved_at
			active_slot = slot
			candidate = saved
	if not candidate.is_empty():
		apply_snapshot(candidate.world)
	elif first_unused != 0:
		active_slot = first_unused
	else:
		shift.hud.say("三个存档都无法恢复，当前为临时试玩")
		return
	ready_for_save = true
	get_tree().auto_accept_quit = false
	_update_label()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and ready_for_save:
		if finished or chasing() or save_current():
			get_tree().quit()
		else:
			shift.hud.say("保存失败，请检查磁盘后按 F5 重试")

func _input(event: InputEvent) -> void:
	if not ready_for_save or not event is InputEventKey or not event.pressed or event.echo:
		return
	if finished or chasing():
		return
	var bench = shift.get_node_or_null("CuttingBench")
	if bench and bench.active and event.physical_keycode in [KEY_F6,KEY_F8]:
		return
	match event.physical_keycode:
		KEY_F8:
			if OS.has_feature("web"):
				return
			get_viewport().set_input_as_handled()
			if panel.visible or get_tree().paused or not shift.captured:
				return
			if not save_current():
				shift.hud.say("进度保存失败，请按 F5 重试")
				return
			get_tree().auto_accept_quit = true
			get_tree().change_scene_to_file.call_deferred("res://first_shift/lan_shift.tscn")
		KEY_F5:
			get_viewport().set_input_as_handled()
			shift.hud.say("世界已保存" if save_current() else "保存失败，请检查磁盘")
		KEY_F6:
			get_viewport().set_input_as_handled()
			set_menu(not panel.visible)
		KEY_ESCAPE:
			if panel.visible:
				get_viewport().set_input_as_handled()
				set_menu(false)

func _build_panel() -> void:
	add_child(help)
	help.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	help.offset_left = -151
	help.offset_right = -20
	help.offset_top = 18
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	help.mouse_filter = Control.MOUSE_FILTER_IGNORE
	help.add_theme_constant_override("outline_size", 5)
	help.add_theme_color_override("font_outline_color", Color("302b24"))
	add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.offset_left = -195
	panel.offset_right = 195
	panel.offset_top = -135
	panel.offset_bottom = 135
	var box := VBoxContainer.new()
	panel.add_child(box)
	var title := Label.new()
	title.text = "经营世界"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	for i in range(1, SLOT_COUNT + 1):
		var button := Button.new()
		box.add_child(button)
		button.pressed.connect(choose_slot.bind(i))
		slot_buttons.append(button)
	box.add_child(status_line)
	var back := Button.new()
	back.text = "继续当前世界"
	back.pressed.connect(set_menu.bind(false))
	box.add_child(back)
	panel.hide()

func _update_label() -> void:
	help.text = "世界 %d    F6 选档" % active_slot
	help.add_theme_font_size_override("font_size",14)
	shift.hud.badge(help)
	help.add_theme_font_override("font", shift.hud.font)
	panel.theme = Theme.new()
	panel.theme.default_font = shift.hud.font

func set_menu(open: bool) -> void:
	if open:
		if not save_current():
			shift.hud.say("保存失败，请检查磁盘后重试")
			return
		for i in SLOT_COUNT:
			var saved := latest(i + 1)
			var summary := "新矿场" if saved.is_empty() else "%d 金币" % saved.world.coins
			slot_buttons[i].text = "世界 %d    %s%s" % [i + 1, summary, "  ·  当前" if i + 1 == active_slot else ""]
		status_line.text = "当前世界已保存"
	shift.set_capture(not open)
	panel.visible = open
	get_tree().paused = open

func choose_slot(slot: int) -> bool:
	if finished or chasing() or slot < 1 or slot > SLOT_COUNT:
		return false
	if slot != active_slot:
		if not save_current():
			status_line.text = "当前世界保存失败"
			return false
		var saved := latest(slot)
		if saved.is_empty() and (FileAccess.file_exists(_file(slot,0)) or FileAccess.file_exists(_file(slot,1))):
			status_line.text = "此世界无法读取，已保留原档"
			return false
		var data: Dictionary = initial if saved.is_empty() else saved.world
		apply_snapshot(data)
		if saved.is_empty():
			world_uid = make_uid()
			shift.terrain.seed_world(world_uid)
		active_slot = slot
		_update_label()
	set_menu(false)
	return true

func snapshot() -> Dictionary:
	var state = shift.state
	var loose := {}
	for obj in get_tree().get_nodes_in_group("loose_item"):
		if obj.get_parent() != shift or obj.is_queued_for_deletion():
			continue
		var id: int = obj.get_meta("item_id")
		if not state.world.on_ground.has(id):
			continue
		loose[id] = obj.transform
	var data := {"coins":state.wallet,"next_id":state.world.next_id,"items":state.world.items.duplicate(),"ground":loose,"bag":state.bag.duplicate(),"temporary":state._temporary_id,"selected":state.selected_slot(),"levels":shift.terrain.levels.duplicate(),"position":shift.player.position,"yaw":shift.player.rotation.y,"pitch":shift.pitch}
	data["pockets"] = shift.terrain.gem_sites.duplicate()
	data["collapse_seeded"] = shift.terrain.collapse_seeded
	data["world_uid"] = world_uid
	data["details"] = state.world.item_details.duplicate(true)
	data["modules"] = {}
	for module_name in MODULE_NAMES:
		var node = shift.get_node_or_null(NodePath(module_name))
		if node != null:
			var block: Dictionary = node.save_module()
			if node.has_method("stored_ids"):
				block["held_ids"] = node.stored_ids()
			data.modules[module_name] = block
	if not valid_world(data):
		return {}
	return data

func valid_world(data: Dictionary) -> bool:
	if data.has("pockets"):
		if not data.pockets is PackedVector3Array or data.pockets.size()>16 or typeof(data.get("collapse_seeded", false)) != TYPE_BOOL:
			return false
		for pocket: Vector3 in data.pockets:
			if not pocket.is_finite() or pocket.x<=-5.0 or pocket.x>=5.0 or pocket.z<=-8.0 or pocket.z>=1.0 or pocket.y>=0 or pocket.y < -4.2:
				return false
	for key in ["coins", "next_id", "selected", "temporary"]:
		if typeof(data.get(key)) != TYPE_INT:
			return false
	if data.coins < 0 or data.next_id < 1 or not data.get("items") is Dictionary or not data.get("ground") is Dictionary or not data.get("bag") is Array:
		return false
	if data.selected < -1 or data.selected >= data.bag.size() or (data.selected >= 0 and data.temporary != 0):
		return false
	if not data.get("levels") is PackedFloat32Array or data.levels.size() != shift.terrain.COLS * shift.terrain.ROWS:
		return false
	for value in data.levels:
		if not is_finite(value) or value < -12.0 or value > 4.0:
			return false
	if not data.get("position") is Vector3 or not data.position.is_finite() or not data.get("yaw") is float or not is_finite(data.yaw) or not data.get("pitch") is float or not is_finite(data.pitch):
		return false
	var seen := {}
	for id in data.ground:
		if not data.ground[id] is Transform3D or not data.ground[id].is_finite():
			return false
		seen[id] = true
	var carried: Array = data.bag.duplicate()
	carried.append(data.temporary)
	for id in carried:
		if typeof(id) != TYPE_INT:
			return false
		if id != 0:
			if seen.has(id):
				return false
			seen[id] = true
	if not data.get("modules",{}) is Dictionary or not data.get("details",{}) is Dictionary:
		return false
	var modules: Dictionary = data.get("modules",{})
	var cabinet = modules.get("Cabinet",{})
	if not cabinet is Dictionary or not preload("res://first_shift/cabinet.gd").valid_module(cabinet,data.items):
		return false
	for module_name in modules:
		var block = modules[module_name]
		if not block is Dictionary or not block.get("held_ids",[]) is Array:
			return false
		var held: Array = block.get("held_ids",[])
		if module_name == "Cabinet" and not block.has("held_ids"):
			held = block.get("slots",[]).filter(func(id): return id != 0)
		for id in held:
			if not id is int or id <= 0 or seen.has(id):
				return false
			seen[id] = true
	for id in data.get("details",{}):
		if not data.items.has(id) or not data.details[id] is Dictionary:
			return false
	for id in data.items:
		if data.items[id] != State.SACK:
			continue
		var contents = data.get("details", {}).get(id, {}).get("contents")
		if not contents is Array:
			return false
		for cargo in contents:
			if not cargo is int or seen.has(cargo) or data.items.get(cargo) not in [State.SOIL, State.ORE]:
				return false
			if data.get("details", {}).get(cargo, {}).has("archive_key"):
				return false
			seen[cargo] = true
	if seen.size() != data.items.size():
		return false
	for id in data.items:
		if typeof(id) != TYPE_INT or id <= 0 or id >= data.next_id or not seen.has(id) or not data.items[id] is StringName:
			return false
	return true

func apply_snapshot(data: Dictionary) -> void:
	shift.cancel_dig()
	for obj in get_tree().get_nodes_in_group("loose_item"):
		if obj.get_parent() == shift:
			shift.remove_child(obj)
			obj.queue_free()
	var state = State.new()
	state.world.coins = data.coins
	state.world.next_id = data.next_id
	state.world.items.assign(data.items)
	state.world.item_details = data.get("details",{}).duplicate(true)
	world_uid = data.get("world_uid", "")
	if world_uid.is_empty():
		world_uid = make_uid()
	state.bag.assign(data.bag)
	state._temporary_id = data.temporary
	state._selected_slot = data.selected
	shift.state = state
	shift.terrain.restore_pockets(data,world_uid)
	shift.terrain.levels = data.levels.duplicate()
	shift.terrain._rebuild()
	for id in data.ground:
		state.world.on_ground[id] = true
		var transform: Transform3D = data.ground[id]
		var obj: RigidBody3D = shift.loose_item(id, transform.origin)
		obj.transform = transform
	shift.player.position = data.position
	shift.player.rotation.y = data.yaw
	shift.player.velocity = Vector3.ZERO
	shift.pitch = data.pitch
	shift.camera.rotation.x = data.pitch
	shift.aim = {}
	for module_name in MODULE_NAMES:
		var node = shift.get_node_or_null(NodePath(module_name))
		if node != null:
			node.load_module(data.get("modules",{}).get(module_name,{}))

func _file(slot: int, copy: int) -> String:
	return directory.path_join("world_%d_%d.save" % [slot,copy])

func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() <= 0 or file.get_length() > MAX_BYTES:
		return {}
	var packet = file.get_var(false)
	if packet is Dictionary and typeof(packet.get("world")) == TYPE_DICTIONARY and _completed(str(packet.world.get("world_uid", ""))):
		return {}
	if not packet is Dictionary or packet.get("version") != SAVE_VERSION or typeof(packet.get("sequence")) != TYPE_INT or typeof(packet.get("saved_at")) != TYPE_INT or not packet.get("world") is Dictionary or not valid_world(packet.world):
		return {}
	return packet

func latest(slot: int) -> Dictionary:
	var a := _read(_file(slot,0))
	var b := _read(_file(slot,1))
	return b if a.is_empty() or (not b.is_empty() and b.sequence > a.sequence) else a

func save_current() -> bool:
	if not ready_for_save or finished or chasing():
		return false
	var data := snapshot()
	if data.is_empty():
		return false
	var previous := latest(active_slot)
	var seq := 1 if previous.is_empty() else int(previous.sequence) + 1
	var path := _file(active_slot, seq % 2)
	var temporary := path + ".tmp"
	var file := FileAccess.open(temporary,FileAccess.WRITE)
	if file == null:
		return false
	file.store_var({"version":SAVE_VERSION,"sequence":seq,"saved_at":int(Time.get_unix_time_from_system() * 1000000.0),"world":data}, false)
	file.flush()
	file.close()
	if _read(temporary).is_empty():
		return false
	if FileAccess.file_exists(path) and DirAccess.remove_absolute(path) != OK:
		return false
	return DirAccess.rename_absolute(temporary,path) == OK

func _completed(uid: String) -> bool:
	return uid.length() == 32 and uid.is_valid_hex_number() and FileAccess.file_exists(directory.path_join("finished_" + uid + ".bin"))

func _release_completed(slot: int) -> void:
	for copy in [0,1]:
		var path := _file(slot,copy)
		if not FileAccess.file_exists(path):
			continue
		var f := FileAccess.open(path,FileAccess.READ)
		if f == null or f.get_length() > MAX_BYTES:
			continue
		var row = f.get_var(false)
		f.close()
		if row is Dictionary and row.get("world") is Dictionary and _completed(str(row.world.get("world_uid",""))):
			DirAccess.remove_absolute(path)

func finish_world(escaped: bool) -> bool:
	if finished:
		return true
	var cabinet = shift.get_node_or_null("Cabinet")
	if not ready_for_save or cabinet == null or not cabinet.archive_locked(world_uid,escaped):
		return false
	var path := directory.path_join("finished_" + world_uid + ".bin")
	var f := FileAccess.open(path+".tmp",FileAccess.WRITE)
	if f == null:
		return false
	f.store_var({"world":world_uid,"escaped":escaped,"time":int(Time.get_unix_time_from_system())})
	f.flush()
	f.close()
	if not _completed(world_uid) and DirAccess.rename_absolute(path+".tmp",path) != OK:
		return false
	finished = true
	for copy in [0,1]:
		if FileAccess.file_exists(_file(active_slot,copy)):
			DirAccess.remove_absolute(_file(active_slot,copy))
	return true

func _sync_help_visibility() -> void:
	help.visible = shift.hud.visible and not finished
