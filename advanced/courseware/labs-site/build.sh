#!/usr/bin/env bash
# Сборка сайта лабораторных и PDF.
#   pip install mkdocs-material ; нужен Google Chrome / Chromium для PDF
set -euo pipefail
cd "$(dirname "$0")"
export NO_MKDOCS_2_WARNING=1
mkdocs build -d site
CHROME=$(command -v google-chrome || command -v chromium || command -v chromium-browser)
mkdir -p pdf
for page in labs/lab1 labs/lab2 labs/lab2-hyperv labs/lab3 labs/lab4 labs/lab5; do
  name=$(basename "$page")
  "$CHROME" --headless=new --no-sandbox --disable-gpu --no-pdf-header-footer \
    --print-to-pdf="pdf/${name}.pdf" "file://$PWD/site/${page}/index.html"
done
echo "Сайт: site/  PDF: pdf/   (публикация: mkdocs gh-deploy)"
