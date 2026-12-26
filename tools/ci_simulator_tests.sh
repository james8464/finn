#!/bin/bash
# Run one suite on a disposable GitHub-hosted simulator. Never reset a developer device.
set -euo pipefail
suite=${1:?suite required}
: "${DEVICE_ID:?}" "${RUNNER_TEMP:?}"
TEST_TARGETS=$(python3 tools/ci_test_groups.py "$suite")
[[ -n "$TEST_TARGETS" ]] || exit 1
if [[ "$suite" == interface-* ]]; then
  [[ "${GITHUB_ACTIONS:-}" == true && "${RUNNER_ENVIRONMENT:-}" == github-hosted ]] || exit 1
  xcrun simctl shutdown "$DEVICE_ID" || true
  xcrun simctl erase "$DEVICE_ID"
  xcrun simctl bootstatus "$DEVICE_ID" -b
fi

# A clean simulator exposes the local storefront to the next app process.
catalog_status=0
if [[ "$suite" == analysis ]]; then
  xcodebuild test -project Finn/Finn.xcodeproj -scheme Finn \
    -only-testing:FinnTests/StoreKitCatalogTests \
    -destination "platform=iOS Simulator,id=$DEVICE_ID" \
    -derivedDataPath "$RUNNER_TEMP/DerivedData" \
    -resultBundlePath "$RUNNER_TEMP/Catalog.xcresult" \
    -parallel-testing-enabled NO -test-timeouts-enabled YES \
    -default-test-execution-time-allowance 600 -jobs 2 \
    -collect-test-diagnostics never CODE_SIGNING_ALLOWED=NO || catalog_status=$?
fi
test_arguments=()
while IFS= read -r target; do
  test_arguments+=("-only-testing:$target")
done <<< "$TEST_TARGETS"
xcodebuild test \
  -project Finn/Finn.xcodeproj \
  -scheme Finn \
  "${test_arguments[@]}" \
  -destination "platform=iOS Simulator,id=$DEVICE_ID" \
  -derivedDataPath "$RUNNER_TEMP/DerivedData" \
  -resultBundlePath "$RUNNER_TEMP/$suite.xcresult" \
  -parallel-testing-enabled NO \
  -test-timeouts-enabled YES -default-test-execution-time-allowance 600 \
  -jobs 2 \
  -collect-test-diagnostics never \
  CODE_SIGNING_ALLOWED=NO
exit "$catalog_status"
