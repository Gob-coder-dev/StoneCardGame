## Aura continue : groupes alliés, bonus déterministes et liens avant/après.
extends RefCounted
const BattleMonsterModel := preload("res://scripts/engine/BattleMonster.gd")
const SIDES = MonsterSide.ALL
const Board := preload("res://scripts/engine/combat/CombatBoard.gd")
const Effects := preload("res://scripts/domain/MonsterEffects.gd")

## Seuls les monstres Essaim d'un camp dont le dieu est celui de la carte
## reçoivent des lames d'aura. Un monstre Essaim capturé par un autre dieu
## perd donc son aura. Sans monstre Essaim, il n'y a rien à recalculer.
static func recalculate(state: GameState) -> void:
	var members := _active_members(state)
	for component in _connected_components(state, members):
		_apply_component_bonus(state, component)


static func _active_members(state: GameState) -> Dictionary:
	var members := {}
	for index in range(state.board.size()):
		var cell: Dictionary = state.board[index]
		var monster := Board.monster_at(cell)
		if monster == null or not MonsterLoader.has_effect(monster.monster_id, Effects.SWARM):
			continue
		if Board.has_active_power(state, cell, Effects.SWARM):
			members[index] = true
		else:
			_clear_bonus(monster)
	return members


static func _connected_components(state: GameState, members: Dictionary) -> Array:
	var components: Array = []
	var visited := {}
	for index in members:
		if visited.has(index):
			continue
		var owner: int = state.board[index]["owner"]
		var component: Array[int] = []
		var pending: Array[int] = [index]
		visited[index] = true
		while not pending.is_empty():
			var current: int = pending.pop_back()
			component.append(current)
			var row := floori(float(current) / state.board_size)
			var col := current % state.board_size
			for adjacent in state.adjacent_positions(row, col):
				var next_index := state.index_of(adjacent["row"], adjacent["col"])
				if not visited.has(next_index) and members.has(next_index) \
						and state.board[next_index]["owner"] == owner:
					visited[next_index] = true
					pending.append(next_index)
		components.append(component)
	return components


static func _apply_component_bonus(state: GameState, component: Array) -> void:
	if component.size() < 2:
		_clear_bonus(Board.monster_at(state.board[component[0]]))
		return
	var contributions := {}
	for index in component:
		var donor := Board.monster_at(state.board[index])
		contributions[donor.instance_id] = true
	for member_index in component:
		var member := Board.monster_at(state.board[member_index])
		var placements := member.swarm_placements
		# Une pose ou une capture voisine peut changer les priorités sans
		# changer les apports du groupe. Seules les nouvelles lames les lisent.
		var membership_changed := placements.size() != contributions.size()
		for donor_id in placements.keys():
			if not contributions.has(donor_id):
				for side in placements[donor_id]:
					member.swarm_blades[side] -= 1
				placements.erase(donor_id)
				membership_changed = true
		if not membership_changed:
			continue
		var priorities := {}
		if Effects.swarm_prioritizes_attack(MonsterLoader.monster_power_tier(member.monster_id)):
			priorities = _face_priorities(state, member_index)
		for donor_id in contributions:
			var placed: Array = placements.get(donor_id, [])
			placements[donor_id] = placed
			var pair_key := "%d:%d" % [mini(member.instance_id, donor_id), maxi(member.instance_id, donor_id)]
			var start := absi(hash(pair_key + ":" + str(member.instance_id))) % SIDES.size()
			if placed.is_empty():
				_add_ally_blade(member, start, priorities, placed)


static func _clear_bonus(member: BattleMonster) -> void:
	if not member.swarm_placements.is_empty():
		member.swarm_placements.clear()
		member.swarm_blades = _empty_side_map()


static func _face_priorities(state: GameState, index: int) -> Dictionary:
	var row := floori(float(index) / state.board_size)
	var col := index % state.board_size
	var owner: int = state.board[index]["owner"]
	var priorities := {}
	for neighbor in state.adjacent_positions(row, col):
		var cell := state.get_cell(neighbor["row"], neighbor["col"])
		if cell["cell_type"] != GameState.CELL_BLOCKED and cell["owner"] != owner:
			priorities[neighbor["direction"]] = 1 if cell["owner"] == GameState.PLAYER_NONE else 0
	return priorities


static func _add_ally_blade(member: BattleMonsterModel, start: int,
		priorities: Dictionary, placed: Array) -> void:
	# À priorité égale, conserver l'ordre cyclique propre à la contribution.
	var best_side := ""
	var best_priority := 3
	for offset in range(SIDES.size()):
		var side := SIDES[(start + offset) % SIDES.size()]
		if member.free_marker_slots(side) == 0:
			continue
		var priority: int = priorities.get(side, 2)
		if priority < best_priority:
			best_side = side
			best_priority = priority
		if priorities.is_empty() or best_priority == 0:
			break
	if not best_side.is_empty():
		member.swarm_blades[best_side] += Effects.SWARM_BLADES_PER_MEMBER
		placed.append(best_side)


## Capture les seules données nécessaires à la présentation de l'Essaim.
## L'instantané reste interne au résolveur : les vues reçoivent ensuite un
## compte rendu avant/après et ne recalculent jamais les groupes elles-mêmes.


