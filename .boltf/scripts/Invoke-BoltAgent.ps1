<#
.SYNOPSIS
  Wrapper fino sobre el binario boltf para delegar una tarea a un agente joya.
.DESCRIPTION
  Las "manos": resuelve el binario boltf, pasa el agente y la tarea, y (opcional)
  escribe el resultado en un artefacto. El "cerebro" corre en Foundry (A2A).
.PARAMETER Agent
  Nombre logico del agente (p.ej. bolt-constitution, bolt-architect).
.PARAMETER Task
  Texto de la tarea. Alternativamente usa -TaskFile.
.PARAMETER TaskFile
  Ruta a un fichero con la tarea (p.ej. la RFP + contexto).
.PARAMETER Out
  Ruta del artefacto a escribir con la salida del agente.
.EXAMPLE
  .\.boltf\scripts\Invoke-BoltAgent.ps1 -Agent bolt-constitution -TaskFile rfp.md -Out .boltf/memory/constitution.md
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory)][string]$Agent,
  [string]$Task,
  [string]$TaskFile,
  [string]$Out
)
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$boltf = Split-Path -Parent $here
$bin = Join-Path $boltf 'bin/boltf.exe'
if (-not (Test-Path $bin)) { throw "Binario no encontrado: $bin. Compila con .\.boltf\scripts\Build-Bolt.ps1" }

$args = @('ask', '--agent', $Agent)
if ($Task)     { $args += @('--task', $Task) }
if ($TaskFile) { $args += @('--task-file', $TaskFile) }
if ($Out)      { $args += @('--out', $Out) }

& $bin @args
