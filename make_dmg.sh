#!/bin/bash
# Gera dist/GameLauncher-<versão>.dmg (universal: Apple Silicon + Intel).
set -e
cd "$(dirname "$0")"
VERSION=$(cat VERSION)
./build.sh universal

STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
cp -R "Game Launcher.app" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
cp docs/FIRST-OPEN.txt "$STAGE/Read me first.txt"
xattr -cr "$STAGE"

mkdir -p dist
rm -f "dist/GameLauncher-${VERSION}.dmg"
hdiutil create -volname "Game Launcher" -srcfolder "$STAGE" -ov -format UDZO -fs HFS+ "dist/GameLauncher-${VERSION}.dmg"
shasum -a 256 "dist/GameLauncher-${VERSION}.dmg" | tee "dist/GameLauncher-${VERSION}.dmg.sha256"
echo "Pronto: $PWD/dist/GameLauncher-${VERSION}.dmg"
