#!/usr/bin/env bash
# Creates the macOS + Windows project folders and applies Hopper's tweaks.
# Safe to run more than once. Used by GitHub Actions and on your own computer.
set -euo pipefail
cd "$(dirname "$0")/.."

flutter create --platforms=macos,windows --org uk.co.hopperapp --project-name hopper .

# macOS: turn off the App Sandbox so Hopper can read cards in /Volumes and
# write to any drive or server the user picks.
for f in macos/Runner/DebugProfile.entitlements macos/Runner/Release.entitlements; do
  perl -0pi -e 's#<key>com.apple.security.app-sandbox</key>\s*<true/>#<key>com.apple.security.app-sandbox</key>\n\t<false/>#' "$f"
done

# macOS: app name + a window big enough for the layout.
perl -pi -e 's/^PRODUCT_NAME = .*/PRODUCT_NAME = Hopper/' macos/Runner/Configs/AppInfo.xcconfig
SWIFT=macos/Runner/MainFlutterWindow.swift
perl -0pi -e 's/let windowFrame = self\.frame/let windowFrame = NSRect(x: 0, y: 0, width: 1360, height: 860)/' "$SWIFT"
if ! grep -q "minSize" "$SWIFT"; then
  perl -0pi -e 's/(self\.setFrame\(windowFrame, display: true\))/$1\n    self.minSize = NSSize(width: 1100, height: 720)\n    self.center()/' "$SWIFT"
fi

# macOS: no App Nap. Otherwise macOS slows Hopper right down when its window
# is hidden or the screen is off, which can crawl a long copy (1.13).
PLIST=macos/Runner/Info.plist
if ! grep -q "NSAppSleepDisabled" "$PLIST"; then
  perl -0pi -e 's#</dict>\s*</plist>\s*$#\t<key>NSAppSleepDisabled</key>\n\t<true/>\n</dict>\n</plist>\n#' "$PLIST"
fi

# Windows: window title, size and product name.
perl -pi -e 's/Win32Window::Size size\(\d+, \d+\);/Win32Window::Size size(1360, 860);/' windows/runner/main.cpp
perl -pi -e 's/window\.Create\(L"hopper"/window.Create(L"Hopper"/' windows/runner/main.cpp
perl -pi -e 's/"ProductName", "hopper"/"ProductName", "Hopper"/; s/"FileDescription", "hopper"/"FileDescription", "Hopper"/' windows/runner/Runner.rc

# App icons
cp assets/branding/macos/app_icon_*.png macos/Runner/Assets.xcassets/AppIcon.appiconset/
cp assets/branding/app_icon.ico windows/runner/resources/app_icon.ico

echo "Platforms ready."
