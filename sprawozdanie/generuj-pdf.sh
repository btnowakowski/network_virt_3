#!/bin/sh
# Buduje sprawozdanie.pdf z pliku sprawozdanie.md (wymaga: pandoc, weasyprint).
set -e
cd "$(dirname "$0")"
pandoc sprawozdanie.md -s --embed-resources -c styl.css -o .sprawozdanie.html
weasyprint .sprawozdanie.html sprawozdanie.pdf 2>/dev/null
rm -f .sprawozdanie.html
echo "Gotowe: $(pwd)/sprawozdanie.pdf"
