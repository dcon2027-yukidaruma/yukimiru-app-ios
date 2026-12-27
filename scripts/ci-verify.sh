#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C
cd "$(dirname "${BASH_SOURCE[0]}")/.."

suite="${1:-}"
case "$suite" in
    unit) test_target=YukimiruCoreTests ;;
    integration) test_target=YukimiruIntegrationTests ;;
    e2e) ;;
    *) echo "Usage: $0 {unit|integration|e2e}" >&2; exit 2 ;;
esac

reports="$PWD/.build/ci/$suite"
mkdir -p "$reports"
run_dir="$(mktemp -d "$reports/run.XXXXXX")"
xcodebuild -version

if [[ "$suite" == e2e ]]; then
    destinations="$(xcodebuild -project Yukimiru.xcodeproj -scheme Yukimiru -showdestinations)"
    simulator_id="$(python3 - "$destinations" <<'PY'
import re
import sys

eligible = sys.argv[1].split("Ineligible destinations", 1)[0]
simulators = re.findall(
    r"platform:iOS Simulator,\s*(?:arch:[^,]+,\s*)?id:([0-9A-Fa-f-]{36}),\s*"
    r"OS:([\d.]+),\s*name:(iPhone[^}]+)",
    eligible,
)
if not simulators:
    sys.exit("No eligible iPhone simulator for the Yukimiru scheme")
device = max(
    simulators,
    key=lambda entry: (
        tuple(map(int, entry[1].split("."))),
        " Pro" in entry[2] and " Max" not in entry[2],
        entry[2],
    ),
)
print(device[0])
PY
)"
    result="$run_dir/Yukimiru.xcresult"
    xcodebuild -project Yukimiru.xcodeproj -scheme Yukimiru \
        -destination "platform=iOS Simulator,id=$simulator_id" -destination-timeout 120 \
        -configuration Debug -parallel-testing-enabled NO -enableCodeCoverage YES \
        -derivedDataPath "$PWD/.build/ci/derived-e2e" -resultBundlePath "$result" \
        CODE_SIGNING_ALLOWED=NO ENABLE_DEBUG_DYLIB=NO test 2>&1 | tee "$run_dir/tests.log"
    xcrun xccov view --report --json "$result" > "$run_dir/coverage.json"
    xcrun xcresulttool get test-results summary --path "$result" > "$run_dir/test-results.json"
else
    scratch="$PWD/.build/ci/swiftpm-$suite"
    filter="^${test_target}[./]"
    xcrun swift test --scratch-path "$scratch" --enable-code-coverage --filter "$filter" \
        2>&1 | tee "$run_dir/tests.log"
    coverage_path="$(xcrun swift test --scratch-path "$scratch" --show-codecov-path)"
    cp "$coverage_path" "$run_dir/coverage.json"
fi

python3 scripts/ci-coverage.py "$suite" "$run_dir"
