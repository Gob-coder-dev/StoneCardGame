## Légende commune aux règles et à l’aide des dieux. Les valeurs viennent du moteur.
extends RefCounted

const Effects := preload("res://scripts/domain/MonsterEffects.gd")
const Badge := preload("res://scripts/ui/PowerBadge.gd")
const Glossary := preload("res://scripts/data/PowerGlossary.gd")


static func powers(god_id: String) -> Array:
	return DivineCatalog.powers(god_id)


static func title(kind: String) -> String:
	return _format(Glossary.ENTRIES[kind][0])


static func description(kind: String) -> String:
	return _format(Glossary.ENTRIES[kind][1])


static func _format(value: String) -> String:
	return value.format({
		"random_cost": UIFormat.cost(MonsterCostRules.RANDOM_BLADE_COST),
		"shield_cost": UIFormat.cost(MonsterCostRules.SHIELD_COST),
		"long_cost": UIFormat.cost(MonsterCostRules.LONG_BLADE_COST),
		"swarm": Effects.SWARM_BLADES_PER_MEMBER,
	})


static func make_badge(kind: String, tint: Color, count: int, height: float) -> Control:
	var badge := Badge.new()
	badge.kind = kind
	badge.color = tint
	badge.count = count
	badge.custom_minimum_size = Vector2(height * (1.6 if count > 0 else 1.0), height)
	badge.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	return badge
