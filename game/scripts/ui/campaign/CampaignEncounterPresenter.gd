## CampaignEncounterPresenter.gd
## Transforme un nœud de campagne en données d'affichage. Aucune rencontre
## n'est créée ici et aucune progression n'est lue ou modifiée.
class_name CampaignEncounterPresenter
extends RefCounted

const LAB_UPGRADE_ICON := preload("res://assets/ui/campaign/lab_upgrade.svg")
const ModeIcons := preload("res://scripts/ui/campaign/CampaignModeIcons.gd")
const OPPONENT_FIXED := "fixed"
const OPPONENT_RANDOM := "random"
const OPPONENT_PROFILE := "profile"
const OPPONENT_NEUTRAL := "neutral"
const OPPONENT_MARATHON := "marathon"
const BotIdentityModel := preload("res://scripts/data/BotIdentity.gd")
const GameModeRulesModel := preload("res://scripts/domain/GameModeRules.gd")
const SeriesRulesModel := preload("res://scripts/domain/SeriesRules.gd")
const CardPowerTierRulesModel := preload("res://scripts/domain/CardPowerTierRules.gd")

## Traduction courte des étoiles, pour que la difficulté de l'IA ne se confonde
## pas avec la puissance des cartes.
const STAR_WORDS: Array[String] = ["Débutant", "Facile", "Moyen", "Difficile", "Expert", "Stratège"]
const STAR_HINTS: Array[String] = [
	"L'adversaire fait des erreurs.",
	"L'adversaire joue simplement.",
	"L'adversaire joue correctement.",
	"L'adversaire joue bien.",
	"L'adversaire cherche le meilleur coup immédiat.",
	"L'adversaire évalue aussi ta riposte.",
]


static func summary(node: CampaignNode, player_god_id: String = "") -> Dictionary:
	if node == null:
		return {}
	var mode := ModeIcons.for_node(node)
	var theme_name := _god_name(node.theme_god_id)
	var generated_god_name := _god_name(node.generator_god_id())
	var opponent_label := opponent_god_label(node, player_god_id)
	var deck_label := _deck_label(node, generated_god_name)
	var accent := opponent_color(node).to_html()
	var stars := ai_stars(node)
	var tier := node.max_power_tier()
	var mode_label := ModeIcons.label(mode)
	var mode_description := GameModeRulesModel.mode_description(mode)
	var series_label := SeriesRulesModel.label(node.series_format())
	if node.is_marathon():
		mode_description = "Gardez le même deck. Une défaite met fin au marathon. En cas d’égalité, rejouez la manche."
		series_label = "%d victoires requises" % (node.marathon_rounds().size() + 1)
	elif mode == GameModeRulesModel.MODE_MIRROR and opponent_kind(node) == OPPONENT_NEUTRAL:
		mode_description = "Vous recevez le même deck neutre que le Pr. Stone."
	return {
		"id": node.id,
		"name": node.name,
		"chapter": node.chapter,
		"region": node.region,
		"type": node.type,
		"type_label": node.type_label(),
		"tutorial_id": node.tutorial_id,
		"opponent_label": opponent_label,
		"opponent_god_label": opponent_god_label(node, player_god_id),
		"opponent_god_id": opponent_god_id(node, player_god_id),
		"opponent_god_unknown": opponent_god_unknown(node, player_god_id),
		"player_god_id": player_god_id,
		"launch_problem": CampaignEncounterFactory.player_god_problem(node, player_god_id),
		"theme_god_id": node.theme_god_id,
		"theme_label": ("Inspiration : %s" % theme_name) if theme_name != "" else "",
		"mode": mode,
		"mode_label": mode_label,
		"mode_description": mode_description,
		"tier_label": CardPowerTierRulesModel.label(tier),
		"power_label": CardPowerTierRulesModel.short_label(tier),
		"power_description": CardPowerTierRulesModel.description(tier),
		"tier": tier,
		"stars": stars,
		"stars_word": stars_word(stars),
		"stars_hint": stars_hint(stars),
		"rewards": reward_summary(node),
		"technical_lines": technical_lines(node),
		"deck_label": deck_label,
		"series_label": series_label,
		"accent": accent,
		"requires_preparation": node.needs_preparation(),
		"is_mini_boss": node.is_mini_boss(),
		"is_boss": node.is_boss(),
		"is_tutorial": node.is_tutorial(),
	}


## Les modes générés peuvent imposer un dieu indépendamment du thème du chemin.
static func opponent_kind(node: CampaignNode) -> String:
	if node.is_marathon():
		return OPPONENT_MARATHON
	if node.game_mode() == GameModeRulesModel.MODE_MIRROR \
			and not node.mirror_fixed_deck().is_empty() and node.generator_god_id().is_empty():
		return OPPONENT_NEUTRAL
	if GameModeRulesModel.generates_loadout(node.game_mode()):
		return OPPONENT_RANDOM if node.generator_god_id().is_empty() else OPPONENT_FIXED
	if node.opponent_god_policy() == CampaignNode.GOD_PROFILE:
		return OPPONENT_PROFILE
	return OPPONENT_NEUTRAL if node.fixed_god_id().is_empty() else OPPONENT_FIXED


static func opponent_god_id(node: CampaignNode, player_god_id: String = "") -> String:
	if node == null:
		return ""
	if GameModeRulesModel.generates_loadout(node.game_mode()):
		return node.generator_god_id()
	if node.opponent_god_policy() == CampaignNode.GOD_PROFILE:
		return player_god_id
	return node.fixed_god_id()


