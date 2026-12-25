extends CanvasLayer

const Items = preload("res://first_shift/item_visual.gd")
const GOLD := Color("ffcf78")
const INK := Color("102b29ef")
const CREAM := Color("fff1d5")
const EDGE := Color("657a6b")
const JADE := Color("67cbb1")
const SHADOW := Color("071a17")

var font: Font = make_font()
var balance: Label
var pack: Label
var prompt: Label
var notice: Label
var pointer := Control.new()
var slots_row := HBoxContainer.new()
var thumbnail_cache: Dictionary = {}
var cached_slots: Array = []
var cached_selection := -99
var message_remaining := 0.0
var player_hand := "空手"
var capacity := 0
var slot_count := 0
var location: Label
var compass: Control
var focus_frame: Control
var focus_caption: Label
var focus_visible := 0.0
var last_slots_key := ""

static func make_font() -> Font:
	if OS.has_feature("web") and ResourceLoader.exists("res://web_fonts/MineUI.otf"):
		return load("res://web_fonts/MineUI.otf") as Font
	var system_font := SystemFont.new()
	system_font.font_names = PackedStringArray(["Microsoft YaHei", "Noto Sans CJK SC", "WenQuanYi Micro Hei", "Arial Unicode MS"])
	return system_font

func _ready() -> void:
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	balance = label(root, 22, GOLD)
	var wallet_style := plate(INK, Color("bb8e54"), 6)
	wallet_style.content_margin_left = 43
	wallet_style.content_margin_right = 14
	balance.add_theme_stylebox_override("normal", wallet_style)
	place(balance, Control.PRESET_TOP_LEFT, Vector2(18,15), Vector2(0,38))
	balance.draw.connect(draw_coin)
	pointer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(pointer)
	place(pointer, Control.PRESET_CENTER, Vector2(-8,-8), Vector2(16,16))
	pointer.draw.connect(draw_sight)
	location = label(root, 13, Color("e8dcc1"))
	location.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	location.add_theme_stylebox_override("normal",plate(Color("102321bd"),Color("c6a36a66"),5))
	place(location, Control.PRESET_CENTER_TOP, Vector2(-92,15), Vector2(184,28))
	compass = Control.new()
	compass.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(compass)
	place(compass, Control.PRESET_CENTER_TOP, Vector2(-102,50), Vector2(204,18))
	compass.draw.connect(draw_compass.bind(compass))
	prompt = label(root, 15, CREAM)
	prompt.add_theme_stylebox_override("normal",plate(Color("102321e6"), Color("d7b06b70"), 7))
	prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt.grow_horizontal = Control.GROW_DIRECTION_BOTH
	prompt.clip_text = true
	place(prompt, Control.PRESET_CENTER_RIGHT, Vector2(-328,20), Vector2(290,44))
	prompt.hide()
	notice = label(root, 17, Color("ffde9f"))
	notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	notice.grow_horizontal = Control.GROW_DIRECTION_BOTH
	notice.clip_text = true
	notice.add_theme_constant_override("outline_size",5)
	place(notice, Control.PRESET_CENTER_RIGHT, Vector2(-328,-26), Vector2(300,44))
	pack = label(root, 14, CREAM)
	pack.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pack.grow_horizontal = Control.GROW_DIRECTION_BOTH
	pack.add_theme_stylebox_override("normal",plate(Color("102725e6"),Color("d7b06b70"),3))
	place(pack, Control.PRESET_CENTER_BOTTOM, Vector2(0,-37),Vector2(0,25))
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(center)
	place(center, Control.PRESET_CENTER_BOTTOM, Vector2(-198,-119), Vector2(396,78))
	center.add_child(slots_row)
	slots_row.add_theme_constant_override("separation",6)
	focus_frame = Control.new()
	focus_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(focus_frame)
	place(focus_frame, Control.PRESET_CENTER_RIGHT, Vector2(-328,-74), Vector2(300,44))
	focus_frame.draw.connect(draw_focus.bind(focus_frame))
	focus_caption = label(focus_frame, 14, Color("f4e6c8"))
	focus_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	focus_caption.grow_horizontal = Control.GROW_DIRECTION_BOTH
	focus_caption.clip_text = true
	focus_caption.text = ""
	place(focus_caption, Control.PRESET_FULL_RECT, Vector2(14,-3), Vector2(-28,-6))
	focus_frame.modulate.a = 0.0

