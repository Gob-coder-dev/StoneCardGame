## Ordre unique des effets post-attaque, partagé par la partie et les IA.
## attack_plan est le plan d'AttackResolver : captures et attaques ratées.
extends RefCounted
const Weakness := preload("res://scripts/engine/effects/WeaknessSystem.gd")
const Theft := preload("res://scripts/engine/effects/ShieldTheftSystem.gd")
const Effects := preload("res://scripts/domain/MonsterEffects.gd")

static func resolve(state: GameState, source: BattleMonster, row: int, col: int, attack_plan: Dictionary) -> Array:
	var events: Array = []
	# Une source capturée perd son Miasme. Ses cibles gardent les autres malus.
	events.append_array(Weakness.update_miasma(state, row, col))
	if not source.neutralized and MonsterLoader.has_effect(source.monster_id, Effects.SHIELD_THEFT):
		var origins: Array = attack_plan["captures"] + attack_plan.get("pillage_ties", [])
		events.append_array(Theft.resolve(state, source, row, col, origins))
	return events
