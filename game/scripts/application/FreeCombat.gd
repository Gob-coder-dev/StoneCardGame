## Préparation locale sans nœud de campagne, transaction ni statistique.
extends ModePreparationService

const Challenges := preload("res://scripts/application/campaign/BossChallenges.gd")

const FILE := "user://free_combat.cfg"
const ID := "free_combat"
const RANDOM := "*"
const LEVELS := ["Inoffensive", "Facile", "Normale", "Difficile", "Redoutable", "Impitoyable"]
const SOURCES := ["slot0", "slot1", "slot2", "random", "custom"]

var options := {}
var access: ContentAccessState
var result := {}
var error := ""
var settings_path := FILE
var _saved_options: Dictionary
var _random_pool: Array

func _init() -> void:
	super()
	access = ProgressionAccessService.new().state()
	reset()
	_saved_options = options.duplicate(true)

func reset() -> void:
	options = {
		"mode": "classic", "level": 3, "series": "ft1",
		"first": 0, "blocks": -1, "cells": [], "visible": false, "secret": false,
		"left": PlayerData.player_god_id, "right": RANDOM,
		"left_source": "slot%d" % PlayerData.get_selected_deck(), "right_source": "random",
		"left_custom": [], "right_custom": []
	}
	error = ""

func restore() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(settings_path) != OK:
		return
	for key in options:
		var value: Variant = cfg.get_value("match", key, options[key])
		if typeof(value) == typeof(options[key]):
			options[key] = value
	if not options.mode in GameModeRules.MODES or not options.series in SeriesRules.FORMATS \
			or not options.blocks in [-2, -1, 0, 1, 2] \
			or not options.first in [0, 1, 2] or options.level < 1 or options.level > LEVELS.size():
		reset()
		return
	# Conserver les autres réglages des anciennes parties sur petit plateau.
	if cfg.get_value("match", "size", 4) != 4:
		options.cells = []
		options.blocks = -1
	if options.right_source == "campaign":
		options.right_source = "random"
	for side in ["left", "right"]:
		var id: String = options[side]
		if not options[side + "_source"] in SOURCES or (id != "" and id != RANDOM and not id in _god_ids):
			reset()
			return
		# Désactiver les secrets empêche de les jouer sans effacer les formes acquises.
		options[side + "_custom"] = options[side + "_custom"].filter(
			func(v): return v is String and PlayerData.owns_monster(v))
	var cells := []
	for i in options.cells:
		if i is int and i >= 0 and i < 16 and not cells.has(i) and cells.size() < 2:
			cells.append(i)
	options.cells = cells
	_saved_options = options.duplicate(true)

func save_if_changed() -> Error:
	return OK if options == _saved_options else save()

func save() -> Error:
	var cfg := ConfigFile.new()
	for key in options:
		cfg.set_value("match", key, options[key])
	var status := cfg.save(settings_path)
	if status == OK:
		_saved_options = options.duplicate(true)
	return status

## Les deux camps partagent la collection. Seul un tirage peut en sortir.
func monster_pool(random_draw := false) -> Array:
	var pool := []
	for monster in MonsterLoader.get_all_monsters(2 if options.secret else 0):
		var id: String = monster.id
		var rarity := MonsterLoader.monster_rarity(id)
		if not random_draw or rarity == "secret":
			if PlayerData.owns_monster(id):
				pool.append(monster)
		elif access.allows_rarity(rarity) and MonsterLoader.monster_power_tier(id) <= access.lab_tier:
			pool.append(monster)
	return pool

func selected_deck(side: String) -> Array:
	var source: String = options[side + "_source"]
	if source.begins_with("slot"):
		return PlayerData.get_deck(options[side], int(source.right(1)))
	if source == "custom":
		return options[side + "_custom"].duplicate()
	return []

