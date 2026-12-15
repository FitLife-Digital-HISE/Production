using './main.bicep'

param prefix = 'fitlife'
param environment = 'prod'
param dockerUser = readEnvironmentVariable('DOCKER_USER')
param sshPublicKey = readEnvironmentVariable('SSH_PUBLIC_KEY')
param adminSourceIp = readEnvironmentVariable('ADMIN_SOURCE_IP')
param vmSize = readEnvironmentVariable('VM_SIZE', 'Standard_B2s_v2')
param deployApps = bool(readEnvironmentVariable('DEPLOY_APPS', 'false'))
param vaultUsername = 'fitlife'
param vaultPassword = readEnvironmentVariable('VAULT_PASSWORD', '')
param vaultCaCertificate = readEnvironmentVariable('VAULT_CA_CERT', '')
