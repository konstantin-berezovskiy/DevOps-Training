param base string
param location string
param tags object
param adminUsername string
@secure()
param adminPassword string
param workstationSize string
param nodeSize string
param nodeCount int
param allowedSourceCidrs array
param webPorts array
param quizSourceCidrs array
param shutdownTime string
param shutdownTimezone string
param advanced bool
param instructorKeys array
@secure()
param nodePrivateKeyB64 string
param nodePublicKey string
param labResourceGroup string

var nodeIps = [for i in range(0, nodeCount): '10.10.1.${11 + i}']
var vmNames = concat(['${base}-ws'], map(range(1, nodeCount), i => '${base}-node${i}'))
var image = { publisher: 'Canonical', offer: 'ubuntu-24_04-lts', sku: 'server', version: 'latest' }
var keyPath = '/home/${adminUsername}/.ssh/authorized_keys'

// --- Сеть -------------------------------------------------------------------
resource nsg 'Microsoft.Network/networkSecurityGroups@2024-05-01' = {
  name: '${base}-nsg'
  location: location
  tags: tags
  properties: {
    securityRules: concat([
      {
        name: 'ssh-from-classroom'
        properties: {
          priority: 100
          direction: 'Inbound'
          access: 'Allow'
          protocol: 'Tcp'
          sourcePortRange: '*'
          sourceAddressPrefixes: allowedSourceCidrs
          destinationAddressPrefix: '*'
          destinationPortRange: '22'
        }
      }
      {
        name: 'web-from-classroom'
        properties: {
          priority: 110
          direction: 'Inbound'
          access: 'Allow'
          protocol: 'Tcp'
          sourcePortRange: '*'
          sourceAddressPrefixes: allowedSourceCidrs
          destinationAddressPrefix: '*'
          destinationPortRanges: webPorts
        }
      }
    ], empty(quizSourceCidrs) ? [] : [
      {
        name: 'quiz-from-class'
        properties: {
          priority: 120
          direction: 'Inbound'
          access: 'Allow'
          protocol: 'Tcp'
          sourcePortRange: '*'
          sourceAddressPrefixes: quizSourceCidrs
          destinationAddressPrefix: '*'
          destinationPortRange: '8002'
        }
      }
    ])
  }
}

resource natIp 'Microsoft.Network/publicIPAddresses@2024-05-01' = {
  name: '${base}-nat-ip'
  location: location
  tags: tags
  sku: { name: 'Standard' }
  properties: { publicIPAllocationMethod: 'Static' }
}

// Подсеть приватная (без исходящего интернета по умолчанию): узлам он нужен для apt и Docker
resource nat 'Microsoft.Network/natGateways@2024-05-01' = {
  name: '${base}-nat'
  location: location
  tags: tags
  sku: { name: 'Standard' }
  properties: {
    idleTimeoutInMinutes: 10
    publicIpAddresses: [{ id: natIp.id }]
  }
}

resource vnet 'Microsoft.Network/virtualNetworks@2024-05-01' = {
  name: '${base}-vnet'
  location: location
  tags: tags
  properties: {
    addressSpace: { addressPrefixes: ['10.10.0.0/16'] }
    subnets: [
      {
        name: 'lab'
        properties: {
          addressPrefix: '10.10.1.0/24'
          defaultOutboundAccess: false
          natGateway: { id: nat.id }
          networkSecurityGroup: { id: nsg.id }
        }
      }
    ]
  }
}

resource wsIp 'Microsoft.Network/publicIPAddresses@2024-05-01' = {
  name: '${base}-ws-pip'
  location: location
  tags: tags
  sku: { name: 'Standard' }
  properties: {
    publicIPAllocationMethod: 'Static'
    dnsSettings: { domainNameLabel: '${base}-ws-${take(uniqueString(resourceGroup().id), 5)}' }
  }
}

resource wsNic 'Microsoft.Network/networkInterfaces@2024-05-01' = {
  name: '${base}-ws-nic'
  location: location
  tags: tags
  properties: {
    ipConfigurations: [
      {
        name: 'ipconfig1'
        properties: {
          subnet: { id: vnet.properties.subnets[0].id }
          privateIPAllocationMethod: 'Static'
          privateIPAddress: '10.10.1.10'
          publicIPAddress: { id: wsIp.id }
        }
      }
    ]
  }
}

resource nodeNic 'Microsoft.Network/networkInterfaces@2024-05-01' = [for i in range(0, nodeCount): {
  name: '${base}-node${i + 1}-nic'
  location: location
  tags: tags
  properties: {
    ipConfigurations: [
      {
        name: 'ipconfig1'
        properties: {
          subnet: { id: vnet.properties.subnets[0].id }
          privateIPAllocationMethod: 'Static'
          privateIPAddress: nodeIps[i]
        }
      }
    ]
  }
}]

