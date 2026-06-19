<#
boltf-login.ps1 — Login interactivo del usuario contra Keycloak (Device Authorization Grant).

Uso:
  pwsh ./plugin/login/boltf-login.ps1            # usuario test, IdP en la nube
  pwsh ./plugin/login/boltf-login.ps1 -User test

Que hace:
  1) Pide un device_code al IdP y te muestra una URL + codigo.
  2) Abres la URL, te logueas como el usuario test y aceptas.
  3) El script sondea hasta recibir el access_token (RS256, scope boltf:skills).
  4) Exporta BOLTF_TOKEN en esta sesion y lo guarda en .boltf-token.txt (gitignored).

Despues, Copilot CLI usa ${BOLTF_TOKEN} (ver plugin/mcp-servers/bolt-skills.json).
#>
param(
  [string]$IdpBase = "https://boltf-idp.thankfulhill-4288b2be.northcentralus.azurecontainerapps.io",
  [string]$ClientId = "boltf-cli-device",
  [string]$User = "test"
)

$ErrorActionPreference = "Stop"
$realm = "$IdpBase/realms/boltf"
$deviceUrl = "$realm/protocol/openid-connect/auth/device"
$tokenUrl  = "$realm/protocol/openid-connect/token"

Write-Host "[boltf] Solicitando device code (cliente: $ClientId, usuario sugerido: $User)..."
$dev = Invoke-RestMethod -Method Post -Uri $deviceUrl -ContentType "application/x-www-form-urlencoded" `
  -Body @{ client_id = $ClientId; scope = "boltf:skills" }

Write-Host ""
Write-Host "  1) Abre:  $($dev.verification_uri_complete ?? $dev.verification_uri)"
Write-Host "  2) Codigo: $($dev.user_code)"
Write-Host "  3) Inicia sesion como '$User' (password de PoC) y acepta."
Write-Host ""
try { Start-Process ($dev.verification_uri_complete ?? $dev.verification_uri) | Out-Null } catch {}

$interval = [int]($dev.interval ?? 5)
$deadline = (Get-Date).AddSeconds([int]($dev.expires_in ?? 600))
$token = $null

while ((Get-Date) -lt $deadline) {
  Start-Sleep -Seconds $interval
  try {
    $resp = Invoke-RestMethod -Method Post -Uri $tokenUrl -ContentType "application/x-www-form-urlencoded" `
      -Body @{ grant_type = "urn:ietf:params:oauth:grant-type:device_code"; device_code = $dev.device_code; client_id = $ClientId }
    $token = $resp.access_token
    break
  } catch {
    $err = ($_.ErrorDetails.Message | ConvertFrom-Json -ErrorAction SilentlyContinue).error
    if ($err -eq "authorization_pending" -or $err -eq "slow_down") { continue }
    throw
  }
}

if (-not $token) { Write-Error "No se obtuvo token (expirado o cancelado)."; exit 1 }

$env:BOLTF_TOKEN = $token
$token | Out-File -FilePath ".boltf-token.txt" -Encoding ascii -NoNewline
Write-Host "[boltf] OK. BOLTF_TOKEN exportado en esta sesion y guardado en .boltf-token.txt"
Write-Host "[boltf] Ya puedes usar Copilot CLI con el plugin bolt-skills."
