@description('Location for all resources')
param location string = 'swedencentral'

@description('Name of the existing VNet to deploy into')
param vnetName string = 'agent-vnet-test'

@description('Address prefix for the jumpbox subnet')
param jumpboxSubnetPrefix string = '192.168.2.0/24'

@description('Name of the jumpbox subnet')
param jumpboxSubnetName string = 'jumpbox-subnet'

@description('VM size')
param vmSize string = 'Standard_B4als_v2'

@description('Admin username for the VM')
param adminUsername string = 'azureuser'

@description('Your public IP address for SSH access')
param allowedSshSourceIp string

@description('SSH public key for VM authentication')
@secure()
param sshPublicKey string

@description('Name of the jumpbox VM')
param vmName string = 'jumpbox-vm'

@description('Name of the Cosmos DB account to grant access to')
param cosmosDbAccountName string = ''

@description('Name of the AI Foundry account to grant agent access to')
param aiFoundryAccountName string = ''

// Reference the existing VNet
resource vnet 'Microsoft.Network/virtualNetworks@2024-05-01' existing = {
  name: vnetName
}

// NSG for jumpbox - only allow SSH from the specified IP
resource nsg 'Microsoft.Network/networkSecurityGroups@2024-05-01' = {
  name: '${vmName}-nsg'
  location: location
  properties: {
    securityRules: [
      {
        name: 'AllowSSH'
        properties: {
          priority: 100
          direction: 'Inbound'
          access: 'Allow'
          protocol: 'Tcp'
          sourcePortRange: '*'
          destinationPortRange: '22'
          sourceAddressPrefix: allowedSshSourceIp
          destinationAddressPrefix: '*'
        }
      }
      {
        name: 'DenyAllInbound'
        properties: {
          priority: 4096
          direction: 'Inbound'
          access: 'Deny'
          protocol: '*'
          sourcePortRange: '*'
          destinationPortRange: '*'
          sourceAddressPrefix: '*'
          destinationAddressPrefix: '*'
        }
      }
    ]
  }
}

// Create the jumpbox subnet in the existing VNet
resource jumpboxSubnet 'Microsoft.Network/virtualNetworks/subnets@2024-05-01' = {
  parent: vnet
  name: jumpboxSubnetName
  properties: {
    addressPrefix: jumpboxSubnetPrefix
    networkSecurityGroup: {
      id: nsg.id
    }
  }
}

// Public IP for SSH access
resource publicIp 'Microsoft.Network/publicIPAddresses@2024-05-01' = {
  name: '${vmName}-pip'
  location: location
  sku: {
    name: 'Standard'
  }
  properties: {
    publicIPAllocationMethod: 'Static'
  }
}

// NIC attached to the jumpbox subnet
resource nic 'Microsoft.Network/networkInterfaces@2024-05-01' = {
  name: '${vmName}-nic'
  location: location
  properties: {
    ipConfigurations: [
      {
        name: 'ipconfig1'
        properties: {
          subnet: {
            id: jumpboxSubnet.id
          }
          privateIPAllocationMethod: 'Dynamic'
          publicIPAddress: {
            id: publicIp.id
          }
        }
      }
    ]
  }
}

// Linux VM
resource vm 'Microsoft.Compute/virtualMachines@2024-07-01' = {
  name: vmName
  location: location
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    hardwareProfile: {
      vmSize: vmSize
    }
    osProfile: {
      computerName: vmName
      adminUsername: adminUsername
      linuxConfiguration: {
        disablePasswordAuthentication: true
        ssh: {
          publicKeys: [
            {
              path: '/home/${adminUsername}/.ssh/authorized_keys'
              keyData: sshPublicKey
            }
          ]
        }
      }
    }
    storageProfile: {
      imageReference: {
        publisher: 'Canonical'
        offer: 'ubuntu-24_04-lts'
        sku: 'server'
        version: 'latest'
      }
      osDisk: {
        createOption: 'FromImage'
        managedDisk: {
          storageAccountType: 'Standard_LRS'
        }
      }
    }
    networkProfile: {
      networkInterfaces: [
        {
          id: nic.id
        }
      ]
    }
  }
}

