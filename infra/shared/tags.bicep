// Common tagging module for ghost-runner platform resources.
// All resources should use this module to ensure consistent tagging.

@description('The deployment environment (e.g., dev, staging, prod).')
param environment string

@description('The Azure region where the resource is deployed.')
param location string = ''

@description('Additional tags to merge with the default tag set.')
param extraTags object = {}

var defaultTags = {
  project: 'ghost-runner'
  environment: environment
  managedBy: 'bicep'
  location: location
}

@description('Merged tags combining defaults with any extra tags provided.')
output tags object = union(defaultTags, extraTags)
