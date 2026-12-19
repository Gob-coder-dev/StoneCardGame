## Arbitre commun aux coups réels et aux simulations.
## Coordonne la pose, les attaques puis les effets ; chaque règle vit dans son système.
class_name CombatResolver
extends RefCounted
const BattleMonsterModel := preload("res://scripts/engine/BattleMonster.gd")
const Board := preload("res://scripts/engine/combat/CombatBoard.gd")
const Effects := preload("res://scripts/domain/MonsterEffects.gd")
const PlacementEffects := preload("res://scripts/engine/effects/PlacementEffectResolver.gd")
const Attack := preload("res://scripts/engine/combat/AttackResolver.gd")
const PostAttackEffects := preload("res://scripts/engine/effects/PostAttackEffectResolver.gd")
const Swarm := preload("res://scripts/engine/effects/SwarmSystem.gd")
const Weakness := preload("res://scripts/engine/effects/WeaknessSystem.gd")

static func apply_move(state: GameState, row: int, col: int, monster_id: String, player: int) -> Dictionary:
	var placed := place_monster(state, row, col, monster_id, player)
	if not placed.get("success", false):
		return placed
	var result := finish_move(state, row, col, player)
	result["placement"] = placed
	return result

static func place_monster(state: GameState, row: int, col: int, monster_id: String, player: int) -> Dictionary:
	if not PlacementRules.is_valid(state, row, col, monster_id, player):
		return {"success": false, "reason": "invalid_placement"}
	var swarm_before := Swarm.snapshot(state)
	var definition := MonsterLoader.get_monster(monster_id)
	var battle_monster: BattleMonsterModel = BattleMonsterModel.new()
	battle_monster.configure(monster_id, definition, state.take_instance_id())
	var placement_effects := PlacementEffects.resolve(state, battle_monster, definition)
	var index := state.index_of(row, col)
	state.board[index]["monster_id"] = monster_id
	state.board[index]["owner"] = player
	state.board[index]["placed_by"] = player
	state.board[index]["monster"] = battle_monster
	state.empty_playable_cells -= 1
	state.hand_of(player).erase(monster_id)
	if definition.get("effects", []).has(Effects.ANTI_POWER):
		PlacementEffects.neutralize_neighbors(state, row, col, player)
	var pre_attack_effects := Weakness.update_miasma(state, row, col, true)
	Swarm.recalculate(state)
	var swarm_events := Swarm.transitions(
		swarm_before, Swarm.snapshot(state), row, col)
	return {
		"success": true,
		"row": row,
		"col": col,
		"monster_id": monster_id,
		"owner": player,
		"placement_effects": placement_effects,
		"pre_attack_effects": pre_attack_effects,
		"swarm_events": swarm_events
	}

static func finish_move(state: GameState, row: int, col: int, player: int, attack_plan: Dictionary = {}) -> Dictionary:
	var source := Board.monster_at(state.get_cell(row, col))
	if source == null:
		return {"success": false, "reason": "missing_source", "captures": [], "effects": [], "swarm_events": []}
	var swarm_before := Swarm.snapshot(state)
	# place_monster() vient de recalculer l'Essaim : le plan lit déjà ses bonus.
	if attack_plan.is_empty():
		attack_plan = Attack.resolve(state, row, col, player, source)
	var captures: Array = attack_plan["captures"]
	for capture in captures:
		var captured := state.get_cell(capture["row"], capture["col"])
		captured["owner"] = player
		Board.monster_at(captured).miasma_targets = 0
	var effects := PostAttackEffects.resolve(state, source, row, col, attack_plan)
	Swarm.recalculate(state)
	return {"success": true, "captures": captures, "attacks": attack_plan["attacks"],
		"effects": effects, "swarm_events": Swarm.transitions(swarm_before, Swarm.snapshot(state), row, col)}

## Façade stable pour les requêtes des IA et du coordinateur d'écran.
static func resolve_attacks(state: GameState, row: int, col: int, player: int, source: BattleMonsterModel) -> Dictionary:
	return Attack.resolve(state, row, col, player, source)

static func find_captures(state: GameState, row: int, col: int, player: int, source: BattleMonsterModel) -> Array:
	return Attack.resolve(state, row, col, player, source)["captures"]

static func recalculate_swarm(state: GameState) -> void:
	Swarm.recalculate(state)

static func swarm_links(state: GameState) -> Array:
	return Swarm.links(state)
