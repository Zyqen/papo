#!/bin/bash
# Papo: cole este texto em "Script de inicialização" ao criar a máquina no Google Cloud
# (e2-micro, grátis para sempre). As chamadas vão pelo LiveKit Cloud (plano grátis).
#
# TROQUE as 3 linhas abaixo pelos dados do seu projeto no LiveKit Cloud
# (cloud.livekit.io → Settings → API Keys). Mantenha as aspas.
export LIVEKIT_PUBLIC_URL="wss://COLE-AQUI.livekit.cloud"
export LIVEKIT_API_KEY="COLE-AQUI"
export LIVEKIT_API_SECRET="COLE-AQUI"

if [[ "$LIVEKIT_PUBLIC_URL$LIVEKIT_API_KEY$LIVEKIT_API_SECRET" == *COLE-AQUI* ]]; then
  echo "Papo: preencha as chaves do LiveKit Cloud no script de inicialização." | tee /root/PAPO-ERRO.txt
  exit 1
fi

curl -fsSL --retry 20 --retry-delay 10 --retry-all-errors \
  https://raw.githubusercontent.com/Zyqen/papo/main/deploy/nuvem.sh -o /root/papo-nuvem.sh
bash /root/papo-nuvem.sh
