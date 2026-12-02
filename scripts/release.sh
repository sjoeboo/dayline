#!/bin/sh
# Archives Dayline for App Store Connect and, with --upload, sends it to TestFlight.
#
#   scripts/release.sh [ios|mac|all] [--upload]
#
# - Build number: the commit count on HEAD (it only grows on main), so every upload from a new commit is accepted.
#   Override with BUILD_NUMBER=… when re-uploading the same commit. The version (MARKETING_VERSION) is in project.yml.
# - Signing: automatic, with the team and identifiers in Config/Local.xcconfig. It needs either the Apple account
#   signed in to Xcode (Settings → Accounts) or an App Store Connect API key in ASC_KEY_PATH (the .p8 file),
#   ASC_KEY_ID and ASC_ISSUER_ID. Exporting for App Store Connect switches CloudKit and push to Production.
# - Output: build/release/<platform>/ (git-ignored): the .xcarchive, and the exported .ipa/.pkg without --upload.
#
# Before the first upload: create the app in App Store Connect and deploy the CloudKit schema to Production
# (docs/RELEASING.md).
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

platform=${1:-all}
upload=no
for arg in "$@"; do
  [ "$arg" = "--upload" ] && upload=yes
done
case "$platform" in ios | mac | all) ;; --upload) platform=all ;; *)
  echo "usage: scripts/release.sh [ios|mac|all] [--upload]" >&2
  exit 64
  ;;
esac

if [ -n "$(git status --porcelain)" ]; then
  echo "The working tree has changes. Commit or stash them first, so the build matches a commit." >&2
  exit 1
fi
if [ ! -f Config/Local.xcconfig ]; then
  echo "Config/Local.xcconfig is missing (it holds your team and identifiers). See Config/Local.xcconfig.example." >&2
  exit 1
fi

# An App Store Connect API key, if given, signs and uploads without an Xcode account.
set --
if [ -n "${ASC_KEY_PATH:-}" ]; then
  : "${ASC_KEY_ID:?ASC_KEY_ID is required with ASC_KEY_PATH}" "${ASC_ISSUER_ID:?ASC_ISSUER_ID is required with ASC_KEY_PATH}"
  [ -f "$ASC_KEY_PATH" ] || { echo "ASC_KEY_PATH doesn't point at a file: $ASC_KEY_PATH" >&2; exit 1; }
  set -- -authenticationKeyPath "$ASC_KEY_PATH" -authenticationKeyID "$ASC_KEY_ID" \
    -authenticationKeyIssuerID "$ASC_ISSUER_ID"
fi

build_number=${BUILD_NUMBER:-$(git rev-list --count HEAD)}
version=$(sed -n 's/^ *MARKETING_VERSION: *"\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' project.yml | head -1)
destination=export
[ "$upload" = yes ] && destination=upload
echo "Dayline $version ($build_number), commit $(git rev-parse --short HEAD), $platform, destination: $destination"

xcodegen generate --quiet

workdir=$(mktemp -d -t dayline-release)
trap 'rm -rf "$workdir"' EXIT
options="$workdir/ExportOptions.plist"
cat >"$options" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>$destination</string>
  <key>signingStyle</key><string>automatic</string>
  <key>manageAppVersionAndBuildNumber</key><false/>
  <key>uploadSymbols</key><true/>
</dict>
</plist>
PLIST

# release <name> <destination> [authentication args…]: inside a function "$@" is the function's own arguments, so the
# API-key arguments are passed in after the first two.
release() {
  name=$1
  sdk_destination=$2
  shift 2
  out="build/release/$name"
  rm -rf "$out"
  mkdir -p "$out"
  echo "→ Archiving for ${name}…"
  xcodebuild archive \
    -scheme Dayline \
    -configuration Release \
    -destination "$sdk_destination" \
    -archivePath "$out/Dayline.xcarchive" \
    -allowProvisioningUpdates "$@" \
    CURRENT_PROJECT_VERSION="$build_number" \
    -quiet
  echo "→ Exporting for ${name} (${destination})…"
  xcodebuild -exportArchive \
    -archivePath "$out/Dayline.xcarchive" \
    -exportOptionsPlist "$options" \
    -exportPath "$out" \
    -allowProvisioningUpdates "$@" \
    -quiet
  echo "✓ ${name} done: ${out}"
}

# `if`, not `[ … ] && release`: a failure inside an &&-list doesn't stop a `set -e` script.
if [ "$platform" = ios ] || [ "$platform" = all ]; then release ios 'generic/platform=iOS' "$@"; fi
if [ "$platform" = mac ] || [ "$platform" = all ]; then release mac 'generic/platform=macOS' "$@"; fi

if [ "$upload" = yes ]; then
  echo "Uploaded. App Store Connect processes the build in 10–30 minutes, then it appears in TestFlight."
fi
