# Guide de l’entraînement SamStone

Toutes les commandes se lancent depuis `rl/` dans PowerShell. Le tableau du
[README](README.md) donne les quatre entrées. Le
[plan technique](PLAN_DE_DEVELOPPEMENT.md) détaille les critères.

## Installer et vérifier

Utiliser Python 3.11. Les commandes ci-dessous installent la version CPU.
Pour le socle sur DirectML sous Windows, utiliser `requirements-directml.lock`
et `device: directml` dans la configuration. Le profil de socle livré
utilise DirectML par défaut. Régler `device: cpu` dans une copie de ce
profil et la passer avec `-Config` pour un poste CPU.

```powershell
py -3.11 -m venv .venv311
.\.venv311\Scripts\python.exe -m pip install -r requirements-cpu.lock
.\.venv311\Scripts\python.exe -m pip install --no-build-isolation --no-deps -e .
$env:GODOT_BIN = "C:\Program Files (x86)\godot\Godot_v4.7.2-stable_win64.exe"
.\.venv311\Scripts\python.exe scripts\check_environment.py --strict-lock --device cpu
```

Les lanceurs utilisent `.venv311` et `GODOT_BIN`. On peut indiquer un autre
exécutable Python 3.11 via `SAMSTONE_PYTHON`. Importer le projet dans Godot
avant le premier lancement ou après un déplacement du dépôt, pour régénérer
son cache de classes. Les processus headless isolent les données utilisateur.

## Lancer ou reprendre

Une même commande reprend les checkpoints et résultats du même dossier.
Utiliser `Ctrl+C` dans le terminal qui exécute le lanceur. La reprise repart
de la dernière sauvegarde enregistrée. Pour une nouvelle expérience,
choisir un dossier distinct avec `-Dossier`. Les options d’initialisation
s’appliquent à la première exécution dans ce dossier.

### 1 · Socle universel

```powershell
.\scripts\01_socle_universel.ps1
```

Le run est écrit dans `runs/01_socle_universel`. Lire `foundation_status.json`
pour suivre les paliers et la validation finale. Le résultat certifié se trouve
dans `foundation_validated.pt`. Pour repartir de poids compatibles avec un
nouvel optimiseur et de nouveaux compteurs, utiliser `-ImporterDepuis` dans
un dossier neuf. `-Silencieux` conserve les journaux et masque les messages
de progression du terminal.

Le socle historique conservé dans `artifacts/01_socle_universel` a obtenu sa
certification avec son catalogue et ses règles d’origine. Pour obtenir un
nouveau socle certifié, il peut servir d’initialisation.

```powershell
.\scripts\01_socle_universel.ps1 -ImporterDepuis artifacts\01_socle_universel\foundation_validated.pt
```

### 2 · Self-play

```powershell
.\scripts\02_self_play.ps1
```

Le lancement standard utilise le socle certifié de la phase 1 avec les règles
actuelles. Pour utiliser un autre socle compatible, passer `-Socle`. Le run
écrit `self_play_status.json` et, après la dernière promotion,
`self_play_validated.pt` dans `runs/02_self_play`.

Le checkpoint adapté utilisé par la dernière recherche est conservé dans
`artifacts/02_self_play/latest.pt`. C’est une référence pilote déjà entraînée
avec les règles actuelles. Pour l’adapter à nouveau dans un dossier distinct,
utiliser `-AdapterDepuis` avec le profil de decks souhaité.

```powershell
.\scripts\02_self_play.ps1 -Dossier runs\02_self_play_adaptation `
  -AdapterDepuis artifacts\02_self_play\latest.pt `
  -Config artifacts\02_self_play\config.yaml
```

### 3 · Recherche de decks

```powershell
.\scripts\03_recherche_decks.ps1
```

Le mode approfondi utilise la référence de self-play, les finalistes et le
calendrier du run `runs/03_recherche_decks/approfondie`. Il reprend les résultats
en cache. Le profil de référence prévoit 20 générations et 12 decks adverses.
Pour une nouvelle recherche approfondie, passer un autre `-Dossier`.
Le lanceur prépare son profil à partir de `configs/recherche_decks.yaml` et des
finalistes du dossier `-References`. Une fois généré, `config.yaml` fixe le
calendrier du run.

```powershell
.\scripts\03_recherche_decks.ps1 -Mode Rapide -Dieux veskar,ilyr
.\scripts\03_recherche_decks.ps1 -Mode Officielle
```

Le mode rapide réduit le budget. Le mode officiel exige un checkpoint certifié
de self-play, ou le candidat et son rapport vérifiés via `-Checkpoint` et
`-RapportSelfPlay`. Les résultats se trouvent dans le sous-dossier `reports`.

### 4 · Spécialisation des boss

```powershell
.\scripts\04_specialisation_boss.ps1
.\scripts\04_specialisation_boss.ps1 -Dieux veskar
```