static func snapshot(state: GameState) -> Dictionary:
	var members := {}
	var component_links := {}
	for index in range(state.board.size()):
		var cell: Dictionary = state.board[index]
		if not Board.has_active_power(state, cell, Effects.SWARM):
			continue
		var monster := Board.monster_at(cell)
		var instance_id := int(monster.instance_id)
		members[instance_id] = {
			"instance_id": instance_id,
			"row": floori(float(index) / state.board_size),
			"col": index % state.board_size,
			"owner": int(cell["owner"]),
			"blades": monster.swarm_blades.duplicate(true)
		}
	for instance_id in members:
		var member: Dictionary = members[instance_id]
		for offset in [Vector2i(0, 1), Vector2i(1, 0)]:
			var next_row: int = int(member["row"]) + offset.x
			var next_col: int = int(member["col"]) + offset.y
			if next_row >= state.board_size or next_col >= state.board_size:
				continue
			var other_cell := state.get_cell(next_row, next_col)
			if int(other_cell["owner"]) != int(member["owner"]) or not Board.has_active_power(state, other_cell, Effects.SWARM):
				continue
			var other := Board.monster_at(other_cell)
			var other_id := int(other.instance_id)
			var key := _swarm_link_key(int(instance_id), other_id)
			component_links[key] = {
				"key": key,
				"a_instance": int(instance_id), "b_instance": other_id,
				"a_row": int(member["row"]), "a_col": int(member["col"]),
				"b_row": next_row, "b_col": next_col
			}
	return {"members": members, "links": component_links}


## Description publique et immuable du réseau courant, destinée au
## coordinateur d'affichage. Elle permet de reconstruire les lianes après un
## rafraîchissement sans dupliquer les règles d'adjacence dans la vue.


static func links(state: GameState) -> Array:
	var component_links: Dictionary = snapshot(state)["links"]
	var keys: Array = component_links.keys()
	keys.sort()
	var result: Array = []
	for key in keys:
		result.append(component_links[key].duplicate(true))
	return result


## Décrit uniquement le réseau touché, même si les faces sont pleines.


static func transitions(before: Dictionary, after: Dictionary,
		source_row: int, source_col: int) -> Array:
	var before_members: Dictionary = before.get("members", {})
	var after_members: Dictionary = after.get("members", {})
	var before_links: Dictionary = before.get("links", {})
	var after_links: Dictionary = after.get("links", {})
	var affected := _changed_members(before_members, after_members,
		before_links, after_links)
	if affected.is_empty():
		return []
	_expand_affected_component(affected, before_links, after_links)
	return [CombatEvents.swarm_change(source_row, source_col,
		_member_transitions(affected, before_members, after_members),
		_visible_links(affected, before_links),
		_visible_links(affected, after_links))]


static func _changed_members(before_members: Dictionary, after_members: Dictionary,
		before_links: Dictionary, after_links: Dictionary) -> Dictionary:
	var affected := {}
	for instance_id in before_members:
		var old_member: Dictionary = before_members[instance_id]
		var new_member: Dictionary = after_members.get(instance_id, {})
		if not new_member.is_empty() \
				and old_member.get("blades", {}) != new_member.get("blades", {}):
			affected[instance_id] = true
	for instance_id in after_members:
		if not before_members.has(instance_id) \
				and after_members[instance_id].get("blades", {}) != _empty_side_map():
			affected[instance_id] = true
	for key in before_links:
		if not after_links.has(key):
			_mark_link_members(affected, before_links[key])
	for key in after_links:
		if not before_links.has(key):
			_mark_link_members(affected, after_links[key])
	return affected


static func _mark_link_members(affected: Dictionary, link: Dictionary) -> void:
	affected[link["a_instance"]] = true
	affected[link["b_instance"]] = true


## Les liaisons stables transportent l'impulsion à toute la composante touchée.
static func _expand_affected_component(affected: Dictionary, before_links: Dictionary,
		after_links: Dictionary) -> void:
	var expanded := true
	while expanded:
		expanded = false
		for component_links in [before_links, after_links]:
			for key in component_links:
				var link: Dictionary = component_links[key]
				var a = link["a_instance"]
				var b = link["b_instance"]
				if affected.has(a) and not affected.has(b):
					affected[b] = true
					expanded = true
				elif affected.has(b) and not affected.has(a):
					affected[a] = true
					expanded = true


static func _member_transitions(affected: Dictionary, before_members: Dictionary,
		after_members: Dictionary) -> Array:
	var result: Array = []
	var member_ids: Array = affected.keys()
	member_ids.sort()
	for instance_id in member_ids:
		var old_member: Dictionary = before_members.get(instance_id, {})
		var new_member: Dictionary = after_members.get(instance_id, {})
		var reference_monster: Dictionary = new_member if not new_member.is_empty() else old_member
		result.append({
			"instance_id": instance_id,
			"row": int(reference_monster["row"]), "col": int(reference_monster["col"]),
			"before": old_member.get("blades", _empty_side_map()).duplicate(true),
			"after": new_member.get("blades", _empty_side_map()).duplicate(true)
		})
	return result


static func _visible_links(affected: Dictionary, component_links: Dictionary) -> Array:
	var result: Array = []
	var keys: Array = component_links.keys()
	keys.sort()
	for key in keys:
		var link: Dictionary = component_links[key]
		if affected.has(link["a_instance"]) and affected.has(link["b_instance"]):
			result.append(link.duplicate(true))
	return result


static func _swarm_link_key(first: int, second: int) -> String:
	return "%d:%d" % [mini(first, second), maxi(first, second)]


static func _empty_side_map() -> Dictionary:
	return {"top": 0, "bottom": 0, "left": 0, "right": 0}
