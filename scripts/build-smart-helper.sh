#!/usr/bin/env bash
# Package the network-isolated editor using the same runtime and Metal library as Zeg.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
bundle="$1"
executable="$2"
helper="$bundle/Contents/Helpers/ZegSmart.app"
inner="$helper/Contents"
metal="$bundle/Contents/Resources/Metal/ggml-llama.metallib"

[[ "$bundle" == */Zeg.app && -d "$bundle" && ! -L "$bundle" && ! -e "$helper" ]]
[[ "$(cd "$bundle" && pwd -P)" != /Applications/* ]]
[[ -x "$executable" && -f "$metal" ]]
mkdir -p "$inner/MacOS" "$inner/Resources/Metal"
cp -c "$metal" "$inner/Resources/Metal/" 2>/dev/null || cp "$metal" "$inner/Resources/Metal/"
chmod 644 "$inner/Resources/Metal/ggml-llama.metallib"

cat > "$inner/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>ZegSmart</string>
  <key>CFBundleIdentifier</key><string>com.stephansturges.zeg.SmartEditor</string>
  <key>CFBundleName</key><string>Zeg Smart Editor</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSBackgroundOnly</key><true/>
</dict></plist>
PLIST

bundled_executable="$inner/MacOS/ZegSmart"
ditto "$executable" "$bundled_executable"
chmod 755 "$bundled_executable"
xcrun strip -S "$bundled_executable"
# Recent toolchains add their development-only Swift library directories
# to LC_RPATH, sometimes inside the builder's home directory. Zeg links
# the system libraries directly. Keep system and loader-relative paths.
while IFS= read -r search_path; do
  case "$search_path" in
    /*.xctoolchain/usr/lib/swift*/macosx|/Library/Developer/CommandLineTools/usr/lib/swift*/macosx)
      xcrun install_name_tool -delete_rpath "$search_path" "$bundled_executable"
      ;;
  esac
done < <(otool -l "$bundled_executable" | sed -n 's/^ *path \(.*\) (offset [0-9][0-9]*)$/\1/p')
if LC_ALL=C grep -aFq '/Users/' "$bundled_executable"; then
  printf 'error: packaged executable still contains a local user path\n' >&2
  exit 1
fi

"$root/scripts/check-release-binary.sh" "$inner/MacOS/ZegSmart"
codesign --force --sign - --options runtime "$helper"
codesign --verify --strict --verbose=2 "$helper"
