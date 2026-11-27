#!/bin/bash
# Compila o Game Launcher e cria "Game Launcher.app" nesta pasta.
# Uso:  ./build.sh            -> app para o seu Mac (rápido)
#       ./build.sh universal  -> app para Apple Silicon + Intel (usado no .dmg)
set -e
cd "$(dirname "$0")"
VERSION=$(cat VERSION)
APP="Game Launcher.app"

if [ "$1" = "universal" ]; then
  swift build -c release --arch arm64 --arch x86_64
  BIN=$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/GameLauncher
else
  swift build -c release
  BIN=".build/release/GameLauncher"
fi

# Ícone (gerado por código se ainda não existir)
if [ ! -f AppIcon.icns ]; then
  swift tools/make_icon.swift AppIcon.iconset
  iconutil -c icns AppIcon.iconset -o AppIcon.icns
  rm -rf AppIcon.iconset
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/GameLauncher"
strip -x "$APP/Contents/MacOS/GameLauncher"          # tira símbolos de depuração
cp AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp -R Resources/*.lproj "$APP/Contents/Resources/"    # traduções (pt-BR, en, es, zh-Hans)

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Game Launcher</string>
<key>CFBundleDisplayName</key><string>Game Launcher</string>
<key>CFBundleIdentifier</key><string>app.gamelauncher.mac</string>
<key>CFBundleExecutable</key><string>GameLauncher</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>${VERSION}</string>
<key>CFBundleVersion</key><string>${VERSION}</string>
<key>CFBundleDevelopmentRegion</key><string>pt-BR</string>
<key>CFBundleLocalizations</key><array><string>pt-BR</string><string>en</string><string>es</string><string>zh-Hans</string></array>
<key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSHumanReadableCopyright</key><string>MIT License</string>
</dict></plist>
PLIST

xattr -cr "$APP"                                      # remove metadados estendidos
codesign --force --deep --sign - "$APP"               # assinatura "ad hoc" (sem conta de desenvolvedor)
echo "Pronto: $PWD/$APP"
