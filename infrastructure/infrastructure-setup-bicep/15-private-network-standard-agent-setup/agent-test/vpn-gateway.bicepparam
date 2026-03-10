using './vpn-gateway.bicep'

param location = 'swedencentral'
param vnetName = 'agent-vnet-test'
param gatewaySubnetPrefix = '192.168.3.0/24'
param vpnClientAddressPoolPrefix = '172.16.0.0/24'
param gatewaySku = 'VpnGw1'
param gatewayName = 'vpn-gateway'
