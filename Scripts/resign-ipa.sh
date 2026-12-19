#!/usr/bin/env bash
#
# Re-signs an unsigned IPA with your own certificate and provisioning profile.
# Used by the "Sign IPA With Own Certificate" GitHub Actions workflow, but it
# works locally too:
#
#   export SIGNING_CERT_P12_BASE64=$(base64 -i Certificate.p12 | tr -d '\n')
#   export SIGNING_CERT_PASSWORD=...
#   export SIGNING_PROVISIONING_PROFILE_BASE64=$(base64 -i Profile.mobileprovision | tr -d '\n')
#   ./Scripts/resign-ipa.sh mkv2mp4-unsigned.ipa mkv2mp4-signed.ipa
#
# Requirements:
#   - Use a Development or Ad Hoc profile. App Store profiles cannot be sideloaded.
#   - The profile's App ID must match the app's bundle ID (wildcard profiles work).
#   - The profile's entitlements must include the app group used by the share
#     extension (default: group.io.github.ddr_ai.mkv2mp4).
#   - Optional: BUNDLE_ID_OVERRIDE rewrites the bundle ID while signing.

set -euo pipefail

IPA_IN="${1:?Usage: resign-ipa.sh <input-unsigned.ipa> <output-signed.ipa>}"
IPA_OUT="${2:?Usage: resign-ipa.sh <input-unsigned.ipa> <output-signed.ipa>}"

: "${SIGNING_CERT_P12_BASE64:?Set SIGNING_CERT_P12_BASE64 (base64 of your .p12)}"
: "${SIGNING_CERT_PASSWORD:?Set SIGNING_CERT_PASSWORD}"
: "${SIGNING_PROVISIONING_PROFILE_BASE64:?Set SIGNING_PROVISIONING_PROFILE_BASE64 (base64 of your .mobileprovision)}"
KEYCHAIN_PASSWORD="${KEYCHAIN_PASSWORD:-mkv2mp4-temp-keychain}"

WORK="$(mktemp -d /tmp/mkv2mp4-resign.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT

# Decodes a base64 string ($1) into a file ($2), on both GNU and macOS base64.
decode_to_file() {
  printf '%s' "$1" > "$WORK/b64.txt"
  if base64 --decode "$WORK/b64.txt" > "$2" 2>/dev/null; then
    return
  fi
  base64 -D -i "$WORK/b64.txt" -o "$2"
}

# MARK: - Keychain with the signing certificate

KEYCHAIN="$WORK/signing.keychain-db"
security create-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
security set-keychain-settings -lut 21600 "$KEYCHAIN"
security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"

decode_to_file "$SIGNING_CERT_P12_BASE64" "$WORK/cert.p12"
security import "$WORK/cert.p12" -k "$KEYCHAIN" -P "$SIGNING_CERT_PASSWORD" \
  -T /usr/bin/codesign -T /usr/bin/security
security set-key-partition-list -S apple-tool:,apple: -s \
  -k "$KEYCHAIN_PASSWORD" "$KEYCHAIN" >/dev/null 2>&1 || true

# Make the temporary keychain searchable by codesign.
# shellcheck disable=SC2046
security list-keychains -d user -s "$KEYCHAIN" $(security list-keychains -d user | tr -d '"')
security default-keychain -d user -s "$KEYCHAIN"

IDENTITY="$(security find-identity -v -p codesigning "$KEYCHAIN" | grep -oE '[A-F0-9]{40}' | head -n 1)"
if [ -z "$IDENTITY" ]; then
  echo "No codesigning identity found in the imported certificate."
  exit 1
fi
echo "Signing with identity: $IDENTITY"

# MARK: - Unpack the IPA and install the provisioning profile

unzip -q "$IPA_IN" -d "$WORK/unzipped"
APP_DIR="$(find "$WORK/unzipped/Payload" -maxdepth 1 -name '*.app' | head -n 1)"
if [ -z "$APP_DIR" ]; then
  echo "Could not find a .app inside Payload."
  exit 1
fi

decode_to_file "$SIGNING_PROVISIONING_PROFILE_BASE64" "$WORK/profile.mobileprovision"
security cms -D -i "$WORK/profile.mobileprovision" > "$WORK/profile.plist"
/usr/libexec/PlistBuddy -x -c 'Print :Entitlements' "$WORK/profile.plist" > "$WORK/entitlements.xml"

find "$APP_DIR" -type d -name '_CodeSignature' -exec rm -rf {} + 2>/dev/null || true
cp "$WORK/profile.mobileprovision" "$APP_DIR/embedded.mobileprovision"

for APPEX in "$APP_DIR"/PlugIns/*.appex; do
  [ -d "$APPEX" ] || continue
  cp "$WORK/profile.mobileprovision" "$APPEX/embedded.mobileprovision"
  if [ -n "${BUNDLE_ID_OVERRIDE:-}" ]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $BUNDLE_ID_OVERRIDE.ShareExtension" "$APPEX/Info.plist"
  fi
done

if [ -n "${BUNDLE_ID_OVERRIDE:-}" ]; then
  echo "Rewriting bundle ID to $BUNDLE_ID_OVERRIDE"
  /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $BUNDLE_ID_OVERRIDE" "$APP_DIR/Info.plist"
fi

# MARK: - Sign nested code first, then the app

find "$APP_DIR" \( -name '*.framework' -o -name '*.dylib' \) -print0 |
while IFS= read -r -d '' ITEM; do
  /usr/bin/codesign --force --sign "$IDENTITY" --timestamp=none "$ITEM"
done

find "$APP_DIR" -name '*.appex' -print0 |
while IFS= read -r -d '' APPEX; do
  /usr/bin/codesign --force --sign "$IDENTITY" \
    --entitlements "$WORK/entitlements.xml" --timestamp=none "$APPEX"
done

/usr/bin/codesign --force --sign "$IDENTITY" \
  --entitlements "$WORK/entitlements.xml" --timestamp=none "$APP_DIR"

/usr/bin/codesign --verify --deep --strict --verbose=2 "$APP_DIR"

# MARK: - Repackage

cd "$WORK/unzipped"
rm -f "$IPA_OUT"
zip -qry "$IPA_OUT" Payload
echo "Signed IPA written to: $IPA_OUT"
