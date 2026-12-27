#!/bin/bash
set -euo pipefail

if [[ $# != 1 || ! $1 =~ ^[1-9][0-9]*(\.[0-9]{1,2}){0,2}$ ]]; then
    echo "Usage: YUKIMIRU_TESTFLIGHT_TEAM_ID=TEAM_ID $0 BUILD_NUMBER" >&2
    exit 64
fi

build_number="$1"
team_id="${YUKIMIRU_TESTFLIGHT_TEAM_ID:-}"
marketing_version="${YUKIMIRU_TESTFLIGHT_MARKETING_VERSION:-}"
if [[ ! $team_id =~ ^[A-Z0-9]{10}$ ]]; then
    echo "Set YUKIMIRU_TESTFLIGHT_TEAM_ID to a paid Apple Developer Program Team ID." >&2
    exit 64
fi

version_args=()
if [[ -n $marketing_version ]]; then
    if [[ ! $marketing_version =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]; then
        echo "Set YUKIMIRU_TESTFLIGHT_MARKETING_VERSION to an X.Y.Z version." >&2
        exit 64
    fi
    version_args+=("MARKETING_VERSION=$marketing_version")
fi

signing_identity="${YUKIMIRU_TESTFLIGHT_SIGNING_IDENTITY:-}"
profile_id="${YUKIMIRU_TESTFLIGHT_PROFILE_UUID:-}"
if [[ -n $signing_identity || -n $profile_id ]]; then
    if [[ ! $signing_identity =~ ^[A-F0-9]{40}$ ||
          ! $profile_id =~ ^[[:xdigit:]]{8}(-[[:xdigit:]]{4}){3}-[[:xdigit:]]{12}$ ]]; then
        echo "Manual signing requires the Apple Distribution identity fingerprint and App Store profile UUID." >&2
        exit 64
    fi
    archive_signing=(
        CODE_SIGN_STYLE=Manual
        "CODE_SIGN_IDENTITY=$signing_identity"
        "PROVISIONING_PROFILE_SPECIFIER=$profile_id"
    )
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

if [[ -z $signing_identity ]]; then
    archive_signing=("${auth_args[@]}")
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

if [[ -n $signing_identity ]]; then
    plutil -replace signingStyle -string manual "$export_options"
    plutil -insert signingCertificate -string "$signing_identity" "$export_options"
    plutil -insert provisioningProfiles -json "{\"com.iy0306.yukimiru\":\"$profile_id\"}" "$export_options"
    plutil -insert testFlightInternalTestingOnly -bool YES "$export_options"
fi

xcodebuild \
    -project "$repo_dir/Yukimiru.xcodeproj" \
    -scheme Yukimiru \
    -configuration Release \
    -destination 'generic/platform=iOS' \
    -derivedDataPath "$output_dir/DerivedData" \
    -archivePath "$archive_path" \
    "${archive_signing[@]}" \
    ${version_args[@]+"${version_args[@]}"} \
    "DEVELOPMENT_TEAM=$team_id" \
    "CURRENT_PROJECT_VERSION=$build_number" \
    archive

if [[ -n $marketing_version ]]; then
    archived_version="$(/usr/libexec/PlistBuddy -c 'Print :ApplicationProperties:CFBundleShortVersionString' "$archive_path/Info.plist")"
    archived_build="$(/usr/libexec/PlistBuddy -c 'Print :ApplicationProperties:CFBundleVersion' "$archive_path/Info.plist")"
    if [[ $archived_version != "$marketing_version" || $archived_build != "$build_number" ]]; then
        echo "The Xcode archive did not contain the requested release version and build number." >&2
        exit 1
    fi
fi

if [[ ${YUKIMIRU_TESTFLIGHT_ARCHIVE_ONLY:-} == 1 ]]; then
    printf 'Archive: %s\n' "$archive_path"
    exit 0
fi

xcodebuild -exportArchive \
    -archivePath "$archive_path" \
    -exportOptionsPlist "$export_options" \
    -exportPath "$output_dir/upload" \
    "${auth_args[@]}"

echo "Archive: $archive_path"
