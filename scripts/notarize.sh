#!/bin/zsh
# Has Apple notarize dist/Backshift.app and staples the ticket to it.
# Uses the account signed in to Xcode, so there are no passwords to set up.
set -e
cd "$(dirname "$0")/.."
APP=dist/Backshift.app
TEAM=$(codesign -dv $APP 2>&1 | awk -F= '/TeamIdentifier/ {print $2}')
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
plist() { /usr/libexec/PlistBuddy -c "Print $1" $APP/Contents/Info.plist }

# An archive is a folder with a description, which is all Xcode needs to submit an app.
ARCHIVE=$WORK/Backshift.xcarchive
mkdir -p $ARCHIVE/Products/Applications
ditto $APP $ARCHIVE/Products/Applications/Backshift.app
cat > $ARCHIVE/Info.plist <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>ApplicationProperties</key><dict>
    <key>ApplicationPath</key><string>Applications/Backshift.app</string>
    <key>Architectures</key><array><string>arm64</string><string>x86_64</string></array>
    <key>CFBundleIdentifier</key><string>$(plist CFBundleIdentifier)</string>
    <key>CFBundleShortVersionString</key><string>$(plist CFBundleShortVersionString)</string>
    <key>CFBundleVersion</key><string>$(plist CFBundleVersion)</string>
    <key>SigningIdentity</key><string>Developer ID Application</string>
    <key>Team</key><string>$TEAM</string>
  </dict>
  <key>ArchiveVersion</key><integer>2</integer>
  <key>CreationDate</key><date>$(date -u +%Y-%m-%dT%H:%M:%SZ)</date>
  <key>Name</key><string>Backshift</string>
  <key>SchemeName</key><string>Backshift</string>
</dict></plist>
EOF
cat > $WORK/upload.plist <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>developer-id</string>
  <key>destination</key><string>upload</string>
  <key>teamID</key><string>$TEAM</string>
  <key>signingStyle</key><string>automatic</string>
</dict></plist>
EOF
xcodebuild -exportArchive -archivePath $ARCHIVE -exportOptionsPlist $WORK/upload.plist \
  -exportPath $WORK/upload -allowProvisioningUpdates | tail -3

echo "Waiting for Apple…"
for i in {1..60}; do
  if xcodebuild -exportNotarizedApp -archivePath $ARCHIVE -exportPath $WORK/final >$WORK/log 2>&1; then
    rm -rf $APP
    ditto $WORK/final/Backshift.app $APP
    xcrun stapler validate $APP
    spctl --assess --type execute --verbose=2 $APP
    exit 0
  fi
  sleep 15
done
cat $WORK/log >&2
exit 1
