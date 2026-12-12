#!/usr/bin/env bash
#
# Скачивает встроенную библиотеку орнаментов (Twemoji) и пересобирает index.json.
#
# Использование:
#   Scripts/fetch-ornaments.sh            # скачать недостающие файлы, пересобрать index.json
#   Scripts/fetch-ornaments.sh --force    # перекачать всё заново
#
# Скрипт идемпотентен: уже скачанные файлы не трогаются (если не задан --force),
# а index.json и LICENSE-twemoji.txt пересобираются каждый раз из таблицы ниже,
# поэтому индекс и содержимое ресурсов не могут разойтись.
#
# Сеть нужна только здесь, на этапе сборки ресурсов. В рантайме приложения
# библиотека орнаментов лежит в ресурсах пакета и сеть не используется.
#
# Источник: https://github.com/jdecked/twemoji
# Лицензия графики: Creative Commons Attribution 4.0 (CC BY 4.0),
# см. Sources/BubwordsCore/Resources/Ornaments/LICENSE-twemoji.txt.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET_DIR="$ROOT/Sources/BubwordsCore/Resources/Ornaments"
BASE_URL="https://raw.githubusercontent.com/jdecked/twemoji/main/assets/svg"
LICENSE_URL="https://raw.githubusercontent.com/jdecked/twemoji/main/LICENSE-GRAPHICS"

FORCE=0
if [ "${1:-}" = "--force" ]; then
  FORCE=1
fi

mkdir -p "$TARGET_DIR"

# Таблица орнаментов: code | category | id | русское имя | файл
# Порядок и набор разделов — источник истины для index.json.
read -r -d '' MANIFEST <<'EOF' || true
1f422|animals|turtle|Черепаха|turtle.svg
1f431|animals|cat|Кошка|cat.svg
1f436|animals|dog|Собака|dog.svg
1f42d|animals|mouse|Мышь|mouse.svg
1f419|animals|octopus|Осьминог|octopus.svg
1f41f|animals|fish|Рыба|fish.svg
1f427|animals|penguin|Пингвин|penguin.svg
1f43b|animals|bear|Медведь|bear.svg
1f98a|animals|fox|Лис|fox.svg
1f33f|plants|herb|Трава|herb.svg
1f337|plants|tulip|Тюльпан|tulip.svg
1f338|plants|sakura|Цветение сакуры|sakura.svg
1f339|plants|rose|Роза|rose.svg
1f33b|plants|sunflower|Подсолнух|sunflower.svg
1f332|plants|evergreen|Ель|evergreen.svg
1f334|plants|palm|Пальма|palm.svg
1f335|plants|cactus|Кактус|cactus.svg
1f340|plants|clover|Четырёхлистник|clover.svg
1f680|space|rocket|Ракета|rocket.svg
1f30c|space|milkyway|Млечный путь|milkyway.svg
2b50|space|star|Звезда|star.svg
1f303|space|nightstars|Ночное небо со звёздами|nightstars.svg
1f30e|space|globe|Глобус|globe.svg
1f5fa|space|worldmap|Карта мира|worldmap.svg
1f6f8|space|saucer|Летающая тарелка|saucer.svg
1f319|space|crescent|Полумесяц|crescent.svg
1f311|space|newmoon|Новолуние|newmoon.svg
1f697|transport|car|Автомобиль|car.svg
1f68c|transport|bus|Автобус|bus.svg
1f686|transport|train|Поезд|train.svg
1f6b2|transport|bicycle|Велосипед|bicycle.svg
1f681|transport|helicopter|Вертолёт|helicopter.svg
1f6a2|transport|ship|Корабль|ship.svg
2708|transport|airplane|Самолёт|airplane.svg
1f695|transport|taxi|Такси|taxi.svg
1f6f4|transport|scooter|Самокат|scooter.svg
1f34e|food|apple|Яблоко|apple.svg
1f347|food|grapes|Виноград|grapes.svg
1f353|food|strawberry|Клубника|strawberry.svg
1f34c|food|banana|Банан|banana.svg
1f355|food|pizza|Пицца|pizza.svg
1f370|food|shortcake|Тортик|shortcake.svg
1f36a|food|cookie|Печенье|cookie.svg
1f32d|food|hotdog|Хот-дог|hotdog.svg
1f35e|food|bread|Хлеб|bread.svg
26bd|sport|soccer|Футбол|soccer.svg
1f3c0|sport|basketball|Баскетбол|basketball.svg
1f3be|sport|tennis|Теннис|tennis.svg
1f3c8|sport|football|Американский футбол|football.svg
1f3c6|sport|trophy|Кубок|trophy.svg
1f3b3|sport|bowling|Боулинг|bowling.svg
1f3af|sport|bullseye|Мишень|bullseye.svg
26f3|sport|golf|Гольф|golf.svg
1f3c1|sport|finish|Флаг финиша|finish.svg
2764|symbols|heart|Сердце|heart.svg
1f525|symbols|fire|Огонь|fire.svg
2728|symbols|sparkles|Искры|sparkles.svg
1f4af|symbols|hundred|Сто|hundred.svg
1f451|symbols|ring|Кольцо|ring.svg
1f48e|symbols|gem|Алмаз|gem.svg
1f4a1|symbols|bulb|Лампочка|bulb.svg
1f3b2|symbols|dice|Игральный кубик|dice.svg
1f6e0|symbols|wrench|Гаечный ключ|wrench.svg
EOF

