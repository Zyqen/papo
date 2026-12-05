#!/usr/bin/env bash
# Instala o servidor do Papo numa VPS Linux (Ubuntu/Debian) com HTTPS automático.
# Uso (como root, dentro da pasta "deploy"):   bash install.sh
# Opcional: PAPO_DOMAIN=papo.seudominio.com bash install.sh
set -euo pipefail
cd "$(dirname "$0")"

if ! command -v docker >/dev/null 2>&1; then
  echo "→ Instalando Docker..."
  curl -fsSL https://get.docker.com | sh
fi

if [ ! -f .env ]; then
  IP="$(curl -fsS https://api.ipify.org || curl -fsS https://ifconfig.me)"
  DOMAIN="${PAPO_DOMAIN:-${IP//./-}.sslip.io}"
  {
    echo "PAPO_DOMAIN=$DOMAIN"
    echo "LIVEKIT_API_KEY=papo$(openssl rand -hex 6)"
    echo "LIVEKIT_API_SECRET=$(openssl rand -hex 32)"
    echo "ALLOW_REGISTRATION=true"
    echo "MAX_UPLOAD_MB=50"
  } > .env
  chmod 600 .env
  echo "→ Configuração criada em deploy/.env"
fi
# shellcheck disable=SC1091
source .env

if command -v ufw >/dev/null 2>&1 && ufw status | grep -q "Status: active"; then
  echo "→ Liberando portas no firewall (ufw)"
  ufw allow 80/tcp && ufw allow 443/tcp && ufw allow 7881/tcp && ufw allow 7882/udp
fi

mkdir -p data caddy-data caddy-config
docker compose up -d --build

echo
echo "✓ Papo no ar!"
echo "  Endereço para colocar no app:  $PAPO_DOMAIN"
echo "  (o certificado HTTPS pode levar 1 minuto para ficar pronto)"
echo
echo "  Se a sua VPS tem um firewall no painel do provedor, libere:"
echo "  80/TCP, 443/TCP, 7881/TCP e 7882/UDP"
