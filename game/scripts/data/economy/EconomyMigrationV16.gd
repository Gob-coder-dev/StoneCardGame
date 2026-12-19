## Rattrapage des gains fixes à la lecture des profils antérieurs à la v16.
## Barèmes figés pour que les équilibrages suivants ne modifient pas ce calcul.
## Le format du profil sauvegarde ensemble le nouveau numéro, les soldes et les reçus.
extends RefCounted

const Json := preload("res://scripts/data/JsonFile.gd")
const Integer := preload("res://scripts/domain/IntegerValue.gd")
const CREDITS := "res://data/economy/v16_campaign_credits.json"
const FAMILIES := ["veskar", "nerava", "kharun", "ilyr", "sylkha", "enigma"]
const MOVED_CARDS := ["fever_peak", "trophy_wall", "series_of_masks"]


static func apply(inventory: PlayerInventory, quests: Dictionary) -> void:
	var credits: Dictionary = Json.read(CREDITS)
	# Les reçus des combats aléatoires ne conservent pas le dieu tiré.
	for family in credits:
		for node in credits[family]:
			if inventory.has_transaction("campaign:6:%s:first" % node):
				inventory.credit({family: credits[family][node]})
	if inventory.has_transaction("campaign:6:final_01:first"):
		inventory.credit(_all_gods(84))
		inventory.credit({"neutral": 80})

	var claimed: Dictionary = quests.get("claimed", {}) if quests.get("claimed") is Dictionary else {}
	for family in FAMILIES:
		var old: String = "aleator_set" if family == "veskar" else "family_" + family
		if _paid(inventory, claimed, old) > 0:
			_mark(inventory, claimed, "family_sets:" + family, 1)
			inventory.credit({family: 48})
	var modes_done := true
	for mode in ["mode_random", "mode_mirror", "mode_draft"]:
		modes_done = modes_done and _paid(inventory, claimed, mode) > 0
	if modes_done:
		_mark(inventory, claimed, "special_modes", 1)
		inventory.credit(_all_gods(80))

	# Crédite seulement le supplément de chaque devise, sans reprendre les
	# anciennes âmes neutres. Les cartes déplacées passent du palier 1 au 2.
	var supplements := {
		"tutorial_done": [{"neutral": 76}], "perfect_round": [{"neutral": 20}],
		"pvp_matches": [{"neutral": 16}], "gods_unlocked": [_all_gods(60)],
		"campaign_nodes": [_all_gods(60), _all_gods(100), _all_gods(120)],
		"n2_cards": [{"neutral": 40}, {"veskar": 150, "sylkha": 150}],
		"n4_cards": [{"nerava": 100, "kharun": 100}, {"ilyr": 100, "enigma": 100}],
		"rituals_high_diff": [{"veskar": 100, "sylkha": 100}],
		"bestiary_cards": [{}, {"ilyr": 50, "enigma": 50}],
		"feast_of_souls": [{}, _all_gods(80)],
		"fever_peak": [{"nerava": 100}, {}],
		"trophy_wall": [{"veskar": 100, "sylkha": 100}, {}],
		"series_of_masks": [{"neutral": 150}, {}],
	}
	for id in supplements:
		var paid := _paid(inventory, claimed, id)
		if paid == 0:
			continue
		var count := 2 if id in MOVED_CARDS else mini(paid, supplements[id].size())
		for index in count:
			inventory.credit(supplements[id][index])
		_mark(inventory, claimed, id, count)
	if not claimed.is_empty():
		quests["claimed"] = claimed


static func _all_gods(amount: int) -> Dictionary:
	var result := {}
	for family in FAMILIES:
		result[family] = amount
	return result


static func _paid(inventory: PlayerInventory, claimed: Dictionary, id: String) -> int:
	var count := Integer.read(claimed.get(id))
	while count < 4 and inventory.has_transaction("quest:%s:%d" % [id, count]):
		count += 1
	return count


static func _mark(inventory: PlayerInventory, claimed: Dictionary, id: String, count: int) -> void:
	claimed[id] = count
	for index in count:
		inventory.mark_transaction("quest:%s:%d" % [id, index])
