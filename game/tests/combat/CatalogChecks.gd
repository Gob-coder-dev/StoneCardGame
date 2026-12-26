extends "res://tests/support/CombatTestSuite.gd"
const OpponentFixture := preload("res://tests/support/OpponentFixture.gd")
const Effects := preload("res://scripts/domain/MonsterEffects.gd")
const ContentChecks := preload("res://scripts/data/ContentValidator.gd")
const PlayerSaveCodec := preload("res://scripts/data/PlayerSaveCodec.gd")
const Board := preload("res://scripts/engine/combat/CombatBoard.gd")
const Catalogue := preload("res://scripts/data/MonsterLoader.gd")

func run() -> void:
	await _test_catalog_and_decks()
	await _test_immutable_catalog()
	_test_content_validation()
	_test_active_power_rule()
	_test_card_texts()
	_test_deck_rules_with_isolated_catalogue()


func _test_deck_rules_with_isolated_catalogue() -> void:
	var catalogue := Catalogue.new()
	catalogue._index_monster({"id": "isolated_n1", "god_id": "neutral",
		"blades": {"top": 1}}, "isolated", 1, 2)
	catalogue._index_monster({"id": "isolated_n2", "god_id": "neutral",
		"blades": {"top": 2}}, "isolated", 2, 2)
	var deck := ["isolated_n1"]
	var replacement := DeckRules.try_set_level(catalogue, deck, "isolated", 2)
	var refused := DeckRules.try_add(catalogue, deck, "isolated_n2")
	_check(DeckRules.validate_deck(catalogue, deck, false)["valid"]
		and DeckRules.sanitize_deck(catalogue, ["gueule_de_travers_n1", "isolated_n1", "isolated_n2"]) == deck
		and replacement["deck"] == ["isolated_n2"]
		and refused["reason"] == DeckRules.REASON_DUPLICATE
		and refused["cost"] == catalogue.monster_cost("isolated_n1"),
		"deck isolé : nettoyage, validation, évolution et coût d’un refus utilisent le même catalogue")
	catalogue.free()


func _test_active_power_rule() -> void:
	_check(MonsterLoader.monster_affinity("porte_nid_n1") == "sylkha"
		and MonsterLoader.monster_affinity("le_nud_hurlant_n2") == "neutral"
		and MonsterLoader.monster_affinity("pierre_inconnue") == "",
		"le catalogue fournit l'affinité brute, sans confondre une inconnue et une neutre")
	_check(not MonsterLoader.is_monster_available_to_god("le_nud_hurlant_n2", "dieu_inconnu")
		and not MonsterLoader.is_monster_available_to_god("pierre_inconnue", "veskar"),
		"une carte ou un dieu inconnu ne devient pas disponible par défaut")
	var state := _state_with_hands([], [])
	state.human_god_id = "sylkha"
	state.ai_god_id = "nerava"
	_check(not Board.has_active_power(state, state.get_cell(0, 0), Effects.SWARM),
		"une case vide n'active aucun pouvoir")
	_force_instance(state, 1, 1, "fx_swarm_okuni_a", GameState.PLAYER_HUMAN)
	var cell := state.get_cell(1, 1)
	_check(Board.has_active_power(state, cell, Effects.SWARM)
		and not Board.has_active_power(state, cell, Effects.WEAKEN_ADJACENT),
		"une pierre active seulement le pouvoir qu'elle possède dans le camp de son dieu")
	cell["owner"] = GameState.PLAYER_AI
	_check(not Board.has_active_power(state, cell, Effects.SWARM),
		"une capture par un autre dieu désactive le pouvoir continu")
	state.ai_god_id = "sylkha"
	_check(Board.has_active_power(state, cell, Effects.SWARM),
		"une capture par le même dieu conserve le pouvoir continu")
	_force_instance(state, 0, 0, "fx_weaken_local", GameState.PLAYER_AI)
	var neutral := state.get_cell(0, 0)
	_check(Board.has_active_power(state, neutral, Effects.WEAKEN_ADJACENT),
		"un pouvoir continu neutre reste actif quel que soit le dieu")
	neutral["owner"] = GameState.PLAYER_NONE
	_check(not Board.has_active_power(state, neutral, Effects.WEAKEN_ADJACENT),
		"sans propriétaire, même une pierre neutre n'active pas son pouvoir")


