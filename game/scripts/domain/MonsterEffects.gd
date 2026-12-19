## Identifiants des pouvoirs déclarés dans le champ "effects" des catalogues de monstres.
## Moteur, interface et validation lisent ces constantes au lieu de recopier
## les textes ; ContentValidator signale tout identifiant absent de ALL.
extends RefCounted

## Déclin : à la pose, le Miasme affaiblit de 1 les voisines adverses présentes.
const WEAKEN_ADJACENT := "weaken_adjacent"
## Déclin : vagues du Miasme sur un axe entier, déclenchées à la pose.
const WEAKEN_ROW := "weaken_row"
const WEAKEN_COLUMN := "weaken_column"
## Essaim : aura de groupe entre monstres Essaim alliées reliées.
const SWARM := "swarm"
## Pillage : la force vaincue ou une partie de la force égalée donne des boucliers.
const ANTI_POWER := "anti_power"
const SHIELD_THEFT := "shield_theft"

## Valeurs de gameplay partagées par les systèmes et leurs légendes visuelles.
const SWARM_BLADES_PER_MEMBER := 1

## Pouvoirs de la famille Déclin : une carte n'en porte qu'un seul.
const DECLINE: Array[String] = [WEAKEN_ADJACENT, WEAKEN_ROW, WEAKEN_COLUMN]
const ALL: Array[String] = [WEAKEN_ADJACENT, WEAKEN_ROW, WEAKEN_COLUMN, SWARM, SHIELD_THEFT, ANTI_POWER]


static func swarm_prioritizes_attack(tier: int) -> bool:
	return tier >= 3
