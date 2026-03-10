using './dns-resolver.bicep'

param location = 'swedencentral'
param vnetName = 'agent-vnet-test'
param dnsResolverSubnetPrefix = '192.168.4.0/24'
param resolverName = 'dns-resolver'
