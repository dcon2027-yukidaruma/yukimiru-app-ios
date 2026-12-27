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
xcodebuild -version | tee "$run_dir/xcode-version.txt"

if [[ "$suite" == e2e ]]; then
    simulator_id="$(python3 scripts/ci-simulator.py "$run_dir")"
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