static func opponent_god_label(node: CampaignNode, player_god_id: String = "") -> String:
	if node == null:
		return ""
	var god_id := opponent_god_id(node, player_god_id)
	match opponent_kind(node):
		OPPONENT_RANDOM:
			return "Dieu aléatoire"
		OPPONENT_PROFILE:
			return "Ton dieu" if god_id.is_empty() else "Ton dieu · %s" % _god_name(god_id)
		OPPONENT_FIXED:
			return _god_name(god_id)
	return BotIdentityModel.NEUTRAL_BOT_NAME


static func opponent_god_unknown(node: CampaignNode, player_god_id: String = "") -> bool:
	if node == null:
		return false
	var kind := opponent_kind(node)
	return kind == OPPONENT_RANDOM or (kind == OPPONENT_PROFILE and player_god_id.is_empty())


static func opponent_color(node: CampaignNode) -> Color:
	match opponent_kind(node):
		OPPONENT_FIXED:
			return Color(str(MonsterLoader.get_god(opponent_god_id(node)).get("color", "#a6a7b3")))
		OPPONENT_PROFILE:
			return Color("#8d8d8d")
		OPPONENT_MARATHON:
			return Color("#e6bc77")
		OPPONENT_RANDOM:
			return Color("#b7a8c9")
	return Color("#a6a7b3")


## Barème de la fiche : seule la précision de l'IA décide des étoiles,
## l'anticipation ajoute un cran. Le palier reste une puce séparée.
static func stars_word(stars: int) -> String:
	return STAR_WORDS[clampi(stars, 1, STAR_WORDS.size()) - 1]


static func stars_hint(stars: int) -> String:
	return STAR_HINTS[clampi(stars, 1, STAR_HINTS.size()) - 1]


static func stars_text(stars: int) -> String:
	return "★★★★★★" if stars == 6 else BotIdentityModel.stars_text(stars)


static func ai_stars(node: CampaignNode) -> int:
	if node == null:
		return 1
	var ai := node.ai_profile()
	if bool(ai.get("anticipation", false)):
		return 6
	var precision := clampf(float(ai.get("precision", 0.0)), 0.0, 1.0)
	var stars := 1
	if precision >= 0.78:
		stars = 5
	elif precision >= 0.55:
		stars = 4
	elif precision >= 0.35:
		stars = 3
	elif precision >= 0.15:
		stars = 2
	return stars


## Les mêmes jalons alimentent le badge de carte et la récompense de la fiche.
static func lab_upgrade(node_id: String) -> Dictionary:
	for gate in ContentGateConfig.get_config().get("gates", []):
		if gate.get("required_campaign_node", "") == node_id:
			return {"power": clampi(int(gate["lab_tier"]) - 1, 1, 3)}
	return {}


static func lab_upgrade_label(power: int) -> String:
	return "Amélioration du laboratoire (puissance %d)" % power


## Aperçu des deux versements possibles et de la pièce de première victoire.
static func reward_summary(node: CampaignNode) -> Dictionary:
	if node == null:
		return {}
	var cards: Array[String] = []
	for raw in node.reward_definition().get("card_rewards", []):
		var id := MonsterLoader.variant_id(str(raw["lineage_id"]), 1)
		if id != "":
			cards.append(id)
	return {"first": CampaignRewardService.amounts(node, true),
		"replay": CampaignRewardService.amounts(node, false), "cards": cards,
		"lab_upgrade": lab_upgrade(node.id), "marathon": node.is_marathon()}


## La fiche masque les valeurs par défaut (FT1, plateau 4 × 4, deck fixe de
## huit cartes). Un boss ou un mini-boss reste l'exception : ses détails sont
## annoncés parce qu'ils font partie de la rencontre signée.
static func technical_lines(node: CampaignNode) -> Array[String]:
	var lines: Array[String] = []
	if node == null:
		return lines
	if node.is_marathon():
		lines.append("Pr. Stone, puis les six dieux")
		lines.append("%d victoires requises" % (node.marathon_rounds().size() + 1))
		return lines
	var signature := node.is_boss() or node.is_mini_boss()
	var deck := _deck_label(node, _god_name(node.generator_god_id()))
	if deck != "" and (signature or node.opponent_deck_policy() != CampaignNode.DECK_FIXED
			or node.fixed_deck().size() != DeckRules.DECK_SIZE):
		lines.append(deck)
	if signature or node.series_format() != SeriesRulesModel.SERIES_FT1:
		lines.append(SeriesRulesModel.label(node.series_format()))
	if signature or node.board_size() != GameState.DEFAULT_BOARD_SIZE:
		lines.append("Plateau %d × %d" % [node.board_size(), node.board_size()])
	if node.player_hand_size() != DeckRules.DECK_SIZE \
			or node.opponent_hand_size() != DeckRules.DECK_SIZE:
		lines.append("Main %d / %d cartes" % [
			node.player_hand_size(), node.opponent_hand_size()])
	return lines


static func _deck_label(node: CampaignNode, generated_god_name: String) -> String:
	match node.opponent_deck_policy():
		CampaignNode.DECK_FIXED:
			return "Deck fixe • %d cartes" % node.fixed_deck().size()
		CampaignNode.DECK_GENERATED:
			if generated_god_name == "":
				return "Deck généré selon la puissance"
			return "Deck généré — %s%s" % [generated_god_name,
				" pur" if node.generator_min_god_cards() >= DeckRules.DECK_SIZE else ""]
		CampaignNode.DECK_MIRRORED:
			return "Deck miroir fixe • %d cartes" % node.mirror_fixed_deck().size() \
				if not node.mirror_fixed_deck().is_empty() else "Deck identique généré pour les deux camps"
		CampaignNode.DECK_DRAFT:
			return "Draft local • 8 choix"
	return ""


static func _god_name(god_id: String) -> String:
	if god_id == "":
		return ""
	return str(MonsterLoader.get_god(god_id).get("name", god_id))
