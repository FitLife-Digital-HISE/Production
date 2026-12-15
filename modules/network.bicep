param location string
param vnetName string
param dnsZoneName string
param vmPrivateIp string

resource vnet 'Microsoft.Network/virtualNetworks@2023-09-01' = {
  name: vnetName
  location: location
  properties: {
    addressSpace: {
      addressPrefixes: [
        '10.0.0.0/16'
      ]
    }
    subnets: [
      {
        name: 'backend'
        properties: {
          addressPrefix: '10.0.1.0/24'
        }
      }
      {
        name: 'services'
        properties: {
          addressPrefix: '10.0.2.0/24'
          delegations: [
            {
              name: 'aci'
              properties: {
                serviceName: 'Microsoft.ContainerInstance/containerGroups'
              }
            }
          ]
        }
      }
      {
        name: 'gateway'
        properties: {
          addressPrefix: '10.0.3.0/24'
        }
      }
    ]
  }
}

resource dnsZone 'Microsoft.Network/privateDnsZones@2020-06-01' = {
  name: dnsZoneName
  location: 'global'
}

resource dnsLink 'Microsoft.Network/privateDnsZones/virtualNetworkLinks@2020-06-01' = {
  parent: dnsZone
  name: '${vnetName}-link'
  location: 'global'
  properties: {
    registrationEnabled: false
    virtualNetwork: {
      id: vnet.id
    }
  }
}

var backendHostNames = [
  'vault'
  'mongodb'
  'rabbitmq'
  'loki'
  'grafana'
]

resource backendRecords 'Microsoft.Network/privateDnsZones/A@2020-06-01' = [for hostName in backendHostNames: {
  parent: dnsZone
  name: hostName
  properties: {
    ttl: 300
    aRecords: [
      {
        ipv4Address: vmPrivateIp
      }
    ]
  }
}]

output backendSubnetId string = vnet.properties.subnets[0].id
output servicesSubnetId string = vnet.properties.subnets[1].id
output gatewaySubnetId string = vnet.properties.subnets[2].id
