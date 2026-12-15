param location string
param gatewayName string
param subnetId string
param dnsZoneName string
param servicesIp string

var nginxConfig = replace(loadTextContent('../nginx/nginx.conf'), '__SERVICES_IP__', servicesIp)

resource nginx 'Microsoft.ContainerInstance/containerGroups@2023-05-01' = {
  name: gatewayName
  location: location
  properties: {
    osType: 'Linux'
    restartPolicy: 'Always'
    subnetIds: [
      {
        id: subnetId
      }
    ]
    ipAddress: {
      type: 'Private'
      ports: [
        {
          port: 4000
          protocol: 'TCP'
        }
      ]
    }
    volumes: [
      {
        name: 'nginx-config'
        secret: {
          'nginx.conf': base64(nginxConfig)
        }
      }
    ]
    containers: [
      {
        name: 'nginx'
        properties: {
          image: 'nginx:latest'
          command: [
            'nginx'
            '-c'
            '/etc/nginx/custom/nginx.conf'
            '-g'
            'daemon off;'
          ]
          ports: [
            {
              port: 4000
              protocol: 'TCP'
            }
          ]
          volumeMounts: [
            {
              name: 'nginx-config'
              mountPath: '/etc/nginx/custom'
              readOnly: true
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

resource dnsZone 'Microsoft.Network/privateDnsZones@2020-06-01' existing = {
  name: dnsZoneName
}

resource gatewayRecord 'Microsoft.Network/privateDnsZones/A@2020-06-01' = {
  parent: dnsZone
  name: 'fitgateway'
  properties: {
    ttl: 300
    aRecords: [
      {
        ipv4Address: nginx.properties.ipAddress.ip
      }
    ]
  }
}

output privateIp string = nginx.properties.ipAddress.ip
