#!/usr/bin/env bash
# Release from this Mac:  scripts/release.sh 0.2.0
# The same steps as Token Receipt (D29): build, sign with the Developer ID, notarize and staple
# the app, then the DMG; zip the app for the updater; upload the DMG, the zip and latest.json to
# the updates site; deploy the website; commit VERSION, tag, push and make the GitHub release,
# with that version's notes from CHANGELOG.md.
# Uses the notary profile in the Keychain and the Netlify and GitHub logins, so no secrets leave
# this Mac.
#
#   scripts/release.sh 0.2.0 --dry-run   build, ad hoc sign, DMG, zip and latest.json in dist/;
#                                        no Apple, no uploads, no git. Checks the script.
#
# The names, the updates address and the Netlify sites come from Config/Brand.xcconfig.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:?Usage: scripts/release.sh 0.2.0 [--dry-run]}"
DRY="${2:-}"
setting() { sed -nE "s/^$1 = (.*)$/\1/p" Config/Brand.xcconfig | sed 's|/\$()/|//|'; }
APP_NAME="$(setting APP_NAME)"
TEAM="$(setting SIGNING_TEAM)"
UPDATES_URL="$(setting UPDATES_HOST)"
UPDATES_SITE="$(setting UPDATES_SITE)"
WEBSITE_SITE="$(setting WEBSITE_SITE)"
SIGN_IDENTITY="${SIGN_IDENTITY:-Developer ID Application: Prithvi Tharun ($TEAM)}"
NOTARY_PROFILE="${NOTARY_PROFILE:-token-receipt}"
NETLIFY=(npx -y netlify-cli@latest)
FILE="${APP_NAME// /}"            # "Zombie Crew" → ZombieCrew.dmg; "ZombieCrew" stays ZombieCrew
DIST="$PWD/dist"
APP="$DIST/$APP_NAME.app"
DMG="$DIST/$FILE.dmg"
ZIP="$DIST/$FILE.zip"

fail() { echo "$*" >&2; exit 1; }

