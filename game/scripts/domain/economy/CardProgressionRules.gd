## Détermine le prix et les conditions de la prochaine forme d’une lignée.
class_name CardProgressionRules
extends RefCounted


static func next_form(lineage: String, level: int, config: Dictionary) -> Dictionary:
	if lineage == MonsterLoader.SECRET_LINEAGE:
		return {}
	var monster := MonsterLoader.variant_id(lineage, level + 1)
	if monster == "":
		return {}
	var rarity := MonsterLoader.monster_rarity(monster)
	var tier := MonsterLoader.monster_power_tier(monster)
	var price := int(config.get("creation_prices", {}).get(rarity, 0)) if level == 0 \
		else int(config.get("upgrade_prices", {}).get(str(tier), 0))
	return {"monster_id": monster, "level": level + 1, "rarity": rarity,
		"tier": tier, "price": price, "family": MonsterLoader.monster_affinity(monster)}
