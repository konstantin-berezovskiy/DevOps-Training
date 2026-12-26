// Стенд одного слушателя: группы ресурсов, сеть, рабочая VM, узлы, песочница.
// Запуск: deploy.ps1 (создаёт ключ и пароль, читает ../stands.tfvars.json).
targetScope = 'subscription'

@description('Логин слушателя: строчные латинские буквы и цифры')
@minLength(1)
@maxLength(10)
param student string
param location string
param prefix string = 'devops'
param adminUsername string = 'student'
param workstationSize string = 'Standard_D4s_v5'
param nodeSize string = 'Standard_B2s'
@minValue(1)
@maxValue(9)
param nodeCount int = 2
@description('Откуда разрешены SSH и веб-порты')
param allowedSourceCidrs array
param webPorts array = [
  '80', '8080', '5000', '5106', '5200', '3000', '5601', '8000', '8001', '8002', '8003', '8929', '9090', '9093', '18080', '20001'
]
@description('Откуда открыт только порт 8002 (итоговый тест). Пусто — правило не создаётся')
param quizSourceCidrs array = []
@description('Автоотключение, HHMM. Пусто — не создавать')
param shutdownTime string = '1430'
param shutdownTimezone string = 'UTC'
@description('Ставить инструменты углублённого курса')
param advanced bool = true
@description('Открытые ключи преподавателя и рабочих мест: вход на рабочую VM')
param instructorKeys array = []
@secure()
param adminPassword string
@secure()
@description('Закрытый ключ рабочая VM -> узлы, base64')
param nodePrivateKeyB64 string
param nodePublicKey string
param tags object = { course: 'devops-basic' }

var base = '${prefix}-${student}'
var allTags = union(tags, { student: student })

resource standRg 'Microsoft.Resources/resourceGroups@2024-03-01' = {
  name: '${base}-stand-rg'
  location: location
  tags: allTags
}

resource labRg 'Microsoft.Resources/resourceGroups@2024-03-01' = {
  name: '${base}-lab-rg'
  location: location
  tags: allTags
}

module stand 'stand.bicep' = {
  name: '${base}-stand'
  scope: standRg
  params: {
    base: base
    location: location
    tags: allTags
    adminUsername: adminUsername
    adminPassword: adminPassword
    workstationSize: workstationSize
    nodeSize: nodeSize
    nodeCount: nodeCount
    allowedSourceCidrs: allowedSourceCidrs
    webPorts: webPorts
    quizSourceCidrs: quizSourceCidrs
    shutdownTime: shutdownTime
    shutdownTimezone: shutdownTimezone
    advanced: advanced
    instructorKeys: instructorKeys
    nodePrivateKeyB64: nodePrivateKeyB64
    nodePublicKey: nodePublicKey
    labResourceGroup: labRg.name
  }
}

module labRole 'lab-role.bicep' = {
  name: '${base}-lab-role'
  scope: labRg
  params: { principalId: stand.outputs.principalId, vmName: '${base}-ws' }
}

output workstationIp string = stand.outputs.workstationIp
output workstationFqdn string = stand.outputs.workstationFqdn
output nodeIps array = stand.outputs.nodeIps
output labResourceGroup string = labRg.name
