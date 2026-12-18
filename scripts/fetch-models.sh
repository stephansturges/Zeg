#!/usr/bin/env bash

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

for manifest in \
  "$repo_root/Models/TranscribePsy2-0.6B.json" \
  "$repo_root/Models/TranscribePsy2-250M-EU-sub.json" \
  "$repo_root/Models/s1-mini-gguf.json" \
  "$repo_root/Models/SmartMode.json"; do
  "$repo_root/scripts/fetch-model.sh" --manifest "$manifest"
done

printf '%s\n' 'all bundled models fetched and verified'
