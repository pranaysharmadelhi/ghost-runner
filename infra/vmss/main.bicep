// Top-level deployment for ghost-runner VMSS fleet.
// Deploys networking and VMSS per region, then assigns AcrPull roles.

targetScope = 'resourceGroup'

// ---------------------------------------------------------------------------
// Parameters
// ---------------------------------------------------------------------------

@description('Deployment environment.')
@allowed(['dev', 'prod'])
param environment string

@description('List of Azure regions to deploy VMSS fleet into.')
param locations array = [
  'eastus'
  'eastus2'
  'centralus'
  'southcentralus'
  'northcentralus'
  'westus'
  'westus2'
  'westus3'
]

@description('Resource ID of the Azure Compute Gallery image version to use for VMSS instances.')
param galleryImageVersionId string

@description('Name of the Azure Container Registry (informational, used for pipeline context).')
#disable-next-line no-unused-params
param acrName string

@description('Resource ID of the ACR (used for role assignment scoping).')
param acrId string

@description('VM size for scale set instances.')
param vmSize string = 'Standard_D4as_v5'

@description('Default number of instances per VMSS (scaled to zero by default).')
@minValue(0)
@maxValue(50)
param defaultCapacity int = 0

@description('Maximum number of instances per VMSS.')
@minValue(1)
@maxValue(50)
param maxCapacity int = 50

@description('VNet address prefix applied to every region.')
param vnetAddressPrefix string = '10.0.0.0/16'

@description('Worker subnet address prefix applied to every region.')
param subnetAddressPrefix string = '10.0.0.0/20'

// ---------------------------------------------------------------------------
// Variables
// ---------------------------------------------------------------------------

var tags = {
  project: 'ghost-runner'
  environment: environment
  managedBy: 'bicep'
}

// ---------------------------------------------------------------------------
// Modules
// ---------------------------------------------------------------------------

@description('Per-region networking — VNet, subnet, and NSG.')
module networking 'modules/networking.bicep' = [
  for (loc, i) in locations: {
    name: 'networking-${loc}'
    params: {
      location: loc
      environment: environment
      tags: tags
      vnetAddressPrefix: vnetAddressPrefix
      subnetAddressPrefix: subnetAddressPrefix
    }
  }
]

@description('Per-region VMSS — Flexible-orchestration Spot instances.')
module vmss 'modules/vmss.bicep' = [
  for (loc, i) in locations: {
    name: 'vmss-${loc}'
    params: {
      location: loc
      environment: environment
      tags: tags
      subnetId: networking[i].outputs.subnetId
      imageReferenceId: galleryImageVersionId
      vmSize: vmSize
      defaultCapacity: defaultCapacity
      maxCapacity: maxCapacity
    }
    dependsOn: [
      networking[i]
    ]
  }
]

@description('AcrPull role assignment per VMSS managed identity.')
module identity 'modules/identity.bicep' = [
  for (loc, i) in locations: {
    name: 'identity-${loc}'
    params: {
      principalId: vmss[i].outputs.principalId
      acrId: acrId
      roleAssignmentNameSuffix: loc
    }
    dependsOn: [
      vmss[i]
    ]
  }
]

// ---------------------------------------------------------------------------
// Outputs
// ---------------------------------------------------------------------------

@description('Names of all deployed VMSS instances.')
output vmssNames array = [for (loc, i) in locations: vmss[i].outputs.vmssName]

@description('Principal IDs of all VMSS managed identities.')
output vmssPrincipalIds array = [for (loc, i) in locations: vmss[i].outputs.principalId]
