## Compléments du catalogue hors combat. Séparés de gods.json pour conserver
## l'identité LAN quand seuls un emblème ou une liste de défis changent.
class_name DivineCatalog
extends RefCounted

const PATH := "res://data/divine_catalog.json"
const Glossary := preload("res://scripts/data/PowerGlossary.gd")
const ORIGINAL := "original"
const CAMPAIGN := "campaign"
const PANTHEON := "pantheon"
const ALL := "all"
const GROUPS := [ORIGINAL, CAMPAIGN, PANTHEON]

static var _catalog: Dictionary = {}


static func _data() -> Dictionary:
	if _catalog.is_empty():
		var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		var errors := problems(raw, MonsterLoader.get_all_gods())
		if errors.is_empty():
			_catalog = raw
		else:
			for message in errors:
				push_error("DivineCatalog: " + message)
			_catalog = {ORIGINAL: [], CAMPAIGN: [], PANTHEON: [], "families": {}}
	return _catalog


static func ids(group: String) -> Array:
	if group == ALL:
		return MonsterLoader.get_all_gods().map(func(god: Dictionary): return god["id"])
	if group not in GROUPS:
		return []
	return _data()[group].duplicate()


static func gods(group: String) -> Array:
	if group == ALL:
		return MonsterLoader.get_all_gods()
	return ids(group).map(MonsterLoader.get_god)


static func powers(god_id: String) -> Array:
	return _data()["families"].get(god_id, {}).get("powers", []).duplicate()


static func soul_icon(family: String) -> String:
	return _data()["families"].get(family, {}).get("soul_icon", "")


## Les groupes sont des listes ordonnées et explicites. Une extension n'allonge
## ni le marathon ni les objectifs de médailles lors de son installation.
static func problems(raw: Variant, definitions: Array) -> Array[String]:
	var errors: Array[String] = []
	if not raw is Dictionary or not raw.get("families") is Dictionary:
		return ["Catalogue de familles absent ou illisible."]
	var families: Dictionary = raw["families"]
	var known := {}
	for god in definitions:
		if not god is Dictionary or not god.get("id") is String:
			errors.append("Définition de dieu invalide.")
			continue
		var id := str(god.get("id", ""))
		if id in ["", "neutral", "*", "godless"] or known.has(id):
			errors.append("Identifiant de dieu réservé ou répété : %s." % id)
		known[id] = true
		if not families.has(id):
			errors.append("Famille manquante pour %s." % id)
		if not ResourceLoader.exists(str(god.get("asset", "")), "Texture2D"):
			errors.append("Portrait absent pour %s." % id)
	for id in families:
		var family: Variant = families[id]
		if not known.has(id) or not family is Dictionary:
			errors.append("Famille inconnue ou invalide : %s." % id)
			continue
		if not ResourceLoader.exists(str(family.get("soul_icon", "")), "Texture2D"):
			errors.append("Emblème absent pour %s." % id)
		_check_list(family.get("powers"), Glossary.ENTRIES, "pouvoirs de %s" % id, errors)
	for group in GROUPS:
		_check_list(raw.get(group), known, group, errors)
	if raw.get(ORIGINAL) is Array and raw.get(CAMPAIGN) is Array:
		if raw[ORIGINAL].size() != DeckRules.DECK_SIZE - 2:
			errors.append("Marathon : réserver deux places neutres dans le deck de Stone.")
		for id in raw[ORIGINAL]:
			if id not in raw[CAMPAIGN]:
				errors.append("Dieu du marathon absent de la campagne : %s." % id)
	return errors


static func _check_list(values: Variant, allowed: Dictionary, label: String, errors: Array[String]) -> void:
	if not values is Array:
		errors.append("Liste attendue pour %s." % label)
		return
	var seen := {}
	for id in values:
		if not id is String or not allowed.has(id) or seen.has(id):
			errors.append("%s : entrée inconnue ou répétée (%s)." % [label, id])
		else:
			seen[id] = true
