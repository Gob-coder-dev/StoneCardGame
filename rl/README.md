# SamStone RL

Entraînement hors ligne des six boss de SamStone. Python collecte les parties
et optimise les politiques avec PPO. Godot exécute les validations. Le format
de jeu est un plateau **4 × 4**, huit cartes par deck et 128 actions.

## Démarrer

Depuis `rl/`, installer Python 3.11 et Godot selon le
[guide d’installation et de reprise](GUIDE_COMMANDES.md). Chaque commande
reprend automatiquement son dossier de run si une sauvegarde y existe.

| Phase | Commande PowerShell | Sortie |
|---|---|---|
| 1 · Socle universel | `.\scripts\01_socle_universel.ps1` | Une politique entraînée contre les bots |
| 2 · Self-play | `.\scripts\02_self_play.ps1` | Une politique améliorée face à des champions figés |
| 3 · Recherche de decks | `.\scripts\03_recherche_decks.ps1` | Des decks classés et des rapports par dieu |
| 4 · Spécialisation des boss | `.\scripts\04_specialisation_boss.ps1` | Une politique par dieu avec un deck fixe |

Pour reprendre la campagne de boss de référence, lancer directement la
phase 4. Le checkpoint universel et les rapports de decks sont déjà ses entrées
par défaut. Ajouter `-Dieux veskar` pour ne reprendre que Véskar.

## Où trouver les fichiers

| Dossier | Contenu |
|---|---|
| `configs/` | Réglages des phases et profils de diagnostic |
| `scripts/` | Lanceurs, suivi, validation et export |
| `src/samstone_rl/` | Moteurs, PPO, ligue, évaluations et spécialisation |
| `tests/` | Contrats, parité avec Godot, reprise et export |
| `artifacts/` | Checkpoints de référence et rapports conservés localement |
| `runs/` | États d’avancement, checkpoints, métriques et résultats locaux |

Git ignore les données générées. Les [contrats et critères](PLAN_DE_DEVELOPPEMENT.md)
décrivent les validations et le lien entre un checkpoint, le catalogue, les règles
et le moteur Godot.
