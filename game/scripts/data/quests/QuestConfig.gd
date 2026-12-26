## QuestConfig.gd
## Catalogue des quêtes. Ajouter une mission ne demande aucune ligne de code :
## une entrée dans data/quests/quests.json suffit, et sa cohérence est vérifiée
## au chargement avec les jalons et les sources d’acquisition.
class_name QuestConfig
extends RefCounted

const PATH := "res://data/quests/quests.json"
const MetricsModel := preload("res://scripts/application/quests/QuestMetrics.gd")
const GateConfigModel := preload("res://scripts/data/progression/ContentGateConfig.gd")

static var _cache: Dictionary = {}
static var _by_id: Dictionary[String, Dictionary] = {}


static func get_config() -> Dictionary:
	return _data().duplicate(true)


static func _data() -> Dictionary:
	if _cache.is_empty():
		_cache = _read()
	return _cache


static func clear_cache_for_tests() -> void:
	_cache.clear()
	_by_id.clear()


static func dailies() -> Array:
	var raw: Variant = _data().get("daily", [])
	return (raw as Array).duplicate(true) if raw is Array else []


static func uniques() -> Array:
	var raw: Variant = _data().get("unique", [])
	return (raw as Array).duplicate(true) if raw is Array else []


static func daily_count() -> int:
	return maxi(1, int(_data().get("daily_count", 3)))


static func is_exclusive_lineage(lineage: String) -> bool:
	return exclusive_quest(lineage) != ""


static func exclusive_quest(lineage: String) -> String:
	for quest in _data().get("unique", []):
		for tier in quest.get("tiers", []):
			for card in tier.get("cards", []):
				if card.get("lineage_id", "") == lineage:
					return str(quest.get("title", ""))
	return ""


static func definition(quest_id: String) -> Dictionary:
	if _by_id.is_empty():
		_index_definitions()
	return _by_id.get(quest_id, {}).duplicate(true)


static func _index_definitions() -> void:
	for kind in ["daily", "unique"]:
		var entries: Variant = _data().get(kind, [])
		if entries is Array:
			for quest in entries:
				if quest is Dictionary:
					var quest_id := str(quest.get("id", ""))
					if not _by_id.has(quest_id):
						_by_id[quest_id] = quest


