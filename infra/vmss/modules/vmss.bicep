// VMSS module for ghost-runner workers.
// Deploys a Flexible-orchestration Spot VMSS with ephemeral OS disk,
// system-assigned managed identity, and no SSH/password access.

// ---------------------------------------------------------------------------
// Parameters
// ---------------------------------------------------------------------------

@description('Azure region for the VMSS deployment.')
param location string

@description('Deployment environment.')
@allowed(['dev', 'prod'])
param environment string

@description('Resource tags to apply.')
param tags object

@description('Resource ID of the subnet to attach VMSS instances to.')
param subnetId string

@description('Resource ID of the Azure Compute Gallery image version.')
param imageReferenceId string

@description('VM size for scale set instances.')
param vmSize string = 'Standard_D4as_v5'

@description('Default number of instances (scaled to zero by default).')
@minValue(0)
@maxValue(50)
param defaultCapacity int = 0

@description('Maximum number of instances the scale set can scale to. Used by autoscale rules outside this module.')
@minValue(1)
@maxValue(50)
#disable-next-line no-unused-params
param maxCapacity int = 50

@description('Admin username for the VMSS instances (password auth is disabled).')
param adminUsername string = 'ghostrunner'

// ---------------------------------------------------------------------------
// Variables
// ---------------------------------------------------------------------------

var locationShort = replace(replace(replace(replace(replace(replace(replace(replace(location, 'eastus2', 'eus2'), 'eastus', 'eus'), 'centralus', 'cus'), 'southcentralus', 'scus'), 'northcentralus', 'ncus'), 'westus2', 'wus2'), 'westus3', 'wus3'), 'westus', 'wus')
var vmssName = 'vmss-ghostrunner-${environment}-${locationShort}'

// Minimal cloud-init: ensure Docker daemon is running on first boot.
var cloudInitScript = '''
#cloud-config
runcmd:
  - systemctl enable docker
  - systemctl start docker
'''

// ---------------------------------------------------------------------------
// Resources
// ---------------------------------------------------------------------------

@description('Flexible-orchestration Spot VMSS for ghost-runner workers.')
resource vmss 'Microsoft.Compute/virtualMachineScaleSets@2024-03-01' = {
  name: vmssName
  location: location
  tags: tags
  identity: {
    type: 'SystemAssigned'
  }
  sku: {
    name: vmSize
    tier: 'Standard'
    capacity: defaultCapacity
  }
  properties: {
    orchestrationMode: 'Flexible'
    platformFaultDomainCount: 1
    priorityMixPolicy: {
      baseRegularPriorityCount: 0
      regularPriorityPercentageAboveBase: 0
    }
    virtualMachineProfile: {
      priority: 'Spot'
      evictionPolicy: 'Deallocate'
      billingProfile: {
        maxPrice: -1 // pay up to on-demand price
      }
      osProfile: {
        computerNamePrefix: 'gr-${locationShort}'
        adminUsername: adminUsername
        linuxConfiguration: {
          disablePasswordAuthentication: true
          provisionVMAgent: true
        }
        customData: base64(cloudInitScript)
      }
      storageProfile: {
        imageReference: {
          id: imageReferenceId
        }
        osDisk: {
          createOption: 'FromImage'
          caching: 'ReadOnly'
          diffDiskSettings: {
            option: 'Local'
            placement: 'ResourceDisk'
          }
          managedDisk: {
            storageAccountType: 'Standard_LRS'
          }
        }
      }
      networkProfile: {
        networkApiVersion: '2020-11-01'
        networkInterfaceConfigurations: [
          {
            name: 'nic-${vmssName}'
            properties: {
              primary: true
              enableAcceleratedNetworking: true
              ipConfigurations: [
                {
                  name: 'ipconfig1'
                  properties: {
                    primary: true
                    subnet: {
                      id: subnetId
                    }
                  }
                }
              ]
            }
          }
        ]
      }
    }
    scaleInPolicy: {
      rules: [
        'OldestVM'
      ]
    }
  }
}

// ---------------------------------------------------------------------------
// Outputs
// ---------------------------------------------------------------------------

@description('The resource ID of the VMSS.')
output vmssId string = vmss.id

@description('The name of the VMSS.')
output vmssName string = vmss.name

@description('The principal ID of the VMSS system-assigned managed identity.')
output principalId string = vmss.identity.principalId
