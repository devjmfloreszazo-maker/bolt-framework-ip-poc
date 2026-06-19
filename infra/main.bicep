// main.bicep — infra minima para la PoC boltf-secure.
//
// Despliega:
//   - User-assigned managed identity (la usa el Container App para ACR/Key Vault/Foundry)
//   - Azure Container Registry (imagen del servicio boltf)
//   - Key Vault (secretos: p.ej. token del agente Foundry; en prod, sin secretos si se usa MI)
//   - Log Analytics + entorno de Container Apps
//   - Container App: el servicio boltf (skills en sesion + delegacion a Foundry)
//   - Container App: Keycloak (IdP que emite las licencias JWT) con el realm boltf
//   - Azure AI Foundry (account kind=AIServices) + project (donde corre el agente joya)
//
// Todo en cloud: Keycloak corre como Container App detras del ingress TLS. El
// servicio se cablea a su JWKS/issuer automaticamente. En prod podria sustituirse
// por Entra External ID; el servicio solo necesita el JWKS_URL.
//
// Validar con:  az bicep build --file main.bicep
// Desplegar con: az deployment group create -g <rg> -f main.bicep -p @main.parameters.json

@description('Prefijo corto para nombrar recursos')
param namePrefix string = 'boltf'

@description('Region')
param location string = resourceGroup().location

@description('Region de Foundry. Las Skills y los hosted agents (preview) operan SOLO en North Central US, por eso se fija aqui con independencia de la region del resource group.')
@allowed([
  'northcentralus'
])
param foundryLocation string = 'northcentralus'

@description('Imagen del servicio en ACR (tag). Empieza con un placeholder y luego haces push.')
param serviceImage string = 'mcr.microsoft.com/k8se/quickstart:latest'

@description('Imagen de Keycloak en ACR (realm boltf horneado).')
param keycloakImage string = 'quay.io/keycloak/keycloak:26.0'

@description('Usuario admin de Keycloak (bootstrap).')
param kcAdminUser string = 'admin'

@description('Password admin de Keycloak (bootstrap).')
@secure()
param kcAdminPassword string

@description('Audience esperada en el JWT')
param jwtAudience string = 'boltf-skills'

@description('Scope requerido')
param jwtScope string = 'boltf:skills'

@description('Nombre del agente joya en Foundry que invoca el servicio')
param foundryAgentName string = 'bolt-architect-agent'

@description('Nombre del despliegue del modelo en Foundry (lo usa el agente joya)')
param foundryModelDeployment string = 'gpt-4o'

@description('Modelo y version a desplegar en Foundry')
param foundryModelName string = 'gpt-4o'
param foundryModelVersion string = '2024-11-20'

@description('Capacidad (TPM en miles) del despliegue del modelo')
param foundryModelCapacity int = 20

@description('Despliegue de embeddings para los memory stores (preview) de Foundry')
param foundryEmbeddingDeployment string = 'text-embedding-3-small'
param foundryEmbeddingModelName string = 'text-embedding-3-small'
param foundryEmbeddingModelVersion string = '1'

@description('Capacidad (TPM en miles) del despliegue de embeddings')
param foundryEmbeddingCapacity int = 50

var suffix = uniqueString(resourceGroup().id)
var acrName = toLower('${namePrefix}acr${suffix}')
var kvName = toLower('${namePrefix}kv${suffix}')
var foundryName = toLower('${namePrefix}fdry${suffix}')

resource uami 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' = {
  name: '${namePrefix}-id'
  location: location
}

resource acr 'Microsoft.ContainerRegistry/registries@2023-11-01-preview' = {
  name: acrName
  location: location
  sku: { name: 'Basic' }
  properties: { adminUserEnabled: false }
}

// AcrPull para la identidad
resource acrPull 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(acr.id, uami.id, 'acrpull')
  scope: acr
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '7f951dda-4ed3-4680-a7ca-43fe172d538d') // AcrPull
    principalId: uami.properties.principalId
    principalType: 'ServicePrincipal'
  }
}

resource kv 'Microsoft.KeyVault/vaults@2023-07-01' = {
  name: kvName
  location: location
  properties: {
    sku: { family: 'A', name: 'standard' }
    tenantId: subscription().tenantId
    enableRbacAuthorization: true
    softDeleteRetentionInDays: 7
  }
}

resource law 'Microsoft.OperationalInsights/workspaces@2023-09-01' = {
  name: '${namePrefix}-law'
  location: location
  properties: { sku: { name: 'PerGB2018' }, retentionInDays: 30 }
}