func _loadout(side: String, generation_seed: int, random_deck: bool) -> Dictionary:
	var god: String = options[side]
	var draw: bool = random_deck or options[side + "_source"] == "random"
	var pool := _random_pool if draw else _pool
	var deck := selected_deck(side)
	if draw:
		if pool.is_empty():
			return {"ok": false, "reason": "Aucun monstre disponible."}
		var generator := LoadoutGenerator.new(pool)
		if god == RANDOM:
			god = _god_ids[generation_seed % _god_ids.size()]
		var generated := generator.generate_for_god(generation_seed, god, GameModeRules.MAX_POWER_TIER)
		if not generated.ok:
			return generated
		deck = generated.deck
	var allowed := {}
	for card in pool:
		allowed[card.id] = true
	for id in deck:
		if MonsterLoader.monster_rarity(id) == "secret" and not options.secret:
			return {"ok": false, "reason": "Active les monstres secrets dans les paramètres avancés."}
		if not allowed.has(id) or not MonsterLoader.monster_affinity(id) in ["neutral", god]:
			return {"ok": false, "reason": "Un monstre est indisponible pour ce combat."}
	var check := DeckRules.validate_deck(MonsterLoader, deck, true, god)
	if not check.valid:
		return {"ok": false, "reason": "Choisis huit monstres compatibles ou un deck aléatoire."}
	return {"ok": true, "loadout": GameLoadout.create(god, deck, generation_seed)}

func prepare_immediate(mode: String, generation_seed: int, _max_tier: int,
		_one: Dictionary, _two: Dictionary, _constraints: Dictionary = {}) -> Dictionary:
	var left := _loadout("left", generation_seed, mode == "random")
	if not left.ok:
		return {"ok": false, "reason": "Ton deck — " + str(left.reason)}
	if mode == "mirror":
		return _success(left.loadout, left.loadout.copy())
	var right := _loadout("right", generation_seed + 7919, mode == "random")
	if not right.ok:
		return {"ok": false, "reason": "Adversaire — " + str(right.reason)}
	return _success(left.loadout, right.loadout)

func begin() -> bool:
	error = ""
	if not Challenges.available():
		error = "Remporte le marathon du Pr. Stone pour débloquer le Combat libre."
		return false
	_pool = monster_pool()
	_random_pool = monster_pool(true)
	if options.mode == "draft" and _pool.is_empty():
		error = "Aucun monstre disponible pour la sélection."
		return false
	var session := CampaignModeSession.new(self)
	var rival: String = _god_ids.pick_random() if options.right == RANDOM else options.right
	var setup := session.configure({"mode": options.mode, "power_tier": access.lab_tier,
		"series": options.series}, {"god_id": options.left}, {"god_id": rival}, randi())
	if not setup.ok:
		error = setup.reason
		return false
	BattleContext.clear_campaign_node()
	BattleContext.select_opponent({"id": ID, "name": "Combat libre"})
	BattleContext.install_mode_session(session)
	BattleContext.free_combat = self
	if save() != OK:
		push_warning("Combat libre : réglages non enregistrés.")
	_prepare_board()
	return true

func next_round() -> bool:
	var next := BattleContext.prepare_next_mode_round()
	if not next.ok:
		error = next.reason
		return false
	_prepare_board()
	return true

func _prepare_board() -> void:
	result.clear()
	var level: int = options.level
	const BOARD_SIZE := 4
	var cells: Array = options.cells.duplicate()
	if options.blocks >= 0:
		cells = range(BOARD_SIZE * BOARD_SIZE)
		cells.shuffle()
		cells.resize(options.blocks)
	var blocked := []
	for i in cells:
		blocked.append([floori(float(i) / BOARD_SIZE), i % BOARD_SIZE])
	BattleContext.forced_first_player = options.first
	BattleContext.selected_opponent.merge({
		"ai": {"precision": minf(1.0, (level - 1) * 0.25), "anticipation": level == 6},
		"difficulty_label": LEVELS[level - 1],
		"match_setup": {"board_size": BOARD_SIZE, "random_blocked_cells": options.blocks == -1,
			"blocked_cells": blocked}
	}, true)

func route() -> String:
	if options.mode == "classic":
		BattleContext.confirm_mode_preparation()
		return GameRoutes.PRE_BATTLE
	return GameRoutes.CAMPAIGN_PREPARATION

func record(winner: int, human: int, ai: int) -> void:
	BattleContext.record_mode_round(winner, human, ai)
	var series := BattleContext.campaign_mode_session.series()
	result = {"winner": winner, "human": human, "ai": ai, "finished": series.finished,
		"wins_one": series.wins_one, "wins_two": series.wins_two, "overall": series.winner}
