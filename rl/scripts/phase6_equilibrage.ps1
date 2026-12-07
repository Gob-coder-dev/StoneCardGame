param(
    [string]$Checkpoint = 'runs\ppo_self_play_v2\phase5_validated.pt',
    [string]$Output = 'runs\deck_evolution',
    [string]$PreviousReports = '',
    [string]$RapportPhase5 = '',
    [switch]$PiloteRapide,
    [switch]$PiloteApprofondi,
    [ValidateSet('veskar', 'nerava', 'kharun', 'ilyr', 'sylkha', 'enigma')]
    [string[]]$Dieux = @('veskar', 'nerava', 'kharun', 'ilyr', 'sylkha', 'enigma')
)

$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath (Split-Path -Parent $PSScriptRoot)
if (-not $env:GODOT_BIN) {
    $env:GODOT_BIN = 'C:\Program Files (x86)\godot\Godot_v4.7.2-stable_win64.exe'
}

$python = '.\.venv311\Scripts\python.exe'
$modeArgs = @()
$pilot = $PiloteRapide -or $PiloteApprofondi
if ($PiloteRapide -and $PiloteApprofondi) { throw 'Choisir un seul mode pilote.' }
if ($pilot) {
    if ($RapportPhase5) { throw 'Choisir un mode pilote ou un rapport de phase 5.' }
    if (-not $PSBoundParameters.ContainsKey('Checkpoint')) {
        $Checkpoint = 'artifacts\equilibrage_reference\latest.pt'
    }
    if (-not $PSBoundParameters.ContainsKey('Output')) {
        $Output = if ($PiloteRapide) { 'runs\deck_evolution_pilote' } else { 'runs\deck_evolution_approfondie' }
    }
    if (-not $PSBoundParameters.ContainsKey('PreviousReports')) {
        $PreviousReports = 'artifacts\equilibrage_reference\reports'
    }
    $modeArgs = @('--pilot')
    if ($PiloteRapide) { $modeArgs += '--quick' }
}
if (-not (Test-Path -LiteralPath $checkpoint)) {
    throw "Le checkpoint de phase 5 est absent : $checkpoint"
}
if ($RapportPhase5) {
    if (-not (Test-Path -LiteralPath $RapportPhase5 -PathType Leaf)) {
        throw "Le rapport de phase 5 est absent : $RapportPhase5"
    }
    $modeArgs = @('--accept-phase5-report', $RapportPhase5)
}
if ($PiloteApprofondi) {
    $Output = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Output)
    $config = Join-Path $Output 'config.yaml'
    if (-not (Test-Path -LiteralPath $config -PathType Leaf)) {
        @'
import json
import sys
from pathlib import Path

import yaml

from samstone_rl.utils.checkpoints import atomic_text

reports, output = map(Path, sys.argv[1:])
config = yaml.safe_load(Path("configs/deck_evolution.yaml").read_text(encoding="utf-8"))
for reference in list(config["opponents"]):
    god = reference["god"]
    report = json.loads((reports / f"phase6_gate_{god}.json").read_bytes())
    config["opponents"].append({
        "id": f"finaliste_{god}",
        "god": god,
        "deck": report["finalists"][0]["stone_ids"],
    })
output.parent.mkdir(parents=True, exist_ok=True)
atomic_text(output, yaml.safe_dump(config, sort_keys=False))
'@ | & $python - $PreviousReports $config
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    }
    $modeArgs += @('--config', $config)
}

foreach ($god in $Dieux) {
    $seedArgs = @()
    if ($PreviousReports) {
        $previous = Join-Path $PreviousReports "phase6_gate_$god.json"
        if (Test-Path -LiteralPath $previous) {
            $seedArgs = @('--seed-finalists', $previous)
        }
    }
    $report = Join-Path $output "reports\phase6_gate_$god.json"
    $before = (Get-Item -LiteralPath $report -ErrorAction SilentlyContinue).LastWriteTimeUtc
    Write-Output "Phase 6 : $god"
    & $python -u scripts\run_deck_evolution.py $god $checkpoint --output $output @seedArgs @modeArgs
    $code = $LASTEXITCODE
    if ($pilot -and $code -ne 0) { exit $code }
    if ($code -ne 0) {
        $written = Get-Item -LiteralPath $report -ErrorAction SilentlyContinue
        if ($code -ne 1 -or -not $written -or $written.LastWriteTimeUtc -eq $before) { exit $code }
        $gate = Get-Content -LiteralPath $written.FullName -Raw | ConvertFrom-Json
        if ($gate.passed) { exit $code }
    }
}

if ($pilot) { exit 0 }
& $python scripts\validate_phase6.py (Join-Path $output 'reports')
exit $LASTEXITCODE
