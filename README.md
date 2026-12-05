# Papo 💬

Aplicativo próprio de **chamadas de voz, vídeo, compartilhamento de tela e chat** para você e seus amigos.
Funciona como app nativo (não é site) no **Windows, Android, iPhone e Mac**.

**⬇️ Baixar o Papo:** [página de downloads](https://github.com/Zyqen/papo/releases/latest). No PC, use o `Papo-Instalador-Windows.exe`; no celular Android, o `Papo-Android.apk`. Depois é só criar a conta.

## O que tem

- **Contas** (nome de usuário + senha) e **amigos**: adicionar, aceitar, recusar e ver quem está online.
- **Conversas privadas**: texto, emojis, links, fotos e arquivos (até 50 MB), respostas, edição, apagar, "digitando...".
- **Chamadas privadas** de voz e vídeo, com toque de chamada e tela para atender ou recusar.
- **Salas** (como servidores): canais de texto, canais de voz, código de convite, membros, menções com @.
- **Compartilhar a tela** do PC (tela inteira ou uma janela) e do celular, de **720p até 4K** e **até 60 fps**.
- **Microfone de alta qualidade**: Opus 64 kbps com supressão de ruído, cancelamento de eco e proteção contra perda de pacotes.
  Também há um modo **música / alta fidelidade** (estéreo, 128 kbps, sem filtros).
- **Câmera até 1080p**. Quem tem internet fraca recebe automaticamente uma versão menor (*simulcast*), e a qualidade de quem tem internet boa não cai.
- Silenciar, ensurdecer, volume de cada pessoa, trocar microfone/fone/câmera, virar a câmera do celular e escolher entre viva-voz e fone de ouvido.
- Atalhos no PC: **Ctrl+Shift+M** silencia e **Ctrl+Shift+D** ensurdece.
- Status (Disponível, Ausente, Não perturbe, Invisível), foto de perfil e cor do perfil.
- Visual escuro, bonito e leve.

## Como funciona

São duas partes:

1. **O servidor**: guarda contas, amigos, salas e mensagens, e faz as chamadas funcionarem (usa o [LiveKit](https://livekit.io), código aberto). Ele fica ligado num computador seu ou na nuvem.
2. **O app**: cada pessoa instala no PC ou no celular e digita o endereço do servidor na primeira vez.

---

## Passo 1: ligar o servidor

### Opção A: no seu PC com Windows (mais simples)

1. Baixe e extraia o **`Papo-Servidor-Windows.zip`**.
2. Na primeira vez, clique com o botão direito em **`Liberar no Firewall (executar como administrador).bat`** e escolha **Executar como administrador**.
3. Dê dois cliques em **`Iniciar Servidor Papo.bat`**. A janela mostra o endereço, por exemplo `192.168.0.15:8080`.
4. Todo mundo coloca esse endereço no app.

Nessa forma, o PC precisa ficar ligado com a janela aberta enquanto vocês usam o Papo.

**E os amigos que estão em outras casas?** Escolha um jeito:

- **Tailscale** (grátis e sem mexer no roteador): você e seus amigos instalam o [Tailscale](https://tailscale.com) e entram na mesma rede. No app, use o IP do Tailscale do seu PC, por exemplo `100.101.102.103:8080`.
- **Abrir portas no roteador**: redirecione para o seu PC as portas **8080 TCP**, **7881 TCP** e **7882 UDP**. Depois use o arquivo **`Iniciar Servidor Papo (amigos pela internet).bat`**. Seus amigos usam o seu IP público (veja em meuip.com.br).

### Opção B: na nuvem, ligado 24 horas, grátis e sem cartão ⭐

Assim o seu PC não precisa ficar ligado, e o Papo funciona de qualquer lugar (Wi-Fi ou 4G/5G). São dois serviços grátis, e nenhum pede cartão:

- **Cloudflare Workers** (plano *Free*): guarda contas, amigos, salas, mensagens e arquivos.
- **LiveKit Cloud** (plano *Build*): leva o áudio, o vídeo e a tela das chamadas.

**Limites do grátis (para um grupo de amigos costuma sobrar):**
- Chamadas: cerca de **5.000 minutos-pessoa por mês** (duas pessoas conversando 1 hora = 120 minutos). Se passar, as chamadas param até o mês virar.
- Cloudflare: **100 mil acessos por dia** e uns **5 GB** de espaço; cada arquivo pode ter até **25 MB**. Se passar, para até o dia seguinte.
- Como nenhum dos dois tem cartão cadastrado, **ninguém nunca é cobrado**.

**1. LiveKit Cloud (chamadas)**
1. Entre em [cloud.livekit.io](https://cloud.livekit.io) e crie a conta (dá para entrar com Google ou GitHub).
2. Crie um projeto chamado `papo`.
3. Vá em **Settings → API Keys → Create key** e copie três coisas: a **URL** (`wss://....livekit.cloud`), a **API Key** e a **API Secret**. A Secret só aparece uma vez.

**2. Cloudflare (servidor)**
1. Clique no botão:

   [![Deploy to Cloudflare](https://deploy.workers.cloudflare.com/button)](https://deploy.workers.cloudflare.com/?url=https://github.com/Zyqen/papo/tree/main/server)

2. Crie a conta grátis do Cloudflare (só e-mail e senha) e conecte a sua conta do GitHub quando ele pedir.
3. Dê um nome ao repositório que ele vai criar (por exemplo `papo-servidor`) e preencha os três campos com o que você copiou do LiveKit: `LIVEKIT_URL`, `LIVEKIT_API_KEY` e `LIVEKIT_API_SECRET`.
4. Clique em **Criar e implantar** (*Create and deploy*). Em uns 2 minutos aparece o endereço, algo como `papo.seu-nome.workers.dev`.

**3. Pronto**

Abra o endereço no navegador: a página mostra o que colocar no app. O Cloudflare guarda uma cópia do servidor no seu GitHub, e qualquer mudança nessa cópia é publicada sozinha.

### Opção C: uma máquina na nuvem (Google Cloud, Oracle ou VPS paga)

O instalador [`deploy/nuvem.sh`](deploy/nuvem.sh) funciona em qualquer máquina com Ubuntu ou Debian: instala tudo com HTTPS automático e se atualiza sozinho todo dia de madrugada.

- **Google Cloud** (máquina *e2-micro*, grátis, mas pede cartão de crédito): crie uma instância **e2-micro** na região **us-east1**, com **Ubuntu 24.04**, **disco permanente padrão de 30 GB**, **nenhum backup** e **tráfego HTTP/HTTPS liberado**. Em *Avançado → Automação → Script de inicialização*, cole [`deploy/google-cloud.sh`](deploy/google-cloud.sh) trocando os três `COLE-AQUI` pelas chaves do LiveKit Cloud. Depois de uns 10 minutos, abra o IP externo no navegador para ver o endereço do app. Crie um orçamento de R$ 1 com alerta em *Faturamento*, e no fim da avaliação clique em *Ativar conta completa* (senão o Google desliga a máquina).
- **Oracle Cloud "Always Free":** é grátis e forte, mas no Brasil o cadastro tem pedido **CNPJ**. Crie uma instância *Ubuntu 24.04*, forma **VM.Standard.A1.Flex** (2 OCPUs, 12 GB), cole [`deploy/cloud-init.sh`](deploy/cloud-init.sh) em *Opções avançadas → Gerenciamento → Colar script cloud-init* e, na *Lista de segurança* da sub-rede, libere TCP `80,443,7881` e UDP `7882` para `0.0.0.0/0`.
- **VPS paga** (Hostinger, Contabo, DigitalOcean, Magalu Cloud..., a partir de uns R$ 25/mês): cole o mesmo `deploy/cloud-init.sh` no campo *user data* / *script de inicialização*, ou rode dentro da máquina:

```bash
curl -fsSL https://raw.githubusercontent.com/Zyqen/papo/main/deploy/nuvem.sh | sudo bash
```

Libere as portas **80/TCP, 443/TCP, 7881/TCP e 7882/UDP** no painel. Para usar o LiveKit Cloud também numa VPS, defina `LIVEKIT_PUBLIC_URL`, `LIVEKIT_API_KEY` e `LIVEKIT_API_SECRET` antes do comando (como em `deploy/google-cloud.sh`). Nesse caso só as portas 80 e 443 precisam ficar abertas. Com domínio próprio, use `PAPO_DOMAIN=papo.seudominio.com`.

---

## Passo 2: instalar o app

Os instaladores são gerados automaticamente pelo **GitHub Actions** (de graça). Veja como:

1. Crie uma conta em [github.com](https://github.com) e um repositório novo (por exemplo `papo`).
2. Envie esta pasta inteira para o repositório. Pelo site, use "Add file → Upload files"; ou instale o GitHub Desktop.
3. Abra a aba **Actions**. O processo **"Gerar Papo"** roda sozinho e leva de 15 a 30 minutos.
   iPhone e Mac não são gerados a cada envio, porque usam máquinas Mac (que gastam 10x mais minutos em repositório privado). Para gerá-los, clique em **Gerar Papo → Run workflow**, ou crie uma tag (veja abaixo).
4. Quando terminar, clique na execução e baixe em **Artifacts**:

| Arquivo | Para quê |
|---|---|
| `Papo-Windows` → **`Papo-Instalador-Windows.exe`** | Instala no Windows e cria o atalho na **Área de Trabalho** |
| `Papo-Windows` → `Papo-Windows-portatil.zip` | Versão sem instalar (extraia e abra `Papo.exe`) |
| `Papo-Android` → **`Papo-Android.apk`** | Instala no Android (permita "instalar apps desconhecidos") |
| `Papo-iPhone` → `Papo-iPhone-sem-assinatura.ipa` | iPhone (veja abaixo) |
| `Papo-macOS` → `Papo-macOS.zip` | Mac (clique com o botão direito → Abrir na 1ª vez) |
| `Papo-Servidor-Windows` | O servidor para PC Windows (Opção A) |

**O app já vem com o servidor configurado** (o endereço fica em [`app/lib/config.dart`](app/lib/config.dart)): quem instala só cria a conta ou entra. Para outro grupo, troque o endereço nesse arquivo ou crie a variável `PAPO_SERVER` em *Settings → Secrets and variables → Actions → Variables*. No app, *Trocar servidor* continua disponível.

**Página de downloads:** crie uma *tag* como `v1.0.0` (em *Releases → Draft a new release*). Os arquivos aparecem numa página fácil de compartilhar com os amigos.

### iPhone

A Apple só deixa instalar apps fora da App Store com uma conta Apple:

- **Grátis**: instale o `.ipa` com o [Sideloadly](https://sideloadly.io) usando o seu Apple ID. O app vale por 7 dias; depois, é só reinstalar.
- **Conta de desenvolvedor (US$ 99/ano)**: dá para usar TestFlight e distribuir para os amigos por 90 dias de cada vez.

No iPhone, o compartilhamento de tela usa a "Transmissão de Tela" do iOS: toque em compartilhar tela e escolha **Papo → Iniciar transmissão**.

### Assinatura do APK (para atualizar sem desinstalar)

Sem uma chave própria, cada APK gerado vem com uma chave de teste diferente. Aí o Android pede para desinstalar a versão antiga antes de instalar a nova. Para resolver, crie uma chave uma vez (precisa do Java):

```bash
keytool -genkey -v -keystore papo.jks -keyalg RSA -keysize 2048 -validity 10000 -alias papo
```

Depois, no GitHub, crie os *Secrets* `ANDROID_KEYSTORE_BASE64` (o arquivo `papo.jks` em base64), `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` (`papo`) e `ANDROID_KEY_PASSWORD`. **Guarde o `papo.jks` e as senhas com cuidado.**

---

## Compilar no seu próprio computador (opcional)

Precisa do [Flutter](https://flutter.dev) 3.50 ou mais novo.

```bash
cd app
```

```bash
flutter pub get
```

```bash
flutter build windows --release
```

O app fica em `app/build/windows/x64/runner/Release/Papo.exe`. Para Android, use `flutter build apk --release` (precisa do Android Studio). iPhone e Mac precisam de um Mac com Xcode.

Para rodar o servidor sem o pacote pronto (precisa do Node.js 22.13 ou mais novo):

```bash
cd server
```

```bash
npm install
```

```bash
npm start
```

Coloque o `livekit-server` ([downloads](https://github.com/livekit/livekit/releases)) na pasta `server/bin` para as chamadas funcionarem.

---

## Bom saber

- **Chamadas recebidas** tocam com o app aberto ou em segundo plano. Com o app totalmente fechado não chega aviso (o Papo não usa os servidores de notificação do Google nem da Apple).
- **Som do aparelho na tela compartilhada**: os apps transmitem a imagem da tela, mas não o som do PC ou do celular (limitação do WebRTC nativo). Para mostrar um vídeo ou música com som, use o modo **música / alta fidelidade** do microfone ou, no PC, um cabo de áudio virtual (ex.: VB-Cable).
- **Qualidade x internet**: 1080p a 30 fps pede cerca de 5 Mbps de upload; 1440p ou 4K, de 8 a 15 Mbps. Ajuste em *Configurações → Voz e vídeo*.
- **Backup**: tudo fica na pasta `dados` (servidor Windows) ou em `/opt/papo/deploy/data` (máquina na nuvem). No Cloudflare, os dados ficam guardados no próprio Cloudflare.
- **Ninguém novo criando conta**: use `ALLOW_REGISTRATION=false` (no `config.bat` do Windows, no `.env` da VPS ou em *Settings → Variables* no Cloudflare).

## Estrutura do projeto

```
app/       App em Flutter (Windows, Android, iPhone, Mac)
server/    Servidor (contas, amigos, salas, chat em tempo real, chamadas): Node.js ou Cloudflare Workers
deploy/    Instalação na nuvem (Docker + LiveKit + HTTPS)
tools/     Scripts (pacote do servidor Windows, ícone, sons, extensão do iPhone)
.github/   Build automático de todos os instaladores
```
