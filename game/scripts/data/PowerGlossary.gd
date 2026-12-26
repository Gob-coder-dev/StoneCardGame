## Textes indexés par le symbole du pouvoir. Les valeurs sont interpolées par la présentation.
extends RefCounted

const MIASMA_DURATION := " Le malus suit la cible si elle change de camp. Il disparaît si la source est capturée."
const MIASMA_AXIS_RULE := " perdent 1 de force par face avant l’attaque, même au-delà d’une case bloquée." + MIASMA_DURATION + " La vague ne touche pas les cartes posées plus tard. Les boucliers restent actifs."

const SWARM_RULE := "Au contact d’une carte Essaim alliée, cette carte gagne {swarm} lame d’attaque par carte reliée."

const ENTRIES := {
	"anti_power": ["Anti-pouvoir",
		"À la pose, avant l’attaque, neutralise les pouvoirs des monstres adverses adjacents jusqu’à la fin de la manche."],
	"fortune": ["Lames aléatoires",
		"À la pose, les lames roses vont au hasard sur les faces qui ont de la place. La carte indique leur nombre."],
	"coin_horizontal": ["Pile ou face horizontal",
		"À la pose, une chance sur deux d’échanger la gauche et la droite avant l’attaque."],
	"coin_vertical": ["Pile ou face vertical",
		"À la pose, une chance sur deux d’échanger le haut et le bas avant l’attaque."],
	"weaken_row": ["Miasme de rangée", "À la pose, les ennemis déjà présents sur la même rangée" + MIASMA_AXIS_RULE],
	"weaken_column": ["Miasme de colonne", "À la pose, les ennemis déjà présents sur la même colonne" + MIASMA_AXIS_RULE],
	"weaken_adjacent": ["Miasme",
		"À la pose, les ennemis déjà présents sur les cases voisines perdent 1 de force par face avant l’attaque. Les Miasmes se cumulent." + MIASMA_DURATION + " Les cartes posées ensuite restent indemnes."],
	"shield": ["Bouclier",
		"Chaque bouclier ajoute 1 en défense sur sa face. Avec 2 lames et 1 bouclier, la face attaque à 2 et défend à 3."],
	"long": ["Horizon · Lames longues",
		"Au contact, toutes les lames comptent. À distance, seules les bleues frappent. Elles traversent le vide, les alliés et les cibles capturées. Un ennemi qui résiste ou une case bloquée arrête le tir."],
	"swarm": ["Essaim · +{swarm}",
		SWARM_RULE + " Les lames sont placées au hasard."],
	"swarm_advanced": ["Essaim offensif · +{swarm}",
		SWARM_RULE + " Les lames sont placées en priorité vers les ennemis."],
	"theft": ["Pillage",
		"Une capture rapporte un bouclier par lame active ou bouclier de la face adverse. Une égalité au contact en rapporte la moitié, arrondie au supérieur. Les gains des différentes faces se cumulent. Les boucliers vont sur les autres faces, en priorité vers une case libre, puis occupée, puis vers le bord ou une case bloquée. La cible garde ses symboles."],
}
