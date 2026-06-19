<#
.SYNOPSIS
  Build del motor boltf (Rust) -> binario nativo en .boltf/bin.
.DESCRIPTION
  Compila el crate .boltf/engine en modo release y copia el binario a
  .boltf/bin/boltf.exe. Requiere Rust (cargo). Si no esta, instala con:
    winget install --id Rustlang.Rustup --exact
.EXAMPLE
  pwsh -NoProfile -File .\.boltf\scripts\Build-Bolt.ps1
#>
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$boltf = Split-Path -Parent $here          # .boltf
$engine = Join-Path $boltf 'engine'
$bin = Join-Path $boltf 'bin'

# cargo (rustup lo instala en ~/.cargo/bin, no siempre en PATH de la shell actual)
$cargoBin = Join-Path $env:USERPROFILE '.cargo\bin'
if (Test-Path $cargoBin) { $env:Path = "$cargoBin;$env:Path" }
if (-not (Get-Command cargo -ErrorAction SilentlyContinue)) {
  throw "cargo no encontrado. Instala Rust: winget install --id Rustlang.Rustup --exact ; reinicia la shell."
}

# El toolchain GNU autocontenido no trae 'as.exe'; necesita un mingw-w64 completo
# (gcc/as/ld/dlltool). Si dlltool no esta en PATH, intenta localizar WinLibs
# instalado por winget y anadelo. Instalalo con:
#   winget install --id BrechtSanders.WinLibs.POSIX.UCRT --exact
if (-not (Get-Command dlltool.exe -ErrorAction SilentlyContinue)) {
  $mingw = Get-ChildItem -Recurse -Filter 'dlltool.exe' `
    -Path (Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Packages') -ErrorAction SilentlyContinue |
    Where-Object { $_.FullName -match 'mingw64\\bin\\dlltool.exe$' } |
    Select-Object -First 1
  if ($mingw) { $env:Path = "$($mingw.Directory.FullName);$env:Path" }
}

Write-Host "[build] cargo build --release ($engine)" -ForegroundColor Cyan
Push-Location $engine
try {
  cargo build --release
}
finally {
  Pop-Location
}

New-Item -ItemType Directory -Force -Path $bin | Out-Null
$src = Join-Path $engine 'target/release/boltf.exe'
Copy-Item $src (Join-Path $bin 'boltf.exe') -Force
Write-Host "[build] OK -> $(Join-Path $bin 'boltf.exe')" -ForegroundColor Green
