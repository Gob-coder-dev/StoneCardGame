## Déclin : Miasmes déclenchés une fois à la pose.
## PostAttackEffectResolver fixe l'ordre ; ce système calcule les malus.
extends RefCounted
const Board := preload("res://scripts/engine/combat/CombatBoard.gd")
const Effects := preload("res://scripts/domain/MonsterEffects.gd")

## La carte qui vient d'être posée affecte les ennemis avant son attaque.
## Chaque source conserve les cibles adverses présentes lors de sa pose.
## Retourne un événement WEAKEN par monstre plus affaibli et WEAKNESS_EXPIRED
## par monstre soulagé. La source d'un WEAKEN est de préférence le monstre posé.
static func update_miasma(state: GameState, source_row: int, source_col: int,
		skip_new_monster: bool = false) -> Array:
	var events: Array = []
	# Les IA simulent des milliers de coups : sans Miasme actif ni malus à
	# retirer, on s'arrête après un seul passage sur le plateau.
	var active := PackedByteArray()
	active.resize(state.board.size())
	var needs_update := false
	var source_index := state.index_of(source_row, source_col)
	for index in range(state.board.size()):
		var cell: Dictionary = state.board[index]
		var monster := Board.monster_at(cell)
		if monster == null:
			continue
		for kind in Effects.DECLINE.size():
			if Board.has_active_power(state, cell, Effects.DECLINE[kind]):
				active[index] = kind + 1
				break
		needs_update = needs_update or active[index] != 0 or monster.miasma_weakness > 0
	if not needs_update:
		return events
	if skip_new_monster and active[source_index] != 0:
		_mark_targets_at_cast(state, source_index, source_row, source_col, active[source_index])
	for index in range(state.board.size()):
		var cell: Dictionary = state.board[index]
		var monster := Board.monster_at(cell)
		if monster == null or (skip_new_monster and index == source_index):
			continue
		var row := floori(float(index) / state.board_size)
		var col := index % state.board_size
		var aura := 0
		var aura_source := -1
		if int(cell["owner"]) != GameState.PLAYER_NONE:
			for neighbor_index in active.size():
				if active[neighbor_index] == 0 or neighbor_index == index:
					continue
				var source: Dictionary = state.board[neighbor_index]
				var caster := Board.monster_at(source)
				var target_bit := 1 << index
				if source["owner"] == cell["owner"]:
					caster.miasma_targets &= ~target_bit
					continue
				if not (caster.miasma_targets & target_bit):
					continue
				aura += 1
				if aura_source < 0 or neighbor_index == source_index:
					aura_source = neighbor_index
		if aura == monster.miasma_weakness:
			continue
		var weakness_before := monster.weakness()
		var increased := aura > monster.miasma_weakness
		monster.miasma_weakness = aura
		if increased:
			events.append(CombatEvents.weakness(CombatEvents.WEAKEN, row, col,
				weakness_before, monster.weakness(),
				floori(float(aura_source) / state.board_size), aura_source % state.board_size,
				["adjacent", "row", "column"][active[aura_source] - 1]))
		else:
			events.append(CombatEvents.weakness(CombatEvents.WEAKNESS_EXPIRED, row, col,
				weakness_before, monster.weakness(), -1, -1, "adjacent"))
	return events


static func _mark_targets_at_cast(state: GameState, origin: int, row: int, col: int, kind: int) -> void:
	var source: Dictionary = state.board[origin]
	var caster := Board.monster_at(source)
	for index in state.board.size():
		if Board.is_enemy(state.board[index], int(source["owner"])) and _reaches(kind,
				floori(float(index) / state.board_size) - row, index % state.board_size - col):
			caster.miasma_targets |= 1 << index


## Géométrie des Miasmes sur un plateau de taille quelconque.
static func _reaches(kind: int, row_delta: int, col_delta: int) -> bool:
	match kind:
		1: return absi(row_delta) + absi(col_delta) == 1
		2: return row_delta == 0
		3: return col_delta == 0
		_: return false
