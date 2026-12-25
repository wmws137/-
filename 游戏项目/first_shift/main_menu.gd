extends Control

const Session = preload("res://first_shift/menu_session.gd")
const Storage = preload("res://first_shift/world_storage.gd")
const Yard = preload("res://first_shift/yard_art.gd")
const Layout = preload("res://first_shift/yard_layout.gd")
const Items = preload("res://first_shift/item_visual.gd")
const HUD = preload("res://first_shift/shift_hud.gd")
const GOLD := Color("f5c574")
const INK := Color("172f2b")
const PAPER := Color("fff3da")
const JADE := Color("65cdb2")

var rows := VBoxContainer.new()
var notice := Label.new()
var title := Label.new()
var slider: HSlider
var level: Label
var switching := false
var on_home := true
var pending_delete := 0
var panel := VBoxContainer.new()
var heading_mark: Mark
var title_rule := Panel.new()

# A cut stone and three action icons drawn directly in the game's palette.
class Mark extends Control:
	var motif: String
	var tint: Color

	func _init(symbol: String, color: Color, extent: float) -> void:
		motif = symbol
		tint = color
		custom_minimum_size = Vector2.ONE * extent
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		size_flags_vertical = Control.SIZE_SHRINK_CENTER

	func _draw() -> void:
		draw_set_transform(Vector2.ZERO, 0.0, size / 24.0)
		match motif:
			"gem":
				draw_colored_polygon(PackedVector2Array([Vector2(1,9),Vector2(6,3),Vector2(18,3),Vector2(23,9),Vector2(12,22)]),Color("46aa8b"))
				draw_colored_polygon(PackedVector2Array([Vector2(1,9),Vector2(6,3),Vector2(10,3),Vector2(7,9)]),Color("b6f5c8"))
				draw_colored_polygon(PackedVector2Array([Vector2(7,9),Vector2(10,3),Vector2(15,3),Vector2(18,9)]),Color("78ddaf"))
				draw_colored_polygon(PackedVector2Array([Vector2(1,9),Vector2(7,9),Vector2(12,22)]),Color("299478"))
				draw_colored_polygon(PackedVector2Array([Vector2(18,9),Vector2(23,9),Vector2(12,22)]),Color("167366"))
				draw_line(Vector2(1,9),Vector2(23,9),Color("a0f2c2"),0.7)
				draw_line(Vector2(6,3),Vector2(18,3),Color("fff5cb"),1.1)
			"pick":
				draw_line(Vector2(4,21),Vector2(17,5),tint,2.7,true)
				draw_polyline(PackedVector2Array([Vector2(6,3),Vector2(12,4),Vector2(17,8),Vector2(21,14)]),tint,2.6,true)
			"crew":
				for x in [8.0,16.0]:
					draw_circle(Vector2(x,8),3.1,tint,true,-1.0,true)
					draw_arc(Vector2(x,19),5.1,PI,TAU,16,tint,2.1,true)
			"settings":
				for i in 3:
					var y := 5.0+i*7
					draw_line(Vector2(2,y),Vector2(22,y),tint,1.8,true)
					draw_circle(Vector2(8 if i!=1 else 16,y),2.7,tint,true,-1.0,true)
			"arrow":
				draw_polyline(PackedVector2Array([Vector2(9,5),Vector2(16,12),Vector2(9,19)]),tint,2.4,true)

