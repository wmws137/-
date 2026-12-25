extends RefCounted

const MENU := "res://first_shift/main_menu.tscn"
const GAME := "res://first_shift/first_shift.tscn"
const LAN := "res://first_shift/lan_shift.tscn"
const DATA := "user://first_shift_worlds"
static var requested_slot := 0
static var message := ""
static var sensitivity := 1.0
static var settings_read := false
static var settings_file := "user://mining_options.cfg"
static var world_directory := DATA

static func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(settings_file) == OK:
		var value = cfg.get_value("input", "look_speed", 1.0)
		if typeof(value) in [TYPE_FLOAT, TYPE_INT] and is_finite(float(value)):
			sensitivity = clampf(float(value), 0.25, 2.5)
	settings_read = true

static func save_settings(value: float) -> Error:
	var cfg := ConfigFile.new()
	cfg.set_value("input", "look_speed", value)
	var err := cfg.save(settings_file)
	if err == OK:
		sensitivity = value
	return err

static func look_speed() -> float:
	if not settings_read:
		load_settings()
	return 0.002 * sensitivity