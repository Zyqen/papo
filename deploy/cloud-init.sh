#!/bin/bash
# Papo: cole este texto no campo "cloud-init" ao criar a máquina na Oracle Cloud
# (em outras VPS o campo se chama "user data" ou "script de inicialização").
# Na primeira vez que a máquina ligar, ela instala o servidor do Papo sozinha (uns 5 a 10 minutos).
curl -fsSL --retry 20 --retry-delay 10 --retry-all-errors \
  https://raw.githubusercontent.com/Zyqen/papo/main/deploy/nuvem.sh -o /root/papo-nuvem.sh
bash /root/papo-nuvem.sh
