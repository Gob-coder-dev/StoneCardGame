## Extension en mémoire, sans sauvegarde, sans toucher au manifeste livré.
extends "res://tests/support/CombatTestSuite.gd"

const Codec := preload("res://scripts/data/PlayerSaveCodec.gd")
const Catalog := preload("res://scripts/ui/presentation/CollectionCatalog.gd")
const Laboratory := preload("res://scripts/ui/presentation/LaboratoryCatalog.gd")
const Choices := preload("res://scripts/ui/presentation/GodChoices.gd")
const Bosses := preload("res://scripts/application/campaign/BossChallenges.gd")
const Secrets := preload("res://scripts/domain/quests/PantheonSecrets.gd")
const EXTRA := "test_extension"
const CARD := "test_revenant_n1"
const LINEAGE := "test_revenant"


func run() -> void:
	_routes()
	_catalog_problems()
	var previous := Codec.starter_profile()
	previous["inventory"]["souls_by_family"]["veskar"] = 42
	previous["pantheon"] = {"veskar": ["nerava"]}
	previous["quests"] = {"claimed": {"family_sets:veskar": 1}}
	var original := DivineCatalog._data()
	var god := MonsterLoader.get_god("kharun")
	god["id"] = EXTRA
	god["name"] = "Dieu fictif"
	MonsterLoader._gods[EXTRA] = god
	MonsterLoader._gods_list.append(god)
	DivineCatalog._catalog = original.duplicate(true)
	DivineCatalog._catalog["families"][EXTRA] = original["families"]["kharun"].duplicate(true)
	var card := MonsterLoader.get_monster("chevalier_sans_visage_n1")
	card["id"] = CARD
	card["god_id"] = EXTRA
	MonsterLoader._index_monster(card, LINEAGE, 1, 1)
	# Aucun await entre l'installation et la restauration des index.
	_extension()
	_old_profile(previous)
	MonsterLoader._monsters_list.pop_back()
	MonsterLoader._monsters.erase(CARD)
	MonsterLoader._lineages.erase(LINEAGE)
	DivineCatalog._catalog = original
	MonsterLoader._gods_list.pop_back()
	MonsterLoader._gods.erase(EXTRA)


func _routes() -> void:
	var valid := true
	for destination in GameRoutes.MOBILE:
		valid = valid and ResourceLoader.exists(GameRoutes.resolve(destination), "PackedScene")
	_check(valid and GameRoutes.resolve("absent").is_empty(), "Navigation : destinations mobiles valides")
	_check(GameRoutes.resolve(ScreenId.COLLECTION, {ScreenId.COLLECTION: "autre"}) == "autre"
		and GameRoutes.resolve(ScreenId.COLLECTION) == GameRoutes.COLLECTION,
		"Navigation : résoudre une autre disposition ne change pas la table mobile")


func _catalog_problems() -> void:
	var gods := MonsterLoader.get_all_gods()
	var raw := DivineCatalog._data().duplicate(true)
	_check(raw["original"] == Codec.MigrationV16.FAMILIES,
		"Catalogue : ordre et identifiants du marathon historique conservés")
	_check(DivineCatalog.problems(raw, gods).is_empty(), "Catalogue : familles et illustrations présentes")
	raw["families"]["veskar"]["powers"].append("inconnu")
	raw["campaign"].append("intrus")
	raw["pantheon"].append("ilyr")
	_check(DivineCatalog.problems(raw, gods).size() == 3, "Catalogue : pouvoirs, références et doublons contrôlés")
	for id in DivineCatalog.ids(DivineCatalog.PANTHEON):
		_check(Bosses.supports_god(id) and FileAccess.file_exists(Bosses.BOSS_PATH % id),
			"Panthéon : modèle et encodage disponibles pour %s" % id)