func _ready() -> void:
	get_tree().auto_accept_quit = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Session.load_settings()
	build_backdrop()
	theme = Theme.new()
	theme.default_font = HUD.make_font()
	panel.set_anchors_preset(PRESET_CENTER_LEFT)
	panel.offset_left = 68
	panel.offset_right = 416
	panel.grow_vertical = GROW_DIRECTION_BOTH
	panel.add_theme_constant_override("separation", 18)
	add_child(panel)
	var brand_strip := HBoxContainer.new()
	brand_strip.add_theme_constant_override("separation",10)
	panel.add_child(brand_strip)
	var eyebrow := Label.new()
	eyebrow.text = "DEEP VEIN  /  FIRST SHIFT"
	eyebrow.add_theme_font_size_override("font_size",11)
	eyebrow.add_theme_color_override("font_color",Color("e5c58e"))
	eyebrow.add_theme_constant_override("outline_size",3)
	eyebrow.add_theme_color_override("font_outline_color",Color("142621"))
	brand_strip.add_child(eyebrow)
	var eyebrow_rule := ColorRect.new()
	eyebrow_rule.color = Color("d1a462b0")
	eyebrow_rule.custom_minimum_size.x = 58
	eyebrow_rule.custom_minimum_size.y = 1
	eyebrow_rule.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	brand_strip.add_child(eyebrow_rule)
	var heading := HBoxContainer.new()
	heading.add_theme_constant_override("separation",12)
	panel.add_child(heading)
	heading_mark = Mark.new("gem",PAPER,45)
	heading.add_child(heading_mark)
	title.add_theme_color_override("font_color",PAPER)
	title.add_theme_constant_override("outline_size",4)
	title.add_theme_constant_override("shadow_offset_y",3)
	title.add_theme_color_override("font_shadow_color",Color("0a1918a8"))
	title.add_theme_color_override("font_outline_color",INK)
	heading.add_child(title)
	title_rule.custom_minimum_size = Vector2(0,2)
	title_rule.add_theme_stylebox_override("panel", _rule_style())
	panel.add_child(title_rule)
	var subtitle := Label.new()
	subtitle.name = "Subtitle"
	subtitle.text = "寻矿  ·  开采  ·  赶在塌方前带出宝石"
	subtitle.add_theme_font_size_override("font_size",13)
	subtitle.add_theme_color_override("font_color",Color("d5d8c6"))
	subtitle.add_theme_constant_override("outline_size",3)
	subtitle.add_theme_color_override("font_outline_color",Color("10231f"))
	panel.add_child(subtitle)
	rows.add_theme_constant_override("separation",9)
	panel.add_child(rows)
	panel.add_child(notice)
	notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	notice.add_theme_color_override("font_color",GOLD)
	notice.add_theme_font_size_override("font_size",13)
	home()
	if not Session.message.is_empty():
		set_notice(Session.message)
		Session.message = ""

func build_backdrop() -> void:
	add_child(Yard.new())
	add_child(preload("res://first_shift/dig_terrain.gd").new())
	var camera := Camera3D.new()
	add_child(camera)
	camera.fov = 51
	camera.position = Vector3(1.0,2.8,3.6)
	camera.look_at(Vector3(8.1,1.72,0.55))
	var products := [&"first_bag_slot", &"sorting_sack", &"shovel", &"first_pickaxe"]
	var places := [Layout.BAG_POSITION, Layout.SACK_POSITION, Layout.SHOVEL_POSITION, Layout.PICK_POSITION]
	for i in products.size():
		var prop := Items.create(products[i])
		prop.position = places[i]
		prop.rotation.y = Layout.STALL_YAW
		add_child(prop)
	var shade := TextureRect.new()
	add_child(shade)
	shade.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var gradient := GradientTexture2D.new()
	gradient.gradient = Gradient.new()
	gradient.gradient.colors = PackedColorArray([Color("0c211efa"),Color("122c27e8"),Color("182d2930"),Color("15272600")])
	gradient.gradient.offsets = PackedFloat32Array([0.0,0.31,0.60,0.89])
	shade.texture = gradient
	var warm_wash := ColorRect.new()
	add_child(warm_wash)
	warm_wash.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	warm_wash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	warm_wash.color = Color("ffd08c13")
	var frame := Panel.new()
	add_child(frame)
	frame.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	frame.offset_left = 17
	frame.offset_top = 17
	frame.offset_right = -17
	frame.offset_bottom = -17
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var frame_style := StyleBoxFlat.new()
	frame_style.bg_color = Color.TRANSPARENT
	frame_style.border_color = Color("f2d49b36")
	frame_style.set_border_width_all(1)
	frame_style.set_corner_radius_all(2)
	frame.add_theme_stylebox_override("panel",frame_style)
	var corner := Panel.new()
	add_child(corner)
	corner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	corner.position = Vector2(17,17)
	corner.size = Vector2(44,3)
	var corner_style := StyleBoxFlat.new()
	corner_style.bg_color = Color("e8bd79d6")
	corner.add_theme_stylebox_override("panel",corner_style)

func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and not on_home:
		get_viewport().set_input_as_handled()
		if pending_delete != 0:
			slots()
		else:
			home()

