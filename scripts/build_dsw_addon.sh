#!/bin/sh
# Rebuilds src/dsw-addon/dist/reportPages.js from src/dsw-addon/reportPages.ts with DeepSee Web's
# own addon build (npm run build:addons = tsc --project ./src/addons), as DSW's Addons.md describes.
# Needs git and Node.js 20+. Usage: scripts/build_dsw_addon.sh [work folder]
set -e
DSW_REF=${DSW_REF:-dbe75664ff7201eb2e5b9d232bc26262fc670b00}   # DeepSee Web 4.0.33 sources
here=$(cd "$(dirname "$0")/.." && pwd)
work=${1:-$(mktemp -d)}
git clone -q https://github.com/intersystems-community/DeepSeeWeb.git "$work/dsw"
git -C "$work/dsw" checkout -q "$DSW_REF"
cp "$here/src/dsw-addon/reportPages.ts" "$work/dsw/src/addons/"
(cd "$work/dsw" && npm ci --ignore-scripts --no-audit --no-fund && npm run build:addons)
cp "$work/dsw/dist-addons/src/addons/reportPages.js" "$here/src/dsw-addon/dist/reportPages.js"
echo "built src/dsw-addon/dist/reportPages.js"
