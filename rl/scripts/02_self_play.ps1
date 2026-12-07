param(
    [string]$Config = 'configs\self_play.yaml',
    [string]$Dossier = 'runs\02_self_play',
    [string]$Socle = 'runs\01_socle_universel\foundation_validated.pt',
    [string]$AdapterDepuis = '',
    [switch]$Silencieux
)

$ErrorActionPreference = 'Stop'
Push-Location -LiteralPath (Split-Path -Parent $PSScriptRoot)
try {
    . (Join-Path $PSScriptRoot 'lib/commun.ps1')
    $python = Initialize-SamStone
    $output = Resolve-SamStonePath $Dossier
    $latest = Join-Path $output 'latest.pt'
    if (Test-Path -LiteralPath $latest -PathType Leaf) {
        Write-Output "Reprise du self-play sauvegarde : $latest"
        $options = @('--resume', $latest)
    } elseif ($AdapterDepuis) {
        if (-not (Test-Path -LiteralPath $AdapterDepuis -PathType Leaf)) {
            throw "Checkpoint d'adaptation introuvable : $AdapterDepuis"
        }
        $options = @('--adapt-from', $AdapterDepuis)
    } else {
        if (-not (Test-Path -LiteralPath $Socle -PathType Leaf)) {
            throw "Socle certifie introuvable : $Socle. Executer la phase 1 ou passer -Socle."
        }
        $options = @('--foundation', $Socle)
    }
    if ($Silencieux) { $options += '--quiet' }
    Write-Output "Phase 2 - Self-play : $output"
    & $python -u -m samstone_rl.training.self_play --config $Config --output $output @options
    exit $LASTEXITCODE
} finally {
    Pop-Location
}
