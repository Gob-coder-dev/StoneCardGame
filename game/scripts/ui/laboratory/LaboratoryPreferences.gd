## Préférences locales du labo, indépendantes du profil et de la campagne.
extends RefCounted

const PATH := "user://laboratory_view.cfg"
const REQUIRED_REVEALS := 2


static func family() -> String:
	return str(_read().get_value("laboratory", "family", "neutral"))


static func set_family(value: String) -> void:
	var config := _read()
	config.set_value("laboratory", "family", value)
	config.save(PATH)


static func can_skip() -> bool:
	return int(_read().get_value("laboratory", "complete_reveals", 0)) >= REQUIRED_REVEALS


static func record_full_reveal() -> void:
	var config := _read()
	var count := int(config.get_value("laboratory", "complete_reveals", 0))
	if count < REQUIRED_REVEALS:
		config.set_value("laboratory", "complete_reveals", maxi(0, count) + 1)
		config.save(PATH)


static func _read() -> ConfigFile:
	var config := ConfigFile.new()
	config.load(PATH)
	return config
