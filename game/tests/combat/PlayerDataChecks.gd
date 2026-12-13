extends "res://tests/support/CombatTestSuite.gd"
const Codec := preload("res://scripts/data/PlayerSaveCodec.gd")
const Storage := preload("res://scripts/data/PlayerSaveStorage.gd")
const PlayerModel := preload("res://scripts/data/PlayerData.gd")
## Fichier propre à ce test : la vraie sauvegarde du joueur n'est jamais touchée.
const TEST_PATH := "user://beastpact_test_profile.json"

func run() -> void:
	_test_codec()
	_test_banks_codec()
	_test_storage()
	_test_incomplete_profile()
	_test_blocked_recovery()
	_test_autosave()
	_test_failed_save()
	_test_economy_notifications()


func _test_codec() -> void:
	var legacy := {"player_deck": ["porte_greffes_n1", "le_demonteur_n2", "la_machine_aux_mille_depouilles_n1", "le_nud_hurlant_n2"],
		"player_name": "  Testeur  ", "stats": {"wins": 7}}
	var profile := Codec.decode(legacy)
	_check(profile["player_god_id"] == "enigma" and profile["player_name"] == "Testeur",
		"une ancienne sauvegarde conserve son pseudo et retrouve son dieu")
	_check(profile["stats"]["wins"] == 7 and profile["stats"]["losses"] == 0,
		"les statistiques anciennes sont conservées et complétées")
	_check(profile["decks_by_god"]["enigma"][0] == legacy["player_deck"]
		and profile["selected_deck_by_god"]["enigma"] == 0,
		"l'ancien deck migre dans le premier emplacement de son dieu")
	var round_trip := Codec.decode(Codec.encode(profile["decks_by_god"], profile["selected_deck_by_god"], profile["player_god_id"],
		profile["player_name"], profile["stats"], profile["inventory"]))
	_check(round_trip == profile, "le nouveau format conserve toutes les données après chargement")
	_check(not profile.has("selected_npc_id") and not profile.has("last_winner"),
		"le contexte du combat reste absent de la sauvegarde du joueur")
	var version_one := Codec.decode({"save_version": 1, "player_god_id": "veskar", "player_deck": ["le_nud_hurlant_n2"]})
	_check(version_one["decks_by_god"]["veskar"] == [["le_nud_hurlant_n2"], [], []]
		and version_one["save_version"] == Codec.VERSION,
		"la version 1 conserve son deck et crée deux emplacements vides")


