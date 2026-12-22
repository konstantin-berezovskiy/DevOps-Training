#!/usr/bin/env bash
# ЛР 1, задание 5: репозиторий с 30 коммитами, в одном из которых сломан расчёт скидки.
# Найдите его командой git bisect (вручную и через git bisect run ./test.sh).
#   ./make-history.sh ~/advanced/bisect-demo
set -euo pipefail
DIR=${1:-$HOME/advanced/bisect-demo}
rm -rf "$DIR" && mkdir -p "$DIR" && cd "$DIR"
git init -q -b main
git config user.name "Коллега"; git config user.email "colleague@example.com"
cat > price.py <<'PY'
def discount(price, percent):
    """Цена со скидкой percent %, округлённая до рубля."""
    return round(price * (100 - percent) / 100)
PY
cat > test.sh <<'SH'
#!/bin/sh
# 0 — расчёт верный (good), 1 — ошибка (bad)
# -B: без __pycache__, иначе при быстром переключении коммитов Python берёт устаревший .pyc
python3 -B -c "from price import discount; assert discount(1000, 15) == 850, discount(1000, 15)"
SH
chmod +x test.sh
git add . && git commit -qm "feat: расчёт скидки"
git tag v1.0
BAD=$(( RANDOM % 20 + 6 ))
for i in $(seq 2 30); do
  echo "# изменение $i: $(date +%N)" >> CHANGELOG.md
  if [ "$i" -eq "$BAD" ]; then
    sed -i 's|(100 - percent)|(100 + percent)|' price.py   # ошибка: знак скидки
  fi
  git add . && git commit -qm "chore: изменение $i"
done
echo "Готово: $DIR, $(git rev-list --count HEAD) коммитов. Хороший — v1.0, плохой — HEAD."
