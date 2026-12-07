param(
    [string]$Config = 'configs\socle_universel.yaml',
    [string]$Dossier = 'runs\01_socle_universel',
    [string]$ImporterDepuis = '',
    [switch]$Silencieux
)

$ErrorActionPreference = 'Stop'
Push-Location -LiteralPath (Split-Path -Parent $PSScriptRoot)
try {
    . (Join-Path $PSScriptRoot 'lib/commun.ps1')
    $python = Initialize-SamStone
    $output = Resolve-SamStonePath $Dossier
    $latest = Join-Path $output 'latest.pt'
    $options = @()
    if (Test-Path -LiteralPath $latest -PathType Leaf) {
        Write-Output "Reprise du socle sauvegarde : $latest"
        $options = @('--resume', $latest)
    } elseif ($ImporterDepuis) {
        $options = @('--resume', $ImporterDepuis, '--weights-only')
    }
    if ($Silencieux) { $options += '--quiet' }
    Write-Output "Phase 1 - Socle universel : $output"
    & $python -u -m samstone_rl.training.foundation --config $Config --output $output @options
    exit $LASTEXITCODE
} finally {
    Pop-Location
}
