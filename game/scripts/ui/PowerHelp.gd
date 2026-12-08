## Légende commune aux règles et à l’aide des dieux. Les valeurs viennent du moteur.
extends RefCounted

const Effects := preload("res://scripts/domain/MonsterEffects.gd")
const Badge := preload("res://scripts/ui/PowerBadge.gd")
const MIASMA_AXIS_RULE := " perdent 1 de force par face avant l’attaque, même au-delà d’une case bloquée. Le malus dure tant que la source reste dans son camp et que la cible reste adverse. La vague ne touche pas les cartes posées plus tard. Les boucliers restent actifs."

const BY_GOD := {
	"veskar": ["fortune", "coin_horizontal", "coin_vertical"],
	"nerava": ["weaken_adjacent", "weaken_row", "weaken_column"],
	"kharun": ["shield"],
	"ilyr": ["long"],
	"sylkha": ["swarm", "swarm_advanced"],
	"enigma": ["theft"],
}

const ENTRIES := {
	"fortune": ["Lames aléatoires",
		"À la pose, les lames roses vont au hasard sur les faces qui ont de la place. La carte indique leur nombre. Chaque lame rose coûte {random_cost} point."],
	"coin_horizontal": ["Pile ou face horizontal",
		"À la pose, une chance sur deux d’échanger la gauche et la droite avant l’attaque."],
	"coin_vertical": ["Pile ou face vertical",
		"À la pose, une chance sur deux d’échanger le haut et le bas avant l’attaque."],
	"weaken_row": ["Miasme de rangée", "À la pose, les ennemis déjà présents sur la même rangée" + MIASMA_AXIS_RULE],
	"weaken_column": ["Miasme de colonne", "À la pose, les ennemis déjà présents sur la même colonne" + MIASMA_AXIS_RULE],
	"weaken_adjacent": ["Miasme",
		"À la pose, les ennemis déjà présents sur les cases voisines perdent 1 de force par face avant l’attaque. Les Miasmes se cumulent. Le malus dure tant que la source reste dans son camp et que la cible reste adverse. Les cartes posées ensuite restent indemnes."],
	"shield": ["Bouclier",
		"Chaque bouclier coûte {shield_cost} point et ajoute 1 en défense sur sa face. Avec 2 lames et 1 bouclier, la face attaque à 2 et défend à 3."],
	"long": ["Horizon · Lames longues",
		"Au contact, toutes les lames comptent. À distance, seules les bleues frappent. Elles traversent le vide, les alliés et les cibles capturées. Un ennemi qui résiste ou une case bloquée arrête le tir."],
	"swarm": ["Essaim · +{swarm}",
		"Dans le camp de Sylkha, les monstres Essaim qui se touchent par les côtés forment un groupe. Chaque membre apporte {swarm} lame à chacun, lui compris, dans une place libre. Les lames restent sur leur face tant que leur donneur fait partie du groupe. Un monstre isolé ne gagne rien."],
	"swarm_advanced": ["Essaim offensif · +{swarm}",
		"Chaque membre apporte {swarm} lame à chacun. Les cartes de palier 3 ou 4 placent leurs nouvelles lames en priorité vers les ennemis voisins, puis vers les cases libres. Les lames déjà placées gardent leur face tant que leur donneur fait partie du groupe. Deux membres donnent deux lames vertes, ce qui peut faire passer une attaque de 2 à 4."],
	"theft": ["Pillage",
		"Une capture rapporte un bouclier par lame active ou bouclier de la face adverse. Une égalité au contact en rapporte la moitié, arrondie au supérieur. Les gains des différentes faces se cumulent. Les boucliers vont sur les autres faces, en priorité vers une case libre, puis occupée, puis vers le bord ou une case bloquée. La cible garde ses symboles."],
}


static func title(kind: String) -> String:
	return _format(ENTRIES[kind][0])


static func description(kind: String) -> String:
	return _format(ENTRIES[kind][1])


static func _format(value: String) -> String:
	return value.format({
		"random_cost": UIFormat.cost(MonsterCostRules.RANDOM_BLADE_COST),
		"shield_cost": UIFormat.cost(MonsterCostRules.SHIELD_COST),
		"long_cost": UIFormat.cost(MonsterCostRules.LONG_BLADE_COST),
		"swarm": Effects.SWARM_BLADES_PER_MEMBER,
	})


static func make_badge(kind: String, tint: Color, count: int, height: float) -> Control:
	var badge := Badge.new()
	badge.kind = kind
	badge.color = tint
	badge.count = count
	badge.custom_minimum_size = Vector2(height * (1.6 if count > 0 else 1.0), height)
	badge.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	return badge