func _test_banks_codec() -> void:
	var profile := Codec.decode({})
	var valid: bool = profile["decks_by_god"].size() == MonsterLoader.get_all_gods().size() + 1
	for key in profile["decks_by_god"]:
		var slots: Array = profile["decks_by_god"][key]
		valid = valid and slots.size() == DeckRules.DECKS_PER_GOD
		if key != Codec.NEUTRAL_DECK_KEY:
			valid = valid and slots == [[], [], []]
	_check(valid and profile["decks_by_god"][Codec.NEUTRAL_DECK_KEY][0].size() == 5,
		"un nouveau profil possède sa banque neutre de départ et trois decks par dieu")
	profile["decks_by_god"]["veskar"][1].append("le_nud_hurlant_n2")
	_check(profile["decks_by_god"]["veskar"][0].is_empty()
		and profile["decks_by_god"]["veskar"][2].is_empty()
		and profile["decks_by_god"]["enigma"][1].is_empty(),
		"aucun tableau de deck n'est partagé entre emplacements ou dieux")
	profile["decks_by_god"]["enigma"][2] = ["porte_greffes_n1"]
	profile["selected_deck_by_god"]["veskar"] = 1
	profile["selected_deck_by_god"]["enigma"] = 2
	profile["player_god_id"] = "veskar"
	profile["inventory"]["unlocked_god_ids"] = ["veskar", "enigma"]
	var reloaded := Codec.decode(JSON.parse_string(JSON.stringify(profile)))
	_check(reloaded["decks_by_god"] == profile["decks_by_god"]
		and reloaded["selected_deck_by_god"] == profile["selected_deck_by_god"]
		and reloaded["player_god_id"] == profile["player_god_id"],
		"un aller-retour JSON conserve toutes les banques et les sélections par dieu")
	var damaged := Codec.decode({"player_god_id": "veskar",
		"decks_by_god": {"veskar": [["le_nud_hurlant_n2", "le_nud_hurlant_n2", "porte_greffes_n1", "inconnu"], null, ["de_boiteux_n1"], ["jumeau_de_cuivre_n1"]],
			"enigma": [["porte_greffes_n1"]], "nerava": "incorrect", "inconnu": [["de_boiteux_n1"]]},
		"selected_deck_by_god": {"veskar": 1.5, "enigma": 2.0, "nerava": -1, "ilyr": 3, "kharun": "2"}})
	_check(damaged["decks_by_god"]["veskar"] == [["le_nud_hurlant_n2"], [], ["de_boiteux_n1"]]
		and damaged["decks_by_god"]["enigma"][0] == ["porte_greffes_n1"]
		and damaged["decks_by_god"]["nerava"] == [[], [], []]
		and not damaged["decks_by_god"].has("inconnu"),
		"un emplacement abîmé est nettoyé sans effacer les autres dieux ni accepter une carte incompatible")
	_check(damaged["selected_deck_by_god"]["veskar"] == 0
		and damaged["selected_deck_by_god"]["enigma"] == 2
		and damaged["selected_deck_by_god"]["nerava"] == 0
		and damaged["selected_deck_by_god"]["ilyr"] == 0
		and damaged["selected_deck_by_god"]["kharun"] == 0,
		"les numéros invalides reviennent au premier emplacement, les indices JSON valides sont conservés")
	_check(Codec.decode({"decks_by_god": [], "selected_deck_by_god": []})["decks_by_god"]["veskar"] == [[], [], []],
		"des banques de type incorrect sont chargées comme des decks vides")


func _test_autosave() -> void:
	_remove_test_files()
	Storage.write(TEST_PATH, {"player_god_id": "veskar", "player_deck": ["le_nud_hurlant_n2"], "player_name": "Testeur", "stats": {"wins": 7}})
	var player := PlayerModel.new(TEST_PATH)
	player.load_save()
	_check(player.get_active_deck() == ["le_nud_hurlant_n2"], "PlayerData charge l'ancien deck avant toute écriture")
	_check(player.set_selected_deck(1) and player.get_active_deck().is_empty(), "choisir le deuxième emplacement ouvre son propre deck")
	var add := DeckRules.try_add(MonsterLoader, player.get_active_deck(), "de_boiteux_n1", "veskar")
	_check(player.set_player_deck(add["deck"])
		and Codec.decode(Storage.read(TEST_PATH))["decks_by_god"]["veskar"][1] == ["de_boiteux_n1"],
		"ajouter une carte dans un deck incomplet l'enregistre immédiatement en JSON")
	var replace := DeckRules.try_replace(MonsterLoader, player.get_active_deck(), "de_boiteux_n1", "jumeau_de_cuivre_n1", "veskar")
	_check(player.set_player_deck(replace["deck"])
		and Codec.decode(Storage.read(TEST_PATH))["decks_by_god"]["veskar"][1] == ["jumeau_de_cuivre_n1"],
		"remplacer une carte enregistre immédiatement le même emplacement")
	var remove := DeckRules.try_remove(MonsterLoader, player.get_active_deck(), "jumeau_de_cuivre_n1")
	_check(player.set_player_deck(remove["deck"])
		and Codec.decode(Storage.read(TEST_PATH))["decks_by_god"]["veskar"][1].is_empty(),
		"retirer la dernière carte enregistre aussi un deck vide")
	_check(player.set_player_deck(["le_nud_hurlant_n2"]) and player.get_deck("veskar", 0) == ["le_nud_hurlant_n2"],
		"une même carte peut appartenir à plusieurs decks indépendants")
	var untouched := player.get_profile()
	var copy := player.get_active_deck()
	copy.clear()
	var snapshot := player.get_profile()
	snapshot["decks_by_god"]["veskar"][1].clear()
	_check(player.get_profile() == untouched, "les lectures du profil et du deck ne permettent pas de modifier les données persistantes")
	_check(not player.set_player_deck(["le_nud_hurlant_n2", "le_nud_hurlant_n2"])
		and not player.set_player_deck(["porte_greffes_n1"]) and not player.set_player_deck(["inconnu"])
		and not player.set_selected_deck(-1) and not player.set_selected_deck(3)
		and not player.set_player_god("inconnu") and player.get_profile() == untouched,
		"une modification invalide ne change ni les cartes, ni le dieu, ni le numéro actif")
	_check(player.set_player_god("enigma") and player.get_active_deck().is_empty(),
		"un autre dieu ouvre sa banque au lieu de filtrer le deck précédent")
	player.set_selected_deck(2)
	player.set_player_deck(["porte_greffes_n1"])
	player.set_player_god("veskar")
	_check(player.get_selected_deck() == 1 and player.get_active_deck() == ["le_nud_hurlant_n2"]
		and player.get_deck("enigma", 2) == ["porte_greffes_n1"], "chaque dieu retrouve son dernier numéro et conserve tous ses decks")
	var reloaded := PlayerModel.new(TEST_PATH)
	reloaded.load_save()
	_check(reloaded.get_profile()["decks_by_god"] == player.get_profile()["decks_by_god"]
		and reloaded.get_profile()["selected_deck_by_god"] == player.get_profile()["selected_deck_by_god"]
		and reloaded.player_god_id == player.player_god_id
		and reloaded.player_name == "Testeur" and reloaded.stats["wins"] == 7,
		"un redémarrage restaure banques, dieu actif, numéros, pseudo et statistiques")
	_check(not DeckRules.is_deck_valid(MonsterLoader, reloaded.get_active_deck(), reloaded.player_god_id),
		"la sauvegarde d'un deck incomplet ne le rend pas jouable")
	player.free()
	reloaded.free()
	_remove_test_files()