func plate(fill: Color, border: Color, padding: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = fill
	s.border_color = border
	s.set_border_width_all(1)
	s.set_corner_radius_all(5)
	s.content_margin_top = padding
	s.content_margin_bottom = padding
	s.content_margin_left = padding+7
	s.content_margin_right = padding+7
	return s

func badge(control: Label) -> void:
	control.add_theme_stylebox_override("normal",plate(INK, EDGE, 4))
	control.add_theme_color_override("font_color", CREAM)
	control.add_theme_constant_override("outline_size",0)

func draw_coin() -> void:
	var c := Vector2(22, floorf(balance.size.y*0.5))
	balance.draw_circle(c+Vector2.DOWN*2,11,Color("995123"))
	balance.draw_circle(c,11,Color("ffdd80"))
	balance.draw_circle(c,8.5,Color("d68f2c"))
	balance.draw_circle(c,7,Color("f6b83d"))
	balance.draw_colored_polygon(PackedVector2Array([c+Vector2.UP*5,c+Vector2.RIGHT*3,c+Vector2.DOWN*5,c+Vector2.LEFT*3]),Color("fff0b2"))

func draw_sight() -> void:
	var c := Vector2(8,8)
	pointer.draw_arc(c,5.0,0,TAU,20,Color("ffedc17a"),1.0,true)
	pointer.draw_circle(c,2.6,Color("17221ed6"))
	pointer.draw_circle(c,1.35,Color("fffce6"))
	for d: Vector2 in [Vector2.LEFT,Vector2.RIGHT,Vector2.UP,Vector2.DOWN]:
		pointer.draw_line(c+d*6.0,c+d*8.0,Color("fff2cb99"),1.0,true)

func draw_compass(control: Control) -> void:
	var w := control.size.x
	var mid := w * 0.5
	control.draw_line(Vector2(12,9),Vector2(w-12,9),Color("fff0cd55"),1.0,true)
	control.draw_line(Vector2(mid,3),Vector2(mid,9),Color("ffd286"),2.0,true)
	control.draw_colored_polygon(PackedVector2Array([Vector2(mid-4,1),Vector2(mid+4,1),Vector2(mid,7)]),Color("ffd286"))
	for i in range(-4,5):
		if i == 0:
			continue
		var x := mid + float(i) * 22.0
		var tall := 6.0 if i % 2 == 0 else 3.0
		control.draw_line(Vector2(x,9-tall),Vector2(x,9),Color("f4dfb577"),1.0,true)

func draw_focus(control: Control) -> void:
	var r := Rect2(Vector2(1,1),control.size-Vector2(2,2))
	control.draw_style_box(plate(Color("0d211fdc"),Color("d9ae6670"),4),r)
	control.draw_line(Vector2(0,7),Vector2(0,21),GOLD,2.0,true)
	control.draw_circle(Vector2(control.size.x-10,control.size.y*0.5),2.0,GOLD)

func label(root: Control, font_size: int, tint: Color) -> Label:
	var out := Label.new()
	out.mouse_filter = Control.MOUSE_FILTER_IGNORE
	out.add_theme_font_override("font", font)
	out.add_theme_font_size_override("font_size",font_size)
	out.add_theme_color_override("font_color", tint)
	out.add_theme_color_override("font_outline_color",Color("102420"))
	out.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	root.add_child(out)
	return out

func place(c: Control, where: Control.LayoutPreset, origin: Vector2, extent: Vector2) -> void:
	c.set_anchors_and_offsets_preset(where)
	c.offset_left = origin.x
	c.offset_top = origin.y
	c.offset_right = origin.x + extent.x
	c.offset_bottom = origin.y + extent.y

func say(text: String, seconds: float = 2.4) -> void:
	notice.text = text
	message_remaining = seconds

func tick(delta: float, wallet: int, slots: int, _filled: int, hand: String, action: String) -> void:
	message_remaining -= delta
	if message_remaining <= 0:
		notice.text = ""
	if balance.text != str(wallet):
		balance.text = str(wallet)
		balance.reset_size()
	capacity = slots
	if slots != slot_count:
		slot_count = slots
		_place_slots.call_deferred()
	player_hand = hand
	update_hand_label()
	if action != prompt.text:
		prompt.text = action
		prompt.visible = not action.is_empty()
	if not action.is_empty():
		prompt.visible = false
	pointer.visible = get_parent().captured
	if location:
		location.text = "第 一 矿 区  ·  晨 间 班"
	if compass:
		compass.queue_redraw()
	var parent: Node = get_parent()
	var has_focus: bool = bool(parent.get("captured")) and not action.is_empty() and action.length() <= 16 and not action.begins_with("点击")
	if parent.has_method("facing_fixture") and parent.has_method("target_body"):
		var aimed: Variant = parent.target_body()
		if aimed != null:
			has_focus = false
	if not action.is_empty() and action.length() > 16:
		has_focus = true
	if action.begins_with("点击"):
		has_focus = false
		prompt.visible = not action.is_empty()
	focus_visible = move_toward(focus_visible,1.0 if has_focus else 0.0,delta*5.0)
	focus_frame.modulate.a = focus_visible
	focus_caption.text = action
	focus_caption.visible = has_focus
	focus_frame.visible = focus_visible > 0.01
	var anchor_target: Vector3 = get_parent().player.global_position if get_parent().player else Vector3.ZERO
	var yaw: float = get_parent().player.global_rotation.y if get_parent().player else 0.0
	var heading: float = fposmod(-rad_to_deg(yaw),360.0)
	var compass_key := "%d/%d/%d" % [int(anchor_target.x*2),int(anchor_target.z*2),int(heading/4)]
	if compass_key != last_slots_key:
		last_slots_key = compass_key
		compass.queue_redraw()

func _place_slots() -> void:
	if not is_inside_tree():
		return
	var total := 0.0
	var visible_cells := 0
	for cell: Control in slots_row.get_children():
		total += cell.custom_minimum_size.x
		if cell.visible:
			visible_cells += 1
	if visible_cells > 1:
		total += float(visible_cells - 1) * 6.0
	for container in slots_row.get_parent().get_children():
		if container == slots_row:
			continue
		if container is Control:
			var c := container as Control
			c.offset_left = -total * 0.5 - 2.0
			c.offset_right = total * 0.5 + 2.0
			c.offset_top = -124.0
			c.offset_bottom = -36.0

func update_hand_label() -> void:
	var caption := player_hand
	if cached_selection < 0 and player_hand != "空手":
		caption = "临时手持  ·  " + player_hand
	elif player_hand == "空手" and capacity == 0:
		caption = "背包未开启"
	if pack.text != caption:
		pack.text = caption
		pack.reset_size()

func draw_lock(cell: Control) -> void:
	var color := Color("c8cbb6")
	var center := cell.size * 0.5
	cell.draw_arc(center+Vector2(0,-4),6.0,PI,TAU,14,color,2.2,true)
	cell.draw_rect(Rect2(center+Vector2(-8,0),Vector2(16,12)),color)
	cell.draw_circle(center+Vector2(0,4),1.9,INK)
	cell.draw_line(center+Vector2(0,4),center+Vector2(0,8),INK,1.8)

func set_slots(items: Array[int], selected: int, kind_of: Callable) -> void:
	var kinds: Array[StringName] = []
	for id in items:
		kinds.append(kind_of.call(id) if id != 0 else &"")
	if cached_slots == kinds and selected == cached_selection:
		return
	cached_slots = kinds
	cached_selection = selected
	update_hand_label()
	for old in slots_row.get_children():
		slots_row.remove_child(old)
		old.queue_free()
	for i in maxi(1,items.size()):
		var locked := items.is_empty()
		var chosen := not locked and i == selected
		var cell := Panel.new()
		cell.custom_minimum_size = Vector2(52,52) if locked else Vector2(64,62)
		cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var style := plate(Color("393a29f5") if chosen else INK, GOLD if chosen else EDGE,0)
		style.set_border_width_all(3 if chosen else 1)
		style.set_corner_radius_all(7)
		style.shadow_color = Color("07161585")
		style.shadow_size = 5
		style.shadow_offset = Vector2i(0,3)
		if chosen:
			style.expand_margin_left = 2
			style.expand_margin_right = 2
			style.expand_margin_top = 2
			style.expand_margin_bottom = 2
		cell.add_theme_stylebox_override("panel",style)
		slots_row.add_child(cell)
		if locked:
			cell.draw.connect(draw_lock.bind(cell))
			continue
		if items[i] != 0:
			var icon := TextureRect.new()
			icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
			cell.add_child(icon)
			icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			icon.texture = item_thumbnail(kinds[i])
			place(icon,Control.PRESET_TOP_LEFT,Vector2(9,5),Vector2(50,52))
			if chosen:
				var glare := Control.new()
				glare.mouse_filter = Control.MOUSE_FILTER_IGNORE
				glare.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
				glare.draw.connect(draw_chosen_shine.bind(glare))
				cell.add_child(glare)
		var number := label(cell,11,Color("26362e") if chosen else CREAM)
		number.text = str(i+1)
		number.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		number.add_theme_stylebox_override("normal",plate(GOLD if chosen else Color("41574f"),Color.TRANSPARENT,0))
		place(number,Control.PRESET_TOP_LEFT,Vector2(0,0),Vector2(21,17))
	_place_slots.call_deferred()

func draw_chosen_shine(control: Control) -> void:
	control.draw_colored_polygon(PackedVector2Array([Vector2(4,1),Vector2(20,1),Vector2(8,11),Vector2(4,11)]),Color("fff3c344"))
	control.draw_line(Vector2(2,4),Vector2(2,control.size.y-4),Color("ffe6a4b5"),1.0,true)

func item_thumbnail(kind: StringName) -> Texture2D:
	if thumbnail_cache.has(kind):
		return thumbnail_cache[kind]
	var viewport := SubViewport.new()
	viewport.size = Vector2i(96,96)
	viewport.own_world_3d = true
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(viewport)
	var environment := Environment.new()
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color.WHITE
	environment.ambient_light_energy = 0.8
	var camera := Camera3D.new()
	camera.environment = environment
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 1.13
	viewport.add_child(camera)
	camera.position = Vector3(0.5,0.56,-2.5)
	camera.look_at(Vector3.ZERO)
	var light := DirectionalLight3D.new()
	viewport.add_child(light)
	light.rotation_degrees = Vector3(-38,155,0)
	light.light_energy = 1.1
	var model := Items.create(kind)
	viewport.add_child(model)
	if kind == &"first_pickaxe":
		model.rotation.z = -0.32
	var thumbnail := viewport.get_texture()
	thumbnail_cache[kind] = thumbnail
	return thumbnail
