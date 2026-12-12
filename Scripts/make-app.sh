#!/usr/bin/env bash
#
# Собирает приложение Bubwords.app — дважды кликабельный бандл для macOS.
#
# Использование:
#   Scripts/make-app.sh              # собрать пакет и положить его в build/Bubwords.app
#   Scripts/make-app.sh --no-build   # не пересобирать (взять уже готовые продукты)
#   Scripts/make-app.sh --open       # после сборки запустить приложение
#   Scripts/make-app.sh --codesign   # подписать бандл ad-hoc (для локальных запусков)
#
# Что делает скрипт:
#   1. `swift build -c release` — релизная сборка пакета.
#   2. Собирает build/Bubwords.app:
#        Contents/MacOS/Bubwords            — исполняемый файл цели BubwordsApp;
#        Contents/Info.plist                — метаданные и типы документов;
#        Contents/Resources/Bubwords_BubwordsCore.bundle — библиотека орнаментов.
#   3. Проверяет, что исполняемый файл на месте и что Info.plist разбирается.
#
# Скрипт идемпотентен: каждая сборка начинается с удаления build/Bubwords.app,
# поэтому повторный запуск даёт тот же результат и не оставляет мусора.
#
# Особенность: SwiftPM собирает цель BubwordsApp «голым» Mach-O-файлом, который
# macOS не считает приложением. Именно поэтому нужен бандл: `Bundle.module`
# (доступ к библиотеке орнаментов) ищет ресурсы рядом с главным бандлом, а
# `open` запускает только то, что лежит в Contents/MacOS.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="$ROOT/build"
APP="$BUILD_DIR/Bubwords.app"
CONTENTS="$APP/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RESOURCES_DIR="$CONTENTS/Resources"
ICON_SOURCE="$ROOT/Resources/AppIcon.icns"
ICON_NAME="AppIcon"
INFO_PLIST="$CONTENTS/Info.plist"

BUNDLE_ID="ru.bubwords.app"
BUNDLE_NAME="Bubwords"
BUNDLE_VERSION="1.0"
BUNDLE_BUILD="1"
EXECUTABLE_NAME="Bubwords"

DO_BUILD=1
DO_OPEN=0
DO_CODESIGN=0

for argument in "$@"; do
    case "$argument" in
        --no-build) DO_BUILD=0 ;;
        --open) DO_OPEN=1 ;;
        --codesign) DO_CODESIGN=1 ;;
        -h|--help)
            sed -n '2,25p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        *)
            echo "Ошибка: неизвестный аргумент «$argument»." >&2
            echo "Допустимо: --no-build, --open, --codesign, --help." >&2
            exit 2
            ;;
    esac
done

say() {
    printf '%s\n' "$*"
}

fail() {
    printf 'Ошибка: %s\n' "$*" >&2
    exit 1
}

# Сборка пакета.
if [ "$DO_BUILD" -eq 1 ]; then
    say "Сборка пакета (release)…"
    ( cd "$ROOT" && swift build -c release )
else
    say "Сборка пропущена (--no-build), берём готовые продукты."
fi

# Каталог с продуктами сборки: SwiftPM сам знает, где он их положил.
PRODUCTS_DIR="$( cd "$ROOT" && swift build -c release --show-bin-path )"
[ -d "$PRODUCTS_DIR" ] || fail "не найден каталог продуктов сборки: $PRODUCTS_DIR"

EXECUTABLE_SOURCE="$PRODUCTS_DIR/BubwordsApp"
[ -f "$EXECUTABLE_SOURCE" ] || fail "не найден исполняемый файл $EXECUTABLE_SOURCE (сначала соберите пакет)"

