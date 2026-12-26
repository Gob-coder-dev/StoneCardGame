## Indicateurs du profil sans dépendance envers la composition des panneaux.
extends RefCounted


static func progression() -> Array:
	var rows := []
	var service := CampaignContext.get_service()
	if service == null or not service.is_ready():
		rows.append(["Campagne", "Indisponible"])
		return rows
	var completed := 0
	var bosses := 0
	var boss_total := 0
	var mini_bosses := 0
	var mini_total := 0
	for node in service.graph().nodes():
		var done := service.is_completed(node.id)
		completed += 1 if done else 0
		if node.is_boss():
			boss_total += 1
			bosses += 1 if done else 0
		if node.is_mini_boss():
			mini_total += 1
			mini_bosses += 1 if done else 0
	rows.append(["Niveaux terminés", "%d / %d" % [completed, service.graph().nodes().size()]])
	rows.append(["Boss vaincus", "%d / %d" % [bosses, boss_total]])
	rows.append(["Mini-boss vaincus", "%d / %d" % [mini_bosses, mini_total]])
	return rows


static func collection() -> Array:
	var rows := []
	var owned := 0
	var evolved := 0
	var evolvable := 0
	var lineages := MonsterLoader.lineage_ids()
	var secret_level := int(PlayerData.card_entry(MonsterLoader.SECRET_LINEAGE)["unlocked_level"])
	if secret_level > 0:
		lineages.append(MonsterLoader.SECRET_LINEAGE)
	for lineage_id in lineages:
		var level := int(PlayerData.card_entry(lineage_id).get("unlocked_level", 0))
		var maximum := secret_level if lineage_id == MonsterLoader.SECRET_LINEAGE else MonsterLoader.lineage_max_level(lineage_id)
		owned += 1 if level > 0 else 0
		if maximum > 1:
			evolvable += 1
			evolved += 1 if level >= maximum else 0
	rows.append(["Lignées obtenues", "%d / %d" % [owned, lineages.size()]])
	rows.append(["Dieux débloqués", "%d / %d" % [PlayerData.unlocked_god_ids().size(), MonsterLoader.get_all_gods().size()]])
	rows.append(["Lignées entièrement évoluées", "%d / %d" % [evolved, evolvable]])
	return rows