// --- cloud-init -------------------------------------------------------------
var inventory = '# Инвентарь ЛР 3 (сгенерирован стендом)\n[web]\n${join(map(range(1, nodeCount), i => 'node${i} ansible_host=10.10.1.${10 + i}'), '\n')}\n\n[all:vars]\nansible_user=${adminUsername}\nansible_ssh_private_key_file=~/.ssh/id_ed25519\nansible_python_interpreter=/usr/bin/python3\n'
var hosts = '${join(map(range(1, nodeCount), i => '10.10.1.${10 + i} node${i}'), '\n')}\n'

var wsValues = {
  USER: adminUsername
  PRIVATE_KEY_B64: nodePrivateKeyB64
  PUBLIC_KEY_B64: base64('${nodePublicKey}\n')
  INVENTORY_B64: base64(inventory)
  HOSTS_B64: base64(hosts)
  LAB_RG: labResourceGroup
  SUBSCRIPTION_ID: subscription().subscriptionId
  PUBLIC_IP: wsIp.properties.ipAddress
  WORKSTATION_SCRIPT_B64: loadFileAsBase64('../scripts/install-workstation.sh')
  ADVANCED_SCRIPT_B64: loadFileAsBase64('../scripts/install-advanced.sh')
  ADVANCED_NODES_B64: loadFileAsBase64('../scripts/advanced-nodes.yml')
  ADVANCED: advanced ? 'true' : 'false'
}
var nodeCloudInit = replace(
  replace(loadTextContent('../cloud-init/node.yaml'), '@@USER@@', adminUsername),
  '@@NODE_SCRIPT_B64@@', loadFileAsBase64('../scripts/install-node.sh'))

// --- Виртуальные машины -----------------------------------------------------
resource ws 'Microsoft.Compute/virtualMachines@2024-07-01' = {
  name: '${base}-ws'
  location: location
  tags: tags
  identity: { type: 'SystemAssigned' }
  properties: {
    hardwareProfile: { vmSize: workstationSize }
    networkProfile: { networkInterfaces: [{ id: wsNic.id }] }
    osProfile: {
      computerName: 'workstation'
      adminUsername: adminUsername
      adminPassword: adminPassword
      customData: base64(reduce(items(wsValues), loadTextContent('../cloud-init/workstation.yaml'), (text, v) => replace(string(text), '@@${v.key}@@', v.value)))
      linuxConfiguration: {
        disablePasswordAuthentication: false
        ssh: { publicKeys: map(concat([nodePublicKey], instructorKeys), k => { path: keyPath, keyData: k }) }
      }
    }
    storageProfile: {
      imageReference: image
      osDisk: { createOption: 'FromImage', caching: 'ReadWrite', diskSizeGB: 64, managedDisk: { storageAccountType: 'Premium_LRS' } }
    }
  }
}

resource node 'Microsoft.Compute/virtualMachines@2024-07-01' = [for i in range(0, nodeCount): {
  name: '${base}-node${i + 1}'
  location: location
  tags: tags
  properties: {
    hardwareProfile: { vmSize: nodeSize }
    networkProfile: { networkInterfaces: [{ id: nodeNic[i].id }] }
    osProfile: {
      computerName: 'node${i + 1}'
      adminUsername: adminUsername
      customData: base64(nodeCloudInit)
      linuxConfiguration: {
        disablePasswordAuthentication: true
        ssh: { publicKeys: [{ path: keyPath, keyData: nodePublicKey }] }
      }
    }
    storageProfile: {
      imageReference: image
      osDisk: { createOption: 'FromImage', caching: 'ReadWrite', managedDisk: { storageAccountType: 'StandardSSD_LRS' } }
    }
  }
}]

resource shutdown 'Microsoft.DevTestLab/schedules@2018-09-15' = [for name in vmNames: if (!empty(shutdownTime)) {
  name: 'shutdown-computevm-${name}'
  location: location
  tags: tags
  properties: {
    status: 'Enabled'
    taskType: 'ComputeVmShutdownTask'
    dailyRecurrence: { time: shutdownTime }
    timeZoneId: shutdownTimezone
    notificationSettings: { status: 'Disabled', timeInMinutes: 30 }
    targetResourceId: resourceId('Microsoft.Compute/virtualMachines', name)
  }
  dependsOn: [ws, node]
}]

output principalId string = ws.identity.principalId
output workstationIp string = wsIp.properties.ipAddress
output workstationFqdn string = wsIp.properties.dnsSettings.fqdn
output nodeIps array = nodeIps
