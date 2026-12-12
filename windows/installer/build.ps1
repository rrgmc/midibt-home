# Builds the Windows installer from an existing release build (flutter build windows --release).
# Used by the release workflow; by hand, from the repository root:
#
#   pwsh windows/installer/build.ps1 -Version 0.1.0 -OutputDir dist
#
# It copies the Visual C++ runtime DLLs next to the app first, so the installed app runs on a PC
# without the VC++ Redistributable, then compiles midibt-home.iss with Inno Setup's ISCC.
param(
  [Parameter(Mandatory = $true)][string]$Version,
  [string]$OutputDir = 'dist',
  [string]$OutputBaseFilename = ''
)
$ErrorActionPreference = 'Stop'

$here = $PSScriptRoot
$repo = Resolve-Path (Join-Path $here '..\..')
$release = Join-Path $repo 'build\windows\x64\runner\Release'
if (-not (Test-Path (Join-Path $release 'midibt_home.exe'))) {
  throw "No release build in $release; run 'flutter build windows --release' first."
}

# The VC++ runtime the app and its plugins link against, from the Visual Studio that built it.
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$vs = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (-not $vs) { throw 'Visual Studio with the C++ tools was not found (vswhere).' }
$crt = Get-ChildItem -Path "$vs\VC\Redist\MSVC" -Directory |
  Sort-Object { try { [version]$_.Name } catch { [version]'0.0' } } -Descending |
  ForEach-Object { Get-ChildItem -Path (Join-Path $_.FullName 'x64') -Directory -Filter 'Microsoft.VC*.CRT' -ErrorAction SilentlyContinue } |
  Select-Object -First 1
if (-not $crt) { throw "No x64 VC++ runtime under $vs\VC\Redist\MSVC." }
foreach ($dll in 'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll') {
  Copy-Item -Path (Join-Path $crt.FullName $dll) -Destination $release -Force
}
Write-Host "VC++ runtime from $($crt.FullName)"

# ISCC: on PATH, or Inno Setup's per-machine or per-user install.
$iscc = (Get-Command iscc -ErrorAction SilentlyContinue).Source
foreach ($c in "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe", "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe") {
  if (-not $iscc -and (Test-Path $c)) { $iscc = $c }
}
if (-not $iscc) { throw 'Inno Setup 6 (ISCC.exe) was not found.' }

New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null
$out = (Resolve-Path $OutputDir).Path
$defines = @("/DAppVersion=$Version", "/DSourceDir=$release", "/DOutputDir=$out")
if ($OutputBaseFilename) { $defines += "/DOutputBaseFilename=$OutputBaseFilename" }
& $iscc /Q @defines (Join-Path $here 'midibt-home.iss')
if ($LASTEXITCODE -ne 0) { throw "ISCC failed with exit code $LASTEXITCODE." }
Get-ChildItem $out -Filter '*.exe' | ForEach-Object { Write-Host "Built $($_.FullName)" }
