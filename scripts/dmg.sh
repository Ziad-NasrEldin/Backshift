#!/bin/zsh
# Packs dist/Backshift.app into dist/Backshift.dmg with a drag-to-install window.
set -e
cd "$(dirname "$0")/.."
OUT=dist/Backshift.dmg
STAGE=$(mktemp -d)
RW=$(mktemp -u).dmg
trap 'rm -rf "$STAGE" "$RW"' EXIT

ditto dist/Backshift.app "$STAGE/Backshift.app"
ln -s /Applications "$STAGE/Applications"
mkdir "$STAGE/.background"
tiffutil -cathidpicheck Resources/dmg.png Resources/dmg@2x.png -out "$STAGE/.background/dmg.tiff" 2>/dev/null
cp Resources/AppIcon.icns "$STAGE/.VolumeIcon.icns"
# Window size and icon positions. scripts/dmg_layout.py regenerates it.
cp Resources/dmg.DS_Store "$STAGE/.DS_Store"

hdiutil create -quiet -volname Backshift -srcfolder "$STAGE" -fs HFS+ -format UDRW -ov "$RW"
MOUNT=$(hdiutil attach "$RW" -nobrowse -noautoopen | awk -F'\t' '/\/Volumes\// {print $3}')
SetFile -a C "$MOUNT" 2>/dev/null || true
hdiutil detach -quiet "$MOUNT"
rm -f $OUT
hdiutil convert -quiet "$RW" -format ULFO -o $OUT

IDENTITY=$(security find-identity -v -p codesigning | awk -F'"' '/Developer ID Application/ {print $2; exit}')
[[ -n "$IDENTITY" ]] && codesign --force --timestamp --sign "$IDENTITY" $OUT
echo "Packed $OUT ($(du -h $OUT | cut -f1 | tr -d ' '))"
