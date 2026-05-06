// Identity module — assigns AcrPull role to a VMSS managed identity on an ACR.

// ---------------------------------------------------------------------------
// Parameters
// ---------------------------------------------------------------------------

@description('The principal ID of the VMSS system-assigned managed identity.')
param principalId string

@description('The resource ID of the Azure Container Registry.')
param acrId string

@description('A unique suffix to disambiguate role assignment names across regions.')
param roleAssignmentNameSuffix string

// ---------------------------------------------------------------------------
// Variables
// ---------------------------------------------------------------------------

// AcrPull built-in role: 7f951dda-4ed3-4680-a7ca-43fe172d538d
var acrPullRoleDefinitionId = subscriptionResourceId(
  'Microsoft.Authorization/roleDefinitions',
  '7f951dda-4ed3-4680-a7ca-43fe172d538d'
)

// ---------------------------------------------------------------------------
// Resources
// ---------------------------------------------------------------------------

@description('AcrPull role assignment granting the VMSS identity read-only access to pull images.')
resource acrPullRoleAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(acrId, principalId, acrPullRoleDefinitionId, roleAssignmentNameSuffix)
  scope: acr
  properties: {
    principalId: principalId
    roleDefinitionId: acrPullRoleDefinitionId
    principalType: 'ServicePrincipal'
  }
}

@description('Reference to the existing ACR for scoping the role assignment.')
resource acr 'Microsoft.ContainerRegistry/registries@2023-07-01' existing = {
  name: last(split(acrId, '/'))
}