// Install .NET SDK and cosmicworks CLI
resource vmExtension 'Microsoft.Compute/virtualMachines/extensions@2024-07-01' = {
  parent: vm
  name: 'install-dotnet-cosmicworks'
  location: location
  properties: {
    publisher: 'Microsoft.Azure.Extensions'
    type: 'CustomScript'
    typeHandlerVersion: '2.1'
    autoUpgradeMinorVersion: true
    settings: {
      commandToExecute: 'bash -c "wget https://dot.net/v1/dotnet-install.sh -O /tmp/dotnet-install.sh && chmod +x /tmp/dotnet-install.sh && /tmp/dotnet-install.sh --channel 9.0 --install-dir /usr/share/dotnet && ln -sf /usr/share/dotnet/dotnet /usr/local/bin/dotnet && export DOTNET_ROOT=/usr/share/dotnet && /usr/local/bin/dotnet tool install --tool-path /usr/local/bin cosmicworks --prerelease && curl -sL https://aka.ms/InstallAzureCLIDeb | bash"'
    }
  }
}

// Grant the VM's managed identity Cosmos DB Contributor role if account name is provided
resource cosmosDb 'Microsoft.DocumentDB/databaseAccounts@2024-11-15' existing = if (!empty(cosmosDbAccountName)) {
  name: cosmosDbAccountName
}

// Cosmos DB Built-in Data Contributor role (00000000-0000-0000-0000-000000000002)
resource cosmosDbRoleAssignment 'Microsoft.DocumentDB/databaseAccounts/sqlRoleAssignments@2024-11-15' = if (!empty(cosmosDbAccountName)) {
  parent: cosmosDb
  name: guid(vm.id, cosmosDb.id, '00000000-0000-0000-0000-000000000002', uniqueString(deployment().name))
  properties: {
    principalId: vm.identity.principalId
    roleDefinitionId: '${cosmosDb.id}/sqlRoleDefinitions/00000000-0000-0000-0000-000000000002'
    scope: cosmosDb.id
  }
}

// Cosmos DB Operator (control plane) - allows creating databases and containers
var cosmosDbOperatorRoleId = '230815da-be43-4aae-9cb4-875f7bd000aa'
resource cosmosDbOperatorRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = if (!empty(cosmosDbAccountName)) {
  name: guid(vm.id, cosmosDb.id, cosmosDbOperatorRoleId)
  scope: cosmosDb
  properties: {
    principalId: vm.identity.principalId
    principalType: 'ServicePrincipal'
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', cosmosDbOperatorRoleId)
  }
}

// Create the cosmicworks database and containers for sample data
resource cosmicworksDb 'Microsoft.DocumentDB/databaseAccounts/sqlDatabases@2024-11-15' = if (!empty(cosmosDbAccountName)) {
  parent: cosmosDb
  name: 'cosmicworks'
  properties: {
    resource: {
      id: 'cosmicworks'
    }
  }
}

resource productsContainer 'Microsoft.DocumentDB/databaseAccounts/sqlDatabases/containers@2024-11-15' = if (!empty(cosmosDbAccountName)) {
  parent: cosmicworksDb
  name: 'products'
  properties: {
    resource: {
      id: 'products'
      partitionKey: {
        paths: ['/categoryId']
        kind: 'Hash'
      }
    }
  }
}

resource employeesContainer 'Microsoft.DocumentDB/databaseAccounts/sqlDatabases/containers@2024-11-15' = if (!empty(cosmosDbAccountName)) {
  parent: cosmicworksDb
  name: 'employees'
  properties: {
    resource: {
      id: 'employees'
      partitionKey: {
        paths: ['/departmentId']
        kind: 'Hash'
      }
    }
  }
}

output vmPublicIp string = publicIp.properties.ipAddress
output vmName string = vm.name
output adminUsername string = adminUsername
output sshCommand string = 'ssh -i ~/.ssh/jumpbox_key ${adminUsername}@${publicIp.properties.ipAddress}'

// Grant the VM's managed identity AI Foundry roles for agent operations
resource aiFoundryAccount 'Microsoft.CognitiveServices/accounts@2025-04-01-preview' existing = if (!empty(aiFoundryAccountName)) {
  name: aiFoundryAccountName
}

// Azure AI Developer - allows creating/managing agents, threads, and runs
var azureAiDeveloperRoleId = '64702f94-c441-49e6-a78b-ef80e0188fee'
resource aiDeveloperRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = if (!empty(aiFoundryAccountName)) {
  name: guid(vm.id, aiFoundryAccount.id, azureAiDeveloperRoleId)
  scope: aiFoundryAccount
  properties: {
    principalId: vm.identity.principalId
    principalType: 'ServicePrincipal'
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', azureAiDeveloperRoleId)
  }
}
