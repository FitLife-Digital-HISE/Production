param location string
param frontendName string
param containerSubnetId string
param appGatewaySubnetId string
param dnsZoneName string
param dockerUser string

resource frontend 'Microsoft.ContainerInstance/containerGroups@2023-05-01' = {
  name: frontendName
  location: location
  properties: {
    osType: 'Linux'
    restartPolicy: 'Always'
    subnetIds: [
      {
        id: containerSubnetId
      }
    ]
    dnsConfig: {
      nameServers: [
        '168.63.129.16'
      ]
      searchDomains: dnsZoneName
    }
    ipAddress: {
      type: 'Private'
      ports: [
        {
          port: 80
          protocol: 'TCP'
        }
      ]
    }
    containers: [
      {
        name: 'frontend'
        properties: {
          image: '${dockerUser}/frontend:latest'
          ports: [
            {
              port: 80
              protocol: 'TCP'
            }
          ]
          resources: {
            requests: {
              cpu: json('0.25')
              memoryInGB: json('0.5')
            }
          }
        }
      }
    ]
  }
}

resource publicIp 'Microsoft.Network/publicIPAddresses@2023-09-01' = {
  name: '${frontendName}-pip'
  location: location
  sku: {
    name: 'Standard'
  }
  properties: {
    publicIPAllocationMethod: 'Static'
  }
}

var appGatewayName = '${frontendName}-appgw'
var appGatewayId = resourceId('Microsoft.Network/applicationGateways', appGatewayName)

resource appGateway 'Microsoft.Network/applicationGateways@2023-09-01' = {
  name: appGatewayName
  location: location
  properties: {
    sku: {
      name: 'Standard_v2'
      tier: 'Standard_v2'
      capacity: 1
    }
    gatewayIPConfigurations: [
      {
        name: 'gateway-ip'
        properties: {
          subnet: {
            id: appGatewaySubnetId
          }
        }
      }
    ]
    frontendIPConfigurations: [
      {
        name: 'public-frontend'
        properties: {
          publicIPAddress: {
            id: publicIp.id
          }
        }
      }
    ]
    frontendPorts: [
      {
        name: 'port-80'
        properties: {
          port: 80
        }
      }
    ]
    backendAddressPools: [
      {
        name: 'frontend-pool'
        properties: {
          backendAddresses: [
            {
              ipAddress: frontend.properties.ipAddress.ip
            }
          ]
        }
      }
    ]
    backendHttpSettingsCollection: [
      {
        name: 'frontend-settings'
        properties: {
          port: 80
          protocol: 'Http'
          requestTimeout: 30
        }
      }
    ]
    httpListeners: [
      {
        name: 'http-listener'
        properties: {
          frontendIPConfiguration: {
            id: '${appGatewayId}/frontendIPConfigurations/public-frontend'
          }
          frontendPort: {
            id: '${appGatewayId}/frontendPorts/port-80'
          }
          protocol: 'Http'
        }
      }
    ]
    requestRoutingRules: [
      {
        name: 'to-frontend'
        properties: {
          priority: 100
          ruleType: 'Basic'
          httpListener: {
            id: '${appGatewayId}/httpListeners/http-listener'
          }
          backendAddressPool: {
            id: '${appGatewayId}/backendAddressPools/frontend-pool'
          }
          backendHttpSettings: {
            id: '${appGatewayId}/backendHttpSettingsCollection/frontend-settings'
          }
        }
      }
    ]
  }
}

output publicIpAddress string = publicIp.properties.ipAddress
