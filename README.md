# Papo 💬

Aplicativo próprio de **chamadas de voz, vídeo, compartilhamento de tela e chat** para você e seus amigos.
Funciona como app nativo (não é site) no **Windows, Android, iPhone e Mac**.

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

### Opção B: na nuvem, ligado 24 horas, de graça (Oracle Cloud) ⭐

Assim o seu PC não precisa ficar ligado, e o Papo funciona de qualquer lugar (Wi-Fi ou 4G/5G).
A Oracle tem um plano **"Always Free"** (grátis para sempre) com uma máquina bem forte, e tem servidores no Brasil.

**1. Criar a conta**
1. Entre em [oracle.com/br/cloud/free](https://www.oracle.com/br/cloud/free/) e clique em **Comece gratuitamente**.
2. Ela pede um cartão só para confirmar que você é uma pessoa de verdade. Usando só os recursos "Always Free", **não cobra nada**.
3. Em **Região inicial**, escolha **Brazil East (Sao Paulo)** ou **Brazil Southeast (Vinhedo)**. Essa escolha não pode ser mudada depois.

**2. Criar a máquina**
1. No painel, abra o menu ☰ → **Computação → Instâncias** → **Criar instância**.
2. **Nome:** `papo`.
3. **Imagem e forma** → **Editar**:
   - **Imagem:** *Canonical Ubuntu* 24.04.
   - **Forma:** *Ampere* → **VM.Standard.A1.Flex**, com **2 OCPUs** e **12 GB** de memória (tem o selo "Always Free").
4. **Rede:** deixe criar uma rede nova, com **sub-rede pública** e **endereço IPv4 público** ligado.
5. **Chaves SSH:** clique em **Salvar chave privada** e guarde o arquivo (só é usado se um dia precisar entrar na máquina).
6. Clique em **Mostrar opções avançadas** → aba **Gerenciamento** → **Colar script cloud-init** e cole **todo** o conteúdo do arquivo [`deploy/cloud-init.sh`](deploy/cloud-init.sh).
7. Clique em **Criar**.

Se aparecer **"Out of capacity"** (sem capacidade), tente de novo mais tarde, ou use a forma **VM.Standard.E2.1.Micro**, que também é grátis, mas mais fraca.

**3. Abrir as portas (obrigatório)**
1. Na página da instância, clique no nome da **Sub-rede** → **Listas de segurança** → **Default Security List...**
2. Clique em **Adicionar regras de entrada** e crie duas regras, as duas com **CIDR de origem** `0.0.0.0/0`:
   - Protocolo **TCP**, porta de destino `80,443,7881`
   - Protocolo **UDP**, porta de destino `7882`

**4. Pronto**
1. Espere uns **10 minutos**: a máquina instala tudo sozinha.
2. Copie o **Endereço IP público** da página da instância e abra no navegador, por exemplo `http://129.151.10.20`.
3. A página mostra o endereço para colocar no app, algo como `129-151-10-20.sslip.io`. É esse que você e seus amigos usam no Papo.

O servidor se atualiza sozinho todo dia de madrugada com as melhorias publicadas no repositório.

**Dica:** a Oracle pode desligar máquinas grátis que ficam muito paradas por 7 dias. Para evitar isso, em **Faturamento → Atualizar conta**, mude para **Pay As You Go**. Continua grátis enquanto você usar só os recursos "Always Free".

**Outra VPS (paga)?** Funciona em qualquer VPS com Ubuntu, como Hostinger, Contabo, DigitalOcean ou Magalu Cloud (a partir de uns R$ 25/mês). Cole o mesmo `deploy/cloud-init.sh` no campo *user data* / *script de inicialização*, ou rode dentro da máquina:

```bash
curl -fsSL https://raw.githubusercontent.com/Zyqen/papo/main/deploy/nuvem.sh | sudo bash
```

Se o painel da VPS tiver firewall, libere as portas **80/TCP, 443/TCP, 7881/TCP e 7882/UDP**. Com domínio próprio, use `sudo PAPO_DOMAIN=papo.seudominio.com bash nuvem.sh`.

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

**Dica:** em *Settings → Secrets and variables → Actions → Variables*, crie a variável `PAPO_SERVER` com o endereço do seu servidor. Assim o app já vem com ele preenchido.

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
- **Backup**: tudo fica na pasta `dados` (servidor Windows) ou em `/opt/papo/deploy/data` (nuvem).
- **Ninguém novo criando conta**: use `ALLOW_REGISTRATION=false` (no `config.bat` do Windows ou no `.env` da VPS).

## Estrutura do projeto

```
app/       App em Flutter (Windows, Android, iPhone, Mac)
server/    Servidor em Node.js (contas, amigos, salas, chat em tempo real, chamadas)
deploy/    Instalação na nuvem (Docker + LiveKit + HTTPS)
tools/     Scripts (pacote do servidor Windows, ícone, sons, extensão do iPhone)
.github/   Build automático de todos os instaladores
```