## Les fiches de pierre sont la seule vitrine du bestiaire : un texte vide,
## double-encodé ou trop long se verrait immédiatement dans le jeu.
func _test_card_texts() -> void:
	var seen := {}
	var broken: Array[String] = []
	var missing := 0
	var longest := 0
	for monster in MonsterLoader.get_all_monsters():
		var lineage := MonsterLoader.monster_lineage(str(monster["id"]))
		if seen.has(lineage):
			continue
		seen[lineage] = true
		var text := str(monster.get("description", ""))
		longest = maxi(longest, text.length())
		if text.strip_edges() == "":
			missing += 1
		for candidate in [text, str(monster.get("power_text", ""))]:
			var encoded: bool = candidate.contains("Ã") or candidate.contains("Â") or candidate.contains("â€")
			if encoded:
				broken.append(lineage)
	_check(seen.size() == MonsterLoader.lineage_ids().size() and missing == 0,
		"chaque lignée raconte son monstre")
	_check(broken.is_empty(),
		"aucun texte de carte n'est double-encodé (%s)" % ", ".join(broken))
	_check(longest <= 140, "une description tient en deux lignes (%d signes)" % longest)


func _test_content_validation() -> void:
	var gods := {}
	for god in MonsterLoader.get_all_gods():
		gods[god["id"]] = god
	var real := ContentChecks.find_problems(MonsterLoader.get_all_monsters(), gods,
		MonsterLoader.default_god_id())
	_check(real.is_empty(), "le catalogue réel ne contient aucune incohérence")
	var typo := {"id": "typo", "god_id": "neutral", "blades": {"top": 1, "bottom": 1, "left": 1, "right": 1},
		"effects": ["swarn"], "coin_flip": "horizonal"}
	var problems := ContentChecks.find_problems([typo], gods, MonsterLoader.default_god_id())
	_check(problems.size() == 2 and problems[0].contains("horizonal") and problems[1].contains("swarn"),
		"un pouvoir ou un axe de pile ou face mal orthographié est signalé au chargement")
	var npc := OpponentFixture.get_npc("disciple_muraille")
	npc["ai"] = {"precison": 0.5, "anticipation": false}
	problems = preload("res://scripts/ai/AIProfile.gd").problems(npc["ai"])
	_check(problems.size() == 2 and problems[0].contains("precison") and problems[1].contains("précision"),
		"un réglage d'IA mal orthographié dans npcs.json est signalé au chargement")