Le mode pilote utilise les finalistes de la recherche approfondie conservée
et le même checkpoint de départ. Le registre de decks est figé au premier
lancement. Chaque dieu conserve son deck et reprend sous
`runs/04_specialisation_boss/pilote/<dieu>`. Lire
`specialization_status.json` pour savoir si le run entraîne, évalue, a validé
deux paliers ou atteint son budget. Les résultats de chaque tentative sont
dans `promotion_*.json`.

Le mode officiel utilise le checkpoint certifié de self-play et les rapports
officiels de recherche validés pour les six dieux. Après l’entraînement,
valider chaque politique dans Godot, puis exporter son checkpoint certifié.

```powershell
.\scripts\04_specialisation_boss.ps1 -Mode Officiel
.\.venv311\Scripts\python.exe scripts\validate_boss.py veskar `
  runs\04_specialisation_boss\officiel\veskar\best.pt
.\.venv311\Scripts\python.exe scripts\export_policy.py `
  runs\04_specialisation_boss\officiel\veskar\boss_veskar_validated.pt `
  --output artifacts\bosses\veskar.sspolicy
```

### Comparer généraliste et spécialistes

Le pilote peut reprendre les six decks d’un registre existant avec
`-DecksFixes`. Godot revérifie leur légalité et le nouveau registre fige le
checkpoint de départ. Le tournoi apparie les matchs en inversant les
politiques à terrain, decks et premier joueur identiques. Il rapporte les
duels miroir par dieu et les résultats des 36 confrontations, en comptant
un nul comme un demi-point.

```powershell
.\scripts\02_self_play.ps1 -Dossier runs\02_comparaison_boss `
  -AdapterDepuis artifacts\02_self_play\latest.pt `
  -Config artifacts\02_self_play\config.yaml

.\scripts\04_specialisation_boss.ps1 -Mode Pilote `
  -Dossier runs\04_specialisation_boss\comparaison `
  -DecksFixes runs\04_specialisation_boss\pilote\boss_roster.json `
  -Checkpoint runs\02_comparaison_boss\best.pt

.\.venv311\Scripts\python.exe -u scripts\compare_boss_policies.py `
  runs\04_specialisation_boss\comparaison --output runs\comparaison_boss
```

Le profil court de phase 2 s’arrête à son budget de 300 mises à jour.
Il fournit un généraliste pilote sélectionné par évaluation. Lancer la
phase 4 après la fin de ce run, puis attendre la fin des six
spécialisations. Le tournoi écrit `rapport.json`. La même commande
reprend les matchs déjà enregistrés après une interruption.

## Suivi et vérifications

Pour surveiller Véskar pendant la spécialisation, utiliser les commandes
suivantes dans deux terminaux.

```powershell
.\.venv311\Scripts\python.exe scripts\monitor_training.py `
  runs\04_specialisation_boss\pilote\veskar --follow
.\.venv311\Scripts\python.exe -m tensorboard.main `
  --logdir runs\04_specialisation_boss --port 6006
```

TensorBoard est accessible sur [localhost:6006](http://localhost:6006).
Les tests de régression se lancent avec `python -m pytest -q` dans
l’environnement installé. Définir `GODOT_BIN` pour inclure les intégrations
avec le moteur.

## Données conservées et anciens noms

| Données | Emplacement |
|---|---|
| Ancienne phase 4 certifiée · socle | `artifacts/01_socle_universel/` |
| Ancienne phase 5 utilisée par les six recherches · self-play | `artifacts/02_self_play/` |
| Ancienne phase 6A · dernier run profond, rapports et matchs | `runs/03_recherche_decks/approfondie/` |
| Ancienne phase 6B · spécialisation actuelle | `runs/04_specialisation_boss/pilote/` |

Les modèles, les rapports historiques et leurs empreintes sont conservés.
Les nouveaux checkpoints enregistrent les identifiants de rôle. Les lecteurs
interprètent les anciens noms dans leur contexte. Les validations officielles
restent liées à leur arbitre et à la provenance des poids.

### Convertir un ancien checkpoint pour DirectML

Les nouveaux fichiers `.pt` utilisent une archive de données sans pickle. Le
lecteur accepte ce format sur CPU et DirectML. Les anciens fichiers PyTorch
nécessitent un environnement séparé avec **PyTorch CPU 2.10 ou plus récent**
pour être lus en mode restreint. PyTorch 2.4.1, requis par DirectML, refuse
ces anciens fichiers.

Depuis `rl/`, avec l’environnement CPU récent et le package du projet installé
dans cet environnement, créer une copie compatible avec DirectML.

```powershell
python scripts/convert_checkpoint.py ancien.pt portable.pt
```

Le fichier source reste la référence des rapports historiques. La copie
possède une nouvelle empreinte de fichier et conserve ses tenseurs et
métadonnées. Utiliser cette copie comme source dans le nouveau run et suivre
les contrôles de provenance habituels.
