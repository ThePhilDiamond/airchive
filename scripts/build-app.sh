#!/bin/sh
# Builds build/Airchive.app: the release build, its Info.plist, the logging profile, and the sample files, signed ad hoc.
# Starts nothing. Each build is a new signature, so macOS asks for the Accessibility permission again.
set -eu
cd "$(dirname "$0")/.."
swift build -c release
id=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" Resources/Info.plist)
app=".staging.noindex/Airchive.app"     # built outside build/ so Spotlight and Launch Services skip the half-made copy
rm -rf .staging.noindex
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/Airchive" "$app/Contents/MacOS/Airchive"
cp Resources/Info.plist "$app/Contents/Info.plist"
sed "s/@ID@/$id/g" "Resources/Airchive logging.mobileconfig.in" > "$app/Contents/Resources/Airchive logging.mobileconfig"
plutil -lint -s "$app/Contents/Resources/Airchive logging.mobileconfig"
cp -R Resources/Samples "$app/Contents/Resources/Samples"
codesign --force --sign - "$app"        # ad hoc: not notarized
codesign --verify --strict "$app"
mkdir -p build
rm -rf build/Airchive.app
mv "$app" build/
rmdir .staging.noindex
echo "Built build/Airchive.app"
