## Budget d'une définition de carte, indépendant du chargement et de l'interface.
class_name MonsterCostRules
extends RefCounted

const MonsterEffects := preload("res://scripts/domain/MonsterEffects.gd")
const NORMAL_BLADE_COST := 1.0
const RANDOM_BLADE_COST := 0.75
const SHIELD_COST := 0.75
## Un pouvoir de famille vaut un point fixe. Chez Kharun, les boucliers
## sont facturés uniquement à l'unité.
## Le pile ou face coûte uniquement les symboles portés par la carte.
const FAMILY_POWER_COST := 1.0
const ANTI_POWER_COST := 4.0
## Les lames longues valent une lame normale. Horizon conserve le supplément fixe.
const LONG_BLADE_COST := 1.0

## Le système ne produit que des quarts de point. Les comparaisons de budget
## passent par cet entier : deux coûts égaux restent exactement égaux, sans
## jamais comparer deux flottants.
const COST_SCALE: int = 4


static func cost_quarters(monster: Dictionary) -> int:
	return int(roundf(cost(monster) * float(COST_SCALE)))


static func cost(monster: Dictionary) -> float:
	if monster.is_empty():
		return 0.0
	var b: Dictionary = monster["blades"]
	var total := float(int(b.get("top", 0)) + int(b.get("bottom", 0)) + int(b.get("left", 0)) + int(b.get("right", 0))) * NORMAL_BLADE_COST
	total += float(monster.get("random_blades", 0)) * RANDOM_BLADE_COST
	for value in monster.get("shields", {}).values():
		total += float(value) * SHIELD_COST
	for value in monster.get("long_blades", {}).values():
		total += float(value) * LONG_BLADE_COST
	if monster.get("effects", []).has(MonsterEffects.ANTI_POWER):
		total += ANTI_POWER_COST
	elif _has_family_power(monster):
		total += FAMILY_POWER_COST
	return maxf(0.0, total)


## Les symboles spéciaux et les effets sont les seuls pouvoirs facturés.
## Une carte neutre ou une carte de famille composée uniquement de lames
## normales ne paie aucun supplément arbitraire.
static func _has_family_power(monster: Dictionary) -> bool:
	if int(monster.get("random_blades", 0)) > 0:
		return true
	var effects: Array = monster.get("effects", [])
	if not effects.is_empty():
		return true
	for field in ["shields", "long_blades"]:
		if field == "shields" and monster.get("god_id", "") == "kharun":
			continue
		for value in monster.get(field, {}).values():
			if int(value) > 0:
				return true
	return false
