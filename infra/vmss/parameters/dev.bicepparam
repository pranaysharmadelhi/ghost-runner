using '../main.bicep'

param environment = 'dev'

param locations = [
  'eastus'
  'eastus2'
  'centralus'
]

param galleryImageVersionId = '/subscriptions/<DEV_SUBSCRIPTION_ID>/resourceGroups/rg-ghostrunner-gallery-dev/providers/Microsoft.Compute/galleries/galGhostRunnerDev/images/ghost-runner-worker/versions/latest'

param acrName = 'acrghostrunnerdev'

param acrId = '/subscriptions/<DEV_SUBSCRIPTION_ID>/resourceGroups/rg-ghostrunner-acr-dev/providers/Microsoft.ContainerRegistry/registries/acrghostrunnerdev'

param vmSize = 'Standard_D4as_v5'

param defaultCapacity = 0

param maxCapacity = 10
