extends CanvasLayer

var balance: Label
var pack: Label
var prompt: Label
var notice: Label
var keys: Label
var help_text: Label
var player_hand := "空手"
var filled_slots := 0
var total_slots := 0
var pointer: ColorRect
const Items = preload("res://first_shift/item_visual.gd")
var thumbnail_cache: Dictionary = {}
var slots_row := HBoxContainer.new()
var dig_bar := ProgressBar.new()
var cached_slots: Array = []
var cached_selection := -99
var message_remaining := 0.0
var font: Font = make_font()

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
	balance = label(root, 20, Color("f9d591"))
	badge(balance)
	place(balance, Control.PRESET_TOP_LEFT, Vector2(18, 15), Vector2(0, 34))
	pack = label(root, 14, Color("fff6df"))
	pack.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	place(pack, Control.PRESET_CENTER_BOTTOM, Vector2(-220, -34), Vector2(440, 24))
	pointer = ColorRect.new()
	pointer.color = Color("fff3d8")
	pointer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(pointer)
	place(pointer, Control.PRESET_CENTER, Vector2(-2,-2), Vector2(4,4))
	prompt = label(root, 17, Color.WHITE)
	prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	place(prompt, Control.PRESET_CENTER, Vector2(-240, 17), Vector2(480, 42))
	notice = label(root, 18, Color("ffe3a4"))
	notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	place(notice, Control.PRESET_CENTER_BOTTOM, Vector2(-290, -151), Vector2(580, 34))
	keys = label(root, 15, Color("fff6df"))
	keys.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	badge(keys)
	place(keys, Control.PRESET_BOTTOM_LEFT, Vector2(18,-40), Vector2(0,26))
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(center)
	place(center, Control.PRESET_CENTER_BOTTOM, Vector2(-200,-91), Vector2(400,55))
	center.add_child(slots_row)
	slots_row.add_theme_constant_override("separation",4)
	dig_bar.show_percentage = false
	dig_bar.max_value = 1.0
	dig_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(dig_bar)
	place(dig_bar,Control.PRESET_CENTER,Vector2(-49,9),Vector2(98,6))
	dig_bar.add_theme_stylebox_override("fill",slot_style(Color("f3c36d"),Color("ffdea1")))
	dig_bar.hide()
	keys.text = "F1  操作帮助"
	help_text = label(root, 14, Color("f4efe2"))
	help_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	badge(help_text)
	var help_lines := ["WASD  移动       空格  跳跃", "左键  按住挖掘 / 单击拾取", "Q  投出       E  选购装备", "1 / 2  选物品格       0  空手"]
	if get_parent().has_node("SaveManager"):
		help_lines.append_array(["F  开石       C  收藏       G  钻机", "T  调查        F5  保存       F6  选档", "Esc  释放鼠标" if OS.has_feature("web") else "F8  局域网     Esc  释放鼠标"])
	else:
		help_lines.append("F8  离房       Esc  释放鼠标")
	help_text.text = "\n".join(help_lines)
	help_text.hide()
	get_viewport().size_changed.connect(layout_help)
	layout_help()

func badge(control: Label) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("162b29e6")
	style.border_color = Color("c69c62")
	style.border_width_left = 2
	style.content_margin_left = 11
	style.content_margin_right = 11
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	style.set_corner_radius_all(2)
	control.add_theme_stylebox_override("normal",style)
	control.add_theme_constant_override("outline_size",0)

func layout_help() -> void:
	var height := help_text.get_minimum_size().y
	var bottom := -51 if get_viewport().get_visible_rect().size.x >= 760 else -101
	place(help_text, Control.PRESET_BOTTOM_LEFT, Vector2(18,bottom-height), Vector2(0,height))

func _input(event: InputEvent) -> void:
	if not visible or not get_parent().captured:
		return
	if event is InputEventKey and event.physical_keycode == KEY_F1 and event.pressed and not event.echo:
		help_text.visible = not help_text.visible
		keys.text = "F1  收起帮助" if help_text.visible else "F1  操作帮助"
		get_viewport().set_input_as_handled()

func label(root: Control, font_size: int, tint: Color) -> Label:
	var out := Label.new()
	out.mouse_filter = Control.MOUSE_FILTER_IGNORE
	out.add_theme_font_override("font", font)
	out.add_theme_font_size_override("font_size", font_size)
	out.add_theme_color_override("font_color", tint)
	out.add_theme_color_override("font_outline_color", Color(0.09,0.11,0.10,0.85))
	out.add_theme_constant_override("outline_size", 5)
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

func tick(delta: float, wallet: int, slots: int, filled: int, hand: String, action: String) -> void:
	message_remaining -= delta
	if message_remaining <= 0:
		notice.text = ""
	balance.text = "团队金币   %d" % wallet
	filled_slots = filled
	total_slots = slots
	player_hand = hand
	update_hand_label()
	prompt.text = action

func update_hand_label() -> void:
	var caption := player_hand
	if player_hand != "空手":
		caption = ("临时手持 · " if cached_selection < 0 else "手持 · ") + player_hand
	pack.text = "个人背包 %d/%d    %s" % [filled_slots,total_slots,caption]

func slot_style(fill: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(2)
	style.set_corner_radius_all(3)
	return style

func set_dig_progress(ratio: float) -> void:
	dig_bar.value = ratio
	dig_bar.visible = ratio > 0.0

func set_slots(items: Array[int], selected: int, kind_of: Callable) -> void:
	# Item ids belong to a world; a different slot may reuse an id for another model.
	var kinds: Array[StringName] = []
	for id in items:
		kinds.append(kind_of.call(id) if id != 0 else &"")
	if cached_slots == kinds and selected == cached_selection:
		return
	cached_slots = kinds
	cached_selection = selected
	update_hand_label()
	while slots_row.get_child_count() > 0:
		var old := slots_row.get_child(0)
		slots_row.remove_child(old)
		old.queue_free()
	var count := maxi(1,items.size())
	for i in count:
		var locked := items.is_empty()
		var chosen := not locked and i == selected
		var cell := Panel.new()
		cell.custom_minimum_size = Vector2(66,50)
		cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cell.add_theme_stylebox_override("panel",slot_style(Color("463b27f0") if chosen else Color("182c2be5"),Color("ffd688") if chosen else Color("788981")))
		slots_row.add_child(cell)
		if locked or items[i] == 0:
			var glyph := label(cell,13,Color("fff0cd"))
			glyph.text = "未解锁" if locked else "空格"
			glyph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			place(glyph,Control.PRESET_TOP_LEFT,Vector2(0,15),Vector2(62,27))
		else:
			var icon := TextureRect.new()
			icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
			cell.add_child(icon)
			icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			icon.texture = item_thumbnail(kinds[i])
			place(icon,Control.PRESET_TOP_LEFT,Vector2(10,2),Vector2(48,45))
		if not locked:
			var number := label(cell,11,Color("f8d390"))
			number.text = str(i+1)
			place(number,Control.PRESET_TOP_LEFT,Vector2(5,1),Vector2(20,17))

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