func _test_failed_save() -> void:
	_remove_test_files()
	Storage.write(TEST_PATH, {"player_god_id": "veskar", "player_deck": ["le_nud_hurlant_n2"]})
	var player := PlayerModel.new(TEST_PATH)
	player.load_save()
	var previous := player.get_profile()
	var disk := Storage.read(TEST_PATH)
	# TEST_PATH est un fichier, donc aucun enfant ne peut y être créé.
	player._save_path = TEST_PATH + "/missing/profile.json"
	_expect_log("PlayerData: profil non enregistré")
	_check(not player.set_player_deck(["de_boiteux_n1"]) and player.get_profile() == previous,
		"un échec d'enregistrement annule la modification du deck")
	_expect_log("PlayerData: profil non enregistré")
	_check(not player.set_selected_deck(2) and player.get_profile() == previous,
		"un échec d'enregistrement garde le numéro précédent actif")
	_expect_log("PlayerData: profil non enregistré")
	_check(not player.set_player_god("enigma") and player.get_profile() == previous and Storage.read(TEST_PATH) == disk,
		"un échec d'enregistrement garde le dieu et le fichier précédents intacts")
	_expect_log("PlayerData: profil non enregistré")
	_check(player.set_player_name("Nouveau nom") == PlayerModel.ProfileChange.SAVE_FAILED
		and player.get_profile() == previous,
		"un échec d'enregistrement restaure le pseudo précédent")
	_expect_log("PlayerData: profil non enregistré")
	_check(player.record_match({"winner": 1, "score_local": 9, "score_opponent": 5, "captures": 3}) != OK
		and player.get_profile() == previous and Storage.read(TEST_PATH) == disk,
		"un échec d'enregistrement restaure toutes les statistiques de la partie")
	player.free()
	_remove_test_files()


func _test_economy_notifications() -> void:
	_remove_test_files()
	var player := PlayerModel.new(TEST_PATH)
	player.load_save()
	var changes := {"inventory": 0, "quests": 0}
	player.inventory_changed.connect(func() -> void: changes["inventory"] += 1)
	player.quests_changed.connect(func() -> void: changes["quests"] += 1)
	var next := PlayerInventory.from_dict(player.inventory_dict())
	next.mark_transaction("test:ledger-only")
	var revision := player.profile_revision()
	_check(player.commit_economy(next) == OK and player.profile_revision() == revision + 1
		and changes == {"inventory": 0, "quests": 0},
		"profil : une rotation est sauvegardée sans notifier deux écrans inchangés")
	next = PlayerInventory.from_dict(player.inventory_dict())
	next.credit({"neutral": 1})
	_check(player.commit_economy(next, null, {"day_index": 2}) == OK
		and changes == {"inventory": 1, "quests": 1},
		"profil : les changements visibles sont émis une fois après la transaction")
	player.free()
	_remove_test_files()