# Бандл ресурсов цели BubwordsCore. Имя у SwiftPM составное:
# <имя пакета>_<имя цели>.bundle — искать надо по шаблону, а не по точному имени.
RESOURCE_BUNDLE_NAME=""
for candidate in "$PRODUCTS_DIR"/*_BubwordsCore.bundle; do
    if [ -d "$candidate" ]; then
        RESOURCE_BUNDLE_NAME="$(basename "$candidate")"
        RESOURCE_BUNDLE_SOURCE="$candidate"
        break
    fi
done
[ -n "$RESOURCE_BUNDLE_NAME" ] || fail "не найден бандл ресурсов BubwordsCore в $PRODUCTS_DIR"

# Чистая сборка бандла: удаляем прошлый результат целиком.
say "Сборка $APP…"
rm -rf "$APP"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

# Исполняемый файл: SwiftPM называет его BubwordsApp, в бандле он должен
# называться так же, как CFBundleExecutable в Info.plist.
cp "$EXECUTABLE_SOURCE" "$MACOS_DIR/$EXECUTABLE_NAME"
chmod +x "$MACOS_DIR/$EXECUTABLE_NAME"

# Бандл ресурсов: `Bundle.module` ищет его рядом с главным бандлом —
# то есть в Contents/Resources.
cp -R "$RESOURCE_BUNDLE_SOURCE" "$RESOURCES_DIR/$RESOURCE_BUNDLE_NAME"

# Иконка приложения.
cp "$ICON_SOURCE" "$RESOURCES_DIR/$ICON_NAME"

# Info.plist.
say "Запись $INFO_PLIST…"
cat > "$INFO_PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>ru</string>
    <key>CFBundleExecutable</key>
    <string>$EXECUTABLE_NAME</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>$BUNDLE_NAME</string>
    <key>CFBundleDisplayName</key>
    <string>$BUNDLE_NAME</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$BUNDLE_VERSION</string>
    <key>CFBundleVersion</key>
    <string>$BUNDLE_BUILD</string>
    <key>CFBundleIconFile</key>
    <string>$ICON_NAME</string>
    <key>LSMinimumSystemVersion</key>
    <string>15.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.graphics-design</string>

    <!-- Тип файла проекта Bubwords: приложение объявляет его как собственный. -->
    <key>UTExportedTypeDeclarations</key>
    <array>
        <dict>
            <key>UTTypeIdentifier</key>
            <string>com.bubwords.project</string>
            <key>UTTypeDescription</key>
            <string>Проект Bubwords</string>
            <key>UTTypeConformsTo</key>
            <array>
                <string>public.json</string>
            </array>
            <key>UTTypeTagSpecification</key>
            <dict>
                <key>public.filename-extension</key>
                <array>
                    <string>bubwords</string>
                </array>
                <key>public.mime-type</key>
                <array>
                    <string>application/json</string>
                </array>
            </dict>
        </dict>
    </array>

    <!-- 3MF: тип зарегистрирован Bambu Studio, но объявляем и у себя,
         чтобы связь работала и без установленного Bambu Studio. -->
    <key>UTImportedTypeDeclarations</key>
    <array>
        <dict>
            <key>UTTypeIdentifier</key>
            <string>com.bambulab.3mf</string>
            <key>UTTypeDescription</key>
            <string>Модель 3MF</string>
            <key>UTTypeConformsTo</key>
            <array>
                <string>public.data</string>
            </array>
            <key>UTTypeTagSpecification</key>
            <dict>
                <key>public.filename-extension</key>
                <array>
                    <string>3mf</string>
                </array>
            </dict>
        </dict>
    </array>

    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key>
            <string>Проект Bubwords</string>
            <key>CFBundleTypeRole</key>
            <string>Editor</string>
            <key>LSHandlerRank</key>
            <string>Owner</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>com.bubwords.project</string>
            </array>
        </dict>
        <dict>
            <key>CFBundleTypeName</key>
            <string>Модель STL</string>
            <key>CFBundleTypeRole</key>
            <string>Editor</string>
            <key>LSHandlerRank</key>
            <string>Alternate</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>public.standard-tesselated-geometry-format</string>
            </array>
        </dict>
        <dict>
            <key>CFBundleTypeName</key>
            <string>Модель 3MF</string>
            <key>CFBundleTypeRole</key>
            <string>Editor</string>
            <key>LSHandlerRank</key>
            <string>Alternate</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>com.bambulab.3mf</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
PLIST

# Проверки: plist должен разбираться, исполняемый файл — быть на месте.
plutil -lint "$INFO_PLIST" > /dev/null || fail "Info.plist не разбирается (plutil -lint не прошёл)"
[ -x "$MACOS_DIR/$EXECUTABLE_NAME" ] || fail "исполняемый файл не исполняемый: $MACOS_DIR/$EXECUTABLE_NAME"
[ -d "$RESOURCES_DIR/$RESOURCE_BUNDLE_NAME" ] || fail "нет бандла ресурсов: $RESOURCES_DIR/$RESOURCE_BUNDLE_NAME"
[ -f "$RESOURCES_DIR/$ICON_NAME" ] || fail "нет иконки приложения: $RESOURCES_DIR/$ICON_NAME"

# Локальная подпись ad-hoc — по желанию. Без неё бандл тоже запускается
# (исполняемый файл уже подписан линкером), но подпись делает бандл
# устойчивее к проверкам LaunchServices.
if [ "$DO_CODESIGN" -eq 1 ]; then
    say "Подпись бандла ad-hoc…"
    codesign --force --sign - --timestamp=none "$APP" > /dev/null 2>&1 \
        || say "Предупреждение: ad-hoc подпись не удалась, бандл останется без неё."
fi

say "Готово: $APP"
say "Запуск: open \"$APP\""

if [ "$DO_OPEN" -eq 1 ]; then
    say "Запуск приложения…"
    open "$APP"
fi
