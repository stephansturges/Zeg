#!/usr/bin/env bash

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [[ $# -lt 1 || $# -gt 2 ]]; then
  printf 'Usage: scripts/sign-release.sh APP_OR_DMG [KEYCHAIN_PATH]\n' >&2
  exit 2
fi

: "${MACOS_SIGNING_IDENTITY:?MACOS_SIGNING_IDENTITY is required}"
: "${APPLE_TEAM_ID:?APPLE_TEAM_ID is required}"
[[ "$APPLE_TEAM_ID" =~ ^[A-Z0-9]{10}$ ]] || {
  printf 'error: invalid Apple team ID\n' >&2
  exit 2
}

# A development certificate may have the same team ID. Require the
# Developer ID CA and Application leaf extensions from Apple TN3127.
publisher="anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = \"$APPLE_TEAM_ID\""

artifact="$1"
keychain_path="${2:-}"
[[ -e "$artifact" ]] || { printf 'error: artifact not found: %s\n' "$artifact" >&2; exit 1; }

codesign_args=(--force --sign "$MACOS_SIGNING_IDENTITY" --timestamp)
if [[ -n "$keychain_path" ]]; then
  codesign_args+=(--keychain "$keychain_path")
fi

case "$artifact" in
  *.app)
    helper="$artifact/Contents/Helpers/ZegSmart.app"
    codesign "${codesign_args[@]}" --options runtime "$helper"
    codesign --verify --strict --verbose=2 "-R=$publisher" "$helper"
    if [[ -d "$artifact/Contents/Frameworks" ]]; then
      while IFS= read -r -d '' nested_file; do
        codesign "${codesign_args[@]}" --options runtime "$nested_file"
      done < <(find "$artifact/Contents/Frameworks" -type f -name '*.dylib' -print0)
      while IFS= read -r -d '' nested_bundle; do
        codesign "${codesign_args[@]}" --options runtime "$nested_bundle"
      done < <(find "$artifact/Contents/Frameworks" -depth -type d -name '*.framework' -print0)
    fi
    if [[ -d "$artifact/Contents/PlugIns" ]]; then
      while IFS= read -r -d '' nested_bundle; do
        codesign "${codesign_args[@]}" --options runtime "$nested_bundle"
      done < <(find "$artifact/Contents/PlugIns" -depth -type d \
        \( -name '*.xpc' -o -name '*.appex' \) -print0)
    fi

    codesign "${codesign_args[@]}" \
      --options runtime \
      --entitlements "$repo_root/Documentation/Distribution/Zeg.entitlements" \
      "$artifact"
    codesign --verify --deep --strict --verbose=2 "-R=$publisher" "$artifact"
    ;;
  *.dmg)
    codesign "${codesign_args[@]}" "$artifact"
    codesign --verify --strict --verbose=2 "-R=$publisher" "$artifact"
    ;;
  *)
    printf 'error: artifact must be an .app or .dmg\n' >&2
    exit 2
    ;;
esac

signature_details="$(codesign -dvvv "$artifact" 2>&1)"
if ! grep -Fxq "TeamIdentifier=$APPLE_TEAM_ID" <<< "$signature_details" ||
   ! grep -q '^Timestamp=' <<< "$signature_details"; then
  printf 'error: expected a timestamped signature from team %s\n' "$APPLE_TEAM_ID" >&2
  exit 1
fi
printf 'Developer ID signature verified: %s\n' "$artifact"
