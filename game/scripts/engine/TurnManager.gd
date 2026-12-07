## Gère le joueur actif et l'ordre des phases. Les règles vivent dans CombatResolver.
## Les durées et les animations appartiennent exclusivement à la présentation.
class_name TurnManager
extends Node
const CombatResolverModel := preload("res://scripts/engine/CombatResolver.gd")

signal coin_flip_result(starting_player: int)
signal turn_started(player: int)
signal monster_placed(row: int, col: int, monster_id: String, owner: int)
signal monster_preparing(row: int, col: int, events: Array)
signal attacks_started(row: int, col: int, attacks: Array, owner: int)
signal monster_captured(row: int, col: int, new_owner: int)
signal effects_resolved(events: Array)
signal swarm_changed(events: Array)
signal presentation_requested(step: CombatPresentation)
signal turn_ended(score_human: int, score_ai: int)
signal game_over(winner: int, score_human: int, score_ai: int)
signal invalid_move(reason: String)

enum Phase { WAITING_INPUT, PLACING, PREPARING, SWARM, ATTACKING, EFFECTS, GAME_OVER }
var phase: Phase = Phase.WAITING_INPUT
var _pending_step: CombatPresentation
var _state: GameState

## `random_seed` fixe le hasard du combat. Le PVP local transmet la graine
## choisie par l'hôte ; 0 conserve le tirage habituel de la campagne.
func start_game(human_hand: Array, ai_hand: Array, blocked_cells: Array,
		npc_id: String = "", forced_first_player: int = 0,
		human_god_id: String = "", ai_god_id: String = "",
		random_seed: int = 0, board_size: int = GameState.DEFAULT_BOARD_SIZE,
		initial_monsters: Array = []) -> void:
	phase = Phase.WAITING_INPUT
	_state = GameState.new(board_size)
	if _pending_step != null:
		_pending_step.cancel()
		_pending_step = null
	_state.npc_id = npc_id
	_state.human_god_id = human_god_id
	_state.ai_god_id = ai_god_id
	_state.set_random_seed(random_seed if random_seed != 0 else randi())
	_state.apply_blocked_cells(blocked_cells)
	_apply_initial_monsters(initial_monsters)
	_state.setup_hands(human_hand, ai_hand)
	_coin_flip(forced_first_player)


func _apply_initial_monsters(entries: Array) -> void:
	for value in entries:
		if not value is Dictionary:
			continue
		var entry: Dictionary = value
		var monster_id := str(entry.get("monster_id", ""))
		var definition := MonsterLoader.get_monster(monster_id)
		if monster_id == "" or definition.is_empty():
			continue
		var monster := BattleMonster.new()
		monster.configure(monster_id, definition, _state.take_instance_id())
		_state.place_initial_monster(int(entry.get("row", -1)), int(entry.get("col", -1)),
			monster, int(entry.get("owner", GameState.PLAYER_AI)))

## Le premier joueur est normalement tiré avant le combat (écran PreBattle) ;
## sans tirage préalable, le même tirage du moteur est utilisé ici.
func _coin_flip(forced_first_player: int = 0) -> void:
	if forced_first_player == GameState.PLAYER_HUMAN or forced_first_player == GameState.PLAYER_AI:
		_state.current_player = forced_first_player
	else:
		_state.current_player = BoardSetupGenerator.draw_first_player()
	emit_signal("coin_flip_result", _state.current_player)
	emit_signal("turn_started", _state.current_player)


## ─── Jouer un coup ────────────────────────────────────────────────────────────

## Entrée générique des deux camps. La campagne passe par les deux wrappers
## ci-dessous ; le mode PVP local appelle directement `play()` avec le camp
## désigné par la commande réseau validée.
func play(player: int, row: int, col: int, monster_id: String) -> bool:
	if _state == null or _state.is_game_over or phase != Phase.WAITING_INPUT:
		return false
	if player != GameState.PLAYER_ONE and player != GameState.PLAYER_TWO:
		return false
	if _state.current_player != player:
		return false
	return _apply_move(row, col, monster_id, player)


## Wrapper de compatibilité de la campagne : conserve le message affiché quand
## le joueur tente de jouer hors de son tour.
func human_play(row: int, col: int, monster_id: String) -> bool:
	if _state != null and not _state.is_game_over and phase == Phase.WAITING_INPUT \
			and _state.current_player != GameState.PLAYER_HUMAN:
		emit_signal("invalid_move", "Ce n'est pas ton tour.")
		return false
	return play(GameState.PLAYER_HUMAN, row, col, monster_id)