func _test_catalog_and_decks() -> void:
	var ids := DivineCatalog.ids(DivineCatalog.ALL)
	_check(ids.size() >= 6 and DivineCatalog.ids(DivineCatalog.ORIGINAL).size() == 6, "le catalogue contient les dieux de lancement")
	var neutral_count := 0
	var family_counts := {}
	for definition in MonsterLoader.get_all_monsters():
		var family := str(definition.get("god_id", "neutral"))
		if family == "neutral":
			neutral_count += 1
		else:
			family_counts[family] = int(family_counts.get(family, 0)) + 1
	var pools_match := true
	for god in MonsterLoader.get_all_gods():
		var god_id := str(god["id"])
		pools_match = pools_match and MonsterLoader.get_monsters_for_god(god_id).size() == neutral_count + int(family_counts.get(god_id, 0))
	_check(pools_match and neutral_count > 0 and family_counts.size() == ids.size(),
		"chaque dieu voit ses cartes de famille et toutes les neutres")
	_check(MonsterLoader.is_monster_available_to_god("de_boiteux_n1", "veskar"), "Dé boiteux est disponible pour Véskar")
	_check(not MonsterLoader.is_monster_available_to_god("de_boiteux_n1", "kharun"), "Dé boiteux est exclusif à Fortune")
	_check(MonsterLoader.is_monster_available_to_god("le_nud_hurlant_n2", "kharun"), "une carte neutre reste disponible")
	_check(is_equal_approx(MonsterLoader.monster_cost("de_boiteux_n1"), 3.5), "les lames aléatoires coûtent 0,75 et leur pouvoir coûte 1")
	_check(is_equal_approx(MonsterLoader.monster_cost("chevalier_sans_visage_n1"), 3.5), "les boucliers de Kharun coûtent 0,75 chacun")
	_check(is_equal_approx(MonsterLoader.monster_cost("echassier_des_brumes_n1"), 5.0), "les lames longues coûtent 1 et leur pouvoir coûte 1")
	_check(is_equal_approx(MonsterLoader.monster_cost("sou_ricanant_n1"), 3.0)
		and is_equal_approx(MonsterLoader.monster_cost("jumeau_de_cuivre_n1"), 5.0),
		"les cartes pile ou face paient uniquement leurs symboles")
	var decline_effects: Array = MonsterLoader.get_monster("le_porte_cercueil_n2").get("effects", [])
	_check(decline_effects == [Effects.WEAKEN_ADJACENT] and is_equal_approx(MonsterLoader.monster_cost("le_porte_cercueil_n2"), 10.0),
		"le Porte-cercueil paie un point fixe pour le Miasme")
	var decline_cards_are_exclusive := true
	for monster_id in ["crache_cendre_n3", "griffe_septique_n2", "le_porte_cercueil_n2"]:
		var count := 0
		for effect in MonsterLoader.get_monster(monster_id).get("effects", []):
			if Effects.DECLINE.has(effect):
				count += 1
		decline_cards_are_exclusive = decline_cards_are_exclusive and count == 1
	_check(decline_cards_are_exclusive, "chaque carte Déclin possède exactement un pouvoir")
	var catalog_respects_slots := true
	var even_shields := true
	for definition in MonsterLoader.get_all_monsters():
		var preview := BattleMonsterModel.new()
		preview.configure(str(definition.get("id", "")), definition)
		even_shields = even_shields and _sum(preview.shields) % 2 == 0
		for side in BattleMonsterModel.SIDES:
			catalog_respects_slots = catalog_respects_slots and preview.marker_count(side) <= 4
	_check(catalog_respects_slots, "tout le catalogue respecte quatre symboles communs par face")
	_check(even_shields, "les cartes à boucliers respectent les coûts en demi-points")
	var original_count := neutral_count
	for id in DivineCatalog.ids(DivineCatalog.ORIGINAL):
		original_count += int(family_counts.get(id, 0))
	_check(original_count == 275 and MonsterLoader.get_lineages_for_god("veskar").size() == 36,
		"la campagne d’origine conserve 275 formes et Véskar voit ses 36 lignées")
	_check(MonsterLoader.get_monster("le_voyeur_n1")["name"] == "Le Voyeur"
		and MonsterLoader.get_monster("devoracle_n1")["random_blades"] == 4
		and MonsterLoader.get_monster("devoracle_n2")["random_blades"] == 6
		and MonsterLoader.monster_cost("devoracle_n1") == 4.0 and MonsterLoader.monster_cost("eclat_cuirasse_n2") == 4.5,
		"les modifications de l'utilisateur sont intégrées avec les coûts calculés")
	var shield_card := MonsterLoader.get_monster("osselet_blinde_n1")
	_check(MonsterLoader.monster_cost("osselet_blinde_n1") == 3.5,
		"les boucliers de Kharun sont facturés à l'unité")
	shield_card["god_id"] = "neutral"
	_check(MonsterCostRules.cost(shield_card) == 4.5,
		"le supplément des boucliers reste lié à la famille de la carte")
	var veskar_deck := ["de_boiteux_n1", "jumeau_de_cuivre_n1", "valet_a_lenvers_n1", "ogre_a_deux_bouches_n1", "le_nud_hurlant_n2", "croupier_manchot_n1", "griffe_a_jetons_n2", "devoracle_n2"]
	_check(DeckRules.is_deck_valid(MonsterLoader, veskar_deck, "veskar"), "un deck dieu + neutres est valide")
	_check(not DeckRules.is_deck_valid(MonsterLoader, veskar_deck, "kharun"), "le même deck est refusé par un autre dieu")
	_check(DeckRules.sanitize_deck(MonsterLoader, veskar_deck, "kharun") == ["ogre_a_deux_bouches_n1", "le_nud_hurlant_n2"], "le nettoyage d'un deck incompatible conserve les cartes neutres")
	var npc_decks_valid := true
	for npc in OpponentFixture.get_npcs_ordered():
		npc_decks_valid = npc_decks_valid and DeckRules.is_deck_valid(MonsterLoader, npc["deck"], npc["god_id"])
	_check(npc_decks_valid, "chaque adversaire a huit lignées compatibles, dans le budget de 80 points")
	_check(PlayerSaveCodec.best_god_for_deck(
		["porte_greffes_n1", "le_demonteur_n2", "la_machine_aux_mille_depouilles_n1", "de_boiteux_n1", "le_nud_hurlant_n2"]) == "enigma",
		"un ancien profil à deck unique retrouve la famille qui contient le plus de ses cartes")


func _test_immutable_catalog() -> void:
	var definition := MonsterLoader.get_monster("de_boiteux_n1")
	definition["blades"]["top"] = 99
	_check(MonsterLoader.get_monster("de_boiteux_n1")["blades"]["top"] != 99,
		"modifier une définition retournée ne modifie pas le catalogue")
	_check(MonsterLoader.has_monster("de_boiteux_n1") and not MonsterLoader.has_monster("pierre_inconnue")
		and MonsterLoader.has_effect("porte_nid_n1", Effects.SWARM) and not MonsterLoader.has_effect("de_boiteux_n1", Effects.SWARM),
		"les lectures indexées sans copie répondent comme le catalogue")
