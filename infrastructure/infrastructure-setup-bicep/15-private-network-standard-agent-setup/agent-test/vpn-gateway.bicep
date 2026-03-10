@description('Location for all resources')
param location string = 'swedencentral'

@description('Name of the existing VNet to deploy into')
param vnetName string = 'agent-vnet-test'

@description('Address prefix for the GatewaySubnet')
param gatewaySubnetPrefix string = '192.168.3.0/24'

@description('VPN client address pool prefix (must not overlap with VNet address space)')
param vpnClientAddressPoolPrefix string = '172.16.0.0/24'

@description('VPN Gateway SKU')
@allowed([
  'VpnGw1'
  'VpnGw2'
])
param gatewaySku string = 'VpnGw1'

@description('Name of the VPN Gateway')
param gatewayName string = 'vpn-gateway'

// Reference the existing VNet
resource vnet 'Microsoft.Network/virtualNetworks@2024-05-01' existing = {
  name: vnetName
}

// Azure requires the subnet to be named exactly 'GatewaySubnet'
resource gatewaySubnet 'Microsoft.Network/virtualNetworks/subnets@2024-05-01' = {
  parent: vnet
  name: 'GatewaySubnet'
  properties: {
    addressPrefix: gatewaySubnetPrefix
  }
}

// Public IP for VPN Gateway
resource gatewayPip 'Microsoft.Network/publicIPAddresses@2024-05-01' = {
  name: '${gatewayName}-pip'
  location: location
  sku: {
    name: 'Standard'
  }
  properties: {
    publicIPAllocationMethod: 'Static'
  }
}

// VPN Gateway with P2S using Entra ID authentication
resource vpnGateway 'Microsoft.Network/virtualNetworkGateways@2024-05-01' = {
  name: gatewayName
  location: location
  properties: {
    gatewayType: 'Vpn'
    vpnType: 'RouteBased'
    vpnGatewayGeneration: 'Generation1'
    sku: {
      name: gatewaySku
      tier: gatewaySku
    }
    ipConfigurations: [
      {
        name: 'default'
        properties: {
          publicIPAddress: {
            id: gatewayPip.id
          }
          subnet: {
            id: gatewaySubnet.id
          }
          privateIPAllocationMethod: 'Dynamic'
        }
      }
    ]
    vpnClientConfiguration: {
      vpnClientAddressPool: {
        addressPrefixes: [
          vpnClientAddressPoolPrefix
        ]
      }
      vpnClientProtocols: [
        'OpenVPN'
      ]
      vpnAuthenticationTypes: [
        'AAD'
      ]
      aadTenant: '${environment().authentication.loginEndpoint}${tenant().tenantId}/'
      aadAudience: 'c632b3df-fb67-4d84-bdcf-b95ad541b5c8'
      aadIssuer: 'https://sts.windows.net/${tenant().tenantId}/'
    }
  }
}

output gatewayId string = vpnGateway.id
output gatewayPublicIp string = gatewayPip.properties.ipAddress
output vpnClientAddressPool string = vpnClientAddressPoolPrefix
