@description('Location for all resources')
param location string = 'swedencentral'

@description('Name of the existing VNet to deploy into')
param vnetName string = 'agent-vnet-test'

@description('Address prefix for the DNS resolver inbound subnet')
param dnsResolverSubnetPrefix string = '192.168.4.0/24'

@description('Name of the DNS Private Resolver')
param resolverName string = 'dns-resolver'

// Reference the existing VNet
resource vnet 'Microsoft.Network/virtualNetworks@2024-05-01' existing = {
  name: vnetName
}

// Dedicated subnet for DNS resolver inbound endpoint (requires delegation)
resource dnsResolverSubnet 'Microsoft.Network/virtualNetworks/subnets@2024-05-01' = {
  parent: vnet
  name: 'dns-resolver-inbound-subnet'
  properties: {
    addressPrefix: dnsResolverSubnetPrefix
    delegations: [
      {
        name: 'dns-resolver-delegation'
        properties: {
          serviceName: 'Microsoft.Network/dnsResolvers'
        }
      }
    ]
  }
}

// Azure DNS Private Resolver
resource dnsResolver 'Microsoft.Network/dnsResolvers@2022-07-01' = {
  name: resolverName
  location: location
  properties: {
    virtualNetwork: {
      id: vnet.id
    }
  }
}

// Inbound endpoint — VPN clients send DNS queries to this IP
resource inboundEndpoint 'Microsoft.Network/dnsResolvers/inboundEndpoints@2022-07-01' = {
  parent: dnsResolver
  name: 'inbound-endpoint'
  location: location
  properties: {
    ipConfigurations: [
      {
        subnet: {
          id: dnsResolverSubnet.id
        }
        privateIpAllocationMethod: 'Dynamic'
      }
    ]
  }
}

output resolverName string = dnsResolver.name
output inboundEndpointIp string = inboundEndpoint.properties.ipConfigurations[0].privateIpAddress