func _test_storage() -> void:
	_remove_test_files()
	var first := {"player_name": "Premier"}
	var second := {"player_name": "Second"}
	var written := Storage.write(TEST_PATH, first) == OK and Storage.write(TEST_PATH, second) == OK
	_check(written and Storage.read(TEST_PATH) == second
		and not FileAccess.file_exists(TEST_PATH + Storage.TEMP_SUFFIX),
		"une sauvegarde remplace la précédente sans laisser de fichier temporaire")

	_write_text(TEST_PATH, "{ profil abîmé")
	_check(Storage.read(TEST_PATH).is_empty() and not FileAccess.file_exists(TEST_PATH)
		and FileAccess.get_file_as_string(TEST_PATH + Storage.UNREADABLE_SUFFIX) == "{ profil abîmé",
		"un profil illisible est mis de côté au lieu d'être écrasé")

	_write_text(TEST_PATH + Storage.TEMP_SUFFIX, JSON.stringify(first))
	_check(Storage.read(TEST_PATH) == first and FileAccess.file_exists(TEST_PATH)
		and not FileAccess.file_exists(TEST_PATH + Storage.TEMP_SUFFIX),
		"un remplacement interrompu récupère le nouveau profil complet")
	_remove_test_files()


func _test_incomplete_profile() -> void:
	var temporary := TEST_PATH + Storage.TEMP_SUFFIX
	var archive := TEST_PATH + Storage.UNREADABLE_SUFFIX
	var profile := Codec.starter_profile()
	profile["player_name"] = "Sauvé"
	_write_text(TEST_PATH, JSON.stringify({"save_version": Codec.VERSION, "inventory": {}}))
	_write_text(archive, "ancien fichier endommagé")
	_write_text(temporary, JSON.stringify(profile))
	var player := PlayerModel.new(TEST_PATH)
	player.load_save()
	_check(player.profile_load_error == OK and player.player_name == "Sauvé"
		and "récupéré" in player.profile_load_notice and not FileAccess.file_exists(temporary),
		"un JSON incomplet laisse la place au profil temporaire complet")
	_check(FileAccess.get_file_as_string(archive) == "ancien fichier endommagé"
		and FileAccess.file_exists(archive + ".1"), "chaque original endommagé est conservé")
	_write_text(TEST_PATH, "{}")
	_write_text(temporary, "{}")
	player.load_save()
	_check("archivé" in player.profile_load_notice and player.player_name == "Joueur"
		and FileAccess.file_exists(archive + ".2") and FileAccess.file_exists(temporary + Storage.UNREADABLE_SUFFIX),
		"deux copies incomplètes sont archivées avant de proposer un profil neuf")
	player.free()
	for path in [archive + ".1", archive + ".2", temporary + Storage.UNREADABLE_SUFFIX]:
		DirAccess.remove_absolute(path)
	_remove_test_files()


func _test_blocked_recovery() -> void:
	var temporary := TEST_PATH + Storage.TEMP_SUFFIX
	var previous := JSON.stringify(Codec.starter_profile())
	DirAccess.make_dir_absolute(TEST_PATH)
	_write_text(temporary, previous)
	var player := PlayerModel.new(TEST_PATH)
	player.load_save()
	_check(player.profile_load_error != OK and player.save() == player.profile_load_error
		and FileAccess.get_file_as_string(temporary) == previous,
		"une restauration bloquée garde la copie complète et suspend les écritures")
	player.free()
	DirAccess.remove_absolute(TEST_PATH)
	_remove_test_files()


func _write_text(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _remove_test_files() -> void:
	for path in [TEST_PATH, TEST_PATH + Storage.TEMP_SUFFIX, TEST_PATH + Storage.UNREADABLE_SUFFIX]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
