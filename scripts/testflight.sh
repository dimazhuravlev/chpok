#!/usr/bin/env bash
# Archives the app and uploads it to TestFlight without Xcode's UI or any
# certificate on the machine: signing happens on export, with the certificate
# Apple keeps for the team ("cloud signing"), authorized by an App Store
# Connect API key. Made for the TestFlight workflow on GitHub
# (.github/workflows/testflight.yml); on a Mac with Xcode set up,
# archive.sh and the Organizer do the same.
#
# The key comes from the environment: ASC_KEY_ID, ASC_ISSUER_ID and
# ASC_KEY_PATH (the .p8 file). With --archive-only none is needed, and
# nothing is signed or uploaded.
set -euo pipefail
cd "$(dirname "$0")/.."

TEAM_ID="$(grep -m1 'DEVELOPMENT_TEAM' project.yml | awk '{print $2}')"
ARCHIVE="build/Chpok.xcarchive"

if [[ "${1:-}" != "--archive-only" ]]; then
  : "${ASC_KEY_ID:?}" "${ASC_ISSUER_ID:?}" "${ASC_KEY_PATH:?}"
fi

mkdir -p build
rm -rf "$ARCHIVE" build/export

# Runs xcodebuild quietly: the whole log in $1, its end on screen.
run_xcodebuild() {
  local log="$1"
  shift
  if xcodebuild "$@" > "$log" 2>&1; then
    tail -n 5 "$log"
  else
    grep -E "error:" "$log" | sort -u || true
    tail -n 60 "$log"
    exit 1
  fi
}

xcodegen generate --quiet

# Unsigned on purpose: signing the archive too would make a new development
# certificate on every fresh machine, and a team can only have a few.
run_xcodebuild build/xcodebuild-archive.log archive \
  -project BubbleShooter.xcodeproj \
  -scheme BubbleShooter \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath "$ARCHIVE" \
  CODE_SIGNING_ALLOWED=NO

echo "ARCHIVE=$(pwd)/${ARCHIVE}"
if [[ "${1:-}" == "--archive-only" ]]; then exit 0; fi

cat > build/ExportOptions.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>upload</string>
  <key>signingStyle</key><string>automatic</string>
  <key>teamID</key><string>${TEAM_ID}</string>
  <key>manageAppVersionAndBuildNumber</key><false/>
  <key>uploadSymbols</key><true/>
</dict>
</plist>
PLIST

run_xcodebuild build/xcodebuild-export.log -exportArchive \
  -archivePath "$ARCHIVE" \
  -exportOptionsPlist build/ExportOptions.plist \
  -exportPath build/export \
  -allowProvisioningUpdates \
  -authenticationKeyPath "$ASC_KEY_PATH" \
  -authenticationKeyID "$ASC_KEY_ID" \
  -authenticationKeyIssuerID "$ASC_ISSUER_ID"

echo "Uploaded. App Store Connect takes a few minutes to process the build."
