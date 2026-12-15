#!/usr/bin/env bash
set -e

COMMON_DIR="$HOME/Docker-compose-common"
KEYS_FILE="$HOME/vault-keys.txt"
PASSWORD_FILE="$HOME/vault-password.txt"

cd "$COMMON_DIR"

echo "1. Laver Vault-certifikat (hvis det mangler)"
mkdir -p vault/certs vault/data
if [ ! -f vault/certs/cert.pem ]; then
  openssl req -x509 -newkey rsa:4096 -nodes -days 365 \
    -keyout vault/certs/key.pem -out vault/certs/cert.pem \
    -subj "/CN=vault" \
    -addext "subjectAltName=DNS:vault,DNS:localhost,IP:127.0.0.1"
  chmod 644 vault/certs/key.pem vault/certs/cert.pem
fi
sudo chown -R 100:1000 vault/data

echo "2. Starter containerne"
docker network create fit-net 2>/dev/null || true
docker compose up -d

vault_cmd() {
  docker exec -i \
    -e VAULT_ADDR=https://127.0.0.1:8200 \
    -e VAULT_CACERT=/vault/certs/cert.pem \
    -e VAULT_TOKEN="$VAULT_TOKEN" \
    vault vault "$@"
}

echo "3. Venter på Vault"
tries=0
until vault_cmd status > /dev/null 2>&1 || [ $? -eq 2 ]; do
  tries=$((tries + 1))
  if [ $tries -gt 60 ]; then
    echo "Vault starter ikke"
    docker logs vault
    exit 1
  fi
  sleep 1
done

echo "4. Initialiserer Vault (kun første gang)"
if [ ! -f "$KEYS_FILE" ]; then
  if vault_cmd status 2>/dev/null | grep -q "Initialized *true"; then
    echo "Vault er allerede initialiseret, men $KEYS_FILE findes ikke."
    echo "Brug en frisk Docker-compose-common uden vault/data, eller slet $COMMON_DIR/vault/data og kør scriptet igen."
    exit 1
  fi
  vault_cmd operator init -key-shares=1 -key-threshold=1 > "$KEYS_FILE"
  chmod 600 "$KEYS_FILE"
fi

UNSEAL_KEY=$(awk '/Unseal Key 1:/ {print $4}' "$KEYS_FILE")
export VAULT_TOKEN=$(awk '/Initial Root Token:/ {print $4}' "$KEYS_FILE")

echo "5. Unsealer Vault"
vault_cmd operator unseal "$UNSEAL_KEY" > /dev/null

echo "6. Opretter secrets, policy og bruger"
if [ ! -f "$PASSWORD_FILE" ]; then
  openssl rand -hex 16 > "$PASSWORD_FILE"
  chmod 600 "$PASSWORD_FILE"
fi
VAULT_PASSWORD=$(cat "$PASSWORD_FILE")

vault_cmd secrets enable -path=secret kv-v2 2>/dev/null || true
vault_cmd kv get secret/fitlife > /dev/null 2>&1 || \
  vault_cmd kv put secret/fitlife Secret="$(openssl rand -hex 32)" Issuer=FitLifeAuth
vault_cmd kv put secret/mongodb ConnectionString="mongodb://admin:secret123@mongodb:27018/?authSource=admin"
vault_cmd kv put secret/rabbitmq Username=fitlife Password=fitlife
echo 'path "secret/data/*" { capabilities = ["read"] }' | vault_cmd policy write fitlife -
vault_cmd auth enable userpass 2>/dev/null || true
vault_cmd write auth/userpass/users/fitlife password="$VAULT_PASSWORD" policies=fitlife

echo ""
echo "Vault er klar."
echo "Unseal key og root token ligger i $KEYS_FILE"
echo "Password til services ligger i $PASSWORD_FILE"
