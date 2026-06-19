<#
deploy.ps1 — despliega la infra base de la PoC boltf-secure de cero en NCUS.

Pasos:
  1. Genera (o reutiliza) la contrasena admin de Keycloak y la guarda en
     infra/.kc-admin-password (gitignored) para que puedas entrar al admin.
  2. Valida el template contra el resource group.
  3. Despliega (az deployment group create).
  4. Muestra los outputs (Foundry endpoint, ACR, FQDNs, identity).

Uso:
  pwsh ./infra/deploy.ps1 -ResourceGroup rg-boltf-ncus
  pwsh ./infra/deploy.ps1 -ResourceGroup rg-boltf-ncus -ValidateOnly
#>
[CmdletBinding()]
param(
  [string]$ResourceGroup = 'rg-boltf-ncus',
  [string]$DeploymentName = "boltf-$(Get-Date -Format yyyyMMdd-HHmmss)",
  [switch]$ValidateOnly
)

$ErrorActionPreference = 'Stop'
$infra = $PSScriptRoot
$pwFile = Join-Path $infra '.kc-admin-password'

# 1) Contrasena admin de Keycloak (persistida localmente, gitignored).
if (Test-Path $pwFile) {
  $kcpw = (Get-Content $pwFile -Raw).Trim()
  Write-Host "[i] Reutilizando contrasena admin de Keycloak de $pwFile"
} else {
  $kcpw = ([guid]::NewGuid().ToString('N') + ([guid]::NewGuid().ToString('N')).Substring(0,4) + 'Aa1!')
  Set-Content -Path $pwFile -Value $kcpw -NoNewline
  Write-Host "[+] Contrasena admin de Keycloak generada y guardada en $pwFile"
}

$bicep = Join-Path $infra 'main.bicep'
$params = Join-Path $infra 'main.parameters.json'

$common = @(
  '--resource-group', $ResourceGroup,
  '--template-file', $bicep,
  '--parameters', "@$params",
  '--parameters', "kcAdminPassword=$kcpw",
  '--only-show-errors'
)

# 2) Validacion.
Write-Host "`n[*] Validando template contra $ResourceGroup ..."
az deployment group validate @common -o none
if ($LASTEXITCODE -ne 0) { throw "Validacion fallida (exit $LASTEXITCODE)" }
Write-Host "[OK] Validacion correcta."

if ($ValidateOnly) { Write-Host "[i] -ValidateOnly: no se despliega."; return }

# 3) Despliegue.
Write-Host "`n[*] Desplegando ($DeploymentName) ... (esto tarda varios minutos)"
az deployment group create @common --name $DeploymentName -o none
if ($LASTEXITCODE -ne 0) { throw "Despliegue fallido (exit $LASTEXITCODE)" }
Write-Host "[OK] Despliegue completado."

# 4) Outputs.
Write-Host "`n[*] Outputs:"
$raw = az deployment group show --resource-group $ResourceGroup --name $DeploymentName --query properties.outputs -o json
$outputs = $raw | ConvertFrom-Json
foreach ($k in $outputs.PSObject.Properties.Name) {
  "{0,-26} = {1}" -f $k, $outputs.$k.value | Write-Host
}

# Guarda los outputs para los siguientes pasos (skills, toolbox, hosted).
$outFile = Join-Path $infra '.last-outputs.json'
$raw | Set-Content -Path $outFile -NoNewline
Write-Host "`n[i] Outputs guardados en $outFile"
Write-Host "[i] Endpoint Foundry para los scripts de skills:"
Write-Host "    `$env:FOUNDRY_PROJECT_ENDPOINT = '$($outputs.foundryEndpoint.value)'"
