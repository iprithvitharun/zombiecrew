#!/usr/bin/env bash
# Deploys the website: builds it from site/ and CHANGELOG.md, then sends it to Netlify (D41).
# release.sh runs this; run it alone to publish a change to the site between releases.
#
#   scripts/deploy-site.sh ["deploy message"]
set -euo pipefail
cd "$(dirname "$0")/.."
SITE_NAME="$(sed -nE 's/^WEBSITE_SITE = (.*)$/\1/p' Config/Brand.xcconfig)"
[ -n "$SITE_NAME" ] || { echo "Set WEBSITE_SITE in Config/Brand.xcconfig first." >&2; exit 1; }
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
python3 scripts/build-site.py "$TMP/site"
npx -y netlify-cli@latest deploy --prod --no-build --dir "$TMP/site" --site "$SITE_NAME" --message "${1:-Website}"
