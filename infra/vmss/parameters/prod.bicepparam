using '../main.bicep'

param environment = 'prod'

param locations = [
  'eastus'
  'eastus2'
  'centralus'
  'southcentralus'
  'northcentralus'
  'westus'
  'westus2'
  'westus3'
]

param galleryImageVersionId = '/subscriptions/<PROD_SUBSCRIPTION_ID>/resourceGroups/rg-ghostrunner-gallery-prod/providers/Microsoft.Compute/galleries/galGhostRunnerProd/images/ghost-runner-worker/versions/latest'

param acrName = 'acrghострunnerprod'

param acrId = '/subscriptions/<PROD_SUBSCRIPTION_ID>/resourceGroups/rg-ghostrunner-acr-prod/providers/Microsoft.ContainerRegistry/registries/acrghострunnerprod'

param vmSize = 'Standard_D4as_v5'

param defaultCapacity = 0

param maxCapacity = 50
