#!/bin/zsh
# Compila DataLeash per uso locale (firma Apple Development), la installa in /Applications e la riavvia.
# Le estensioni di sistema funzionano solo da /Applications.
# Per una versione da distribuire usa Scripts/release.sh.
set -euo pipefail
cd "${0:A:h}"
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}

# Numero di build sempre crescente: l'app aggiorna l'estensione quando cambia.
xcodebuild -project DataLeash.xcodeproj -scheme DataLeash -configuration Debug \
  -derivedDataPath build/local -allowProvisioningUpdates -allowProvisioningDeviceRegistration \
  CURRENT_PROJECT_VERSION="$(date +%Y%m%d%H%M)" \
  build | grep -E "\.swift:.*error:|BUILD (SUCCEEDED|FAILED)" || true

APP=build/local/Build/Products/Debug/DataLeash.app
[[ -d "$APP" ]] || { echo "✗ Build non trovata"; exit 1; }
codesign --verify --deep --strict "$APP"

pkill -x DataLeash || true
sleep 1
rm -rf /Applications/DataLeash.app
ditto "$APP" /Applications/DataLeash.app
open /Applications/DataLeash.app
echo "✓ Installata in /Applications/DataLeash.app"
