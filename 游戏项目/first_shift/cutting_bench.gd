extends Node3D

const GEM := &"unopened_gemstone"
const Finish = preload("res://first_shift/gem_finish.gd")
const LOCATION := Vector3(-6.0,0,1.6)
var shift: Node
var unlocked := false
var stone := 0
var cost := -1
var active := false
var overlay := CanvasLayer.new()
var panel := PanelContainer.new()
var scrim := ColorRect.new()
var phase_label := Label.new()
var change_label := Label.new()
var light_button := Button.new()
var light_installed := false
var side_illumination := false
var light_price := -1
var light_model: Node3D
var scan := ShaderMaterial.new()
var image := TextureRect.new()
var quote_label := Label.new()
var station_label := Label3D.new()
var frame_body := StaticBody3D.new()
var cut_button := Button.new()
var polished_glow: Tween

func _ready() -> void:
	shift = get_parent()
	position = LOCATION
	frame_body.add_to_group("yard_fixture")
	frame_body.collision_mask = 6
	add_child(frame_body)
	var cfg := ConfigFile.new()
	if cfg.load("res://配置/经济数值.cfg") == OK:
		cost = int(cfg.get_value("shop_prices","cutting_station",-1))
		light_price = int(cfg.get_value("shop_prices", "inspection_lamp", -1))
	for x in [-0.75,0.75]:
		for z in [-0.42,0.42]:
			beam(Vector3(x,0.38,z),Vector3(0.14,0.76,0.14),Color("74543c"))
	beam(Vector3(0,0.79,0),Vector3(1.9,0.23,1.15),Color("856647"))
	beam(Vector3(-0.04,0.95,0),Vector3(0.78,0.09,0.69),Color("719b88"))
	beam(Vector3(-0.45,1.16,0),Vector3(0.12,0.57,0.18),Color("566970"))
	beam(Vector3(-0.2,1.42,0),Vector3(0.60,0.09,0.16),Color("c7c2a9"))
	light_model = preload("res://first_shift/item_visual.gd").create(&"inspection_lamp")
	light_model.scale = Vector3.ONE * 0.6
	light_model.position = Vector3(0.65,1.21,0.15)
	add_child(light_model)
	light_model.hide()
	add_child(station_label)
	station_label.position = Vector3(0,2.0,0)
	station_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	station_label.pixel_size = 0.005
	station_label.font_size = 35
	station_label.modulate = Color("def9da")
	add_child(overlay)
	overlay.layer = 12
	scrim.color = Color(0.04,0.08,0.08,0.69)
	overlay.add_child(scrim)
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.hide()
	overlay.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	panel.add_theme_stylebox_override("panel", plate(Color("172725f2"),Color("b18c57"),16))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation",9)
	panel.add_child(box)
	var head := HBoxContainer.new()
	box.add_child(head)
	var title_mark := Label.new()
	title_mark.text = "◆"
	title_mark.add_theme_font_size_override("font_size",18)
	title_mark.add_theme_color_override("font_color",Color("65cdb2"))
	head.add_child(title_mark)
	var title := Label.new()
	title.text = "宝石切割台  /  工坊"
	title.add_theme_font_size_override("font_size",22)
	title.add_theme_color_override("font_color",Color("fff0d1"))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	phase_label.modulate = Color("aacabc")
	head.add_child(phase_label)
	light_button.pressed.connect(use_lamp)
	style_button(light_button)
	light_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	head.add_child(light_button)
	var pad := PanelContainer.new()
	pad.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pad.add_theme_stylebox_override("panel",plate(Color("102323"),Color("304744"),4))
	box.add_child(pad)
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	image.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	pad.add_child(image)
	var shader := Shader.new()
	shader.code = "shader_type canvas_item; uniform float sweep = -1.0; void fragment(){vec4 c=texture(TEXTURE,UV);float d=abs(UV.x+0.32*UV.y-sweep);float flash=(1.0-smoothstep(0.008,0.096,d));COLOR=vec4(mix(c.rgb,vec3(0.88,1.0,0.94),flash*0.55),c.a)*COLOR.a;}"
	scan.shader = shader
	image.material = scan
	var details_row := HBoxContainer.new()
	details_row.add_theme_constant_override("separation",10)
	box.add_child(details_row)
	quote_label.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	quote_label.add_theme_font_size_override("font_size",20)
	quote_label.modulate = Color("f4d49a")
	details_row.add_child(quote_label)
	details_row.add_child(change_label)
	cut_button.pressed.connect(cut)
	style_button(cut_button,true)
	box.add_child(cut_button)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",8)
	box.add_child(row)
	add_button(row,"按报价卖出",sell_stone)
	add_button(row,"取走石头",take_stone)
	add_button(row,"留台离开",leave)
	get_viewport().size_changed.connect(fit_panel)
	fit_panel()
	panel.hide()
	call_deferred("set_fonts")
	refresh_sign()

