// Per-region networking module for ghost-runner VMSS workers.
// Creates a VNet with a worker subnet and an NSG that denies all inbound traffic.

// ---------------------------------------------------------------------------
// Parameters
// ---------------------------------------------------------------------------

@description('Azure region for the networking resources.')
param location string

@description('Deployment environment.')
@allowed(['dev', 'prod'])
param environment string

@description('Resource tags to apply.')
param tags object

@description('Address prefix for the virtual network (e.g., 10.0.0.0/16).')
param vnetAddressPrefix string = '10.0.0.0/16'

@description('Address prefix for the worker subnet (e.g., 10.0.0.0/20).')
param subnetAddressPrefix string = '10.0.0.0/20'

// ---------------------------------------------------------------------------
// Variables
// ---------------------------------------------------------------------------

var locationShort = replace(replace(replace(replace(replace(replace(replace(replace(location, 'eastus2', 'eus2'), 'eastus', 'eus'), 'centralus', 'cus'), 'southcentralus', 'scus'), 'northcentralus', 'ncus'), 'westus2', 'wus2'), 'westus3', 'wus3'), 'westus', 'wus')
var nsgName = 'nsg-ghostrunner-${environment}-${locationShort}'
var vnetName = 'vnet-ghostrunner-${environment}-${locationShort}'
var subnetName = 'snet-workers'

// ---------------------------------------------------------------------------
// Resources
// ---------------------------------------------------------------------------

@description('Network Security Group — denies all inbound, allows outbound.')
resource nsg 'Microsoft.Network/networkSecurityGroups@2023-09-01' = {
  name: nsgName
  location: location
  tags: tags
  properties: {
    securityRules: [
      {
        name: 'DenyAllInbound'
        properties: {
          priority: 4096
          direction: 'Inbound'
          access: 'Deny'
          protocol: '*'
          sourceAddressPrefix: '*'
          sourcePortRange: '*'
          destinationAddressPrefix: '*'
          destinationPortRange: '*'
          description: 'Deny all inbound traffic to worker VMs.'
        }
      }
      {
        name: 'AllowAllOutbound'
        properties: {
          priority: 100
          direction: 'Outbound'
          access: 'Allow'
          protocol: '*'
          sourceAddressPrefix: '*'
          sourcePortRange: '*'
          destinationAddressPrefix: '*'
          destinationPortRange: '*'
          description: 'Allow all outbound traffic from worker VMs.'
        }
      }
    ]
  }
}

@description('Virtual network with a dedicated worker subnet.')
resource vnet 'Microsoft.Network/virtualNetworks@2023-09-01' = {
  name: vnetName
  location: location
  tags: tags
  properties: {
    addressSpace: {
      addressPrefixes: [
        vnetAddressPrefix
      ]
    }
    subnets: [
      {
        name: subnetName
        properties: {
          addressPrefix: subnetAddressPrefix
          networkSecurityGroup: {
            id: nsg.id
          }
        }
      }
    ]
  }
}

// ---------------------------------------------------------------------------
// Outputs
// ---------------------------------------------------------------------------

@description('The resource ID of the worker subnet.')
output subnetId string = vnet.properties.subnets[0].id

@description('The resource ID of the virtual network.')
output vnetId string = vnet.id

@description('The resource ID of the network security group.')
output nsgId string = nsg.id