# Скачиваем SVG.
echo "Скачивание орнаментов в $TARGET_DIR"
COUNT=0
while IFS='|' read -r code category id name file; do
  [ -n "$code" ] || continue
  target="$TARGET_DIR/$file"
  if [ "$FORCE" -eq 0 ] && [ -s "$target" ]; then
    COUNT=$((COUNT + 1))
    continue
  fi
  curl --fail --silent --show-error --location --retry 3 \
    --output "$target.part" "$BASE_URL/$code.svg"
  if ! head -c 200 "$target.part" | grep -q "<svg"; then
    rm -f "$target.part"
    echo "Ошибка: $file не похож на SVG" >&2
    exit 1
  fi
  mv "$target.part" "$target"
  COUNT=$((COUNT + 1))
done <<< "$MANIFEST"
echo "Готово файлов: $COUNT"

# Пересобираем index.json из той же таблицы.
{
  echo "["
  first=1
  while IFS='|' read -r code category id name file; do
    [ -n "$code" ] || continue
    if [ "$first" -eq 1 ]; then first=0; else echo ","; fi
    printf '  { "id": "%s", "name": "%s", "category": "%s", "file": "%s" }' "$id" "$name" "$category" "$file"
  done <<< "$MANIFEST"
  echo ""
  echo "]"
} > "$TARGET_DIR/index.json"

# Лицензия: атрибуция + текст CC BY 4.0.
LICENSE_PART="$TARGET_DIR/LICENSE-twemoji.txt.part"
{
  echo "Twemoji — набор орнаментов встроенной библиотеки Bubwords."
  echo ""
  echo "Attribution: Twemoji, by Twitter, Inc. and other contributors"
  echo "Источник: https://github.com/jdecked/twemoji"
  echo ""
  echo "Графика (SVG-файлы орнаментов) распространяется по лицензии"
  echo "Creative Commons Attribution 4.0 International (CC BY 4.0):"
  echo "https://creativecommons.org/licenses/by/4.0/"
  echo ""
  echo "Текст лицензии Creative Commons Attribution 4.0 International:"
  echo ""
  if curl --fail --silent --show-error --location --retry 3 "$LICENSE_URL" -o "$LICENSE_PART"; then
    cat "$LICENSE_PART"
  else
    echo "(текст лицензии не удалось загрузить; см. https://creativecommons.org/licenses/by/4.0/legalcode)"
  fi
} > "$TARGET_DIR/LICENSE-twemoji.txt"
rm -f "$LICENSE_PART"

echo "Обновлены index.json и LICENSE-twemoji.txt"
