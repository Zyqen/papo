#!/usr/bin/env bash
# Instala o servidor do Papo numa VPS Linux (Ubuntu/Debian) com HTTPS automático.
# Uso (como root, dentro da pasta "deploy"):   bash install.sh
# Opcional: PAPO_DOMAIN=papo.seudominio.com bash install.sh
#
# Chamadas pelo LiveKit Cloud (plano grátis) em vez de um LiveKit nesta máquina:
#   LIVEKIT_PUBLIC_URL=wss://seu-projeto.livekit.cloud LIVEKIT_API_KEY=... LIVEKIT_API_SECRET=... bash install.sh
set -euo pipefail
cd "$(dirname "$0")"

if ! command -v docker >/dev/null 2>&1; then
  echo "→ Instalando Docker..."
  curl -fsSL https://get.docker.com | sh
fi

# Troca (ou acrescenta) uma linha CHAVE=valor no .env.
set_env() {
  local key="$1" value="$2"
  if grep -q "^$key=" .env; then
    local tmp
    tmp="$(mktemp)"
    grep -v "^$key=" .env > "$tmp"
    echo "$key=$value" >> "$tmp"
    cat "$tmp" > .env
    rm -f "$tmp"
  else
    echo "$key=$value" >> .env
  fi
}

if [ ! -f .env ]; then
  IP="$(curl -fsS https://api.ipify.org || curl -fsS https://ifconfig.me)"
  DOMAIN="${PAPO_DOMAIN:-${IP//./-}.sslip.io}"
  {
    echo "PAPO_DOMAIN=$DOMAIN"
    echo "LIVEKIT_API_KEY=papo$(openssl rand -hex 6)"
    echo "LIVEKIT_API_SECRET=$(openssl rand -hex 32)"
    echo "LIVEKIT_PUBLIC_URL="
    echo "ALLOW_REGISTRATION=true"
    echo "MAX_UPLOAD_MB=50"
  } > .env
  chmod 600 .env
  echo "→ Configuração criada em deploy/.env"
fi

# Chaves do LiveKit Cloud vindas do script de inicialização (valem também para trocar depois).
if [ -n "${LIVEKIT_PUBLIC_URL:-}" ]; then
  if [ -z "${LIVEKIT_API_KEY:-}" ] || [ -z "${LIVEKIT_API_SECRET:-}" ]; then
    echo "✗ Para usar o LiveKit Cloud, informe LIVEKIT_PUBLIC_URL, LIVEKIT_API_KEY e LIVEKIT_API_SECRET." >&2
    exit 1
  fi
  set_env LIVEKIT_PUBLIC_URL "$LIVEKIT_PUBLIC_URL"
  set_env LIVEKIT_API_KEY "$LIVEKIT_API_KEY"
  set_env LIVEKIT_API_SECRET "$LIVEKIT_API_SECRET"
  echo "→ Chamadas pelo LiveKit Cloud: $LIVEKIT_PUBLIC_URL"
fi
# shellcheck disable=SC1091
source .env

if [ -n "${LIVEKIT_PUBLIC_URL:-}" ]; then
  MODE=cloud
  export COMPOSE_PROFILES=""
  PORTS="80/TCP e 443/TCP"
else
  MODE=local
  export COMPOSE_PROFILES="livekit-local"
  PORTS="80/TCP, 443/TCP, 7881/TCP e 7882/UDP"
fi

if command -v ufw >/dev/null 2>&1 && ufw status | grep -q "Status: active"; then
  echo "→ Liberando portas no firewall (ufw)"
  ufw allow 80/tcp && ufw allow 443/tcp
  if [ "$MODE" = local ]; then ufw allow 7881/tcp && ufw allow 7882/udp; fi
fi

mkdir -p data caddy-data caddy-config
if [ "$MODE" = cloud ]; then
  # Se antes rodava o LiveKit aqui, desliga ele.
  docker compose --profile livekit-local rm -sf livekit >/dev/null 2>&1 || true
fi
docker compose up -d --build

echo
echo "✓ Papo no ar!"
echo "  Endereço para colocar no app:  $PAPO_DOMAIN"
echo "  (o certificado HTTPS pode levar 1 minuto para ficar pronto)"
echo
echo "  Se a sua VPS tem um firewall no painel do provedor, libere: $PORTS"
