<#
.SYNOPSIS
  Orquestacion end-to-end DETERMINISTA: master -> sub-orquestador -> especialista
  -> escribe el artefacto. El binario fija la secuencia; Foundry decide la fase.
.PARAMETER Goal
  Objetivo del proyecto (lo que se quiere construir).
.PARAMETER State
  (Opcional) Estado del repo. Si se omite, el binario lo escanea solo.
.PARAMETER Root
  Raiz del repo destino donde se escriben los artefactos (default: cwd).
.PARAMETER MaxSteps
  Numero de pasos de la cadena a ejecutar (default 1 = un artefacto por run).
.PARAMETER DryRun
  No escribe ficheros; solo muestra que haria.
.EXAMPLE
  .\.boltf\scripts\Bolt-Run.ps1 -Goal "Construir Lupulo Feliz desde el RFP" -Root .\demo-lupulo-feliz
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory)][string]$Goal,
  [string]$State,
  [string]$Root = '.',
  [int]$MaxSteps = 1,
  [switch]$DryRun
)
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$boltf = Split-Path -Parent $here
$bin = Join-Path $boltf 'bin/boltf.exe'
if (-not (Test-Path $bin)) { throw "Binario no encontrado: $bin. Compila con .\.boltf\scripts\Build-Bolt.ps1" }

$args = @('run', '--goal', $Goal, '--root', $Root, '--max-steps', "$MaxSteps")
if ($State)  { $args += @('--state', $State) }
if ($DryRun) { $args += '--dry-run' }

& $bin @args
