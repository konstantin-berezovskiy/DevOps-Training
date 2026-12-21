#!/usr/bin/env bash
# Нагрузка на «Каталог» для графиков и алертов ЛР 4.
#   ./load.sh [URL] [секунд] [параллельно]      по умолчанию http://localhost:8000 60 4
URL=${1:-http://localhost:8000}; DUR=${2:-60}; PAR=${3:-4}
end=$(( $(date +%s) + DUR ))
echo "Нагрузка на $URL: $DUR с, $PAR потока(ов). Ctrl+C — остановить"
worker() {
  while [ "$(date +%s)" -lt "$end" ]; do
    curl -s -o /dev/null "$URL/api/items"; curl -s -o /dev/null "$URL/api/items/$((RANDOM % 5 + 1))"
    curl -s -o /dev/null "$URL/"; sleep 0.1
  done
}
for _ in $(seq "$PAR"); do worker & done
wait; echo "Готово"
