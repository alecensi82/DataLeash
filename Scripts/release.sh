#!/bin/zsh
# Compila DataLeash con il certificato Developer ID, la notarizza e la archivia.
# Uso: Scripts/release.sh [--publish]
#   --publish  crea anche la release GitHub vX.Y con DataLeash.zip allegato (richiede gh).
#
# L'estensione di sistema (filtro di rete) richiede profili Developer ID e l'entitlement
# content-filter-provider-systemextension: li gestisce Xcode esportando l'archivio con il
# metodo developer-id (Scripts/ExportOptions.plist).
#
# Risultati:
#   Release/DataLeash-X.Y.zip            app notarizzata (archivio di ogni versione)
#   Backup/DataLeash-X.Y-backup-DATA.zip sorgenti della versione
#
# Prerequisito, una volta sola:
#   xcrun notarytool store-credentials "muletto-notary" --team-id 9F246H82T6 --apple-id <apple-id>
set -euo pipefail
cd "${0:A:h}/.."
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
PROFILE=${NOTARY_PROFILE:-muletto-notary}
STAGE=build/dist
ARCHIVE=build/release/DataLeash.xcarchive
APP=$STAGE/DataLeash.app
BUILD_NUMBER=$(date +%Y%m%d%H%M)

rm -rf build/release "$STAGE" && mkdir -p "$STAGE" Release Backup

echo "→ Archivio (build $BUILD_NUMBER)…"
xcodebuild archive -project DataLeash.xcodeproj -scheme DataLeash -configuration Release \
  -archivePath "$ARCHIVE" -derivedDataPath build/release/dd -allowProvisioningUpdates \
  CURRENT_PROJECT_VERSION="$BUILD_NUMBER" | grep -E "\.swift:.*error:|ARCHIVE (SUCCEEDED|FAILED)" || true
[[ -d "$ARCHIVE" ]] || { echo "✗ Archivio non riuscito"; exit 1; }

echo "→ Esportazione Developer ID…"
xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath build/release/export \
  -exportOptionsPlist Scripts/ExportOptions.plist -allowProvisioningUpdates \
  | grep -E "error|EXPORT (SUCCEEDED|FAILED)" || true
ditto build/release/export/DataLeash.app "$APP"
codesign --verify --deep --strict "$APP"

VERSION=$(defaults read "$PWD/$APP/Contents/Info.plist" CFBundleShortVersionString)

echo "→ Notarizzazione v$VERSION…"
ditto -c -k --keepParent "$APP" "$STAGE/notarize.zip"
xcrun notarytool submit "$STAGE/notarize.zip" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$APP"
spctl --assess --type execute -v "$APP"

# Nome fisso per GitHub: .../releases/latest/download/DataLeash.zip punta sempre all'ultima versione.
ditto -c -k --keepParent "$APP" "$STAGE/DataLeash.zip"
cp "$STAGE/DataLeash.zip" "Release/DataLeash-$VERSION.zip"
echo "✓ Release/DataLeash-$VERSION.zip"

if git rev-parse HEAD >/dev/null 2>&1; then
  BACKUP="Backup/DataLeash-$VERSION-backup-$(date +%Y-%m-%d).zip"
  git archive --format=zip -o "$BACKUP" HEAD
  echo "✓ $BACKUP"
fi

if [[ "${1:-}" == "--publish" ]]; then
  gh release create "v$VERSION" "$STAGE/DataLeash.zip" --title "DataLeash $VERSION" --generate-notes
fi
