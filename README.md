# FitLife – production

Bicep-scripts der sætter FitLife op i Azure. Deployment sker manuelt (ingen CD endnu).

## Opbygning

Samme vej som i docker-compose: browseren rammer frontenden, som sender `/auth/`, `/user/`, `/training/` og `/class/` videre til `fitGateway:4000`.

```
Internet
   │
   ▼
Application Gateway (offentlig IP, port 80)      ┐ modules/frontend.bicep
   │                                             │
   ▼                                             │
frontend (nginx + Blazor, port 80)               ┘
   │  /auth/ /user/ /training/ /class/
   ▼
fitGateway (nginx, port 4000)                    ─ modules/gateway.bicep
   │
   ▼
services-containergruppe                         ─ modules/services.bicep
  userservice :8081 · authservice :8082
  trainingservice :8083 · classservice :8084
   │
   ▼  (vault, mongodb, rabbitmq, loki via privat DNS)
Backend-VM med Docker                            ─ modules/backend-vm.bicep
  docker compose up: Vault, MongoDB, RabbitMQ, Loki, Grafana

Alt ligger i samme virtuelle netværk             ─ modules/network.bicep
```

| Fil | Ansvar |
|---|---|
| `main.bicep` | Navngivning, parametre og rækkefølgen mellem modulerne |
| `main.bicepparam` | Værdierne til parametrene (hemmeligheder læses fra miljøvariabler) |
| `modules/network.bicep` | VNet med tre subnets og en privat DNS-zone (`fitlife.internal`) |
| `modules/backend-vm.bicep` | VM'en til "udefra"-apps. Docker installeres via `vm/cloud-init.yaml` |
| `modules/services.bicep` | Vores fire services i én containergruppe |
| `modules/gateway.bicep` | nginx-gatewayen og DNS-navnet `fitGateway` |
| `modules/frontend.bicep` | Frontenden og Application Gateway med offentlig IP |
| `nginx/nginx.conf` | Gatewayens routing. `__SERVICES_IP__` udfyldes af Bicep |

## Afhængigheder og rækkefølge

1. **network** – alt andet skal have et subnet.
2. **backend-vm** – skal køre, og Vault skal være sat op, før services kan starte (de henter hemmeligheder fra Vault ved opstart).
3. **services** – skal findes før gatewayen, fordi gatewayen skal kende dens private IP.
4. **gateway** – skal findes før frontenden, fordi frontendens nginx slår `fitGateway` op, når den starter.
5. **frontend** – til sidst, med den offentlige adgang.

Da trin 2 kræver manuelt arbejde inde på VM'en, deployes der i to omgange styret af `deployApps`.

## Forudsætninger

- Azure CLI (`az login`)
- Images pushet til Docker Hub: `user-service`, `auth-service`, `training-service`, `class-service` og `frontend` (bygges fra `Dockerfile` i Frontend-repoet)
- En SSH-nøgle

## Trin 1 – netværk og VM

```bash
az group create --name fitlife-prod --location swedencentral

export DOCKER_USER=<docker-hub-bruger>
export SSH_PUBLIC_KEY="$(cat ~/.ssh/id_rsa.pub)"
export ADMIN_SOURCE_IP=<din-ip>/32
export DEPLOY_APPS=false

az deployment group create --resource-group fitlife-prod --parameters main.bicepparam
```

Notér `vmPublicIp` fra outputtet.

## Trin 2 – start "udefra"-apps på VM'en

Vent et par minutter efter trin 1, så cloud-init har installeret Docker.

```bash
scp -r ../Docker-compose-common azureuser@<vmPublicIp>:~/
ssh azureuser@<vmPublicIp>
cd Docker-compose-common
docker compose up -d
```

Sæt Vault op (inde på VM'en). Spring init/unseal over, hvis `vault/data` allerede er initialiseret – så bruges jeres eksisterende nøgler.

```bash
alias v='docker exec -i -e VAULT_ADDR=https://127.0.0.1:8200 -e VAULT_CACERT=/vault/certs/cert.pem -e VAULT_TOKEN=$VAULT_TOKEN vault vault'

v operator init -key-shares=1 -key-threshold=1   # gem unseal key og root token
v operator unseal <unseal-key>
export VAULT_TOKEN=<root-token>

v secrets enable -path=secret kv-v2
v kv put secret/fitlife Secret="$(openssl rand -hex 32)" Issuer=FitLifeAuth
v kv put secret/mongodb ConnectionString="mongodb://admin:secret123@mongodb:27018/?authSource=admin"
v kv put secret/rabbitmq Username=fitlife Password=fitlife
echo 'path "secret/data/*" { capabilities = ["read"] }' | v policy write fitlife -
v auth enable userpass
v write auth/userpass/users/fitlife password=<vault-password> policies=fitlife
```

Bemærk portene: MongoDB er `27018` og Vault er `8100` på VM'en (fra `Docker-compose-common/docker-compose.yml`).

## Trin 3 – services og gateway

Fra din egen maskine:

```bash
export DEPLOY_APPS=true
export VAULT_PASSWORD=<vault-password>
export VAULT_CA_CERT="$(cat ../Docker-compose-common/vault/certs/cert.pem)"

az deployment group create --resource-group fitlife-prod --parameters main.bicepparam
```

Notér `publicIp` fra outputtet.

## Trin 4 – test

```bash
curl http://<publicIp>/user/api/user/version
curl http://<publicIp>/class/api/class/version
```

Frontenden ligger på `http://<publicIp>/`.

## Opdatering af en service

Push et nyt image til Docker Hub og genstart containergruppen:

```bash
az container restart --resource-group fitlife-prod --name fitlife-prod-services
```

## Nedlukning

```bash
az group delete --name fitlife-prod
```
