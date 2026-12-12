#!/usr/bin/env bash
#
# Собирает иконку приложения Resources/AppIcon.icns.
#
# Использование:
#   Scripts/make-icon.sh
#
# Что делает скрипт:
#   1. Рисует иконку 1024×1024 (Swift + AppKit): тёмный скруглённый квадрат
#      и жёлтую букву «Б» встроенным шрифтом Comfortaa.
#   2. Собирает набор размеров (16…1024) в каталоге AppIcon.iconset.
#   3. Упаковывает набор в Resources/AppIcon.icns утилитой iconutil.
#
# Требуется встроенный шрифт: Sources/BubwordsCore/Resources/Fonts/Comfortaa.ttf.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FONT="$ROOT/Sources/BubwordsCore/Resources/Fonts/Comfortaa.ttf"
ICONSET="$ROOT/build/AppIcon.iconset"
OUTPUT="$ROOT/Resources/AppIcon.icns"

[ -f "$FONT" ] || { echo "Ошибка: нет встроенного шрифта: $FONT" >&2; exit 1; }

mkdir -p "$ROOT/build" "$ROOT/Resources"

TMP_PNG="$ROOT/build/icon-1024.png"
swift "$ROOT/Scripts/make-icon.swift" "$FONT" "$TMP_PNG"

rm -rf "$ICONSET"
mkdir -p "$ICONSET"
for size in 16 32 64 128 256 512 1024; do
    sips -z "$size" "$size" "$TMP_PNG" --out "$ICONSET/icon_${size}x${size}.png" > /dev/null
done
cp "$ICONSET/icon_32x32.png" "$ICONSET/icon_16x16@2x.png"
cp "$ICONSET/icon_64x64.png" "$ICONSET/icon_32x32@2x.png"
cp "$ICONSET/icon_256x256.png" "$ICONSET/icon_128x128@2x.png"
cp "$ICONSET/icon_512x512.png" "$ICONSET/icon_256x256@2x.png"
cp "$ICONSET/icon_1024x1024.png" "$ICONSET/icon_512x512@2x.png"

iconutil -c icns "$ICONSET" -o "$OUTPUT"
rm -rf "$ICONSET" "$TMP_PNG"

echo "Готово: $OUTPUT"
