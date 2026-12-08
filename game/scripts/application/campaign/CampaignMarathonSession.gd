## Enchaîne une liste d'adversaires avec le deck choisi à l'entrée du niveau.
extends RefCounted

var wins := 0
var results_count := 0
var winner := GameState.PLAYER_NONE
var abandoned := false
var player_god_id: String
var _player_deck: Array
var _opponents: Array[Dictionary]
var _round_index := 0
var _round_recorded := false
var _intro_pending := true


func _init(god_id: String, deck: Array, opponents: Array[Dictionary]) -> void:
	player_god_id = god_id
	_player_deck = deck.duplicate()
	_opponents = opponents.duplicate(true)


func player_deck() -> Array:
	return _player_deck.duplicate()


func opponent() -> Dictionary:
	return _opponents[_round_index].duplicate(true)


func round_number() -> int:
	return _round_index + 1


func round_count() -> int:
	return _opponents.size()


func is_finished() -> bool:
	return winner != GameState.PLAYER_NONE


func take_intro() -> String:
	if not _intro_pending:
		return ""
	_intro_pending = false
	var god_id := str(_opponents[_round_index]["god_id"])
	return "final_marathon_" + (god_id if god_id != "" else "stone")


func record_round(round_winner: int) -> bool:
	if is_finished() or _round_recorded:
		return false
	_round_recorded = true
	results_count += 1
	if round_winner == GameState.PLAYER_HUMAN:
		wins += 1
		if wins == round_count():
			winner = GameState.PLAYER_HUMAN
	elif round_winner == GameState.PLAYER_AI:
		winner = GameState.PLAYER_AI
	return true


func prepare_next_round() -> bool:
	if is_finished() or not _round_recorded:
		return false
	# Une égalité produit un résultat distinct, sans faire entrer un nouveau dieu.
	if wins > _round_index:
		_round_index += 1
		_intro_pending = true
	_round_recorded = false
	return true


func concede() -> void:
	abandoned = true
	winner = GameState.PLAYER_AI
