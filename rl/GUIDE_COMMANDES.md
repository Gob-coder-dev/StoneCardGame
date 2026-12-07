# Guide des commandes — SamStone RL

Les commandes se lancent depuis `rl/`. Définir `GODOT_BIN` dans les terminaux
qui lancent Godot.

## Installation et vérification

Utiliser Python 3.11. Choisir `requirements-cpu.lock` pour le CPU ou
`requirements-directml.lock` pour DirectML sous Windows. Dans le YAML, régler
`device` sur `cpu` ou `directml` selon le verrou installé.

```powershell
py -3.11 -m venv .venv311
.\.venv311\Scripts\python.exe -m pip install -r requirements-directml.lock
.\.venv311\Scripts\python.exe -m pip install --no-build-isolation --no-deps -e .
$env:GODOT_BIN = "C:\chemin\vers\Godot_v4.7.2-stable_win64.exe"
.\.venv311\Scripts\python.exe scripts\check_environment.py --strict-lock
.\.venv311\Scripts\python.exe -m ruff check src scripts tests
.\.venv311\Scripts\python.exe -m pytest -q
```

Le pont exécute Godot avec des données utilisateur temporaires. Après une
modification des classes Godot, importer le projet dans l’éditeur pour
régénérer son cache de classes avant de lancer les commandes en headless.

## Checkpoints et reprises

`--resume` restaure les poids, Adam et les compteurs d’un run. Les parties
incomplètes redémarrent. `--allow-python-source-change` autorise les changements
de sources Python compatibles. Un changement des règles ou du catalogue
demande une nouvelle évaluation.

En phase 4, `--weights-only` importe les poids dans un nouveau dossier.
En phase 5, `--adapt-from` initialise un nouveau run à partir d’un checkpoint
entraîné, avec un nouvel optimiseur. Il utilise aussi le fichier
`phase4_baseline.pt` du run source. Les checkpoints certifiés associent les
poids exacts à leur rapport, à leur catalogue et à leur arbitre Godot.

## Phase 4 — politique universelle

```powershell
.\.venv311\Scripts\python.exe -u -m samstone_rl.training.ppo_cleanrl `
  --config configs\ppo_phase4_vectorized.yaml --quiet
```

Cette commande crée `runs/ppo_phase4_aligned_v3`. Pour reprendre un run compatible
à cet emplacement, ajouter `--resume runs\ppo_phase4_aligned_v3\latest.pt`.
Pour importer les poids d’un ancien run, passer son checkpoint avec
`--resume` et ajouter `--weights-only` en visant un dossier de sortie neuf
dans la configuration.

La collecte utilise Python. Les paliers et le tournoi final sont évalués
dans Godot. Le programme écrit `phase4_status.json` et, après validation,
`phase4_validated.pt`. Veskar doit atteindre au moins 60 % de victoires et au
plus 20 % de défaites dans les évaluations qui lui sont dédiées.

## Phase 5 — champion et candidat

Partir d’une phase 4 certifiée pour les règles et le catalogue courants.

```powershell
.\.venv311\Scripts\python.exe -u -m samstone_rl.training.ppo_self_play `
  --config configs\ppo_self_play_v2.yaml `
  --phase4 runs\ppo_phase4_aligned_v3\phase4_validated.pt --quiet
```

Pour reprendre, remplacer `--phase4 …` par
`--resume runs\ppo_self_play_v2\latest.pt`. Lire `phase5_status.json` pour
suivre le palier. Le programme produit `phase5_validated.pt` après la validation
finale. Un plateau ou un budget épuisé arrête aussi le programme.

Pour générer un profil avec des decks de quatre à huit cartes de famille,
validés par Godot, lancer la commande suivante. Le profil de sortie peut
servir à une adaptation avec `--adapt-from`.

```powershell
.\.venv311\Scripts\python.exe scripts\generate_phase5_deck_pools.py --include-pure
```

## Suivi

Adapter `$run` au dossier du run à suivre.

```powershell
$run = 'runs\ppo_self_play_v2'
.\.venv311\Scripts\python.exe -m tensorboard.main --logdir "$run\tensorboard" --port 6006
```

Ouvrir un autre terminal pour suivre les erreurs et la progression.

```powershell
$run = 'runs\ppo_self_play_v2'
.\.venv311\Scripts\python.exe scripts\monitor_training.py $run --follow --interval 5
```

TensorBoard est accessible sur [localhost:6006](http://localhost:6006).

## Phase 6 — recherche de decks

`configs/deck_evolution.yaml` contient les six adversaires de référence,
les budgets de recherche et les seuils finaux. La recherche teste des decks
de quatre à huit cartes de famille, dans la limite de 80 points.

Avec un checkpoint de phase 5 certifié, lancer la recherche pour les six dieux.

```powershell
.\scripts\phase6_equilibrage.ps1
```

Le lanceur accepte `-Checkpoint`, `-Output` et `-PreviousReports`. L’option
`-RapportPhase5` soumet le rapport d’évaluation d’un candidat de phase 5 à
la vérification d’admission. Par défaut,
il lit `runs/ppo_self_play_v2/phase5_validated.pt` et écrit dans
`runs/deck_evolution`. Relancer avec le même checkpoint, la même configuration
et le même dossier reprend l’évolution et les matchs mis en cache.

### Référence pour la prochaine recherche

`artifacts/equilibrage_reference/latest.pt` est le checkpoint issu de la mini
phase 5 de 300 mises à jour. Le dossier contient les rapports des six
finalistes et les résultats des tournois avant et après l’adaptation.

Ce checkpoint s’utilise avec `--pilot` dans `run_deck_evolution.py`.
`--seed-finalists` propose les decks d’un rapport antérieur comme candidats.
`--quick` réduit le budget pour un essai technique. Le lanceur permet de
reprendre les finalistes de référence pour une recherche rapide ciblée.

```powershell
.\scripts\phase6_equilibrage.ps1 -PiloteRapide -Dieux ilyr,sylkha,nerava
```

Les rapports sont écrits dans `runs/deck_evolution_pilote/reports`.
Pour un tournoi Godot
avec une politique figée, utiliser `scripts/run_balance_tournament.py` avec
`--checkpoint` et `--deck-run`. Le script accepte plusieurs dossiers de decks
par ordre de priorité et utilise les références de `deck_evolution.yaml`.

## Spécialiser et exporter

La spécialisation exige un checkpoint de phase 5 certifié et les rapports
officiels de recherche validés pour les six dieux. Exemple pour Veskar.

```powershell
.\.venv311\Scripts\python.exe scripts\build_boss_roster.py `
  runs\deck_evolution\reports runs\ppo_self_play_v2\phase5_validated.pt
.\.venv311\Scripts\python.exe scripts\train_boss.py veskar `
  --universal runs\ppo_self_play_v2\phase5_validated.pt
.\.venv311\Scripts\python.exe scripts\validate_boss.py veskar `
  runs\boss_specialists\veskar\best.pt
.\.venv311\Scripts\python.exe scripts\export_policy.py `
  runs\boss_specialists\veskar\boss_veskar_validated.pt `
  --output artifacts\bosses\veskar.sspolicy
```

Le registre, le deck, la politique et le contrat du jeu doivent correspondre.
Mesurer la latence et la mémoire sur le téléphone cible avant activation.

## Archives locales

`archive_rl/` contient les anciens runs, les résultats des expériences et
leurs lanceurs. Chaque dossier d’archive reprend l’arborescence d’origine de
`rl/`. Pour reprendre un ancien run, restaurer son dossier complet et utiliser
le profil correspondant. Les archives et les nouvelles sorties sont ignorées
par Git.
