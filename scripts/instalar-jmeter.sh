#!/usr/bin/env bash
# Instala o Apache JMeter 5.6.3 em ~/tools/jmeter (ou em $DESTINO), conferindo o SHA-512.
# Uso:  bash scripts/instalar-jmeter.sh
# Pré-requisito: Java instalado (java -version) e internet.
set -euo pipefail

VERSAO="5.6.3"
DESTINO="${DESTINO:-$HOME/tools/jmeter}"
BASE="https://downloads.apache.org/jmeter/binaries"
ARQ="apache-jmeter-${VERSAO}.tgz"

if [ -x "$DESTINO/bin/jmeter" ]; then
  echo "JMeter já instalado em $DESTINO. Nada a fazer."
  exit 0
fi

command -v java >/dev/null 2>&1 || { echo "ERRO: Java não encontrado. Instale (ex.: sudo apt install default-jre) e rode de novo."; exit 1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
cd "$TMP"

echo "Baixando $ARQ (cerca de 85 MB)..."
curl -fsSL -O "$BASE/$ARQ"
curl -fsSL -O "$BASE/$ARQ.sha512"

echo "Conferindo o SHA-512 (garante que o arquivo não veio corrompido nem adulterado)..."
sha512sum -c "$ARQ.sha512"

mkdir -p "$DESTINO"
tar -xzf "$ARQ" -C "$DESTINO" --strip-components=1

# Roda a partir de uma pasta temporária para o jmeter.log não cair dentro do projeto
"$DESTINO/bin/jmeter" --version 2>&1 | grep -E '[0-9]+\.[0-9]+\.[0-9]+' | tail -1
echo "Pronto. JMeter em: $DESTINO/bin/jmeter"