func ai_play(row: int, col: int, monster_id: String) -> bool:
	return play(GameState.PLAYER_AI, row, col, monster_id)


## ─── Application d'un coup (orchestration courte) ────────────────────────────

func _apply_move(row: int, col: int, monster_id: String, player: int) -> bool:
	if not PlacementRules.is_valid(_state, row, col, monster_id, player):
		invalid_move.emit("Placement invalide.")
		return false
	phase = Phase.PLACING
	var placement := CombatResolverModel.place_monster(_state, row, col, monster_id, player)
	monster_placed.emit(row, col, monster_id, player)
	_resolve_placed_move(row, col, player, placement, _state)
	return true

func _resolve_placed_move(row: int, col: int, player: int, placement: Dictionary, move_state: GameState) -> void:
	var pose := CombatPresentation.new(CombatPresentation.Kind.PLACEMENT, row, col, player)
	pose.pending_swarm = placement["swarm_events"]
	await _present(pose)
	if _state != move_state:
		return
	var preparations: Array = placement["placement_effects"]
	if not preparations.is_empty():
		phase = Phase.PREPARING
		monster_preparing.emit(row, col, preparations)
		await _present(CombatPresentation.new(CombatPresentation.Kind.PREPARATION, row, col, player, preparations))
		if _state != move_state:
			return
	await _reveal_swarm(placement["swarm_events"], row, col, player)
	if _state != move_state:
		return
	var pre_attack_effects: Array = placement["pre_attack_effects"]
	if not pre_attack_effects.is_empty():
		phase = Phase.EFFECTS
		await _present(CombatPresentation.new(
			CombatPresentation.Kind.EFFECTS, row, col, player, pre_attack_effects))
		if _state != move_state:
			return
	var plan := CombatResolverModel.resolve_attacks(move_state, row, col, player, move_state.get_cell(row, col)["monster"])
	if not plan["attacks"].is_empty():
		phase = Phase.ATTACKING
		attacks_started.emit(row, col, plan["attacks"], player)
		await _present(CombatPresentation.new(CombatPresentation.Kind.ATTACK, row, col, player, plan["attacks"]))
		if _state != move_state:
			return
	var result := CombatResolverModel.finish_move(move_state, row, col, player, plan)
	for capture in result["captures"]:
		monster_captured.emit(capture["row"], capture["col"], player)
	phase = Phase.EFFECTS
	effects_resolved.emit(result["effects"])
	var effects := CombatPresentation.new(CombatPresentation.Kind.EFFECTS, row, col, player, result["effects"])
	effects.pending_swarm = result["swarm_events"]
	await _present(effects)
	if _state != move_state:
		return
	await _reveal_swarm(result["swarm_events"], row, col, player)
	if _state == move_state:
		_advance_turn(player)

func _reveal_swarm(events: Array, row: int, col: int, player: int) -> void:
	if events.is_empty():
		return
	phase = Phase.SWARM
	swarm_changed.emit(events)
	await _present(CombatPresentation.new(CombatPresentation.Kind.SWARM, row, col, player, events))

func _present(step: CombatPresentation) -> void:
	if presentation_requested.get_connections().is_empty():
		# Un match sans interface n'a aucune animation à attendre.
		await get_tree().process_frame
		step.complete()
		return
	_pending_step = step
	presentation_requested.emit(step)
	if not step.completed:
		await step.finished
	if _pending_step == step:
		_pending_step = null

func _advance_turn(player: int) -> void:
	phase = Phase.WAITING_INPUT
	var score := RulesEngine.calculate_score(_state)
	_state.score_human = score["human"]
	_state.score_ai = score["ai"]
	emit_signal("turn_ended", _state.score_human, _state.score_ai)

	if RulesEngine.is_game_over(_state):
		phase = Phase.GAME_OVER
		_state.is_game_over = true
		_state.winner = RulesEngine.determine_winner(_state)
		emit_signal("game_over", _state.winner, _state.score_human, _state.score_ai)
		return

	_state.current_player = GameState.PLAYER_TWO if player == GameState.PLAYER_ONE else GameState.PLAYER_ONE
	emit_signal("turn_started", _state.current_player)


## ─── Accès à l'état ───────────────────────────────────────────────────────────

func get_state() -> GameState:
	return _state

## Copie pour l'IA : la main du joueur humain y est masquée (voir GameState).

func get_state_for_ai() -> GameState:
	return _state.clone_for_ai()

func _exit_tree() -> void:
	_state = null
	if _pending_step != null:
		_pending_step.cancel()
		_pending_step = null
