## EconomyConfig.gd
## Charge et valide la configuration économique. Le gameplay ne dépend jamais
## de valeurs écrites dans une scène ou un contrôleur UI.
class_name EconomyConfig
extends RefCounted

const PATH := "res://data/economy/economy_config.json"
static var _cache: Dictionary = {}


static func get_config() -> Dictionary:
	if _cache.is_empty():
		_cache = _read()
	return _cache.duplicate(true)


static func clear_cache_for_tests() -> void:
	_cache.clear()


static func problems(config: Dictionary = {}) -> Array[String]:
	var value := get_config() if config.is_empty() else config
	var result: Array[String] = []
	if int(value.get("section_price", 0)) <= 0:
		result.append("Prix de section invalide.")
	var repeat := float(value.get("repeat_reward_multiplier", -1.0))
	if repeat <= 0.0 or repeat >= 1.0:
		result.append("Le multiplicateur de revanche doit être compris entre 0 et 1.")
	for rarity in CardPowerTierRules.RARITIES:
		if rarity == "secret":
			continue
		if int(value.get("creation_prices", {}).get(rarity, 0)) <= 0:
			result.append("Prix de création invalide pour '%s'." % rarity)
	var previous := 0
	for tier in range(1, CardPowerTierRules.MAX_TIER + 1):
		var price := int(value.get("upgrade_prices", {}).get(str(tier), 0))
		if price <= previous:
			result.append("Le prix d’évolution doit augmenter au palier %d." % tier)
		previous = price
	var deck: Variant = value.get("starter", {}).get("deck", [])
	if not deck is Array or deck.size() != 5:
		result.append("Le deck de départ doit contenir cinq cartes.")
	else:
		for id in deck:
			if not MonsterLoader.has_monster(str(id)) or MonsterLoader.monster_affinity(str(id)) != "neutral" \
					or MonsterLoader.monster_rarity(str(id)) != "common" or MonsterLoader.monster_level(str(id)) != 1:
				result.append("La carte de départ '%s' doit être une commune neutre N1." % id)
	return result


static func _read() -> Dictionary:
	var file := FileAccess.open(PATH, FileAccess.READ)
	if file == null:
		push_error("EconomyConfig: impossible d'ouvrir %s." % PATH)
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if not parsed is Dictionary:
		push_error("EconomyConfig: JSON invalide.")
		return {}
	return parsed
