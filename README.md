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
- Git og en bash-terminal (Git Bash på Windows, almindelig terminal på Mac/Linux)
- Images pushet til Docker Hub: `user-service`, `auth-service`, `training-service`, `class-service` og `frontend` (bygges fra `Dockerfile` i Frontend-repoet)
- En SSH-nøgle (se trin 0)

## Hent koden

`production` og `Docker-compose-common` skal ligge ved siden af hinanden i samme mappe. Kør i en mappe efter eget valg:

```bash
mkdir fitlife && cd fitlife
git clone https://github.com/FitLife-Digital-HISE/production.git
git clone https://github.com/FitLife-Digital-HISE/Docker-compose-common.git
cd production
```

Resten af kommandoerne køres fra `production`-mappen.

## Trin 0 – SSH-nøgle

Deploymentet opretter ikke en SSH-nøgle, den skal findes i forvejen. Den bruges til at logge ind på VM'en i trin 2. Tjek om du har en:

```bash
ls ~/.ssh/*.pub
```

Hvis der ikke kommer noget, så lav en (tryk Enter til spørgsmålene):

```bash
ssh-keygen -t ed25519
```

Det giver `~/.ssh/id_ed25519` (privat, deles aldrig) og `~/.ssh/id_ed25519.pub` (offentlig, sendes til Azure).

## Trin 1 – netværk og VM

Fra `production`-mappen:

```bash
az login
az group create --name fitlife-prod --location swedencentral

export DOCKER_USER=selaleg97   # Docker Hub-brugeren hvor vores images ligger
export SSH_PUBLIC_KEY="$(cat ~/.ssh/id_ed25519.pub)"
export ADMIN_SOURCE_IP="$(curl -s https://ifconfig.me)/32"
export DEPLOY_APPS=false

az deployment group create --resource-group fitlife-prod --parameters main.bicepparam
```

`ADMIN_SOURCE_IP` er din offentlige IP, så kun du kan SSH'e ind på VM'en. Skifter du netværk, skal du køre trin 1 igen med den nye IP.

Notér `vmPublicIp` fra outputtet.

## Trin 2 – start "udefra"-apps på VM'en

Vent et par minutter efter trin 1, så cloud-init har installeret Docker.

Vault sættes helt op fra bunden af `vm/setup-vault.sh`. Det kræver ikke en eksisterende Vault: scriptet laver selv certifikat, initialiserer og unsealer Vault og opretter secrets og en bruger til vores services.

Fra `production`-mappen. Erstat `indsæt-vmPublicIp` med IP'en fra trin 1 (fx `export VM_IP=20.91.12.34`):

```bash
export VM_IP=indsæt-vmPublicIp

scp -r ../Docker-compose-common vm/setup-vault.sh azureuser@$VM_IP:~/
ssh azureuser@$VM_IP "bash ~/setup-vault.sh"
```

Første gang spørger ssh om du stoler på maskinen – skriv `yes`.

Brug en frisk klon af `Docker-compose-common` (som under *Hent koden*). En lokal kopi med en eksisterende `vault/data` virker ikke, fordi scriptet så ikke kender nøglerne.

Scriptet gemmer to filer på VM'en, som bruges i trin 3:

| Fil | Indhold |
|---|---|
| `~/vault-keys.txt` | Unseal key og root token. Gem dem et sikkert sted |
| `~/vault-password.txt` | Password som vores services logger ind i Vault med |

Scriptet kan køres igen. Genstartes VM'en, er Vault låst (sealed) igen – kør så bare `ssh azureuser@$VM_IP "bash ~/setup-vault.sh"` igen.

Bemærk portene: MongoDB er `27018` og Vault er `8100` på VM'en (fra `Docker-compose-common/docker-compose.yml`).

## Trin 3 – services og gateway

Fra din egen maskine, i `production`-mappen. Variablerne fra trin 1 og `VM_IP` fra trin 2 skal stadig være sat. Har du åbnet en ny terminal, så kør `export`-linjerne igen først.

Password og certifikat hentes direkte fra VM'en:

```bash
export DEPLOY_APPS=true
export VAULT_PASSWORD="$(ssh azureuser@$VM_IP cat vault-password.txt)"
export VAULT_CA_CERT="$(ssh azureuser@$VM_IP cat Docker-compose-common/vault/certs/cert.pem)"

az deployment group create --resource-group fitlife-prod --parameters main.bicepparam
```

Notér `publicIp` fra outputtet.

## Trin 4 – test

```bash
export PUBLIC_IP=indsæt-publicIp

curl http://$PUBLIC_IP/user/api/user/version
curl http://$PUBLIC_IP/class/api/class/version
```

Frontenden ligger på `http://` efterfulgt af `publicIp` i browseren.

## Opdatering af en service

Push et nyt image til Docker Hub og genstart containergruppen:

```bash
az container restart --resource-group fitlife-prod --name fitlife-prod-services
```

## Nedlukning

```bash
az group delete --name fitlife-prod
```
