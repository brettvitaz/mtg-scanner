#!/usr/bin/env bash
# Runs every iOS test on both supported iOS versions: one build, then all parts at the same time.
set -euo pipefail
cd "$(dirname "$0")/.."

versions=(18.6 26.5)
# Two simulators for each version, one for each interface test part below. Three are no faster, and with four
# the Mac is so busy that tests fail.
devices=("iPhone 16" "iPhone 16 Pro" "iPhone 17" "iPhone 17 Pro")
ui=MTGScannerUITests
second=("$ui/CaptureControlsTests" "$ui/ConfidenceFilterTests" "$ui/PriceFilterNavigationTests")
# The first part is everything the second leaves out, so that a new test class always runs.
parts=("${second[*]/#/-skip-testing:}" "${second[*]/#/-only-testing:}")

derived=tmp/ios-all-derived
out=tmp/ios-all-tests
rm -rf "$out"
mkdir -p "$out"
SECONDS=0

build() {
  xcodebuild build-for-testing -workspace apps/ios/MTGScanner.xcworkspace -scheme "$1" \
    -destination 'generic/platform=iOS Simulator' -derivedDataPath "$derived" \
    ONLY_ACTIVE_ARCH=YES ARCHS="$(uname -m)" CODE_SIGNING_ALLOWED=NO >"$out/build-$1.log" 2>&1 || {
    grep -E 'error:|BUILD' "$out/build-$1.log"
    exit 1
  }
}

simulator() { # <iOS version> <name>
  xcrun simctl list devices available -j | python3 -c '
import json, sys
runtime = "iOS-" + sys.argv[1].replace(".", "-")
for key, devices in json.load(sys.stdin)["devices"].items():
    if key.endswith(runtime):
        for device in devices:
            if device["name"] == sys.argv[2]:
                print(device["udid"]); sys.exit()
sys.exit(f"No {sys.argv[2]} simulator for iOS {sys.argv[1]}")' "$1" "$2"
}

run() { # <label> <xctestrun> <simulator> [test filters]
  local label=$1 products=$2 id=$3
  shift 3
  # Xcode's own parallel testing starts several copies of a simulator, which overloads the Mac here.
  xcodebuild test-without-building -xctestrun "$products" -destination "platform=iOS Simulator,id=$id" \
    -parallel-testing-enabled NO \
    -resultBundlePath "$out/$label.xcresult" "$@" >"$out/$label.log" 2>&1
}

ids=()
booted=()
for i in "${!devices[@]}"; do ids+=("$(simulator "${versions[i / 2]}" "${devices[i]}")"); done
for id in "${ids[@]}"; do
  if xcrun simctl boot "$id" 2>/dev/null; then booted+=("$id"); fi
done
# Leave simulators that were already running alone.
trap 'for id in ${booted[@]+"${booted[@]}"}; do xcrun simctl shutdown "$id" || true; done' EXIT

echo "Building..."
rm -f "$derived"/Build/Products/*.xctestrun
build MTGScannerKitTests
build MTGScanner
echo "Built at ${SECONDS}s"
kit=$(ls "$derived"/Build/Products/MTGScannerKitTests_*.xctestrun)
app=$(ls "$derived"/Build/Products/MTGScanner_*.xctestrun)
for id in "${ids[@]}"; do xcrun simctl bootstatus "$id" -b >/dev/null; done
echo "Simulators ready at ${SECONDS}s"

pids=()
labels=()
for v in 0 1; do
  run "kit-${versions[v]}" "$kit" "${ids[v * 2]}" &
  pids+=($!)
  labels+=("kit-${versions[v]}")
  for part in "${!parts[@]}"; do
    # shellcheck disable=SC2086 # each part is a list of arguments
    run "app$((part + 1))-${versions[v]}" "$app" "${ids[v * 2 + part]}" ${parts[part]} &
    pids+=($!)
    labels+=("app$((part + 1))-${versions[v]}")
  done
done

failed=0
for i in "${!pids[@]}"; do
  wait "${pids[i]}" || { echo "FAILED: ${labels[i]} (see $out/${labels[i]}.log)"; failed=1; }
done
python3 scripts/ios_test_totals.py "$out" "${versions[@]}" || failed=1
echo "Finished in ${SECONDS}s"
exit "$failed"
