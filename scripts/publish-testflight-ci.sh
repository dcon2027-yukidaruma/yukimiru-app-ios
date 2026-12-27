#!/bin/bash
set -euo pipefail

mode=publish
case "$#:${1:-}" in
    1:--validate-signing) mode=validate ;;
    3:--archive-only) mode=archive; shift ;;
    2:*) ;;
    *)
        echo "Usage: $0 --validate-signing | [--archive-only] MARKETING_VERSION BUILD_NUMBER" >&2
        exit 64
        ;;
esac

: "${YUKIMIRU_TESTFLIGHT_TEAM_ID:?Set the Apple Developer Team ID}"
: "${IOS_DISTRIBUTION_P12:?Set the base64-encoded Apple Distribution PKCS#12}"
: "${IOS_DISTRIBUTION_P12_PASSWORD:?Set the PKCS#12 export password}"
: "${IOS_APP_STORE_PROFILE:?Set the base64-encoded App Store provisioning profile}"
if [[ ! $YUKIMIRU_TESTFLIGHT_TEAM_ID =~ ^[A-Z0-9]{10}$ ]]; then
    echo "YUKIMIRU_TESTFLIGHT_TEAM_ID must be a ten-character Apple Developer Team ID." >&2
    exit 64
fi
if [[ $mode == publish ]]; then
    : "${APP_STORE_CONNECT_API_KEY:?Set the App Store Connect .p8 secret}"
    : "${APP_STORE_CONNECT_KEY_ID:?Set the App Store Connect key ID}"
    : "${APP_STORE_CONNECT_ISSUER_ID:?Set the App Store Connect issuer ID}"
    : "${YUKIMIRU_TESTFLIGHT_GROUP_ID:?Set the TestFlight internal group UUID}"
fi

umask 077
private_dir="$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/yukimiru-testflight.XXXXXXXX")"
certificate="$private_dir/distribution.p12"
profile="$private_dir/distribution.mobileprovision"
keychain="$private_dir/signing.keychain-db"
keychain_created=false
search_list_modified=false
installed_profile=''
original_keychains=()
while IFS= read -r entry; do
    entry="${entry#*\"}"
    entry="${entry%\"}"
    if [[ -n $entry ]]; then
        original_keychains+=("$entry")
    fi
done < <(security list-keychains -d user)

cleanup() {
    if [[ -n $installed_profile ]]; then
        rm -f -- "$installed_profile"
    fi
    if [[ $keychain_created == true ]]; then
        security delete-keychain "$keychain" >/dev/null 2>&1 || true
    fi
    if [[ $search_list_modified == true ]]; then
        security list-keychains -d user -s ${original_keychains[@]+"${original_keychains[@]}"} || true
    fi
    rm -rf -- "$private_dir"
}
trap cleanup EXIT

printf '%s' "$IOS_DISTRIBUTION_P12" | /usr/bin/base64 -D > "$certificate"
printf '%s' "$IOS_APP_STORE_PROFILE" | /usr/bin/base64 -D > "$profile"
unset IOS_DISTRIBUTION_P12 IOS_APP_STORE_PROFILE

keychain_password="$(openssl rand -hex 24)"
security create-keychain -p "$keychain_password" "$keychain"
keychain_created=true
security set-keychain-settings -lut 3600 "$keychain"
security unlock-keychain -p "$keychain_password" "$keychain"
security import "$certificate" -P "$IOS_DISTRIBUTION_P12_PASSWORD" -f pkcs12 \
    -T /usr/bin/codesign -T /usr/bin/security -k "$keychain"
unset IOS_DISTRIBUTION_P12_PASSWORD
security set-key-partition-list -S apple-tool:,apple: -s -k "$keychain_password" "$keychain" >/dev/null
unset keychain_password

