<#
.SYNOPSIS
  Reintenta una operacion de plano de datos de Foundry hasta que el proyecto
  recien (re)creado quede registrado (devuelve "Project not found" mientras
  propaga, tipicamente 10-30 min tras purgar+recrear con el mismo nombre).
.PARAMETER Script
  Ruta del script Python a ejecutar (deploy-foundry-skills.py, etc.).
.PARAMETER MaxAttempts
  Numero maximo de intentos.
.PARAMETER DelaySeconds
  Espera entre intentos.
#>
param(
    [Parameter(Mandatory = $true)][string]$Script,
    [int]$MaxAttempts = 30,
    [int]$DelaySeconds = 60
)

$ErrorActionPreference = "Continue"
$python = Join-Path $PSScriptRoot "..\..\.venv\Scripts\python.exe"
$env:FOUNDRY_PROJECT_ENDPOINT = "https://boltffdryrjp3xvmpizilm.services.ai.azure.com/api/projects/boltf-project"
$env:FOUNDRY_MODEL_DEPLOYMENT_NAME = "gpt-4o"

for ($i = 1; $i -le $MaxAttempts; $i++) {
    Write-Host "== Intento $i/$MaxAttempts : $Script =="
    $out = & $python $Script 2>&1
    $code = $LASTEXITCODE
    $out | Select-Object -Last 6 | ForEach-Object { Write-Host $_ }
    if ($code -eq 0) {
        Write-Host "OK en intento $i"
        exit 0
    }
    if ($out -match "Project not found") {
        Write-Host "Proyecto aun propagando; espero $DelaySeconds s..."
        Start-Sleep -Seconds $DelaySeconds
        continue
    }
    Write-Host "Fallo no relacionado con propagacion (exit=$code). Abortando."
    exit $code
}
Write-Host "Agotados $MaxAttempts intentos sin exito."
exit 1
