// Azure Container Registry for the ghost-runner platform.
// Premium SKU with geo-replication across US regions for fast image pulls.

targetScope = 'resourceGroup'

// ---------------------------------------------------------------------------
// Parameters
// ---------------------------------------------------------------------------

@description('Base name for the ACR resource. Must be globally unique, alphanumeric only.')
@minLength(5)
@maxLength(50)
param acrName string

@description('Primary Azure region for the ACR resource.')
param location string = resourceGroup().location

@description('Deployment environment.')
@allowed(['dev', 'prod'])
param environment string

@description('Additional US regions to geo-replicate the registry to.')
param replicationLocations array = [
  'eastus2'
  'centralus'
  'southcentralus'
  'westus2'
  'westus3'
]

// ---------------------------------------------------------------------------
// Variables
// ---------------------------------------------------------------------------

var tags = {
  project: 'ghost-runner'
  environment: environment
  managedBy: 'bicep'
}

// ---------------------------------------------------------------------------
// Resources
// ---------------------------------------------------------------------------

@description('Premium ACR with geo-replication and managed identity auth only.')
resource acr 'Microsoft.ContainerRegistry/registries@2023-07-01' = {
  name: acrName
  location: location
  tags: tags
  sku: {
    name: 'Premium'
  }
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    adminUserEnabled: false
    publicNetworkAccess: 'Enabled'
    zoneRedundancy: 'Disabled'
    policies: {
      retentionPolicy: {
        status: 'enabled'
        days: 30
      }
      trustPolicy: {
        type: 'Notary'
        status: 'enabled'
      }
    }
  }
}

@description('Geo-replications for fast image pulls across US regions.')
resource replications 'Microsoft.ContainerRegistry/registries/replications@2023-07-01' = [
  for replicationLocation in replicationLocations: {
    parent: acr
    name: replicationLocation
    location: replicationLocation
    properties: {
      zoneRedundancy: 'Disabled'
    }
  }
]

// ---------------------------------------------------------------------------
// Outputs
// ---------------------------------------------------------------------------

@description('The resource ID of the container registry.')
output acrId string = acr.id

@description('The login server URL for the container registry.')
output acrLoginServer string = acr.properties.loginServer

@description('The name of the container registry.')
output acrName string = acr.name
