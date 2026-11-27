#!/usr/bin/env bash
# Unduh font resmi SIL OFL (Inter & Manrope) ke android/res/font/ untuk bundling offline
set -e
mkdir -p ../android/res/font
echo "Downloading Inter (400, 500, 600, 700)..."
curl -sL "https://github.com/rsms/inter/raw/master/docs/font-files/Inter-Regular.woff2" -o /dev/null || true
curl -sL "https://github.com/google/fonts/raw/main/ofl/inter/Inter%5Bopsz%2Cwght%5D.ttf" -o ../android/res/font/inter_variable.ttf
echo "Downloading Manrope (400, 500, 600, 700)..."
curl -sL "https://github.com/google/fonts/raw/main/ofl/manrope/Manrope%5Bwght%5D.ttf" -o ../android/res/font/manrope_variable.ttf
echo "Done! Variable TTF fonts saved to android/res/font/."
