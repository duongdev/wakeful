#!/usr/bin/env bash
# Builds, signs, notarizes and publishes a Wakeful release from this Mac.
# Usage: TEAM_ID=XXXXXXXXXX scripts/release.sh [--publish]
# Without --publish it stops after the notarized DMG and appcast are in release/out.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/release/out"
WORK="$ROOT/release/work"
NOTARY_PROFILE="${NOTARY_PROFILE:-wakeful}"
PUBLIC_REPO="duongdev/wakeful"
: "${TEAM_ID:?Set TEAM_ID to your Apple Developer Team ID}"

cd "$ROOT"
[[ -z "$(git status --porcelain)" ]] || { echo "There are uncommitted changes"; exit 1; }
if [[ "${1:-}" == "--publish" ]]; then
  # Every user gets a published build through Sparkle, so it must be the merged main.
  git fetch -q origin main
  [[ "$(git rev-parse HEAD)" == "$(git rev-parse origin/main)" ]] || { echo "HEAD is not origin/main"; exit 1; }
  VERSION_TAG="v$(sed -n 's/.*MARKETING_VERSION: "\(.*\)"/\1/p' project.yml)"
  [[ -z "$(git ls-remote --tags origin "$VERSION_TAG")" ]] || { echo "Tag $VERSION_TAG already exists"; exit 1; }
fi
grep -q REPLACE_WITH_SPARKLE_PUBLIC_KEY project.yml && { echo "Set SUPublicEDKey in project.yml"; exit 1; }

rm -rf "$WORK" "$OUT"; mkdir -p "$WORK" "$OUT"

# Release notes come from the CHANGELOG. Checked first, so a missing section fails before the long build.
PLANNED=$(sed -n 's/.*MARKETING_VERSION: "\(.*\)"/\1/p' project.yml)
NOTES="$WORK/notes.md"
awk -v v="$PLANNED" '$0 ~ "^## \\[" v "\\]" {on=1; next} /^## \[|^\[[^]]*\]: / {on=0} on' CHANGELOG.md > "$NOTES"
[[ -s "$NOTES" ]] || { echo "No '## [$PLANNED]' section in CHANGELOG.md"; exit 1; }
xcodegen -q

xcodebuild -project "$ROOT/Wakeful.xcodeproj" -scheme Wakeful -configuration Release \
  -derivedDataPath "$WORK/DerivedData" -archivePath "$WORK/Wakeful.xcarchive" \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="Developer ID Application" DEVELOPMENT_TEAM="$TEAM_ID" \
  OTHER_CODE_SIGN_FLAGS="--timestamp" -quiet archive

cat > "$WORK/export.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>developer-id</string>
  <key>signingStyle</key><string>manual</string>
  <key>signingCertificate</key><string>Developer ID Application</string>
  <key>teamID</key><string>$TEAM_ID</string>
</dict></plist>
EOF
xcodebuild -exportArchive -archivePath "$WORK/Wakeful.xcarchive" \
  -exportOptionsPlist "$WORK/export.plist" -exportPath "$WORK/export" -quiet

APP="$WORK/export/Wakeful.app"
VERSION=$(defaults read "$APP/Contents/Info" CFBundleShortVersionString)
BUILD=$(defaults read "$APP/Contents/Info" CFBundleVersion)
codesign --verify --deep --strict "$APP"
[[ "$VERSION" == "$PLANNED" ]] || { echo "Built $VERSION, but project.yml says $PLANNED"; exit 1; }
echo "Built Wakeful $VERSION ($BUILD)"

# Notarize and staple the app first, so the copy inside the DMG works offline too.
ditto -c -k --keepParent "$APP" "$WORK/Wakeful.zip"
xcrun notarytool submit "$WORK/Wakeful.zip" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$APP"

DMG="$OUT/Wakeful-$VERSION.dmg"
mkdir "$WORK/dmg"; cp -R "$APP" "$WORK/dmg/"; ln -s /Applications "$WORK/dmg/Applications"
hdiutil create -volname Wakeful -srcfolder "$WORK/dmg" -ov -format UDZO "$DMG" >/dev/null
codesign --sign "Developer ID Application" --timestamp "$DMG"
xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$DMG"
spctl --assess --type open --context context:primary-signature -v "$DMG"

# A .md file named like the DMG becomes the update's release notes, shown by Check for Updates.
cp "$NOTES" "$OUT/Wakeful-$VERSION.md"
# ponytail: appcast lists only the newest release (no deltas). Everyone updates straight to latest.
"$WORK/DerivedData/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_appcast" \
  --embed-release-notes \
  --full-release-notes-url "https://github.com/$PUBLIC_REPO/blob/main/CHANGELOG.md" \
  --download-url-prefix "https://github.com/$PUBLIC_REPO/releases/download/v$VERSION/" \
  --link "https://github.com/$PUBLIC_REPO/releases/tag/v$VERSION" "$OUT"
echo "Ready in $OUT"

[[ "${1:-}" == "--publish" ]] || exit 0
read -rp "Publish v$VERSION to $PUBLIC_REPO at $(git rev-parse --short HEAD)? [y/N] " ok
[[ "$ok" == y ]] || exit 1
gh release create "v$VERSION" --repo "$PUBLIC_REPO" --target "$(git rev-parse HEAD)" \
  --title "Wakeful $VERSION" --notes-file "$NOTES" "$DMG" "$OUT/appcast.xml"