# Check everything that can stop a release before changing anything.
[[ $VERSION =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "Give a version like 0.2.0."
# The website's changelog and the GitHub release both come from CHANGELOG.md (D41).
python3 scripts/build-site.py --notes "$VERSION" >/dev/null || exit 1
if [ -z "$DRY" ]; then
    [ "$(git branch --show-current)" = "main" ] || fail "Switch to main first."
    [ -z "$(git status --porcelain)" ] || fail "Commit your changes first."
    git fetch -q origin main
    [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || fail "Local main doesn't match GitHub."
    ! git rev-parse -q --verify "refs/tags/v$VERSION" >/dev/null || fail "v$VERSION already exists."
    [ -n "$UPDATES_URL" ] && [ -n "$UPDATES_SITE" ] \
        || fail "Fill in UPDATES_HOST and UPDATES_SITE in Config/Brand.xcconfig: without them this release could never update."
    if [ -f VERSION ]; then
        # The updater ignores anything that isn't newer.
        [ "$(printf '%s\n%s\n' "$(cat VERSION)" "$VERSION" | sort -V | tail -1)" = "$VERSION" ] \
            && [ "$(cat VERSION)" != "$VERSION" ] || fail "$VERSION isn't newer than $(cat VERSION)."
    fi
    xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1 || {
        echo "No working notary profile named '$NOTARY_PROFILE'. Create one with:" >&2
        echo "  xcrun notarytool store-credentials $NOTARY_PROFILE --apple-id YOUR_APPLE_ID --team-id $TEAM" >&2
        echo "Or name an existing profile: NOTARY_PROFILE=name scripts/release.sh $VERSION" >&2
        exit 1
    }
fi

# `notarytool --wait` exits 0 even when Apple rejects the file, so read the status.
notarize() {
    local result id status
    result="$(xcrun notarytool submit "$1" --keychain-profile "$NOTARY_PROFILE" --wait --output-format json)"
    id="$(jq -r .id <<<"$result")"
    status="$(jq -r .status <<<"$result")"
    echo "Notarization of $(basename "$1"): $status ($id)"
    if [ "$status" != "Accepted" ]; then
        xcrun notarytool log "$id" --keychain-profile "$NOTARY_PROFILE"
        exit 1
    fi
}

# Apple's timestamp server sometimes fails a request ("A timestamp was expected but was not
# found"), and a retry a few seconds later usually works.
sign() {
    local attempt
    for attempt in 1 2 3; do
        codesign --force --timestamp --sign "$SIGN_IDENTITY" "$@" && return 0
        echo "Signing failed (attempt $attempt of 3), retrying..." >&2
        sleep 5
    done
    return 1
}

echo "== Build $APP_NAME $VERSION"
rm -rf "$DIST" && mkdir -p "$DIST"
xcodegen -q
# No stale app from an earlier build can stand in for this one.
rm -rf "build/Build/Products/Release/$APP_NAME.app"
# Build numbers are cosmetic here (the updater compares versions); the UTC minute only goes up.
xcodebuild build -project ZombieCrew.xcodeproj -scheme ZombieCrew -configuration Release \
    -derivedDataPath build -destination 'generic/platform=macOS' \
    -skipPackagePluginValidation -skipMacroValidation -packageAuthorizationProvider netrc \
    MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$(date -u +%Y%m%d%H%M)" \
    CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= > "$DIST/build.log" 2>&1 \
    || { grep -E "error:" "$DIST/build.log" | head -20 >&2; fail "The build failed; see $DIST/build.log."; }
[ "$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" \
    "build/Build/Products/Release/$APP_NAME.app/Contents/Info.plist")" = "$VERSION" ] || fail "The built app isn't $VERSION."
ditto "build/Build/Products/Release/$APP_NAME.app" "$APP"

if [ -n "$DRY" ]; then
    codesign --force --sign - --entitlements App/ZombieCrew.entitlements "$APP"
else
    echo "== Sign and notarize the app"
    # No embedded frameworks: the packages link in statically, so the app is the only code to sign.
    # Signing again replaces the entitlements, so they go in again: without them the microphone is blocked.
    sign --options runtime --entitlements App/ZombieCrew.entitlements "$APP"
    codesign --verify --strict --deep --verbose=2 "$APP"
    ditto -c -k --keepParent "$APP" "$DIST/notarize-upload.zip"
    notarize "$DIST/notarize-upload.zip"
    rm "$DIST/notarize-upload.zip"
    xcrun stapler staple "$APP"
    spctl --assess --type execute --verbose "$APP"
fi

echo "== DMG"
STAGE="$(mktemp -d)"
# The built copies share the installed app's bundle id, and macOS can open one of them in its
# place: on 16 Dec System Settings reopened the build product after a permission was granted, and
# two copies ran every session twice. Once the DMG and zip are made nothing needs them, so on the
# way out macOS forgets them and they go.
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
forget_built_apps() {
    local copy
    for copy in "build/Build/Products/Release/$APP_NAME.app" "$APP"; do
        [ -d "$copy" ] || continue
        "$LSREGISTER" -u "$copy" 2>/dev/null || true
        rm -rf "$copy"
    done
}
trap 'rm -rf "$STAGE"; forget_built_apps' EXIT
mkdir -p "$STAGE/dmg"
ditto "$APP" "$STAGE/dmg/$APP_NAME.app"
ln -s /Applications "$STAGE/dmg/Applications"
hdiutil create -volname "$APP_NAME" -srcfolder "$STAGE/dmg" -ov -format UDZO -quiet "$DMG"
if [ -z "$DRY" ]; then
    sign "$DMG"
    notarize "$DMG"
    xcrun stapler staple "$DMG"
    spctl --assess --type open --context context:primary-signature --verbose "$DMG"
fi

# The updater downloads this zip; the app inside carries the stapled ticket.
ditto -c -k --keepParent "$APP" "$ZIP"
mkdir -p "$STAGE/updates"
cp "$DMG" "$ZIP" "$STAGE/updates/"
jq -n --arg version "$VERSION" --arg url "${UPDATES_URL:-https://example.invalid}/$FILE.zip" \
    '{version: $version, url: $url}' > "$STAGE/updates/latest.json"
cat > "$STAGE/updates/index.html" <<HTML
<!doctype html>
<html><head><title>$APP_NAME updates</title></head>
<body><pre>$APP_NAME update endpoint.</pre></body>
</html>
HTML

if [ -n "$DRY" ]; then
    cp "$STAGE/updates/latest.json" "$DIST/"
    echo "Dry run ready: $DMG, $ZIP and $DIST/latest.json (not signed by Apple, nothing uploaded)"
    exit 0
fi

echo "== Publish"
"${NETLIFY[@]}" deploy --prod --no-build --dir "$STAGE/updates" --site "$UPDATES_SITE" --message "Release v$VERSION"
if [ -n "$WEBSITE_SITE" ]; then
    scripts/deploy-site.sh "Release v$VERSION"
fi
curl -fsS "$UPDATES_URL/latest.json" | grep -q "\"$VERSION\"" || fail "The updates site doesn't show $VERSION yet; check Netlify."

echo "$VERSION" > VERSION
git add VERSION
git commit -q -m "Release v$VERSION"
git tag "v$VERSION"
git push -q origin main "v$VERSION"
GH_TOKEN="${GH_TOKEN:-$(gh auth token -u iprithvitharun)}" \
    gh release create "v$VERSION" "$DMG" "$ZIP" --title "$APP_NAME v$VERSION" \
    --notes "$(python3 scripts/build-site.py --notes "$VERSION")"
echo "Released v$VERSION"
