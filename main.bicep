targetScope = 'resourceGroup'

@description('Kort navn der bruges foran alle ressourcer')
param prefix string = 'fitlife'

@description('Miljø, fx prod')
param environment string = 'prod'

param location string = resourceGroup().location

@description('Docker Hub-brugeren som images hentes fra')
param dockerUser string

@description('Offentlig SSH-nøgle til VM\'en')
@secure()
param sshPublicKey string

@description('IP-adresse der må SSH ind på VM\'en, fx 1.2.3.4/32')
param adminSourceIp string

@description('Størrelse på backend-VM\'en')
param vmSize string = 'Standard_B2s_v2'

@description('false = kun netværk og VM. true = også services og gateway (efter Vault er sat op)')
param deployApps bool = false

param vaultUsername string = 'fitlife'

@secure()
param vaultPassword string = ''

@description('Indholdet af Vaults cert.pem')
@secure()
param vaultCaCertificate string = ''

var namePrefix = '${prefix}-${environment}'
var vmPrivateIp = '10.0.1.4'
var dnsZoneName = '${prefix}.internal'

module network 'modules/network.bicep' = {
  name: 'network'
  params: {
    location: location
    vnetName: '${namePrefix}-vnet'
    dnsZoneName: dnsZoneName
    vmPrivateIp: vmPrivateIp
  }
}

module backendVm 'modules/backend-vm.bicep' = {
  name: 'backend-vm'
  params: {
    location: location
    vmName: '${namePrefix}-backend-vm'
    subnetId: network.outputs.backendSubnetId
    privateIp: vmPrivateIp
    adminUsername: 'azureuser'
    vmSize: vmSize
    sshPublicKey: sshPublicKey
    adminSourceIp: adminSourceIp
  }
}

module services 'modules/services.bicep' = if (deployApps) {
  name: 'services'
  dependsOn: [
    backendVm
  ]
  params: {
    location: location
    containerGroupName: '${namePrefix}-services'
    subnetId: network.outputs.servicesSubnetId
    dnsZoneName: dnsZoneName
    dockerUser: dockerUser
    vaultAddress: 'https://vault:8100'
    vaultUsername: vaultUsername
    vaultPassword: vaultPassword
    vaultCaCertificate: vaultCaCertificate
  }
}

module gateway 'modules/gateway.bicep' = if (deployApps) {
  name: 'gateway'
  params: {
    location: location
    gatewayName: '${namePrefix}-gateway'
    subnetId: network.outputs.servicesSubnetId
    dnsZoneName: dnsZoneName
    servicesIp: services!.outputs.privateIp
  }
}

module frontend 'modules/frontend.bicep' = if (deployApps) {
  name: 'frontend'
  dependsOn: [
    gateway
  ]
  params: {
    location: location
    frontendName: '${namePrefix}-frontend'
    containerSubnetId: network.outputs.servicesSubnetId
    appGatewaySubnetId: network.outputs.gatewaySubnetId
    dnsZoneName: dnsZoneName
    dockerUser: dockerUser
  }
}

output vmPublicIp string = backendVm.outputs.publicIpAddress
output publicIp string = deployApps ? frontend!.outputs.publicIpAddress : ''
