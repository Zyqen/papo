#!/usr/bin/env bash
# Monta o pacote "Papo-Servidor-Windows.zip": Node portátil + servidor Papo + LiveKit.
# Quem baixa só precisa extrair e dar dois cliques em "Iniciar Servidor Papo.bat".
set -euo pipefail

NODE_VERSION="${NODE_VERSION:-22.13.1}"
LIVEKIT_VERSION="${LIVEKIT_VERSION:-1.13.11}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:-$ROOT/dist}"
WORK="$(mktemp -d)"
PKG="$WORK/Papo-Servidor"

mkdir -p "$PKG/bin" "$PKG/app" "$OUT"
OUT="$(cd "$OUT" && pwd)"  # caminho completo: o zip é criado de dentro de outra pasta

echo "→ Baixando Node.js $NODE_VERSION (Windows x64)"
curl -fsSL -o "$WORK/node.zip" "https://nodejs.org/dist/v$NODE_VERSION/node-v$NODE_VERSION-win-x64.zip"
unzip -q -j "$WORK/node.zip" "node-v$NODE_VERSION-win-x64/node.exe" -d "$PKG/bin"

echo "→ Baixando LiveKit $LIVEKIT_VERSION (Windows x64)"
curl -fsSL -o "$WORK/livekit.zip" "https://github.com/livekit/livekit/releases/download/v$LIVEKIT_VERSION/livekit_${LIVEKIT_VERSION}_windows_amd64.zip"
unzip -q -o "$WORK/livekit.zip" -d "$WORK/livekit"
find "$WORK/livekit" -iname 'livekit-server.exe' -exec cp {} "$PKG/bin/" \;
test -f "$PKG/bin/livekit-server.exe"

echo "→ Copiando o servidor Papo"
cp -r "$ROOT/server/src" "$ROOT/server/package.json" "$ROOT/server/package-lock.json" "$PKG/app/"
(cd "$PKG/app" && npm ci --omit=dev --no-audit --no-fund --silent)

cp "$ROOT/tools/windows/"*.bat "$PKG/"
cp "$ROOT/tools/windows/LEIA-ME.txt" "$PKG/"
# Fim de linha do Windows nos arquivos de texto
sed -i 's/\r\{0,1\}$/\r/' "$PKG/"*.bat "$PKG/LEIA-ME.txt"

rm -f "$OUT/Papo-Servidor-Windows.zip"
(cd "$WORK" && zip -qr "$OUT/Papo-Servidor-Windows.zip" "Papo-Servidor")
rm -rf "$WORK"
echo "✓ $OUT/Papo-Servidor-Windows.zip"