static func problems(config: Dictionary = {}) -> Array[String]:
	var value := get_config() if config.is_empty() else expand_groups(config)
	var result: Array[String] = []
	var daily_entries: Variant = value.get("daily", [])
	var unique_entries: Variant = value.get("unique", [])
	if not daily_entries is Array or not unique_entries is Array:
		return ["Le catalogue des quêtes est invalide."]
	if int(value.get("daily_count", 0)) < 1:
		result.append("Le nombre de quêtes quotidiennes doit être positif.")
	var seen := {}
	var gate_ids := {}
	var exclusive_cards := {}
	for gate in GateConfigModel.get_config().get("gates", []):
		if gate is Dictionary:
			gate_ids[str(gate.get("id", ""))] = true
	for kind in ["daily", "unique"]:
		var entries: Array = value.get(kind, [])
		for raw in entries:
			if not raw is Dictionary:
				result.append("Une quête '%s' n'est pas un objet." % kind)
				continue
			var quest: Dictionary = raw
			var quest_id := str(quest.get("id", ""))
			if quest_id == "":
				result.append("Une quête '%s' n'a pas d'identifiant." % kind)
				continue
			if seen.has(quest_id):
				result.append("Identifiant de quête en double : %s." % quest_id)
			seen[quest_id] = true
			var metric := str(quest.get("metric", ""))
			var group := str(quest.get("god_group", DivineCatalog.ALL))
			if quest.has("god_group") and (metric not in ["gods_unlocked", "family_sets"] \
					or DivineCatalog.ids(group).is_empty()):
				result.append("Groupe de dieux invalide pour '%s'." % quest_id)
			var required_gate := str(quest.get("required_gate", ""))
			if required_gate != "" and not gate_ids.has(required_gate):
				result.append("Jalon inconnu pour '%s' : %s." % [quest_id, required_gate])
			var progress_policy := str(quest.get("progress_policy", "lifetime"))
			if not ["lifetime", "since_gate"].has(progress_policy):
				result.append("Politique de progression inconnue pour '%s'." % quest_id)
			if not MetricsModel.is_known(metric):
				result.append("Métrique inconnue pour '%s' : %s." % [quest_id, metric])
			elif kind == "daily" and not MetricsModel.EVENT_METRICS.has(metric):
				result.append("Une quotidienne ne peut pas lire une métrique dérivée : %s." % quest_id)
			if str(quest.get("title", "")) == "":
				result.append("Titre manquant pour '%s'." % quest_id)
			var tiers: Variant = quest.get("tiers", [])
			if not tiers is Array or tiers.is_empty():
				result.append("Paliers manquants pour '%s'." % quest_id)
				continue
			if metric in ["family_sets", "special_modes"] and tiers.size() != 1:
				result.append("Un seul palier attendu pour '%s'." % quest_id)
			var previous := 0
			for raw_tier in tiers:
				if not raw_tier is Dictionary:
					result.append("Palier invalide pour '%s'." % quest_id)
					continue
				var tier: Dictionary = raw_tier
				if tier.has("souls_per_god"):
					result.append("Récompense par dieu ambiguë ou non prise en charge pour '%s'." % quest_id)
				var threshold := int(tier.get("threshold", 0))
				if threshold <= previous:
					result.append("Paliers non croissants pour '%s'." % quest_id)
				previous = threshold
				if metric == "special_modes" and threshold != MetricsModel.SPECIAL_MODES.size():
					result.append("Nombre de modes incohérent pour '%s'." % quest_id)
				var raw_cards: Variant = tier.get("cards", [])
				var reward_cards: Array = raw_cards if raw_cards is Array else []
				if raw_cards != null and not raw_cards is Array:
					result.append("Récompenses de cartes invalides pour '%s'." % quest_id)
				for raw_card in reward_cards:
					if not raw_card is Dictionary:
						result.append("Récompense de carte invalide pour '%s'." % quest_id)
						continue
					var card: Dictionary = raw_card
					var lineage_id := str(card.get("lineage_id", ""))
					if lineage_id == "" or MonsterLoader.variant_id(lineage_id, 1) == "":
						result.append("Lignée inconnue pour '%s' : %s." % [quest_id, lineage_id])
					elif kind != "unique" or exclusive_cards.has(lineage_id):
						result.append("Attribution exclusive invalide pour '%s'." % lineage_id)
					else:
						exclusive_cards[lineage_id] = true
						var monster_id := MonsterLoader.variant_id(lineage_id, 1)
						var rarity := MonsterLoader.monster_rarity(monster_id)
						var power := MonsterLoader.monster_power_tier(monster_id)
						if (rarity == "legendary" or power == 4) and required_gate != "legendary_cards":
							result.append("Jalon légendaire requis pour '%s'." % quest_id)
						elif (rarity == "epic" or power == 3) and required_gate == "":
							result.append("Jalon épique requis pour '%s'." % quest_id)
				var souls: Variant = tier.get("souls_by_family", {})
				if not souls is Dictionary:
					result.append("Récompense d’âmes invalide pour '%s'." % quest_id)
				else:
					if metric == "family_sets" and (souls.has("neutral") or not reward_cards.is_empty() \
							or not _matches_group(souls, group)):
						result.append("Un lot d’âmes par dieu attendu pour '%s'." % quest_id)
					for family in souls:
						if not PlayerInventory.family_ids().has(family) or int(souls[family]) <= 0:
							result.append("Solde de récompense invalide pour '%s'." % quest_id)
					if souls.is_empty() and reward_cards.is_empty():
						result.append("Palier sans récompense pour '%s'." % quest_id)
	return result


static func _read() -> Dictionary:
	var file := FileAccess.open(PATH, FileAccess.READ)
	if file == null:
		push_error("QuestConfig: impossible d'ouvrir %s." % PATH)
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if not parsed is Dictionary:
		push_error("QuestConfig: JSON invalide.")
		return {}
	return expand_groups(parsed)


static func _matches_group(souls: Dictionary, group: String) -> bool:
	var ids := DivineCatalog.ids(group)
	return souls.size() == ids.size() and souls.has_all(ids)


## Résolution avant indexation : l'affichage, les reçus et la validation lisent
## exactement les mêmes paliers. Les quêtes à récompenses explicites restent valides.
static func expand_groups(source: Dictionary) -> Dictionary:
	var config := source.duplicate(true)
	var quests: Variant = config.get("unique")
	if not quests is Array:
		return config
	for quest in quests:
		if not quest is Dictionary or not quest.get("tiers") is Array \
				or quest.get("metric") not in ["gods_unlocked", "family_sets"]:
			continue
		var ids := DivineCatalog.ids(str(quest.get("god_group", DivineCatalog.ALL)))
		for tier in quest["tiers"]:
			if not tier is Dictionary:
				continue
			var target := str(tier.get("threshold", ""))
			if quest["metric"] == "gods_unlocked" and target == "group_size":
				tier["threshold"] = ids.size()
			if quest["metric"] == "family_sets" and target == "family_size":
				var goals := _family_sizes(ids)
				quest["family_goals"] = goals
				# Le minimum sert aussi à rejeter un groupe contenant une famille vide.
				tier["threshold"] = 0 if goals.is_empty() else goals.values().min()
			if tier.has("souls_per_god") and not tier.has("souls_by_family"):
				var souls := {}
				for id in ids:
					souls[id] = tier["souls_per_god"]
				tier["souls_by_family"] = souls
				tier.erase("souls_per_god")
	return config


static func _family_sizes(ids: Array) -> Dictionary:
	var sizes := {}
	for id in ids:
		sizes[id] = 0
	for lineage in MonsterLoader.lineage_ids():
		var id := PlayerInventory.affinity_of(lineage)
		if sizes.has(id):
			sizes[id] += 1
	return sizes