// Application Insights (workspace-based sobre el Log Analytics anterior). Recibe
// las TRAZAS de los agentes de Foundry (OpenTelemetry) via la conexion del
// proyecto, y queda disponible para instrumentar el servicio.
resource appInsights 'Microsoft.Insights/components@2020-02-02' = {
  name: '${namePrefix}-appi'
  location: location
  kind: 'web'
  properties: {
    Application_Type: 'web'
    WorkspaceResourceId: law.id
    IngestionMode: 'LogAnalytics'
  }
}

resource cae 'Microsoft.App/managedEnvironments@2024-03-01' = {
  name: '${namePrefix}-cae'
  location: location
  properties: {
    appLogsConfiguration: {
      destination: 'log-analytics'
      logAnalyticsConfiguration: {
        customerId: law.properties.customerId
        sharedKey: law.listKeys().primarySharedKey
      }
    }
  }
}

// Keycloak (IdP): emite los JWT de licencia. Realm boltf horneado en la imagen.
resource keycloak 'Microsoft.App/containerApps@2024-03-01' = {
  name: '${namePrefix}-idp'
  location: location
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: { '${uami.id}': {} }
  }
  properties: {
    managedEnvironmentId: cae.id
    configuration: {
      ingress: { external: true, targetPort: 8080, transport: 'auto' }
      registries: [ { server: acr.properties.loginServer, identity: uami.id } ]
      secrets: [ { name: 'kc-admin-password', value: kcAdminPassword } ]
    }
    template: {
      containers: [
        {
          name: 'keycloak'
          image: keycloakImage
          resources: { cpu: json('1.0'), memory: '2Gi' }
          env: [
            { name: 'KC_BOOTSTRAP_ADMIN_USERNAME', value: kcAdminUser }
            { name: 'KC_BOOTSTRAP_ADMIN_PASSWORD', secretRef: 'kc-admin-password' }
            { name: 'KC_PROXY_HEADERS', value: 'xforwarded' }
            { name: 'KC_HTTP_ENABLED', value: 'true' }
            { name: 'KC_HOSTNAME_STRICT', value: 'false' }
            { name: 'KC_HEALTH_ENABLED', value: 'true' }
          ]
        }
      ]
      scale: { minReplicas: 1, maxReplicas: 1 }
    }
  }
}

resource service 'Microsoft.App/containerApps@2024-03-01' = {
  name: '${namePrefix}-svc'
  location: location
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: { '${uami.id}': {} }
  }
  properties: {
    managedEnvironmentId: cae.id
    configuration: {
      ingress: { external: true, targetPort: 8300, transport: 'auto' }
      registries: [ { server: acr.properties.loginServer, identity: uami.id } ]
    }
    template: {
      containers: [
        {
          name: 'boltf-svc'
          image: serviceImage
          resources: { cpu: json('0.5'), memory: '1Gi' }
          env: [
            { name: 'PORT', value: '8300' }
            { name: 'JWKS_URL', value: 'https://${keycloak.properties.configuration.ingress.fqdn}/realms/boltf/protocol/openid-connect/certs' }
            { name: 'JWT_ISSUER', value: 'https://${keycloak.properties.configuration.ingress.fqdn}/realms/boltf' }
            { name: 'JWT_AUDIENCE', value: jwtAudience }
            { name: 'JWT_SCOPE', value: jwtScope }
            { name: 'FOUNDRY_PROJECT_ENDPOINT', value: 'https://${foundry.name}.services.ai.azure.com/api/projects/${namePrefix}-project' }
            { name: 'FOUNDRY_AGENT_NAME', value: foundryAgentName }
            { name: 'FOUNDRY_MODEL_DEPLOYMENT_NAME', value: foundryModelDeployment }
            { name: 'AZURE_CLIENT_ID', value: uami.properties.clientId }
            { name: 'APPLICATIONINSIGHTS_CONNECTION_STRING', value: appInsights.properties.ConnectionString }
            { name: 'OTEL_SERVICE_NAME', value: 'boltf-svc' }
          ]
        }
      ]
      scale: { minReplicas: 0, maxReplicas: 2 }
    }
  }
}

