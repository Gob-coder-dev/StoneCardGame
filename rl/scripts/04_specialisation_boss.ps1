param(
    [ValidateSet('Pilote', 'Officiel')]
    [string]$Mode = 'Pilote',
    [ValidateSet('veskar', 'nerava', 'kharun', 'ilyr', 'sylkha', 'enigma')]
    [string[]]$Dieux = @('veskar', 'nerava', 'kharun', 'ilyr', 'sylkha', 'enigma'),
    [string]$Config = 'configs\specialisation_boss.yaml',
    [string]$Dossier = '',
    [string]$Checkpoint = '',
    [string]$Rapports = '',
    [string]$DecksFixes = ''
)

$ErrorActionPreference = 'Stop'
Push-Location -LiteralPath (Split-Path -Parent $PSScriptRoot)
try {
    . (Join-Path $PSScriptRoot 'lib/commun.ps1')
    $python = Initialize-SamStone
    $pilot = $Mode -eq 'Pilote'
    if (-not $Dossier) { $Dossier = "runs\04_specialisation_boss\$($Mode.ToLowerInvariant())" }
    if (-not $Checkpoint) {
        $Checkpoint = if ($pilot) { 'artifacts\02_self_play\latest.pt' } else { 'runs\02_self_play\self_play_validated.pt' }
    }
    if ($DecksFixes -and (-not $pilot -or $Rapports)) {
        throw '-DecksFixes exige le mode Pilote et remplace -Rapports.'
    }
    if (-not $Rapports) {
        $Rapports = if ($pilot) { 'runs\03_recherche_decks\approfondie\reports' } else { 'runs\03_recherche_decks\officielle\reports' }
    }
    $output = Resolve-SamStonePath $Dossier
    $roster = Join-Path $output 'boss_roster.json'
    $rosterArgs = @()
    $modeArgs = @()
    if ($pilot) {
        $rosterArgs = @('--pilot')
        $modeArgs = @('--pilot-ladder')
    }
    $deckSource = $Rapports
    if ($DecksFixes) {
        $deckSource = $DecksFixes
        $rosterArgs += '--fixed-decks'
    }
    & $python scripts\build_boss_roster.py $deckSource $Checkpoint --output $roster --reuse @rosterArgs
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    foreach ($god in $Dieux) {
        $latest = Join-Path $output "$god\latest.pt"
        $source = if (Test-Path -LiteralPath $latest -PathType Leaf) {
            @('--resume', $latest)
        } else {
            @('--universal', $Checkpoint)
        }
        Write-Output "Phase 4 - Specialisation $Mode : $god"
        & $python -u scripts\train_boss.py $god --config $Config --output-root $output --roster $roster @modeArgs @source
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    }
} finally {
    Pop-Location
}