decoded_profile="$private_dir/profile.plist"
security cms -D -i "$profile" -o "$decoded_profile"
identity_records="$(security find-identity -v -p codesigning "$keychain")"
identities="$(awk '/Apple Distribution:/ {print $2}' <<< "$identity_records")"
profile_metadata="$(python3 - "$decoded_profile" "$YUKIMIRU_TESTFLIGHT_TEAM_ID" "$identities" <<'PY'
from datetime import datetime, timezone
from hashlib import sha1
from pathlib import Path
import plistlib
import re
import sys

profile_path, team, identities = sys.argv[1:]
profile = plistlib.loads(Path(profile_path).read_bytes())
entitlements = profile.get("Entitlements", {})
profile_id = profile.get("UUID", "")
expires = profile.get("ExpirationDate")
if (
    profile.get("TeamIdentifier") != [team]
    or entitlements.get("application-identifier") != f"{team}.com.iy0306.yukimiru"
    or entitlements.get("get-task-allow") is not False
    or "iOS" not in profile.get("Platform", [])
    or "ProvisionedDevices" in profile
    or profile.get("ProvisionsAllDevices")
    or not isinstance(expires, datetime)
    or expires.replace(tzinfo=timezone.utc) <= datetime.now(timezone.utc)
    or not re.fullmatch(r"[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}", profile_id)
):
    raise SystemExit("Provide an unexpired App Store profile for com.iy0306.yukimiru and the configured Team ID")

certificates = {sha1(certificate).hexdigest().upper() for certificate in profile.get("DeveloperCertificates", [])}
matching = certificates.intersection(identities.split())
if len(matching) != 1:
    raise SystemExit("The App Store profile must match one valid Apple Distribution identity from the PKCS#12")

print(profile_id, next(iter(matching)))
PY
)"
read -r YUKIMIRU_TESTFLIGHT_PROFILE_UUID YUKIMIRU_TESTFLIGHT_SIGNING_IDENTITY <<< "$profile_metadata"

if [[ $mode == validate ]]; then
    printf 'Apple Distribution identity and App Store profile match com.iy0306.yukimiru and Team ID %s.\n' "$YUKIMIRU_TESTFLIGHT_TEAM_ID"
    exit 0
fi

if [[ ${GITHUB_ACTIONS:-} == true ]]; then
    certificate_subject="$(awk -v fingerprint="$YUKIMIRU_TESTFLIGHT_SIGNING_IDENTITY" '
        $2 == fingerprint &&
        sub(/^[^"]*"Apple Distribution: /, "") &&
        sub(/ \([A-Z0-9]+\)"$/, "") { print }
    ' <<< "$identity_records")"
    if [[ -z $certificate_subject ]]; then
        echo "Could not identify the code-signing display name for log masking." >&2
        exit 1
    fi
    printf '::add-mask::%s\n' "${certificate_subject//%/%25}"
fi

search_list_modified=true
security list-keychains -d user -s "$keychain" ${original_keychains[@]+"${original_keychains[@]}"}

profile_directory="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
mkdir -p "$profile_directory"
profile_destination="$profile_directory/$YUKIMIRU_TESTFLIGHT_PROFILE_UUID.mobileprovision"
if [[ -e $profile_destination ]]; then
    if ! cmp -s "$profile" "$profile_destination"; then
        echo "An installed provisioning profile has the expected UUID but different contents." >&2
        exit 1
    fi
else
    cp "$profile" "$profile_destination"
    installed_profile="$profile_destination"
fi

export YUKIMIRU_TESTFLIGHT_PROFILE_UUID YUKIMIRU_TESTFLIGHT_SIGNING_IDENTITY
if [[ $mode == archive ]]; then
    YUKIMIRU_TESTFLIGHT_ARCHIVE_ONLY=1 YUKIMIRU_TESTFLIGHT_MARKETING_VERSION="$1" \
        bash scripts/upload-testflight.sh "$2"
    exit 0
fi

export APP_STORE_CONNECT_KEY_PATH="$private_dir/AuthKey.p8"
printf '%s\n' "$APP_STORE_CONNECT_API_KEY" > "$APP_STORE_CONNECT_KEY_PATH"
unset APP_STORE_CONNECT_API_KEY
xcrun swift scripts/publish-testflight.swift "$1" "$2"
