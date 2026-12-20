## Point d'entrée des pouvoirs du monstre à la pose.
## Ajouter un pouvoir de pose ici sans allonger CombatResolver.place_monster().
extends RefCounted
const Board := preload("res://scripts/engine/combat/CombatBoard.gd")
const RandomBlades := preload("res://scripts/engine/effects/RandomBladeEffect.gd")
const CoinFlip := preload("res://scripts/engine/effects/CoinFlipEffect.gd")

static func resolve(state: GameState, monster: BattleMonster, definition: Dictionary) -> Array:
	var events: Array = []
	events.append_array(RandomBlades.resolve(state, monster, definition))
	events.append_array(CoinFlip.resolve(state, monster, definition))
	return events


## Seul le camp actuel compte, avant les captures de cette attaque.
static func neutralize_neighbors(state: GameState, row: int, col: int, player: int) -> void:
	for pos in state.adjacent_positions(row, col):
		var cell := state.get_cell(pos["row"], pos["col"])
		if Board.is_enemy(cell, player):
			Board.monster_at(cell).neutralize()
