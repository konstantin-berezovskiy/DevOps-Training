#!/usr/bin/env bash
# Сборка сайта лабораторных и PDF.
#   pip install mkdocs-material ; нужен Google Chrome / Chromium для PDF
set -euo pipefail
cd "$(dirname "$0")"
export NO_MKDOCS_2_WARNING=1
python3 make-final-docs.py       # итоговая работа (Azure и Hyper-V) — из final.tpl.md
python3 make-hyperv-docs.py      # ЛР 1, 3, 4, 5 для локального стенда — из labN.md
mkdocs build -d site
CHROME=$(command -v google-chrome || command -v chromium || command -v chromium-browser)
mkdir -p pdf
for page in labs/lab{1..5} labs/lab{1..5}-hyperv labs/final labs/final-hyperv labs/final-quiz; do
  name=$(basename "$page")
  "$CHROME" --headless=new --no-sandbox --disable-gpu --no-pdf-header-footer \
    --print-to-pdf="pdf/${name}.pdf" "file://$PWD/site/${page}/index.html"
done
echo "Сайт: site/  PDF: pdf/   (публикация: mkdocs gh-deploy)"