func _extension() -> void:
	var all := MonsterLoader.get_all_gods()
	_check(DivineCatalog.problems(DivineCatalog._data(), all).is_empty()
		and DivineCatalog.powers(EXTRA) == ["shield"]
		and SoulDisplay.icon(EXTRA) == SoulDisplay.icon("kharun"), "Extension : emblème et aide réutilisés")
	var cards := Catalog.ordered(EXTRA, 4, Catalog.SortMode.FAMILY)
	_check(cards[0]["id"] == CARD and PlayerInventory.family_ids().has(EXTRA),
		"Extension : la collection propose la forme disponible et les cartes neutres")
	var inventory := PlayerInventory.new()
	var entries := Laboratory.cards(inventory, EXTRA, Laboratory.Filter.NEW)
	_check(entries.size() == 1 and entries[0]["lineage"] == LINEAGE
		and Laboratory.cards(inventory, EXTRA, Laboratory.Filter.OWNED).is_empty(),
		"Extension : catalogue et filtres du laboratoire")
	_check(Choices.free_combat(false).any(func(item): return item["id"] == EXTRA)
		and not Choices.collection().any(func(item): return item["id"] == EXTRA),
		"Extension : disponible en combat libre, verrouillée sur le profil")
	var campaign: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/campaign/campaign_v2.json"))
	_check(CampaignValidator.problems(campaign).is_empty() and not Bosses.supports_god(EXTRA),
		"Extension : le marathon reste valide et aucun modèle n'est inventé")
	_check(EXTRA not in DivineCatalog.ids(DivineCatalog.CAMPAIGN), "Extension : campagne sur inscription")
	DivineCatalog._catalog["campaign"].append(EXTRA)
	_check(CampaignValidator.problems(campaign).is_empty() and EXTRA not in DivineCatalog.ids(DivineCatalog.ORIGINAL),
		"Extension : la campagne peut accueillir le dieu sans agrandir le marathon")
	var progress := {}
	var ids := DivineCatalog.ids(DivineCatalog.PANTHEON)
	for id in ids:
		progress[id] = ids
	_check(Secrets.unlocked(progress, 1) == 2, "Extension : l'objectif des médailles reste atteint")
	var quests: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(QuestConfig.PATH))
	var fixed := QuestConfig.expand_groups(quests)
	_check(QuestConfig.expand_groups(fixed) == fixed, "Quêtes : les paliers numériques restent stables")
	var historical := QuestConfig.definition("gods_unlocked")
	_check(QuestRules.threshold(historical, 0) == 6 and QuestRules.reward(historical, 0)["souls"].size() == 6
		and QuestRules.reward(historical, 0)["souls"]["veskar"] == 60, "Quêtes : seuil et montant d’origine")
	_check(QuestConfig.problems(fixed).is_empty(), "Extension : les récompenses historiques restent valides")
	var dynamic := QuestConfig.expand_groups({"unique": [{"metric": "gods_unlocked",
		"god_group": "all", "tiers": [{"threshold": "group_size", "souls_per_god": 5}]}]})
	var per_family := QuestConfig.expand_groups({"unique": [{"metric": "family_sets",
		"god_group": "all", "tiers": [{"threshold": "family_size", "souls_per_god": 5}]}]})
	var definition: Dictionary = per_family["unique"][0]
	_check(QuestRules.family_target(definition, EXTRA) == 1 and QuestRules.family_target(definition, "veskar") == 12,
		"Extension : les familles ont des objectifs distincts selon leur taille")
	var tier: Dictionary = dynamic["unique"][0]["tiers"][0]
	_check(tier["threshold"] == all.size() and tier["souls_by_family"][EXTRA] == 5,
		"Extension : une quête dynamique inclut la nouvelle famille")


func _old_profile(previous: Dictionary) -> void:
	var upgraded := Codec.decode(previous)
	_check(Codec.is_complete(previous) and Codec.is_complete(upgraded)
		and upgraded["inventory"]["souls_by_family"][EXTRA] == 0
		and upgraded["decks_by_god"][EXTRA] == [[], [], []],
		"Extension : ouverture de l'ancien profil et création des emplacements vides")
	_check(upgraded["inventory"]["souls_by_family"]["veskar"] == 42
		and upgraded["quests"] == previous["quests"] and upgraded["pantheon"] == previous["pantheon"]
		and Codec.decode(upgraded) == upgraded, "Extension : soldes, reçus et médailles stables à la relecture")
	upgraded["inventory"]["souls_by_family"].erase(EXTRA)
	previous["inventory"]["souls_by_family"].erase("veskar")
	_check(not Codec.is_complete(upgraded) and not Codec.is_complete(previous),
		"Extension : une monnaie manquante dans une banque existante reste une erreur")
