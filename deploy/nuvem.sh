#!/usr/bin/env bash
# Instala (ou atualiza) o servidor do Papo numa máquina na nuvem, ligada 24 horas.
# Serve em qualquer máquina na nuvem com Ubuntu ou Debian (Google Cloud grátis, Oracle, VPS paga...).
#
# Jeito mais fácil: cole deploy/google-cloud.sh (Google Cloud + LiveKit Cloud, grátis) ou
# deploy/cloud-init.sh (VPS comum) no campo de script de inicialização ao criar a máquina.
# Ou, já dentro da máquina:   curl -fsSL https://raw.githubusercontent.com/Zyqen/papo/main/deploy/nuvem.sh | sudo bash
#
# Variáveis opcionais: PAPO_REPO (endereço do repositório), PAPO_BRANCH, PAPO_DOMAIN (domínio próprio).
set -euo pipefail

# Tudo dentro de main(): o bash lê o arquivo inteiro antes de rodar, então o script pode se
# atualizar sozinho (git reset) no meio da execução sem se confundir.
main() {
REPO="${PAPO_REPO:-https://github.com/Zyqen/papo}"
BRANCH="${PAPO_BRANCH:-main}"
DIR=/opt/papo

if [ "$(id -u)" -ne 0 ]; then
  echo "Rode como administrador:  sudo bash nuvem.sh" >&2
  exit 1
fi
exec > >(tee -a /var/log/papo.log) 2>&1
echo "=== Papo: instalação/atualização em $(date) ==="

export DEBIAN_FRONTEND=noninteractive
if ! command -v git >/dev/null 2>&1 || ! command -v curl >/dev/null 2>&1; then
  apt-get update -y
  apt-get install -y git curl openssl
fi

# Máquinas pequenas (1 GB): um pouco de memória extra no disco evita travar ao compilar.
if [ ! -f /swapfile ] && [ "$(awk '/MemTotal/ {print $2}' /proc/meminfo)" -lt 2000000 ]; then
  echo "→ Criando 2 GB de memória extra (swap)"
  fallocate -l 2G /swapfile && chmod 600 /swapfile && mkswap /swapfile && swapon /swapfile
  echo '/swapfile none swap sw 0 0' >> /etc/fstab
fi

echo "→ Baixando o Papo de $REPO ($BRANCH)"
if [ -d "$DIR/.git" ]; then
  # Atualiza o código. Configuração e dados (deploy/.env, deploy/data) não são apagados.
  git -C "$DIR" fetch --depth 1 origin "$BRANCH"
  git -C "$DIR" reset --hard FETCH_HEAD
else
  git clone --depth 1 --branch "$BRANCH" "$REPO" "$DIR"
fi

# As imagens Ubuntu da Oracle bloqueiam tudo menos o SSH no firewall interno (iptables).
if command -v iptables >/dev/null 2>&1 && iptables -S INPUT 2>/dev/null | grep -q -- '-j REJECT'; then
  echo "→ Liberando as portas do Papo no firewall interno"
  for regra in "tcp 80" "tcp 443" "tcp 7881" "udp 7882"; do
    read -r proto porta <<< "$regra"
    iptables -C INPUT -p "$proto" --dport "$porta" -j ACCEPT 2>/dev/null ||
      iptables -I INPUT 1 -p "$proto" --dport "$porta" -j ACCEPT
  done
  if command -v netfilter-persistent >/dev/null 2>&1; then netfilter-persistent save; fi
fi

bash "$DIR/deploy/install.sh"

# Atualização automática todo dia de madrugada (pega as melhorias publicadas no repositório).
cat > /etc/cron.d/papo <<EOF
SHELL=/bin/bash
PAPO_REPO=$REPO
PAPO_BRANCH=$BRANCH
17 4 * * * root bash $DIR/deploy/nuvem.sh >/dev/null 2>&1
EOF
echo "→ Atualização automática ligada (todo dia às 4h17)"
}

main "$@"
