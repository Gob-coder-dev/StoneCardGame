## Point d'entrée des pouvoirs propres à la nouvelle monstre, avant sa pose.
## Ajouter un pouvoir de pose ici sans allonger CombatResolver.place_monster().
extends RefCounted
const RandomBlades := preload("res://scripts/engine/effects/RandomBladeEffect.gd")
const CoinFlip := preload("res://scripts/engine/effects/CoinFlipEffect.gd")

static func resolve(state: GameState, monster: BattleMonster, definition: Dictionary) -> Array:
	var events: Array = []
	events.append_array(RandomBlades.resolve(state, monster, definition))
	events.append_array(CoinFlip.resolve(state, monster, definition))
	return events


## Seules les cartes présentes à cet instant sont touchées. Retirer les cibles
## des sources existantes soigne sans donner d'immunité aux prochains Miasmes.
static func neutralize_neighbors(state: GameState, row: int, col: int, player: int) -> void:
	var purified := 0
	for pos in state.adjacent_positions(row, col):
		var index := state.index_of(pos["row"], pos["col"])
		var cell: Dictionary = state.board[index]
		var target := cell.get("monster") as BattleMonster
		if target == null:
			continue
		target.neutralize()
		if cell["owner"] == player:
			purified |= 1 << index
	if purified != 0:
		for cell in state.board:
			var caster := cell.get("monster") as BattleMonster
			if caster != null:
				caster.miasma_targets &= ~purified
