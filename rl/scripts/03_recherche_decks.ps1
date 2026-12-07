param(
    [ValidateSet('Approfondie', 'Rapide', 'Officielle')]
    [string]$Mode = 'Approfondie',
    [string]$Config = 'configs\recherche_decks.yaml',
    [string]$Dossier = '',
    [string]$Checkpoint = '',
    [string]$References = 'runs\03_recherche_decks\approfondie\reports',
    [string]$RapportSelfPlay = '',
    [ValidateSet('veskar', 'nerava', 'kharun', 'ilyr', 'sylkha', 'enigma')]
    [string[]]$Dieux = @('veskar', 'nerava', 'kharun', 'ilyr', 'sylkha', 'enigma')
)

$ErrorActionPreference = 'Stop'
Push-Location -LiteralPath (Split-Path -Parent $PSScriptRoot)
try {
    . (Join-Path $PSScriptRoot 'lib/commun.ps1')
    $python = Initialize-SamStone
    $pilot = $Mode -ne 'Officielle'
    if (-not $Checkpoint) {
        $Checkpoint = if ($pilot) { 'artifacts\02_self_play\latest.pt' } else { 'runs\02_self_play\self_play_validated.pt' }
    }
    if (-not (Test-Path -LiteralPath $Checkpoint -PathType Leaf)) {
        throw "Checkpoint de self-play introuvable : $Checkpoint"
    }
    if (-not $Dossier) { $Dossier = "runs\03_recherche_decks\$($Mode.ToLowerInvariant())" }
    $output = Resolve-SamStonePath $Dossier
    $options = @()
    if ($pilot) { $options = @('--pilot') }
    if ($Mode -eq 'Rapide') { $options += '--quick' }
    if ($RapportSelfPlay) {
        if ($pilot) { throw 'Le rapport de promotion est une admission en mode Officielle.' }
        $options = @('--accept-self-play-report', $RapportSelfPlay)
    }
    if ($Mode -eq 'Approfondie') {
        $frozenConfig = Join-Path $output 'config.yaml'
        if (-not (Test-Path -LiteralPath $frozenConfig -PathType Leaf)) {
            & $python scripts\prepare_deck_search.py $Config $References $frozenConfig
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        }
        $Config = $frozenConfig
    }
    foreach ($god in $Dieux) {
        $seedArgs = @()
        if ($References) {
            $previous = Join-Path $References "deck_search_gate_$god.json"
            if (Test-Path -LiteralPath $previous -PathType Leaf) {
                $seedArgs = @('--seed-finalists', $previous)
            }
        }
        $report = Join-Path $output "reports\deck_search_gate_$god.json"
        $before = (Get-Item -LiteralPath $report -ErrorAction SilentlyContinue).LastWriteTimeUtc
        Write-Output "Phase 3 - Recherche $Mode : $god"
        & $python -u scripts\search_decks.py $god $Checkpoint --config $Config --output $output @seedArgs @options
        $code = $LASTEXITCODE
        if ($code -ne 0) {
            $written = Get-Item -LiteralPath $report -ErrorAction SilentlyContinue
            if ($pilot -or $code -ne 1 -or -not $written -or $written.LastWriteTimeUtc -eq $before) { exit $code }
            $gate = Get-Content -LiteralPath $written.FullName -Raw | ConvertFrom-Json
            if ($gate.passed) { exit $code }
        }
    }
    if ($pilot) { exit 0 }
    & $python scripts\validate_deck_search.py (Join-Path $output 'reports')
    exit $LASTEXITCODE
} finally {
    Pop-Location
}