func set_notice(text: String) -> void:
	notice.text = text
	notice.visible = not text.is_empty()

func page(text: String) -> void:
	pending_delete = 0
	on_home = text == "多人抢矿"
	title.text = text
	title.add_theme_font_size_override("font_size",48 if on_home else 34)
	heading_mark.visible = on_home
	heading_mark.custom_minimum_size = Vector2.ONE * (45 if on_home else 0)
	var subtitle := panel.get_node_or_null("Subtitle")
	if subtitle:
		subtitle.visible = on_home
	set_notice("")
	for child in rows.get_children():
		rows.remove_child(child)
		child.queue_free()

func surface(fill: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(1)
	style.border_width_left = 2
	style.set_corner_radius_all(7)
	style.shadow_color = Color("0718166b")
	style.shadow_size = 5
	style.shadow_offset = Vector2i(0,3)
	style.expand_margin_left = 1
	style.expand_margin_right = 1
	style.content_margin_left = 20
	style.content_margin_right = 18
	return style

func _rule_style() -> StyleBoxFlat:
	var rule := StyleBoxFlat.new()
	rule.bg_color = Color("d4aa69b5")
	rule.content_margin_top = 0
	rule.content_margin_bottom = 0
	return rule

func button(text: String, action: Callable, icon: String = "", primary := false, container: Container = rows) -> Button:
	var btn := Button.new()
	var fill := GOLD if primary else Color("1c3d37ec")
	var ink := INK if primary else PAPER
	btn.text = text
	btn.custom_minimum_size.y = 58 if on_home else 48
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.add_theme_font_size_override("font_size",20 if on_home else 17)
	for state in ["font_color","font_pressed_color","font_hover_color","font_focus_color","font_hover_pressed_color"]:
		btn.add_theme_color_override(state,ink)
	btn.add_theme_stylebox_override("normal",surface(fill,Color("ffe4b0") if primary else Color("557b6c")))
	btn.add_theme_stylebox_override("hover",surface(fill.lightened(0.12),GOLD))
	btn.add_theme_stylebox_override("pressed",surface(fill.darkened(0.10),GOLD))
	btn.add_theme_stylebox_override("disabled",surface(INK,Color("51645a")))
	if primary:
		btn.add_theme_color_override("font_hover_color",INK)
		btn.add_theme_color_override("font_pressed_color",INK)
		for state in ["normal","hover","pressed"]:
			btn.get_theme_stylebox(state).bg_color = fill if state != "hover" else Color("ffd991")
		var sheen := Panel.new()
		sheen.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sheen.position = Vector2(1,1)
		sheen.set_anchors_and_offsets_preset(PRESET_TOP_WIDE)
		sheen.offset_left = 2
		sheen.offset_right = -2
		sheen.offset_bottom = 1
		var sheen_style := StyleBoxFlat.new()
		sheen_style.bg_color = Color("fff7d24a")
		sheen.add_theme_stylebox_override("panel",sheen_style)
		btn.add_child(sheen)
	var outline := surface(Color.TRANSPARENT,Color("ffde9e"))
	outline.set_border_width_all(2)
	btn.add_theme_stylebox_override("focus",outline)
	if not icon.is_empty():
		var symbol := Mark.new(icon,ink,24)
		btn.add_child(symbol)
		symbol.position = Vector2(19,(btn.custom_minimum_size.y-24)/2)
		for state in ["normal","hover","pressed"]:
			btn.get_theme_stylebox(state).content_margin_left = 58
	var arrow := Mark.new("arrow",ink,16)
	btn.add_child(arrow)
	arrow.set_anchors_preset(PRESET_CENTER_RIGHT)
	arrow.offset_left = -31
	arrow.offset_top = -8
	arrow.offset_right = -15
	arrow.offset_bottom = 8
	btn.pressed.connect(action)
	container.add_child(btn)
	return btn

func home() -> void:
	page("多人抢矿")
	button("单人游戏", slots, "pick", true).grab_focus()
	button("设置", options, "settings")

func slots() -> void:
	page("选择矿场")
	var focus: Button
	for slot in range(1,Storage.SLOT_COUNT + 1):
		var exists := false
		var coins := -1
		var seq := -1
		var details := ""
		for copy in range(2):
			var path := Session.world_directory.path_join("world_%d_%d.save" % [slot,copy])
			if not FileAccess.file_exists(path): continue
			var file := FileAccess.open(path,FileAccess.READ)
			if file == null or file.get_length() > Storage.MAX_BYTES:
				exists = true
				continue
			var record = file.get_var(false)
			file.close()
			if record is Dictionary and record.get("world") is Dictionary:
				var uid := str(record.world.get("world_uid",""))
				if uid.length() == 32 and uid.is_valid_hex_number() and FileAccess.file_exists(Session.world_directory.path_join("finished_"+uid+".bin")): continue
			exists = true
			if record is Dictionary and record.get("world") is Dictionary and record.get("version") == Storage.SAVE_VERSION and record.get("sequence") is int and record.world.get("coins") is int and record.sequence > seq:
				seq = record.sequence
				coins = record.world.coins
				var bag = record.world.get("bag",[])
				details = "背包 %d 格" % bag.size() if bag is Array else ""
				if record.get("saved_at") is int and record.saved_at > 0:
					var local_time := int(record.saved_at / 1000000.0) + int(Time.get_time_zone_from_system().bias) * 60
					var date := Time.get_datetime_dict_from_unix_time(local_time)
					details += "      %02d/%02d   %02d:%02d" % [date.month,date.day,date.hour,date.minute]
		var summary := "新建" if not exists else ("继续  ·  %d 金" % coins if coins >= 0 else "无法读取")
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation",8)
		rows.add_child(line)
		var btn := button("矿场 %d      %s" % [slot, summary], enter_slot.bind(slot), "", false, line)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.disabled = exists and coins < 0
		if coins >= 0:
			btn.custom_minimum_size.y = 72
			btn.text += "\n" + details
		if exists:
			var remove := Button.new()
			remove.text = "删除"
			remove.custom_minimum_size.x = 62
			remove.add_theme_color_override("font_color",Color("ffc8ae"))
			remove.add_theme_stylebox_override("normal",surface(Color("472c29ec"),Color("925e51")))
			remove.add_theme_stylebox_override("hover",surface(Color("804339"),Color("ffb393")))
			remove.pressed.connect(confirm_delete.bind(slot))
			line.add_child(remove)
		if not btn.disabled and focus == null:
			focus = btn
	var back := button("返回", home)
	if focus != null: focus.grab_focus()
	else: back.grab_focus()

func confirm_delete(slot: int) -> void:
	page("删除矿场 %d？" % slot)
	pending_delete = slot
	var explanation := Label.new()
	explanation.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	explanation.text = "将清空此矿场的地形、金币、物品和柜内暂存品。局外收藏与其他矿场保留。"
	explanation.add_theme_color_override("font_color",PAPER)
	rows.add_child(explanation)
	button("取消", slots, "", true).grab_focus()
	button("确认删除矿场 %d" % slot, delete_slot.bind(slot))

func delete_slot(slot: int) -> void:
	if switching or slot != pending_delete or slot < 1 or slot > Storage.SLOT_COUNT:
		return
	var err := Storage.delete_slot_files(Session.world_directory, slot)
	slots()
	if err != OK:
		set_notice("删除失败，请检查存档目录后重试。")

func enter_slot(slot: int) -> void:
	Session.requested_slot = slot
	launch(Session.GAME)

func launch(path: String) -> void:
	if switching: return
	switching = true
	var err := get_tree().change_scene_to_file(path)
	if err != OK:
		switching = false
		Session.requested_slot = 0
		set_notice("场景加载失败，请重试。")

func options() -> void:
	page("设置")
	level = Label.new()
	level.add_theme_color_override("font_color",PAPER)
	rows.add_child(level)
	slider = HSlider.new()
	slider.custom_minimum_size.y = 32
	slider.min_value = 0.25
	slider.max_value = 2.5
	slider.step = 0.05
	slider.value = Session.sensitivity
	rows.add_child(slider)
	slider.value_changed.connect(show_sensitivity)
	show_sensitivity(slider.value)
	button("保存并返回", apply_settings,"",true)
	button("取消", home)
	slider.grab_focus()

func show_sensitivity(value: float) -> void:
	level.text = "鼠标灵敏度    %.2f×" % value

func apply_settings() -> void:
	if Session.save_settings(slider.value) == OK: home()
	else: set_notice("设置未保存，请检查可用存储空间。")
