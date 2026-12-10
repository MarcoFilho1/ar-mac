#!/bin/zsh
# Instala o ar-mac em /Applications/ar-mac.app.
#
#   scripts/instalar.sh                    # compila, instala e abre
#   ARMAC_SEM_BUILD=1 scripts/instalar.sh  # usa o build/ar-mac.app que já existe
#   ARMAC_SEM_ABRIR=1 scripts/instalar.sh  # instala sem abrir
set -euo pipefail
export PATH=/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin
cd "${0:a:h}/.."

DEST=/Applications/ar-mac.app
TMP=/Applications/.ar-mac-novo.app

if [[ "${ARMAC_SEM_BUILD:-}" != "1" ]]; then
  scripts/build-app.sh
fi
[[ -d build/ar-mac.app ]] || { echo "build/ar-mac.app não existe. Rode scripts/build-app.sh." >&2; exit 1; }

# Encerra só a cópia instalada (a cópia de build/, por exemplo o modo demonstração, continua).
PIDS=("${(@f)$(pgrep -f "/Applications/ar-mac.app/Contents/MacOS/ArMac" || true)}")
PIDS=(${PIDS:#})
if (( ${#PIDS} > 0 )); then
  echo "Encerrando o ar-mac instalado"
  kill ${PIDS[@]} 2>/dev/null || true
  for _ in {1..20}; do
    pgrep -f "/Applications/ar-mac.app/Contents/MacOS/ArMac" >/dev/null || break
    sleep 0.25
  done
fi

echo "Copiando para $DEST"
rm -rf "$TMP"
ditto build/ar-mac.app "$TMP"
rm -rf "$DEST"
mv "$TMP" "$DEST"

codesign --verify --deep --strict "$DEST"
echo "Assinatura ok"

if [[ "${ARMAC_SEM_ABRIR:-}" == "1" ]]; then
  echo "Instalado (sem abrir): $DEST"
else
  open "$DEST"
  echo "Instalado e aberto: $DEST"
fi