func plate(fill: Color, edge: Color, margin: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = edge
	style.set_border_width_all(1)
	style.set_corner_radius_all(7)
	style.shadow_color = Color("07151470")
	style.shadow_size = 5
	style.shadow_offset = Vector2i(0,3)
	style.content_margin_left = margin
	style.content_margin_right = margin
	style.content_margin_top = margin
	style.content_margin_bottom = margin
	return style


func style_button(button: Button, primary: bool = false) -> void:
	var fill := Color("e7b968") if primary else Color("263d38")
	var ink := Color("192b27") if primary else Color("f8ebd1")
	for state in ["font_color","font_hover_color","font_pressed_color","font_focus_color"]:
		button.add_theme_color_override(state,ink)
	button.add_theme_stylebox_override("normal",plate(fill,Color("ffe0a7") if primary else Color("678377"),8))
	button.add_theme_stylebox_override("hover",plate(fill.lightened(0.12),Color("ffe0a7"),8))
	button.add_theme_stylebox_override("pressed",plate(fill.darkened(0.13),Color("ffe0a7"),8))
	button.add_theme_stylebox_override("disabled",plate(Color("233833"),Color("3b4b44"),8))
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL

func fit_panel() -> void:
	var bounds := get_viewport().get_visible_rect().size
	var size := Vector2(minf(430.0,bounds.x-28.0),minf(474.0,bounds.y-20.0))
	panel.offset_left = -size.x - 20.0
	panel.offset_right = -20.0
	panel.offset_top = -size.y * 0.5
	panel.offset_bottom = size.y * 0.5

func beam(at: Vector3, size: Vector3, tint: Color) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = tint
	mesh.material = mat
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position = at
	add_child(node)
	var shape := BoxShape3D.new()
	shape.size = size
	shift.collider(frame_body, shape, at)

func add_button(row: Control, caption: String, action: Callable) -> void:
	var btn := Button.new()
	btn.text = caption
	style_button(btn)
	btn.pressed.connect(action)
	row.add_child(btn)

func set_fonts() -> void:
	var theme := Theme.new()
	theme.default_font = shift.hud.font
	panel.theme = theme
	station_label.font = shift.hud.font

func _input(e: InputEvent) -> void:
	if not visible or not e is InputEventKey or not e.pressed or e.echo or get_tree().paused:
		return
	if active and e.physical_keycode in [KEY_ESCAPE,KEY_E]:
		get_viewport().set_input_as_handled()
		leave()

func use_station() -> void:
	var manager = shift.get_node_or_null("SaveManager")
	if manager and (manager.chasing() or manager.finished):
		return
	if not unlocked:
		if not shift.state.try_pay(&"cutting_station",cost):
			var lock: String = shift.state.purchase_lock(&"cutting_station")
			shift.hud.say(lock if not lock.is_empty() else "解锁开石台需要 %d 金" % cost)
			return
		unlocked = true
		refresh_sign()
		shift.hud.say("开石台已开启 · 拿着原石再按 E")
		return
	if stone == 0:
		var id: int = shift.state.hand_id()
		if shift.state.kind_of(id) != GEM or not str(shift.state.world.item_details.get(id,{}).get("archive_key", "")).is_empty():
			shift.hud.say("拿着本局采出的原石或半成品再按 E")
			return
		stone = shift.state.drop_hand()
		shift.state.world.on_ground.erase(stone)
		var data: Dictionary = shift.state.world.item_details.get(stone,{})
		data.get_or_add("seed",Finish.material_seed(data,stone))
		data.get_or_add("stage",0)
		data.get_or_add("quote",shift.state.gem_price)
		shift.state.world.item_details[stone] = data
	active = true
	shift.set_capture(false)
	shift.set_process_input(false)
	shift.set_physics_process(false)
	shift.hud.hide()
	scrim.show()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	shift.set_process_unhandled_input(false)
	change_label.text = ""
	panel.show()
	refresh_panel()
	refresh_sign()

func cut() -> void:
	if not active or stone == 0:
		return
	var data: Dictionary = shift.state.world.item_details[stone]
	var stage := int(data.stage)
	if stage >= Finish.CUTS:
		return
	var previous := int(data.quote)
	data.stage = stage+1
	data.quote = Finish.score(data.seed,data.stage,shift.state.gem_price)
	refresh_panel()
	if polished_glow:
		polished_glow.kill()
	var difference := int(data.quote)-previous
	change_label.text = "%+d 金" % difference if difference != 0 else "持平"
	change_label.modulate = Color("92d6b8") if difference >= 0 else Color("eca78f")
	scan.set_shader_parameter("sweep",-0.2)
	polished_glow = create_tween()
	polished_glow.tween_method(func(v: float): scan.set_shader_parameter("sweep",v),-0.2,1.55,0.48 if data.stage==Finish.CUTS else 0.17)

func use_lamp() -> void:
	if not active or stone == 0:
		return
	if not light_installed:
		if not shift.state.try_pay(&"inspection_lamp",light_price):
			return
		light_installed = true
		light_model.show()
	side_illumination = not side_illumination
	refresh_panel()

func refresh_panel() -> void:
	var data: Dictionary = shift.state.world.item_details[stone]
	image.texture = Finish.portrait(data,stone,side_illumination)
	light_button.disabled = not light_installed and (light_price < 0 or shift.state.wallet < light_price or not shift.state.purchase_lock(&"inspection_lamp").is_empty())
	if light_installed:
		light_button.text = "切回常光" if side_illumination else "开启侧光"
	else:
		light_button.text = "装侧光灯 · %d 金" % light_price
	light_button.tooltip_text = "斜照已露切面，比较裂纹边缘与浑浊区。"
	cut_button.disabled = data.stage >= Finish.CUTS
	cut_button.text = "已抛光" if cut_button.disabled else "切下一面"
	phase_label.text = "已切 %d / %d 面" % [data.stage,Finish.CUTS]
	quote_label.text = "当前报价　%d 金" % data.quote

func sell_stone() -> void:
	if not active or stone == 0:
		return
	shift.state.world.on_ground[stone] = true
	if not shift.state.sell(stone):
		shift.state.world.on_ground.erase(stone)
		return
	stone = 0
	leave()
	shift.hud.say("开石成交 · 已计入团队钱包")

func take_stone() -> void:
	if not active or stone == 0:
		return
	var id := stone
	shift.state.world.on_ground[id] = true
	if not shift.state.pickup(id):
		shift.loose_item(id,global_position+Vector3(0.2,0.45,0.82))
	stone = 0
	leave()

func leave() -> void:
	if not active:
		return
	active = false
	side_illumination = false
	if polished_glow:
		polished_glow.kill()
	scan.set_shader_parameter("sweep",-1.0)
	scrim.hide()
	panel.hide()
	shift.set_process_input(true)
	shift.set_physics_process(true)
	shift.set_process_unhandled_input(true)
	shift.hud.show()
	shift.set_capture(true)
	refresh_sign()

var observed_slots := -1

func _process(_delta: float) -> void:
	if not unlocked and observed_slots != shift.state.bag_capacity:
		observed_slots = shift.state.bag_capacity
		refresh_sign()

func refresh_sign() -> void:
	visible = unlocked or stone != 0 or bool(shift.state.feature_config.get_value("feature_unlocks","cutting_station_enabled",true))
	frame_body.collision_layer = 1 if visible else 0
	frame_body.collision_mask = 6 if visible else 0
	if not unlocked:
		var lock: String = shift.state.purchase_lock(&"cutting_station")
		if not lock.is_empty():
			station_label.text = "开石台 · " + lock
			return
	station_label.text = "开石台 · E 接手续切" if stone else ("开石台 · 持原石按 E" if unlocked else "开石台 · E 开启 %d 金" % cost)

func save_module() -> Dictionary:
	return {"unlocked":unlocked,"stone":stone,"light_installed":light_installed}

func load_module(data: Dictionary) -> void:
	leave()
	light_installed = data.get("light_installed",false)
	side_illumination = false
	light_model.visible = light_installed
	unlocked = data.get("unlocked",false)
	stone = data.get("stone",0)
	refresh_sign()

func stored_ids() -> Array[int]:
	var ids: Array[int] = []
	if stone != 0:
		ids.append(stone)
	return ids
