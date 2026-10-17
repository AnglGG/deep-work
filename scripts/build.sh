#!/bin/zsh
set -euo pipefail
project_dir="${0:A:h:h}"
if [[ "${DEEPWORK_BUILD_LOCKED:-}" != "1" ]]; then
  if [[ "${1:-}" == "--incremental" ]]; then
    exec python3 "$project_dir/scripts/build_state.py"
  fi
  exec python3 "$project_dir/scripts/build_state.py" --force "$@"
fi
app_dir="$project_dir/build/Deep Work.app"
mkdir -p "$app_dir/Contents/MacOS" "$app_dir/Contents/Resources"
native_sources=("$project_dir"/native/**/*.swift(.N))
if [[ "${1:-}" != "--resources-only" ]]; then
xcrun swiftc -O -target "$(uname -m)-apple-macosx14.0" -framework AppKit -framework WebKit -framework SwiftUI -framework AVFoundation -framework EventKit "${native_sources[@]}" -o "$app_dir/Contents/MacOS/DeepWork"
fi
rm -rf "$app_dir/Contents/Resources/web" "$app_dir/Contents/Resources/music"
cp -R "$project_dir/web" "$app_dir/Contents/Resources/"
cp -R "$project_dir/music" "$app_dir/Contents/Resources/"
if [[ ! -f "$project_dir/build/AppIcon.icns" ]]; then
  mkdir -p "$project_dir/build/AppIcon.iconset"
  xcrun swift "$project_dir/scripts/icon.swift" "$project_dir/build/icon.png"
  for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$project_dir/build/icon.png" --out "$project_dir/build/AppIcon.iconset/icon_${size}x${size}.png" >/dev/null
    double_size=$((size * 2))
    sips -z "$double_size" "$double_size" "$project_dir/build/icon.png" --out "$project_dir/build/AppIcon.iconset/icon_${size}x${size}@2x.png" >/dev/null
  done
  iconutil -c icns "$project_dir/build/AppIcon.iconset"
fi
cp "$project_dir/build/AppIcon.icns" "$app_dir/Contents/Resources/AppIcon.icns"
cat > "$app_dir/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>DeepWork</string>
<key>CFBundleIdentifier</key><string>local.angel.deepwork</string>
<key>CFBundleName</key><string>Deep Work</string>
<key>CFBundleDisplayName</key><string>Deep Work</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>NSCalendarsFullAccessUsageDescription</key><string>Deep Work guarda las sesiones en el calendario que elijas y elimina su evento cuando borras una sesión.</string>
<key>NSHighResolutionCapable</key><true/>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSSupportsAutomaticTermination</key><false/>
</dict></plist>
PLIST
# TCC must be able to match the app across builds; ad-hoc requirements use cdhash.
# An explicit identity (name or SHA-1) fails normally if unavailable, rather than
# silently replacing a stable signature with ad-hoc signing.
sign_identity="${DEEPWORK_SIGN_IDENTITY:-}"
if [[ -z "$sign_identity" ]]; then
  identities="$(security find-identity -v -p codesigning)"
  sign_identity="$(print -r -- "$identities" | awk '/"Apple Development:/ {print $2; exit}')"
  if [[ -z "$sign_identity" ]]; then
    sign_identity="$(print -r -- "$identities" | awk '/^[[:space:]]*[0-9]+\)/ {print $2; exit}')"
  fi
  sign_identity="${sign_identity:--}"
fi
if [[ "$sign_identity" == "-" ]]; then
  print -u2 "AVISO: firma ad-hoc; el permiso de Calendario puede perderse al reconstruir. Configura DEEPWORK_SIGN_IDENTITY con una identidad válida."
fi
codesign --force --sign "$sign_identity" "$app_dir"
print "App creada: $app_dir"
