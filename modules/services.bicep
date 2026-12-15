param location string
param containerGroupName string
param subnetId string
param dnsZoneName string
param dockerUser string
param vaultAddress string
param vaultUsername string

@secure()
param vaultPassword string

@secure()
param vaultCaCertificate string

var services = [
  {
    name: 'userservice'
    image: '${dockerUser}/user-service:latest'
    port: 8081
    extraEnv: [
      {
        name: 'MongoDb__DatabaseName'
        value: 'UserDB'
      }
    ]
  }
  {
    name: 'authservice'
    image: '${dockerUser}/auth-service:latest'
    port: 8082
    extraEnv: [
      {
        name: 'UserService__BaseUrl'
        value: 'http://localhost:8081'
      }
    ]
  }
  {
    name: 'trainingservice'
    image: '${dockerUser}/training-service:latest'
    port: 8083
    extraEnv: [
      {
        name: 'MongoDb__DatabaseName'
        value: 'TrainingDB'
      }
      {
        name: 'UserService__BaseUrl'
        value: 'http://localhost:8081/api/'
      }
    ]
  }
  {
    name: 'classservice'
    image: '${dockerUser}/class-service:latest'
    port: 8084
    extraEnv: [
      {
        name: 'MongoDb__DatabaseName'
        value: 'ClassDB'
      }
      {
        name: 'UserService__BaseUrl'
        value: 'http://localhost:8081/api/'
      }
    ]
  }
]

var commonEnv = [
  {
    name: 'VAULT_ADDRESS'
    value: vaultAddress
  }
  {
    name: 'VAULT_USERNAME'
    value: vaultUsername
  }
  {
    name: 'VAULT_PASSWORD'
    secureValue: vaultPassword
  }
  {
    name: 'RabbitMQ__HostName'
    value: 'rabbitmq'
  }
  {
    name: 'RabbitMQ__Port'
    value: '5672'
  }
]

var serviceContainers = [for service in services: {
  name: service.name
  properties: {
    image: service.image
    ports: [
      {
        port: service.port
        protocol: 'TCP'
      }
    ]
    environmentVariables: concat(commonEnv, service.extraEnv, [
      {
        name: 'ASPNETCORE_HTTP_PORTS'
        value: string(service.port)
      }
    ])
    volumeMounts: [
      {
        name: 'vault-cert'
        mountPath: '/usr/local/share/ca-certificates'
        readOnly: true
      }
    ]
    resources: {
      requests: {
        cpu: json('0.5')
        memoryInGB: json('1.0')
      }
    }
  }
}]

var gatewayContainer = {
  name: 'fitgateway'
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

resource containerGroup 'Microsoft.ContainerInstance/containerGroups@2023-05-01' = {
  name: containerGroupName
  location: location
  properties: {
    osType: 'Linux'
    restartPolicy: 'Always'
    subnetIds: [
      {
        id: subnetId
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
      ports: [for port in [4000, 8081, 8082, 8083, 8084]: {
        port: port
        protocol: 'TCP'
      }]
    }
    volumes: [
      {
        name: 'vault-cert'
        secret: {
          'vault.crt': base64(vaultCaCertificate)
        }
      }
      {
        name: 'nginx-config'
        secret: {
          'nginx.conf': base64(loadTextContent('../nginx/nginx.conf'))
        }
      }
    ]
    containers: concat(serviceContainers, [gatewayContainer])
  }
}

resource dnsZone 'Microsoft.Network/privateDnsZones@2020-06-01' existing = {
  name: dnsZoneName
}

resource gatewayRecord 'Microsoft.Network/privateDnsZones/A@2020-06-01' = {
  parent: dnsZone
  name: 'fitgateway'
  properties: {
    ttl: 60
    aRecords: [
      {
        ipv4Address: containerGroup.properties.ipAddress.ip
      }
    ]
  }
}

output privateIp string = containerGroup.properties.ipAddress.ip
