## Parcours transactionnels et débuts de campagne du laboratoire.
extends "res://tests/support/CombatTestSuite.gd"

const Fixture := preload("res://tests/support/PlayerProfileFixture.gd")


func run() -> void:
	var fixture := Fixture.new()
	PlayerData.reset_to_starter_profile()
	_check(EconomyConfig.problems().is_empty() and QuestConfig.problems().is_empty(),
		"les catalogues du labo et des quêtes sont cohérents")
	_check(PlayerData.get_active_deck().size() == 5 and PlayerData.unlocked_god_ids().is_empty(),
		"un profil neuf commence avec les cinq neutres et sans dieu")
	var economy := EconomyService.new()
	_check(EconomyService.missing_souls_message(1) == "Il te manque 1 âme."
		and EconomyService.missing_souls_message(2) == "Il te manque 2 âmes.",
		"le labo accorde le nombre d’âmes manquantes")
	var inventory := PlayerInventory.from_dict(PlayerData.inventory_dict())
	_check(inventory.credit({"neutral": 100, "veskar": 18}), "crédit des deux familles")
	_check(not inventory.credit({"neutral": 4, "inconnue": 3}) and inventory.balance("neutral") == 100,
		"un versement invalide est rejeté en entier")
	var exclusive := "la_machine_a_malchance"
	inventory.pending_card_rewards[exclusive] = true
	_check(PlayerData.commit_inventory(inventory) == OK, "profil de test enregistré")
	_check(not economy.open_section("sylkha").get("ok", false), "le solde neutre ne finance pas un dieu")
	var opening := economy.open_section("veskar")
	_check(opening.get("ok", false) and PlayerData.has_unlocked_god("veskar") \
		and PlayerData.souls("veskar") == 8 and PlayerData.souls() == 100,
		"la section débite les âmes du dieu et le débloque")
	_check(PlayerData.owns_monster(MonsterLoader.variant_id(exclusive, 1)) \
		and PlayerData.pending_card_reward_count() == 0, "la section libère les cartes du coffre")
	var lineage := ""
	for monster in MonsterLoader.get_all_monsters():
		var id := str(monster["id"])
		if MonsterLoader.monster_affinity(id) == "veskar" and MonsterLoader.monster_rarity(id) == "common":
			lineage = MonsterLoader.monster_lineage(id)
			if not QuestConfig.is_exclusive_lineage(lineage):
				break
	_check(economy.improve_card(lineage, 0).get("ok", false) and PlayerData.souls("veskar") == 2,
		"une initiation finance l’ouverture et une commune ciblée")
	_check(not economy.improve_card(lineage, 0).get("ok", false) and PlayerData.souls("veskar") == 2,
		"une seconde validation de la création ne débite rien")
	_check(economy.improve_card("gueule_de_travers", 1).get("ok", false) and PlayerData.souls() == 76,
		"une évolution débite le prix du palier et conserve l’ancienne forme")
	_check(not economy.improve_card("gueule_de_travers", 2).get("ok", false),
		"une commune de niveau 3 attend la puissance 3")
	var ready := CampaignContext.get_service()
	var first := CampaignRewardService.amounts(ready.node("init_veskar"), true)
	var replay := CampaignRewardService.amounts(ready.node("init_veskar"), false)
	_check(first == {"neutral": 8, "divine": 36} and replay == {"neutral": 2, "divine": 9},
		"une revanche verse le quart du nouveau barème")
	var late := CampaignRewardService.amounts(ready.node("final_01"), true)
	_check(late == {"neutral": 150, "divine": 100}
		and CampaignRewardService.amounts(ready.node("final_01"), false) == {"neutral": 14, "divine": 8},
		"la prime du marathon est exclue des revanches")
	var reward := CampaignRewardService.prepare_victory(PlayerData.inventory_dict(), null,
		ready, "init_veskar", true, 1, "veskar")
	_check(PlayerData.commit_inventory(reward["inventory"]) == OK,
		"le premier versement de l’initiation est enregistré")
	var duplicate := CampaignRewardService.prepare_victory(PlayerData.inventory_dict(), null,
		ready, "init_veskar", false, 1, "veskar")
	_check(duplicate["receipt"]["already_applied"] and duplicate["receipt"]["souls"].is_empty(),
		"le résultat de la première tentative ne paie pas une seconde fois au tarif de revanche")
	var new_attempt := CampaignRewardService.prepare_victory(PlayerData.inventory_dict(), null,
		ready, "init_veskar", false, 2, "veskar")
	_check(int(new_attempt["receipt"]["souls"]["veskar"]) == 9,
		"une vraie revanche possède un paiement distinct")
	fixture.restore()
