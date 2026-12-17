#!/usr/bin/env bash

set -euo pipefail

if [[ $# -ne 2 ]]; then
  printf 'Usage: scripts/notarize-release.sh SUBMISSION_ARTIFACT STAPLE_TARGET\n' >&2
  exit 2
fi

submission="$1"
staple_target="$2"
[[ -f "$submission" ]] || { printf 'error: submission not found: %s\n' "$submission" >&2; exit 1; }
[[ -e "$staple_target" ]] || { printf 'error: staple target not found: %s\n' "$staple_target" >&2; exit 1; }
if [[ -n "${NOTARY_KEYCHAIN_PROFILE:-}" ]]; then
  auth=(--keychain-profile "$NOTARY_KEYCHAIN_PROFILE")
else
  : "${ASC_KEY_ID:?set NOTARY_KEYCHAIN_PROFILE or ASC_KEY_ID}"
  : "${ASC_PRIVATE_KEY_PATH:?ASC_PRIVATE_KEY_PATH is required}"
  [[ -f "$ASC_PRIVATE_KEY_PATH" ]] || {
    printf 'error: App Store Connect private key file not found\n' >&2
    exit 1
  }
  auth=(--key "$ASC_PRIVATE_KEY_PATH" --key-id "$ASC_KEY_ID")
  # Team keys require an issuer. Individual keys must omit it.
  if [[ -n "${ASC_ISSUER_ID:-}" ]]; then
    auth+=(--issuer "$ASC_ISSUER_ID")
  fi
fi

# Print the receipt before waiting so a dropped connection can be resumed
# with notarytool wait, without uploading the full model bundle again.
receipt="$(xcrun notarytool submit "$submission" "${auth[@]}" --no-wait --output-format json)"
request_id="$(plutil -extract id raw -o - - <<< "$receipt")"
printf 'Notarization submission ID: %s\n' "$request_id"
result="$(xcrun notarytool wait "$request_id" "${auth[@]}" --output-format json)"
if [[ "$(plutil -extract status raw -o - - <<< "$result")" != Accepted ]]; then
  printf 'error: submission was not accepted. Inspect notarytool log %s\n' "$request_id" >&2
  exit 1
fi
xcrun stapler staple "$staple_target"
xcrun stapler validate "$staple_target"
printf 'notarization accepted and ticket stapled: %s\n' "$staple_target"
