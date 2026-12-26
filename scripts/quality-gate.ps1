param(
    [string]$Preset = "windows-vs-debug",
    [switch]$ProbesOnly
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

$repoRoot = (Resolve-Path (Join-Path (Split-Path -Parent $MyInvocation.MyCommand.Path) "..")).Path
Set-Location $repoRoot

function Invoke-Checked {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][scriptblock]$Command
    )

    Write-Host ""
    Write-Host "== $Name ==" -ForegroundColor Cyan
    & $Command

    if ($LASTEXITCODE -ne 0) {
        throw "$Name failed with exit code $LASTEXITCODE"
    }
}

$presets = Get-Content -LiteralPath "CMakePresets.json" -Raw | ConvertFrom-Json
$build = @($presets.buildPresets | Where-Object { $_.name -eq $Preset })
if ($build.Count -ne 1) { throw "Unknown build preset $Preset" }
$configure = @($presets.configurePresets | Where-Object { $_.name -eq $build[0].configurePreset })
if ($configure.Count -ne 1) { throw "No configure preset for $Preset" }
$dir = $configure[0].binaryDir.Replace('${sourceDir}', $repoRoot)
$bin = Join-Path $dir "bin"

$probes = @(
    "ak_editorsceneviewprobe.exe",
    "ak_editortransformgizmoprobe.exe",
    "ak_commandprobe.exe",
    "ak_editormenutoolbarprobe.exe",
    "ak_editorcommandstateprobe.exe"
)

Invoke-Checked "CMake configure" {
    cmake --preset ($configure[0].name)
}

if (Select-String -Quiet -LiteralPath (Join-Path $dir "CMakeCache.txt") -Pattern '^CMAKE_CONFIGURATION_TYPES:[^=]+=.+') {
    $bin = Join-Path $bin $build[0].configuration
}

$targets = @($probes | ForEach-Object { [IO.Path]::GetFileNameWithoutExtension($_) })
if (!$ProbesOnly) {
    Invoke-Checked "CMake build" {
        cmake --build --preset $Preset
    }
}
Invoke-Checked "Required probes" {
    cmake --build --preset $Preset --target @targets
}

$missing = @($probes | Where-Object { !(Test-Path -LiteralPath (Join-Path $bin $_) -PathType Leaf) })
if ($missing.Count) { throw "Missing required probes in $bin - $($missing -join ', ')" }
foreach ($probe in $probes) {
    $path = Join-Path $bin $probe
    Invoke-Checked $probe {
        & $path
    }
}

Write-Host ""
Write-Host "QUALITY GATE PASSED" -ForegroundColor Green
