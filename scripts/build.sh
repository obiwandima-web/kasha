#!/bin/bash
# Builds build/Kasha.app from source. Needs macOS 26 on Apple silicon and the free Command Line Tools.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="$(cat VERSION)"
[ "$(uname -m)" = arm64 ] || { echo "Kasha needs a Mac with Apple silicon (M1 or later)."; exit 1; }
[ "$(sw_vers -productVersion | cut -d. -f1)" -ge 26 ] || { echo "Kasha needs macOS 26 or later."; exit 1; }
xcrun --find swiftc >/dev/null 2>&1 || { echo "Install the free Apple tools first:  xcode-select --install"; exit 1; }

APP=build/Kasha.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/ui" "$APP/Contents/Resources/ru.lproj" "$APP/Contents/Resources/en.lproj"
xcrun swiftc -O -target arm64-apple-macos26.0 Sources/*.swift -o "$APP/Contents/MacOS/Kasha"
cp -R ui/ "$APP/Contents/Resources/ui/"
cp -R chrome "$APP/Contents/Resources/chrome"
cp assets/Light.icns "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Kasha</string>
<key>CFBundleDisplayName</key><string>Kasha</string>
<key>CFBundleIdentifier</key><string>io.github.obiwandima-web.kasha</string>
<key>CFBundleExecutable</key><string>Kasha</string>
<key>CFBundleIconFile</key><string>Light</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$VERSION</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSMicrophoneUsageDescription</key><string>Kasha writes down what you say in the meeting. The audio stays on this Mac.</string>
<key>NSAudioCaptureUsageDescription</key><string>Kasha writes down what the others say in the call. The audio stays on this Mac.</string>
<key>NSSpeechRecognitionUsageDescription</key><string>Kasha turns speech into text on this Mac.</string>
</dict></plist>
P
cat > "$APP/Contents/Resources/ru.lproj/InfoPlist.strings" <<P
"NSMicrophoneUsageDescription" = "Kasha записывает, что говорите вы. Звук остаётся на этом Mac.";
"NSAudioCaptureUsageDescription" = "Kasha записывает, что говорят собеседники в звонке. Звук остаётся на этом Mac.";
"NSSpeechRecognitionUsageDescription" = "Kasha превращает речь в текст на этом Mac.";
P
echo '"CFBundleDisplayName" = "Kasha";' > "$APP/Contents/Resources/en.lproj/InfoPlist.strings"
./scripts/sign.sh "$APP"
echo "Built $APP"