// Azure AI Foundry (account + project) donde corre el AGENTE JOYA por A2A.
// En North Central US para soportar Skills + hosted agents (preview).
resource foundry 'Microsoft.CognitiveServices/accounts@2025-04-01-preview' = {
  name: foundryName
  location: foundryLocation
  kind: 'AIServices'
  sku: { name: 'S0' }
  identity: { type: 'SystemAssigned' }
  properties: {
    allowProjectManagement: true
    customSubDomainName: foundryName
    publicNetworkAccess: 'Enabled'
  }
}

resource foundryProject 'Microsoft.CognitiveServices/accounts/projects@2025-04-01-preview' = {
  parent: foundry
  name: '${namePrefix}-project'
  location: foundryLocation
  identity: { type: 'SystemAssigned' }
  properties: {}
}

// Conexion Application Insights del proyecto: habilita la observabilidad de los
// agentes. El runtime de Agents de Foundry exporta las trazas (OpenTelemetry:
// runs, tool calls, A2A) a este App Insights para inspeccionarlas en KQL.
resource foundryAppInsightsConn 'Microsoft.CognitiveServices/accounts/projects/connections@2025-04-01-preview' = {
  parent: foundryProject
  name: 'appinsights'
  properties: {
    category: 'AppInsights'
    target: appInsights.id
    authType: 'ApiKey'
    isSharedToAll: true
    credentials: {
      key: appInsights.properties.ConnectionString
    }
    metadata: {
      ApiType: 'Azure'
      ResourceId: appInsights.id
    }
  }
}

// Despliegue del modelo que usa el agente joya (gpt-4o por defecto).
resource modelDeployment 'Microsoft.CognitiveServices/accounts/deployments@2025-04-01-preview' = {
  parent: foundry
  name: foundryModelDeployment
  sku: { name: 'GlobalStandard', capacity: foundryModelCapacity }
  properties: {
    model: { format: 'OpenAI', name: foundryModelName, version: foundryModelVersion }
  }
  dependsOn: [ foundryProject ]
}

// Despliegue de embeddings que usan los memory stores (preview) para indexar memoria.
resource embeddingDeployment 'Microsoft.CognitiveServices/accounts/deployments@2025-04-01-preview' = {
  parent: foundry
  name: foundryEmbeddingDeployment
  sku: { name: 'GlobalStandard', capacity: foundryEmbeddingCapacity }
  properties: {
    model: { format: 'OpenAI', name: foundryEmbeddingModelName, version: foundryEmbeddingModelVersion }
  }
  // Serializa con el despliegue de chat (la cuenta no admite creates concurrentes).
  dependsOn: [ modelDeployment ]
}

// La identidad del PROYECTO necesita rol de datos para que los memory stores operen
// (extraer/consolidar/buscar memoria). 'Azure AI User' = 53ca6127-db72-4b80-b1b0-d745d6d5456d.
resource projectAiUser 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(foundry.id, foundryProject.id, 'project-azure-ai-user')
  scope: foundry
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '53ca6127-db72-4b80-b1b0-d745d6d5456d')
    principalId: foundryProject.identity.principalId
    principalType: 'ServicePrincipal'
  }
}

// La identidad del servicio necesita rol de plano de datos para invocar el agente
// (Responses API) en Foundry. 'Azure AI User' = 53ca6127-db72-4b80-b1b0-d745d6d5456d.
resource foundryAiUser 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(foundry.id, uami.id, 'azure-ai-user')
  scope: foundry
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '53ca6127-db72-4b80-b1b0-d745d6d5456d')
    principalId: uami.properties.principalId
    principalType: 'ServicePrincipal'
  }
}

// La identidad necesita leer secretos del Key Vault (RBAC). 'Key Vault Secrets User'
// = 4633458b-17de-408a-b874-0445c86b69e6.
resource kvSecretsUser 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(kv.id, uami.id, 'kv-secrets-user')
  scope: kv
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '4633458b-17de-408a-b874-0445c86b69e6')
    principalId: uami.properties.principalId
    principalType: 'ServicePrincipal'
  }
}

output serviceFqdn string = service.properties.configuration.ingress.fqdn
output keycloakFqdn string = keycloak.properties.configuration.ingress.fqdn
output acrLoginServer string = acr.properties.loginServer
output foundryEndpoint string = 'https://${foundry.name}.services.ai.azure.com/api/projects/${namePrefix}-project'
output foundryLocation string = foundryLocation
output identityClientId string = uami.properties.clientId
output foundryModelDeploymentName string = modelDeployment.name
output foundryEmbeddingDeploymentName string = embeddingDeployment.name
output appInsightsName string = appInsights.name
output logAnalyticsName string = law.name
