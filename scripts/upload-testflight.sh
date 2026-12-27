#!/bin/bash
set -euo pipefail

if [[ $# != 1 || ! $1 =~ ^[1-9][0-9]*$ ]]; then
    echo "Usage: YUKIMIRU_TESTFLIGHT_TEAM_ID=TEAM_ID $0 BUILD_NUMBER" >&2
    exit 64
fi

build_number="$1"
team_id="${YUKIMIRU_TESTFLIGHT_TEAM_ID:-}"
if [[ ! $team_id =~ ^[A-Z0-9]{10}$ ]]; then
    echo "Set YUKIMIRU_TESTFLIGHT_TEAM_ID to a paid Apple Developer Program Team ID." >&2
    exit 64
fi

auth_args=(-allowProvisioningUpdates)
key_path="${APP_STORE_CONNECT_KEY_PATH:-}"
key_id="${APP_STORE_CONNECT_KEY_ID:-}"
issuer_id="${APP_STORE_CONNECT_ISSUER_ID:-}"
if [[ -n $key_path || -n $key_id || -n $issuer_id ]]; then
    if [[ ! -f $key_path || ! -r $key_path || -z $key_id || -z $issuer_id ]]; then
        echo "Set APP_STORE_CONNECT_KEY_PATH, APP_STORE_CONNECT_KEY_ID and APP_STORE_CONNECT_ISSUER_ID together." >&2
        exit 64
    fi
    auth_args+=(
        -authenticationKeyPath "$key_path"
        -authenticationKeyID "$key_id"
        -authenticationKeyIssuerID "$issuer_id"
    )
fi

repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
build_dir="$repo_dir/.build/testflight"
mkdir -p "$build_dir"
output_dir="$(mktemp -d "$build_dir/build-$build_number.XXXXXX")"
archive_path="$output_dir/Yukimiru.xcarchive"
export_options="$output_dir/ExportOptions.plist"

cat > "$export_options" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>destination</key>
    <string>upload</string>
    <key>manageAppVersionAndBuildNumber</key>
    <false/>
    <key>method</key>
    <string>app-store-connect</string>
    <key>signingStyle</key>
    <string>automatic</string>
    <key>teamID</key>
    <string>$team_id</string>
    <key>uploadSymbols</key>
    <true/>
</dict>
</plist>
PLIST

xcodebuild \
    -project "$repo_dir/Yukimiru.xcodeproj" \
    -scheme Yukimiru \
    -configuration Release \
    -destination 'generic/platform=iOS' \
    -derivedDataPath "$output_dir/DerivedData" \
    -archivePath "$archive_path" \
    "${auth_args[@]}" \
    "DEVELOPMENT_TEAM=$team_id" \
    "CURRENT_PROJECT_VERSION=$build_number" \
    archive

xcodebuild -exportArchive \
    -archivePath "$archive_path" \
    -exportOptionsPlist "$export_options" \
    -exportPath "$output_dir/upload" \
    "${auth_args[@]}"

echo "Archive: $archive_path"
