#!/usr/bin/env bash
# Нагрузка на «Магазин»: просмотры и заказы.   ./load.sh [URL] [секунд] [потоков]
URL=${1:-http://localhost:8000}; DUR=${2:-120}; PAR=${3:-3}; end=$(( SECONDS + DUR ))
echo "Нагрузка на $URL: $DUR с, потоков: $PAR"
worker() {
  while [ $SECONDS -lt $end ]; do
    for _ in 1 2 3 4 5; do curl -s -m 5 -o /dev/null "$URL/api/items"; sleep 0.1; done
    curl -s -m 5 -o /dev/null -H 'Content-Type: application/json' -d "{\"item_id\":$((RANDOM % 3 + 1)),\"qty\":1}" "$URL/api/orders"
  done
}
for _ in $(seq "$PAR"); do worker & done; wait; echo Готово
