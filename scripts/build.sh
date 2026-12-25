#!/bin/zsh
# Builds dist/Backshift.app for Apple silicon and Intel.
#   scripts/build.sh          signs with your Developer ID if you have one, otherwise ad hoc
set -e
cd "$(dirname "$0")/.."
VERSION=${VERSION:-$(cat VERSION)}
BUILD=${BUILD:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}
APP=dist/Backshift.app

ARCHS=(arm64 x86_64)
[[ -n "$FAST" ]] && ARCHS=($(uname -m))
SLICES=() JOBS=()
for arch in $ARCHS; do
  # Each architecture has its own scratch folder, so they can build side by side.
  swift build -c release --product Backshift --triple $arch-apple-macosx14.0 --scratch-path .build/$arch &
  JOBS+=($!)
done
for job in $JOBS; do wait $job; done
for arch in $ARCHS; do
  SLICES+=("$(swift build -c release --triple $arch-apple-macosx14.0 --scratch-path .build/$arch --show-bin-path)/Backshift")
done

rm -rf $APP
mkdir -p $APP/Contents/MacOS $APP/Contents/Resources
lipo -create $SLICES -output $APP/Contents/MacOS/Backshift
cp Resources/AppIcon.icns LICENSE $APP/Contents/Resources/
cat > $APP/Contents/Info.plist <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>io.github.ziadnasreldin.backshift</string>
  <key>CFBundleName</key><string>Backshift</string>
  <key>CFBundleDisplayName</key><string>Backshift</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleExecutable</key><string>Backshift</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>LSUIElement</key><true/>
  <key>NSHumanReadableCopyright</key><string>MIT License</string>
</dict></plist>
EOF

IDENTITY=$(security find-identity -v -p codesigning | awk -F'"' '/Developer ID Application/ {print $2; exit}')
if [[ -n "$IDENTITY" ]]; then
  codesign --force --options runtime --timestamp --sign "$IDENTITY" $APP
else
  codesign --force --options runtime --sign - $APP
fi
codesign --verify --strict $APP
echo "Built $APP $VERSION ($BUILD): $(lipo -archs $APP/Contents/MacOS/Backshift)"
