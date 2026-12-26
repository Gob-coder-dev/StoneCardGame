## QuestRules.gd
## Règles pures d'une quête : paliers cumulatifs, prochain palier et récompense.
## Aucun accès au profil, au catalogue de contenu ni à une scène.
class_name QuestRules
extends RefCounted


static func tiers(definition: Dictionary) -> Array:
	var raw: Variant = definition.get("tiers", [])
	return raw if raw is Array else []


static func threshold(definition: Dictionary, tier: int) -> int:
	var values := tiers(definition)
	if tier < 0 or tier >= values.size() or not values[tier] is Dictionary:
		return 0
	var value: Dictionary = values[tier]
	return maxi(0, int(value.get("threshold", 0)))


static func family_target(definition: Dictionary, family: String) -> int:
	return int(definition.get("family_goals", {}).get(family, threshold(definition, 0)))


static func reward(definition: Dictionary, tier: int) -> Dictionary:
	var values := tiers(definition)
	if tier < 0 or tier >= values.size() or not values[tier] is Dictionary:
		return {"souls": {}, "cards": []}
	var value: Dictionary = values[tier]
	return {"souls": value.get("souls_by_family", {}), "cards": value.get("cards", [])}


## Nombre de paliers atteints mais pas encore réclamés, dans l'ordre croissant.
## Un compteur qui dépasse plusieurs seuils laisse donc plusieurs récoltes.
static func claimable_count(definition: Dictionary, claimed: int, value: int) -> int:
	var values := tiers(definition)
	var count := 0
	var index := maxi(0, claimed)
	while index < values.size():
		if value < threshold(definition, index):
			break
		count += 1
		index += 1
	return count


static func next_tier(definition: Dictionary, claimed: int) -> int:
	return claimed if claimed >= 0 and claimed < tiers(definition).size() else -1
