function Initialize-SamStone {
    $pythonPath = if ($env:SAMSTONE_PYTHON) { $env:SAMSTONE_PYTHON } else { '.\.venv311\Scripts\python.exe' }
    if (-not (Test-Path -LiteralPath $pythonPath -PathType Leaf)) {
        throw 'Python 3.11 introuvable. Installer .venv311 ou definir SAMSTONE_PYTHON.'
    }
    if (-not $env:GODOT_BIN) {
        $godot = Get-Command godot, godot4 -CommandType Application -ErrorAction SilentlyContinue |
            Select-Object -First 1
        $env:GODOT_BIN = if ($godot) { $godot.Source } else { 'C:\Program Files (x86)\godot\Godot_v4.7.2-stable_win64.exe' }
    }
    if (-not (Test-Path -LiteralPath $env:GODOT_BIN -PathType Leaf)) {
        throw 'Godot introuvable. Definir GODOT_BIN avec le chemin de son executable.'
    }
    (Resolve-Path -LiteralPath $pythonPath).ProviderPath
}

function Resolve-SamStonePath([string]$Path) {
    $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
}
